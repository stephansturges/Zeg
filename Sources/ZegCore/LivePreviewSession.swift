import Foundation

/// Per-recording preview scheduler. It shares the production capture and model
/// actors and enters MainActor only through the publish callbacks.
actor LivePreviewSession {
    private let audioCapture: any AudioCapturing
    private let transcriptionEngine: any LocalTranscriptionEngine
    private let interval: Duration
    private let maximumWindow: TimeInterval
    private let minimumDuration: TimeInterval
    private let language: DictationLanguage
    private let model: TranscriptionModel
    private let latencyBudget: Duration
    private let publish: @MainActor @Sendable (String) -> Void
    private let circuitOpened: @MainActor @Sendable () -> Void
    private let logger = PrivacySafeLogger(category: "LivePreview")
    private let signposter = PrivacySafeSignposter(category: "LivePreview")
    private static let maximumConsecutiveFailures = 3

    init(
        audioCapture: any AudioCapturing,
        transcriptionEngine: any LocalTranscriptionEngine,
        interval: Duration,
        maximumWindow: TimeInterval,
        minimumDuration: TimeInterval,
        language: DictationLanguage,
        model: TranscriptionModel,
        latencyBudget: Duration,
        publish: @escaping @MainActor @Sendable (String) -> Void,
        circuitOpened: @escaping @MainActor @Sendable () -> Void
    ) {
        self.audioCapture = audioCapture
        self.transcriptionEngine = transcriptionEngine
        self.interval = interval
        self.maximumWindow = maximumWindow
        self.minimumDuration = minimumDuration
        self.language = language
        self.model = model
        self.latencyBudget = latencyBudget
        self.publish = publish
        self.circuitOpened = circuitOpened
    }

    func run(startedAt: ContinuousClock.Instant) async {
        let clock = ContinuousClock()
        var consecutiveFailures = 0
        // Start with a confidence-gated glimpse. When a Bluetooth input
        // delivers in bursts, retry promptly instead of losing a full tick.
        var delay = max(.zero, min(interval, .milliseconds(230)) - (clock.now - startedAt))
        var awaitingSpeech = true
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: delay, tolerance: .milliseconds(2), clock: .continuous)
                delay = interval
                try Task.checkCancellation()
                let cycleStart = clock.now

                logger.info(.livePreviewSnapshotStarted)
                let snapshotInterval = signposter.begin(.livePreviewSnapshotStarted)
                let snapshot = await audioCapture.snapshot(maximumDuration: maximumWindow)
                signposter.end(.livePreviewSnapshotCompleted, snapshotInterval)
                logger.info(.livePreviewSnapshotCompleted)

                guard let audio = snapshot, audio.duration >= minimumDuration else {
                    if awaitingSpeech { delay = min(interval, .milliseconds(55)) }
                    continue
                }

                logger.info(.livePreviewInferenceStarted)
                let inferenceInterval = signposter.begin(.livePreviewInferenceStarted)
                let text: String
                do {
                    text = try await transcriptionEngine.preview(
                        audio,
                        language: language,
                        model: model
                    )
                } catch {
                    signposter.end(.livePreviewInferenceCompleted, inferenceInterval)
                    logger.info(.livePreviewInferenceCompleted)
                    throw error
                }
                signposter.end(.livePreviewInferenceCompleted, inferenceInterval)
                logger.info(.livePreviewInferenceCompleted)

                try Task.checkCancellation()
                if !text.isEmpty {
                    logger.info(.livePreviewPublishRequested)
                    await publish(text)
                    awaitingSpeech = false
                }
                consecutiveFailures = 0

                let elapsed = clock.now - cycleStart
                if elapsed > latencyBudget {
                    logger.info(.livePreviewBudgetExceeded)
                    logger.info(.livePreviewCircuitOpened)
                    await circuitOpened()
                    return
                }
                // Target start-to-start cadence. Never queue a backlog or
                // saturate a slower Mac with back-to-back preview calls.
                delay = max(interval / 3, interval - elapsed)
                if awaitingSpeech {
                    // A quiet start or a withheld first word can end at any
                    // point. Check again promptly, giving slow decodes room.
                    let retry = audio.duration < 0.5
                        ? Duration.milliseconds(65) : max(.milliseconds(95), elapsed * 3)
                    delay = min(delay, retry)
                }
            } catch is CancellationError {
                return
            } catch {
                logger.error(.operationFailed, error: error)
                consecutiveFailures += 1
                guard consecutiveFailures < Self.maximumConsecutiveFailures else {
                    logger.info(.livePreviewCircuitOpened)
                    await circuitOpened()
                    return
                }
                // Preview is optional: retry a bounded number of transient
                // failures without allowing an error loop to compete with the
                // final transcription for the remainder of the recording.
            }
        }
    }
}
