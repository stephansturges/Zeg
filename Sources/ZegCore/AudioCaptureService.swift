@preconcurrency import AVFoundation
import Accelerate
import CoreAudio
import Foundation
import ZegAudioBridge
import os

/// Thread-safe, memory-only audio storage shared with AVAudioEngine's render callback.
final class AudioSampleAccumulator: @unchecked Sendable {
    private struct BorrowedSamples: @unchecked Sendable {
        let baseAddress: UnsafePointer<Float>?
        let count: Int
    }

    struct State: Sendable {
        var samples: [Float] = []
        var firstSample = 0
        var didSignalLimit = false
        var meteredThrough = 0
    }

    let sampleRate: Double
    let maximumSampleCount: Int
    private let state: OSAllocatedUnfairLock<State>

    init(sampleRate: Double, maximumDuration: TimeInterval) {
        self.sampleRate = sampleRate
        maximumSampleCount = max(1, Int((sampleRate * maximumDuration).rounded(.down)))
        var initial = State()
        // The watchdog drains every three seconds, including when preview
        // is off. Leave room for a full model window if reads are delayed.
        let capacity = PCMArchive.unit(for: sampleRate) == nil
            ? maximumSampleCount : min(maximumSampleCount, Int(sampleRate) * 16)
        initial.samples.reserveCapacity(capacity)
        state = OSAllocatedUnfairLock(initialState: initial)
    }

    /// Returns true exactly once, when the duration cap is first reached.
    @discardableResult
    func append(_ newSamples: [Float]) -> Bool {
        newSamples.withUnsafeBufferPointer { append($0) }
    }

    /// Pointer overload used by the audio render callback so it does not need
    /// to materialize a transient `[Float]` for every input buffer.
    @discardableResult
    func append(_ newSamples: UnsafeBufferPointer<Float>) -> Bool {
        let borrowed = BorrowedSamples(
            baseAddress: newSamples.baseAddress,
            count: newSamples.count
        )
        return state.withLock { state in
            let newSamples = UnsafeBufferPointer(
                start: borrowed.baseAddress,
                count: borrowed.count
            )
            let remaining = maximumSampleCount - state.firstSample - state.samples.count
            guard remaining > 0 else { return false }
            state.samples.append(contentsOf: newSamples.prefix(remaining))
            guard state.firstSample + state.samples.count == maximumSampleCount, !state.didSignalLimit else {
                return false
            }
            state.didSignalLimit = true
            return true
        }
    }

    /// Exchange two raw buffers under the tap lock. Retain at least
    /// 80 ms for the level meter and the next converter's filter history.
    /// The caller exclusively owns the retired buffer until the next swap.
    func handOff(into spare: inout [Float], unit: Int, after previousEnd: Int) -> Range<Int>? {
        spare.removeAll(keepingCapacity: true)
        return state.withLockUnchecked { state in
            let end = state.firstSample + state.samples.count
            guard end > previousEnd else { return nil }
            let start = state.firstSample
            let keepFrom = max(0, end / unit - 2) * unit
            spare.append(contentsOf: state.samples.suffix(end - keepFrom))
            swap(&state.samples, &spare)
            state.firstSample = keepFrom
            return start..<end
        }
    }

    var sampleCount: Int {
        state.withLock { $0.firstSample + $0.samples.count }
    }

    /// Direct path for 16 kHz and nonstandard sample rates.
    func withSamples<Result: Sendable>(_ body: @Sendable ([Float]) -> Result) -> Result {
        state.withLock { body($0.samples) }
    }

    /// Read at most 60 ms from the existing mono buffer on the consumer's
    /// queue. No new audio tap, copying the recording or work in the callback.
    func recentRMS() -> Float? {
        state.withLock { state in
            let end = state.firstSample + state.samples.count
            guard end > state.meteredThrough else { return nil }
            let start = max(state.firstSample, state.meteredThrough, end - max(1, Int(sampleRate * 0.06)))
            state.meteredThrough = end
            return vDSP.rootMeanSquare(state.samples[(start - state.firstSample)...])
        }
    }
}

/// Owned by the capture actor. The tap keeps recording while the retired
/// buffer is resampled. Only the unfinished filter tail is ever replaced.
final class PCMArchive {
    static let rate = 16_000.0
    private static let framesPerUnit = 640
    private let unit: Int?
    private var sampleRate: Double { unit == nil ? tap.sampleRate : Self.rate }
    let tap: AudioSampleAccumulator
    private var converter = PCMResampler()
    private var spare: [Float] = []
    private var pending: Range<Int>?
    private var consumed = 0
    private var stable = 0
    private var samples: [Float] = []

