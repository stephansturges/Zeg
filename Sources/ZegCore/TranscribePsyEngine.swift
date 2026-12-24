@preconcurrency import AVFoundation
@preconcurrency import CoreML
import Accelerate
import FluidAudioLocal
import Foundation
import os

/// Offline-only adapter for Zeg's two bundled TranscribePsy2 models. Assets are
/// injected by URL and opened directly with Core ML; this type never invokes a
/// download or cache API.
public actor TranscribePsyEngine: SpeechWindowPreparing {
    private let modelDirectoryURLs: [TranscriptionModel: URL]
    private var manager: AsrManager?
    private var previewEnabled = true

    public func setPreviewEnabled(_ enabled: Bool) async {
        guard enabled != previewEnabled else { return }
        previewEnabled = enabled
        guard let model = preparedModel, let url = modelDirectoryURLs[model] else { return }
        await manager?.configurePreview(at: enabled ? url.appendingPathComponent("Preview.mlmodelc") : nil)
    }

    var isPreviewEncoderReady: Bool {
        get async { await manager?.isPreviewEncoderReady ?? false }
    }
    private var vocabularyCache: (file: NSObjectProtocol, tokens: [Int: String])?
    private var resampler = PCMResampler()
    // Prediction is a pure function of the emitted token sequence. Reuse
    // those calculations only while the same recording is growing.
    private struct Recording {
        let id = UUID()
        let model: TranscriptionModel
        let language: DictationLanguage
        var prefix: TdtPredictorPrefix? = TdtPredictorPrefix()
        var hasPreview = false
    }
    private var recording: Recording?
    private let logger = PrivacySafeLogger(category: "LocalTranscription")
    private let signposter = PrivacySafeSignposter(category: "LocalTranscription")

    public private(set) var isPrepared = false
    public private(set) var preparedModel: TranscriptionModel?

    public init(
        multilingualModelDirectoryURL: URL,
        compactModelDirectoryURL: URL
    ) {
        modelDirectoryURLs = [
            .multilingual: multilingualModelDirectoryURL.standardizedFileURL,
            .compact: compactModelDirectoryURL.standardizedFileURL,
        ]
    }

    /// Focused initializer used by the real-model smoke harness.
    public init(modelDirectoryURL: URL, model: TranscriptionModel = .multilingual) {
        modelDirectoryURLs = [model: modelDirectoryURL.standardizedFileURL]
    }

    public static func requiredAssetNames(for model: TranscriptionModel) -> [String] {
        ["Encoder.mlmodelc", "Decoder.mlmodelc", "JointDecisionv3.mlmodelc", "vocabulary.json"]
    }

    public func prepare(model: TranscriptionModel) async throws {
        guard preparedModel != model else { return }
        #if !arch(arm64)
        throw TranscribePsyEngineError.unsupportedArchitecture
        #else
        logger.info(.localModelLoadStarted)
        do {
            guard let modelDirectoryURL = modelDirectoryURLs[model] else {
                throw TranscribePsyEngineError.missingModelAsset(model.rawValue)
            }
            try Self.validateAssets(in: modelDirectoryURL, model: model)

            // Drop this actor's only reference before loading a replacement.
            // No suspension between deciding to switch and installing it.
            manager = nil
            recording = nil
            isPrepared = false
            preparedModel = nil

            let encoderConfiguration = MLModelConfiguration()
            encoderConfiguration.computeUnits = .cpuAndNeuralEngine
            let encoder = try MLModel(
                contentsOf: modelDirectoryURL.appendingPathComponent("Encoder.mlmodelc"),
                configuration: encoderConfiguration
            )
            let decoder = try TokenModel(
                contentsOf: modelDirectoryURL.appendingPathComponent("Decoder.mlmodelc"),
                role: .decoder
            )
            let joint = try TokenModel(
                contentsOf: modelDirectoryURL.appendingPathComponent("JointDecisionv3.mlmodelc"),
                role: .joint
            )
            let vocabulary = try sharedVocabulary(
                from: modelDirectoryURL.appendingPathComponent("vocabulary.json")
            )

            let models = AsrModels(
                encoder: encoder,
                decoder: decoder,
                joint: joint,
                vocabulary: vocabulary,
                version: model.fluidAudioVersion
            )
            let loaded = AsrManager(models: models, includeTokenTimings: false)
            // Run a fixed synthetic impulse through all three graphs. The
            // silence check would otherwise skip the first prediction.
            var signal = [Float](repeating: 0, count: 5120)
            signal[2048] = 0.1
            var state = try TdtDecoderState(decoderLayers: model.decoderLayers)
            _ = try await loaded.transcribe(signal, decoderState: &state)
            manager = loaded
            isPrepared = true
            preparedModel = model
            if decoder.usesAccelerate && joint.usesAccelerate {
                logger.info(.acceleratedTokenGraphsReady)
            }
            logger.info(.localModelLoadCompleted)
            // Recording and final transcription only depend on the full encoder.
            if previewEnabled {
                await loaded.configurePreview(at: modelDirectoryURL.appendingPathComponent("Preview.mlmodelc"))
            }
        } catch let error as TranscribePsyEngineError {
            logger.error(.operationFailed, error: error)
            throw error
        } catch {
            logger.error(.operationFailed, error: error)
            throw TranscribePsyEngineError.modelLoadFailed
        }
        #endif
    }

    public func transcribe(
        _ audio: CapturedAudio,
        language: DictationLanguage,
        model: TranscriptionModel
    ) async throws -> String {
        try await recognize(audio, language: language, model: model)
    }

    public func preview(
        _ audio: CapturedAudio, language: DictationLanguage, model: TranscriptionModel
    ) async throws -> String {
        try await recognize(audio, language: language, model: model, preview: true)
    }

    // At the start of a word both models can confidently guess a word in
    // the wrong language. Count from the first substantial signal, so a
    // pause after pressing Fn doesn't bypass the short-prefix safeguards.
    // This reads the existing buffer and never trims the recording.
    private static func firstPreviewConfidence(_ audio: CapturedAudio) -> Float? {
        guard audio.duration >= 0.20 else { return nil }
        let peak = vDSP.maximumMagnitude(audio.samples)
        guard peak > 0 else { return nil }
        let threshold = peak * 0.2
        guard let start = audio.samples.firstIndex(where: { abs($0) >= threshold }) else { return nil }
        switch Double(audio.samples.count - start) / audio.sampleRate {
        case ..<0.20: return nil
        case ..<0.30: return 0.90
        case ..<0.50: return 0.80
        default: return 0
        }
    }

    func prepareSpeech(
        from capture: any WindowedAudioCapturing, startedAt: ContinuousClock.Instant,
        language: DictationLanguage, model: TranscriptionModel
    ) async -> PreparedSpeech? {
        guard !Task.isCancelled, let manager, preparedModel == model else { return nil }
        let owner = Recording(model: model, language: language)
        recording = owner
        defer { if recording?.id == owner.id { recording = nil } }
        let rate = Double(ASRConstants.sampleRate)
        let margin = ASRConstants.samplesPerEncoderFrame
        var windows: PreparedWindows?
        while !Task.isCancelled {
            let start = windows?.nextStart ?? 0
            // Keep a frame on each side so the sample-rate converter has
            // the same filter history and lookahead as in the final pass.
            let offset = max(0, start - margin)
            let end = start + ASRConstants.maxModelSamples + margin
            do {
                try await Task.sleep(until: startedAt + .seconds(Double(end) / rate), clock: .continuous)
                guard let audio = await capture.snapshot(
                    start: Double(offset) / rate, duration: Double(end - offset) / rate
                ) else {
                    try await Task.sleep(for: .milliseconds(150))
                    continue
                }
                try Task.checkCancellation()
                let samples = try resampler.convert(audio.samples, from: audio.sampleRate, to: rate)
                windows = try await manager.prepareWindow(
                    samples, startingAt: offset, previous: windows,
                    language: language.fluidAudioLanguage)
            } catch {
                // A failed optimization always leaves the full ASR path available.
                break
            }
        }
        guard let current = recording, current.id == owner.id else { return nil }
        let completed = windows
        let prefix = completed == nil ? current.prefix : nil
        guard completed != nil || prefix != nil else { return nil }
        return PreparedSpeech(language: language, model: model) { audio in
            try await self.recognize(
                audio, language: language, model: model, prepared: completed, prefix: prefix
            )
        }
    }

    private func recognize(
        _ audio: CapturedAudio, language: DictationLanguage, model: TranscriptionModel,
        preview: Bool = false, prepared: PreparedWindows? = nil, prefix: TdtPredictorPrefix? = nil
    ) async throws -> String {
        guard !audio.samples.isEmpty, audio.sampleRate > 0 else {
            throw TranscribePsyEngineError.emptyAudio
        }
        var minimumConfidence: Float = 0
        if preview, recording?.hasPreview != true {
            guard let floor = Self.firstPreviewConfidence(audio) else { return "" }
            minimumConfidence = floor
        }
        try await prepare(model: model)
        guard let manager else { throw TranscribePsyEngineError.modelLoadFailed }

        do {
            logger.info(.localTranscriptionStarted)
            let transcript: String
            do {
                try Task.checkCancellation()
                logger.info(.audioResampleStarted)
                let resampleInterval = signposter.begin(.audioResampleStarted)
                let normalizedSamples: [Float]
                do {
                    defer {
                        signposter.end(.audioResampleCompleted, resampleInterval)
                        logger.info(.audioResampleCompleted)
                    }
                    normalizedSamples = try resampler.convert(
                        audio.samples,
                        from: audio.sampleRate,
                        to: 16_000
                    )
                }
                // Once the live window rolls, preserve the last prefix that
                // started at zero for use when the complete audio arrives.
                let active = preview && recording?.model == model && recording?.language == language
                    ? recording : nil
                let growing = audio.startsAtOrigin && audio.duration < DictationController.defaultLivePreviewWindow
                var decoderState = try TdtDecoderState(
                    decoderLayers: model.decoderLayers, prefix: growing ? active?.prefix ?? prefix : prefix
                )
                try Task.checkCancellation()
                let transcriptionInterval = signposter.begin(.localTranscriptionStarted)
                let result: ASRResult
                do {
                    defer {
                        signposter.end(.localInferenceReturned, transcriptionInterval)
                    }
                    result = try await manager.transcribe(
                        normalizedSamples,
                        decoderState: &decoderState,
                        language: language.fluidAudioLanguage,
                        prepared: prepared, preview: preview
                    )
                }
                logger.info(.localInferenceReturned)
                transcript = preview && result.confidence < minimumConfidence
                    ? "" : result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if let active, recording?.id == active.id {
                    if growing { recording?.prefix = decoderState.prefix }
                    if !transcript.isEmpty { recording?.hasPreview = true }
                }
            }
            logger.info(.localTranscriptionCompleted)
            return transcript
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as TranscribePsyEngineError {
            logger.error(.operationFailed, error: error)
            throw error
        } catch {
            logger.error(.operationFailed, error: error)
            throw TranscribePsyEngineError.transcriptionFailed
        }
    }

    public func releasePooledBuffers() async {
        guard let manager else { return }
        await manager.reset()
        logger.info(.pooledBuffersReleaseRequested)
    }

    public func recover(model: TranscriptionModel) async throws {
        if let manager {
            await manager.cleanup()
            self.manager = nil
        }
        isPrepared = false
        preparedModel = nil
        try await prepare(model: model)
    }

    static func validateAssets(in directory: URL, model: TranscriptionModel) throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(
            atPath: directory.path,
            isDirectory: &isDirectory
        ), isDirectory.boolValue else {
            throw TranscribePsyEngineError.missingModelAsset(model.rawValue)
        }

        for assetName in requiredAssetNames(for: model) {
            let assetURL = directory.appendingPathComponent(assetName)
            guard FileManager.default.fileExists(atPath: assetURL.path) else {
                throw TranscribePsyEngineError.missingModelAsset(assetName)
            }
        }
    }

    private func sharedVocabulary(from url: URL) throws -> [Int: String] {
        // The signed app hard-links the same table into both speech
        // models. Standalone exports may use independent files.
        let file = try? url.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        if let file, let vocabularyCache, vocabularyCache.file.isEqual(file) {
            return vocabularyCache.tokens
        }
        let tokens = try Self.loadVocabulary(from: url)
        if let file { vocabularyCache = (file, tokens) }
        return tokens
    }

    static func loadVocabulary(from url: URL) throws -> [Int: String] {
        do {
            let data = try Data(contentsOf: url, options: [.mappedIfSafe])
            let rawVocabulary = try JSONDecoder().decode([String: String].self, from: data)
            let vocabulary = Dictionary(
                uniqueKeysWithValues: rawVocabulary.compactMap { key, value in
                    Int(key).map { ($0, value) }
                }
            )
            guard !vocabulary.isEmpty else { throw TranscribePsyEngineError.invalidVocabulary }
            return vocabulary
        } catch let error as TranscribePsyEngineError {
            throw error
        } catch {
            throw TranscribePsyEngineError.invalidVocabulary
        }
    }
}

