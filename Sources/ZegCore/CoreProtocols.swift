import Foundation

public protocol AudioCapturing: Sendable {
    func availableInputDevices() async -> [AudioInputDevice]

    func start(
        inputDeviceUID: String?,
        maximumDurationReached: @escaping @Sendable () async -> Void
    ) async throws -> AudioInputSelection

    /// An implementation may configure its device while the cue plays,
    /// but must wait for it before capturing any audio.
    func start(
        inputDeviceUID: String?,
        after cue: Task<Void, Never>?,
        maximumDurationReached: @escaping @Sendable () async -> Void
    ) async throws -> AudioInputSelection

    /// Returns only the trailing portion of the active in-memory capture for
    /// an optional local preview. Implementations must not persist the snapshot
    /// or expose the accumulator's growing backing storage.
    func snapshot(maximumDuration: TimeInterval) async -> CapturedAudio?

    func stop() async throws -> CapturedAudio
    func cancel() async
}

public extension AudioCapturing {
    func start(
        inputDeviceUID: String?,
        after cue: Task<Void, Never>?,
        maximumDurationReached: @escaping @Sendable () async -> Void
    ) async throws -> AudioInputSelection {
        await cue?.value
        try Task.checkCancellation()
        return try await start(inputDeviceUID: inputDeviceUID, maximumDurationReached: maximumDurationReached)
    }
}

/// An append-only capture can expose one complete model window without
/// copying the growing prefix of a long recording.
public protocol WindowedAudioCapturing: AudioCapturing {
    func snapshot(start: TimeInterval, duration: TimeInterval) async -> CapturedAudio?
}

/// A session-scoped, cancellable optimization. The final pass still takes
/// the complete audio and verifies every reusable window against it.
struct PreparedSpeech: Sendable {
    let language: DictationLanguage
    let model: TranscriptionModel
    let finish: @Sendable (CapturedAudio) async throws -> String
}

protocol SpeechWindowPreparing: LocalTranscriptionEngine {
    func prepareSpeech(
        from capture: any WindowedAudioCapturing,
        startedAt: ContinuousClock.Instant,
        language: DictationLanguage, model: TranscriptionModel
    ) async -> PreparedSpeech?
}

public protocol LocalTranscriptionEngine: Sendable {
    func prepare(model: TranscriptionModel) async throws
    func setPreviewEnabled(_ enabled: Bool) async
    func transcribe(
        _ audio: CapturedAudio,
        language: DictationLanguage,
        model: TranscriptionModel
    ) async throws -> String

    func preview(
        _ audio: CapturedAudio, language: DictationLanguage, model: TranscriptionModel
    ) async throws -> String

    /// Optional idle-only maintenance hooks. Engines without retained pools or
    /// a reload boundary inherit the no-op defaults below.
    func releasePooledBuffers() async
    func recover(model: TranscriptionModel) async throws
}

public extension LocalTranscriptionEngine {
    func setPreviewEnabled(_ enabled: Bool) async {}

    func preview(
        _ audio: CapturedAudio, language: DictationLanguage, model: TranscriptionModel
    ) async throws -> String {
        try await transcribe(audio, language: language, model: model)
    }

    func releasePooledBuffers() async {}

    func recover(model: TranscriptionModel) async throws {
        try await prepare(model: model)
    }
}

public protocol TranscriptNormalizing: Sendable {
    var sharesSmartModel: Bool { get }

    func prepare(
        modelURL: URL,
        selection: LlamaBackendSelection,
        warmUp: Bool,
        deadlineMilliseconds: Int
    ) async throws -> LlamaBackend

    func normalize(
        _ input: NormalizationInput,
        settings: CleanupSettings,
        cancellation: S1MiniCancellationToken,
        deadlineMilliseconds: Int
    ) async -> DictationOutcome

    func unload() async
}

public extension TranscriptNormalizing {
    var sharesSmartModel: Bool { false }
}

extension S1MiniNormalizer: TranscriptNormalizing {}

public enum SmartDestination: Sendable {
    case editor, terminal, browser

    /// Stopping a Smart recording requests one formatted paste if needed.
    /// This does not enable clipboard fallback for ordinary dictation or retries.
    @MainActor public func needsFormattedPaste(_ text: String) -> Bool {
        self != .editor && TextInsertionService.containsLineSeparator(text)
    }
}

@MainActor
public protocol TextInserting: AnyObject {
    var smartDestination: SmartDestination { get }
    /// Called once when a recording is accepted. A pending result keeps
    /// its own destination even if another recording starts meanwhile.
    func capturingDestination() -> any TextInserting

    /// Pin the destination after a successful edit. If the editor can't
    /// establish an append point, the combined result remains copyable.
    func destinationForContinuation() -> (any TextInserting)?

    func insert(
        _ transcript: InsertableTranscript,
        clipboardFallbackEnabled: Bool
    ) async throws -> TextInsertionMethod

    func copyToClipboard(_ transcript: InsertableTranscript) throws

    func insertConfirmedMultiline(
        _ transcript: InsertableTranscript
    ) async throws -> TextInsertionMethod
}

public extension TextInserting {
    var smartDestination: SmartDestination { .editor }
    func capturingDestination() -> any TextInserting { self }
    func destinationForContinuation() -> (any TextInserting)? { nil }

    func copyToClipboard(_ transcript: InsertableTranscript) throws {
        _ = transcript
        throw TextInsertionError.insertionFailed
    }

    func insertConfirmedMultiline(
        _ transcript: InsertableTranscript
    ) async throws -> TextInsertionMethod {
        try await insert(transcript, clipboardFallbackEnabled: true)
    }
}

@MainActor
public protocol GlobalHotkeyRegistering: AnyObject {
    func register(
        _ configuration: HotkeyConfiguration,
        onEvent: @escaping @MainActor @Sendable (GlobalHotkeyPhase) -> Void
    ) throws

    func unregister()
}

@MainActor
public protocol GlobalPointerButtonRegistering: AnyObject {
    func register(
        buttonNumber: UInt32?,
        onEvent: @escaping @MainActor @Sendable (GlobalHotkeyPhase) -> Void
    )

    func unregister()
}