    /// A 40 ms boundary falls on an exact sample at both rates. Other
    /// devices use the original single-pass path, including native 16 kHz.
    static func unit(for rate: Double) -> Int? {
        switch rate {
        case 8_000, 11_025, 12_000, 22_050, 24_000, 32_000, 44_100, 48_000,
             88_200, 96_000, 176_400, 192_000:
            Int(rate) / 25
        default:
            nil
        }
    }

    init(_ tap: AudioSampleAccumulator) {
        self.tap = tap
        unit = Self.unit(for: tap.sampleRate)
        guard let unit else { return }
        spare.reserveCapacity(min(tap.maximumSampleCount, Int(tap.sampleRate) * 16))
        samples.reserveCapacity(tap.maximumSampleCount / unit * Self.framesPerUnit)
    }

    func update() throws {
        guard let unit else { return }
        // A transient conversion failure must leave the entire input
        // available to the next reader, including a final stop.
        if let pending { try commit(pending, unit: unit) }
        guard let range = tap.handOff(into: &spare, unit: unit, after: consumed) else { return }
        pending = range
        try commit(range, unit: unit)
    }

    private func commit(_ range: Range<Int>, unit: Int) throws {
        let block = try converter.convert(spare, from: tap.sampleRate, to: Self.rate)
        let offset = range.lowerBound / unit * Self.framesPerUnit
        let next = max(0, range.upperBound / unit - 1) * Self.framesPerUnit
        guard offset <= stable, stable <= next, next <= offset + block.count else {
            throw TranscribePsyEngineError.transcriptionFailed
        }
        // Keep 40–80 ms tentative. New audio supplies the lookahead that
        // the last pass lacked. The final pass keeps its end-of-stream tail.
        samples.removeLast(samples.count - stable)
        samples.append(contentsOf: block.dropFirst(stable - offset))
        stable = next
        consumed = range.upperBound
        pending = nil
    }

    private func read<Result: Sendable>(_ body: @Sendable ([Float]) -> Result) throws -> Result {
        if unit == nil { return tap.withSamples(body) }
        try update()
        return body(samples)
    }

    /// Always detach live windows so the next append cannot trigger
    /// copy-on-write of the entire recording.
    func trailingSnapshot(maximumDuration: TimeInterval) throws -> CapturedAudio? {
        guard maximumDuration.isFinite, maximumDuration > 0 else { return nil }
        let rate = sampleRate
        let limit = max(1, Int(min(Double(tap.maximumSampleCount) * rate / tap.sampleRate,
                                   rate * maximumDuration)))
        return try read { input in
            guard let start = PreviewWindow.start(in: input, rate: rate, limit: limit) else { return nil }
            let copy = input.withUnsafeBufferPointer { Array($0[start...]) }
            return CapturedAudio(samples: copy, sampleRate: rate, startFrame: start)
        }
    }

    func window(start: TimeInterval, duration: TimeInterval) throws -> CapturedAudio? {
        let rate = sampleRate
        let lower = (start * rate).rounded()
        let upper = ((start + duration) * rate).rounded()
        return try read { input in
            guard lower >= 0, upper > lower, upper <= Double(input.count) else { return nil }
            let copy = input.withUnsafeBufferPointer { Array($0[Int(lower)..<Int(upper)]) }
            return CapturedAudio(samples: copy, sampleRate: rate)
        }
    }

    /// Transfer the entire recording only after the tap has stopped.
    func finish() throws -> CapturedAudio {
        let input = try read { $0 }
        guard !input.isEmpty else { throw AudioCaptureError.noAudioCaptured }
        return CapturedAudio(samples: input, sampleRate: sampleRate)
    }
}

/// Reuses one bounded mixdown scratch buffer for the lifetime of an installed
/// tap. AVAudioEngine invokes one tap serially; this object is captured by only
/// that callback and never crosses into controller state.
final class AudioTapSampleProcessor: @unchecked Sendable {
    private var mixdownScratch: [Float]

    init(initialFrameCapacity: Int) {
        mixdownScratch = [Float](repeating: 0, count: max(1, initialFrameCapacity))
    }