private extension TranscriptionModel {
    var fluidAudioVersion: AsrModelVersion {
        switch self {
        case .multilingual: .multilingual
        case .compact: .compact
        }
    }

    var decoderLayers: Int { fluidAudioVersion.decoderLayers }
}

extension DictationLanguage {
    var fluidAudioLanguage: Language? {
        switch self {
        case .automatic: nil
        case .bulgarian: .bulgarian
        case .croatian: .croatian
        case .czech: .czech
        case .danish: .danish
        case .dutch: .dutch
        case .english: .english
        case .estonian: .estonian
        case .finnish: .finnish
        case .french: .french
        case .german: .german
        case .greek: .greek
        case .hungarian: .hungarian
        case .italian: .italian
        case .latvian: .latvian
        case .lithuanian: .lithuanian
        case .maltese: .maltese
        case .polish: .polish
        case .portuguese: .portuguese
        case .romanian: .romanian
        case .russian: .russian
        case .slovak: .slovak
        case .slovenian: .slovenian
        case .spanish: .spanish
        case .swedish: .swedish
        case .ukrainian: .ukrainian
        }
    }
}

struct PCMResampler {
    private var converter: AVAudioConverter?

    static func resample(_ samples: [Float], from sourceRate: Double, to destinationRate: Double) throws -> [Float] {
        var resampler = PCMResampler()
        return try resampler.convert(samples, from: sourceRate, to: destinationRate)
    }