    @discardableResult
    func append(
        _ buffer: AVAudioPCMBuffer,
        to accumulator: AudioSampleAccumulator
    ) -> Bool {
        // A late packet from a changing route must never be resampled at the
        // old rate or read as separate channels when the data is interleaved.
        let format = buffer.format
        guard format.sampleRate == accumulator.sampleRate,
              !format.isInterleaved || format.channelCount == 1,
              let channels = buffer.floatChannelData else { return false }
        let frameCount = Int(buffer.frameLength)
        let channelCount = Int(format.channelCount)
        guard frameCount > 0, channelCount > 0 else { return false }

        if channelCount == 1 {
            return accumulator.append(
                UnsafeBufferPointer(start: channels[0], count: frameCount)
            )
        }

        let scale = 1 / Float(channelCount)
        return mixdownScratch.withUnsafeMutableBufferPointer { scratch in
            // Some devices hand the tap more frames than requested.
            // Mix those in place in bounded chunks without reallocating.
            var offset = 0
            while offset < frameCount {
                let count = min(scratch.count, frameCount - offset)
                for frame in 0..<count {
                    var mixed: Float = 0
                    for channel in 0..<channelCount {
                        mixed += channels[channel][offset + frame] * scale
                    }
                    scratch[frame] = mixed
                }
                if accumulator.append(UnsafeBufferPointer(rebasing: scratch[..<count])) { return true }
                offset += count
            }
            return false
        }
    }
}

public actor AudioCaptureService: WindowedAudioCapturing {
    public static let maximumDuration: TimeInterval = 10 * 60
    private static let tapBufferSize: AVAudioFrameCount = 1_024

    private var engine: ZegAudioInput?
    private var starting = false
    private var archive: PCMArchive?
    private var inputWatchdog: Task<Void, Never>?
    private let logger = PrivacySafeLogger(category: "AudioCapture")
    private let signposter = PrivacySafeSignposter(category: "AudioCapture")

    public init() {}

    public func availableInputDevices() async -> [AudioInputDevice] {
        Self.inputDevices()
    }

    public func start(
        inputDeviceUID: String?,
        maximumDurationReached: @escaping @Sendable () async -> Void
    ) async throws -> AudioInputSelection {
        try await start(inputDeviceUID: inputDeviceUID, after: nil, maximumDurationReached: maximumDurationReached)
    }

    public func start(
        inputDeviceUID: String?,
        after cue: Task<Void, Never>?,
        maximumDurationReached: @escaping @Sendable () async -> Void
    ) async throws -> AudioInputSelection {
        logger.info(.audioCaptureStartEntered)
        let captureStartInterval = signposter.begin(.audioCaptureStartEntered)
        defer { signposter.end(.audioCaptureStarted, captureStartInterval) }
        guard engine == nil, !starting else { throw AudioCaptureError.alreadyRecording }
        starting = true
        defer { starting = false }
        guard await Self.requestMicrophonePermission() else {
            throw AudioCaptureError.microphonePermissionDenied
        }

        try Task.checkCancellation()
        guard engine == nil else { throw AudioCaptureError.alreadyRecording }
        // Give a switching headset time to settle only if the first attempt
        // fails. Re-resolve its ID and use a fresh graph for every attempt.
        let defaultSelection: AudioInputSelection = inputDeviceUID == nil ? .systemDefault : .fellBackToSystemDefault
        for delay in [Duration.milliseconds(80), .milliseconds(160)] {
            let device = inputDeviceUID.flatMap { uid -> AudioDeviceID? in
                guard let id = Self.audioDeviceID(forUID: uid), Self.hasInputStreams(id) else { return nil }
                return id
            }
            do {
                try await startEngine(device: device, after: cue, stopRequested: maximumDurationReached)
                return device == nil ? defaultSelection : .requestedDevice
            } catch is AudioCaptureError {
                try Task.checkCancellation()
                logger.info(.audioCaptureRetry)
                await cue?.value
                try await Task.sleep(for: delay)
            }
        }
        // A selected device that still enumerates can be unusable. Preserve
        // the existing last chance to record on the system default.
        try await startEngine(device: nil, after: cue, stopRequested: maximumDurationReached)
        return defaultSelection
    }

    private func startEngine(
        device: AudioDeviceID?,
        after cue: Task<Void, Never>?,
        stopRequested: @escaping @Sendable () async -> Void
    ) async throws {
        try Task.checkCancellation()
        guard let newEngine = ZegAudioInput(
            engine: AVAudioEngine(),
            deviceID: device ?? kAudioObjectUnknown
        ) else {
            throw AudioCaptureError.microphoneUnavailable
        }
        defer {
            if engine !== newEngine { newEngine.stop() }
        }

        let newAccumulator = AudioSampleAccumulator(
            sampleRate: newEngine.sampleRate,
            maximumDuration: Self.maximumDuration
        )
        let sampleProcessor = AudioTapSampleProcessor(
            initialFrameCapacity: Int(Self.tapBufferSize)
        )
        try Task.checkCancellation()
        let prepared = newEngine.prepare(withBufferSize: Self.tapBufferSize) { @Sendable buffer, _ in
            if sampleProcessor.append(buffer, to: newAccumulator) {
                Task {
                    await stopRequested()
                }
            }
        }

        guard prepared else { throw AudioCaptureError.invalidInputFormat }
        await cue?.value
        try Task.checkCancellation()
        guard newEngine.start() else { throw AudioCaptureError.engineStartFailed }
        try Task.checkCancellation()

        engine = newEngine
        archive = PCMArchive(newAccumulator)
        // A live but silent input still delivers frames. Check for a stopped
        // tap, never voice activity, and only while this capture exists.
        inputWatchdog = Task { [weak self, weak newAccumulator] in
            var previousCount = 0
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                guard let newAccumulator, let count = await self?.checkInput(newAccumulator),
                      !Task.isCancelled else { return }
                guard count > previousCount else {
                    await stopRequested()
                    return
                }
                previousCount = count
            }
        }
        logger.info(.audioCaptureStarted)
    }

    private func checkInput(_ expected: AudioSampleAccumulator) -> Int? {
        guard archive?.tap === expected, !Task.isCancelled else { return nil }
        try? archive?.update()
        return expected.sampleCount
    }

    public func stop() async throws -> CapturedAudio {
        logger.info(.audioCaptureStopEntered)
        let captureStopInterval = signposter.begin(.audioCaptureStopEntered)
        defer { signposter.end(.audioCaptureStopped, captureStopInterval) }
        guard let activeEngine = engine, let archive else {
            throw AudioCaptureError.notRecording
        }

        tearDown(activeEngine)
        let result = try archive.finish()
        logger.info(.audioCaptureStopped)
        return result
    }

    /// Linear RMS of new microphone input. A stalled tap returns nil, never
    /// the last nonzero level indefinitely.
    public func inputLevel() -> Float? {
        archive?.tap.recentRMS()
    }

    public func snapshot(start: TimeInterval, duration: TimeInterval) -> CapturedAudio? {
        try? archive?.window(start: start, duration: duration)
    }

    public func snapshot(maximumDuration: TimeInterval) async -> CapturedAudio? {
        guard let archive else { return nil }
        logger.info(.audioSnapshotLockEntered)
        defer { logger.info(.audioSnapshotCopyCompleted) }
        return try? archive.trailingSnapshot(maximumDuration: maximumDuration)
    }

    public func cancel() async {
        guard let activeEngine = engine else { return }
        tearDown(activeEngine)
        logger.info(.audioCaptureCancelled)
    }

    private func tearDown(_ activeEngine: ZegAudioInput) {
        inputWatchdog?.cancel()
        inputWatchdog = nil
        activeEngine.stop()
        engine = nil
        archive = nil
    }

    /// Setup and recording must agree about whether macOS will allow input.
    public static var microphonePermission: AVAudioApplication.recordPermission {
        AVAudioApplication.shared.recordPermission
    }

    public static func requestMicrophonePermission() async -> Bool {
        switch microphonePermission {
        case .granted:
            true
        case .denied:
            false
        case .undetermined:
            await withCheckedContinuation { continuation in
                AVAudioApplication.requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        @unknown default:
            false
        }
    }

    private static func inputDevices() -> [AudioInputDevice] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize
        ) == noErr, dataSize > 0 else { return [] }

        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var identifiers = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize,
            &identifiers
        ) == noErr else { return [] }

        address.mSelector = kAudioHardwarePropertyDefaultInputDevice
        var defaultInput = AudioDeviceID(kAudioObjectUnknown)
        var inputSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        if AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &inputSize, &defaultInput
        ) != noErr {
            defaultInput = AudioDeviceID(kAudioObjectUnknown)
        }

        return identifiers.compactMap { identifier in
            guard hasInputStreams(identifier),
                  let uid = stringProperty(
                      selector: kAudioDevicePropertyDeviceUID,
                      deviceID: identifier
                  ),
                  let name = stringProperty(
                      selector: kAudioObjectPropertyName,
                      deviceID: identifier
                  ) else { return nil }
            return AudioInputDevice(uid: uid, name: name, isSystemDefault: identifier == defaultInput)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func hasInputStreams(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr
            && size >= UInt32(MemoryLayout<AudioStreamID>.size)
    }

    private static func stringProperty(
        selector: AudioObjectPropertySelector,
        deviceID: AudioDeviceID
    ) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(
            deviceID,
            &address,
            0,
            nil,
            &size,
            &value
        ) == noErr, let value else { return nil }
        return value.takeUnretainedValue() as String
    }

    private static func audioDeviceID(forUID uid: String) -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var unmanagedUID: Unmanaged<CFString>? = Unmanaged.passUnretained(uid as CFString)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            UInt32(MemoryLayout<Unmanaged<CFString>?>.size),
            &unmanagedUID,
            &size,
            &deviceID
        )
        return status == noErr && deviceID != 0 ? deviceID : nil
    }
}