    mutating func convert(
        _ samples: [Float], from sourceRate: Double, to destinationRate: Double
    ) throws -> [Float] {
        guard !samples.isEmpty, sourceRate.isFinite, destinationRate.isFinite,
              sourceRate > 0, destinationRate > 0 else { throw TranscribePsyEngineError.emptyAudio }
        if abs(sourceRate - destinationRate) < 0.5 { return samples }

        if converter?.inputFormat.sampleRate != sourceRate || converter?.outputFormat.sampleRate != destinationRate {
            guard let source = AVAudioFormat(standardFormatWithSampleRate: sourceRate, channels: 1),
                  let destination = AVAudioFormat(standardFormatWithSampleRate: destinationRate, channels: 1)
            else { throw TranscribePsyEngineError.transcriptionFailed }
            converter = AVAudioConverter(from: source, to: destination)
        }
        let frames = ceil(Double(samples.count) * destinationRate / sourceRate) + 32
        let capacity = Int(UInt32.max) / MemoryLayout<Float>.stride
        guard let converter, samples.count <= capacity, frames <= Double(capacity) else {
            throw TranscribePsyEngineError.transcriptionFailed
        }
        // Each snapshot is independent. Clear the converter's filter state
        // before the borrowed buffers leave scope, including on failure.
        return try samples.withUnsafeBytes { source in
            try [Float](unsafeUninitializedCapacity: Int(frames)) { destination, count in
                let input = try Self.wrap(UnsafeMutableRawBufferPointer(mutating: source), format: converter.inputFormat)
                let output = try Self.wrap(UnsafeMutableRawBufferPointer(destination), format: converter.outputFormat)
                input.frameLength = AVAudioFrameCount(samples.count)
                output.frameLength = 0
                let consumed = OSAllocatedUnfairLock(initialState: false)
                var error: NSError?
                defer { converter.reset() }
                let status = converter.convert(to: output, error: &error) { _, flag in
                    let first = consumed.withLock { used in
                        defer { used = true }
                        return !used
                    }
                    flag.pointee = first ? .haveData : .endOfStream
                    return first ? input : nil
                }
                guard status != .error, error == nil, output.frameLength < destination.count else {
                    throw TranscribePsyEngineError.transcriptionFailed
                }
                count = Int(output.frameLength)
            }
        }
    }

    /// The synchronous converter reads from the immutable source and
    /// writes directly into the returned Array's uninitialized storage.
    private static func wrap(_ storage: UnsafeMutableRawBufferPointer, format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
            mNumberChannels: 1, mDataByteSize: UInt32(storage.count), mData: storage.baseAddress
        ))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: &list, deallocator: nil) else {
            throw TranscribePsyEngineError.transcriptionFailed
        }
        return buffer
    }
}
