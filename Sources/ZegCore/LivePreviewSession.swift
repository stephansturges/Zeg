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
        var consensus = PreviewConsensus()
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
                    if let pending = consensus.finishPause(), !Task.isCancelled {
                        await publish(pending)
                    }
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
                if let visible = consensus.update(text, startFrame: audio.startFrame) {
                    logger.info(.livePreviewPublishRequested)
                    await publish(visible)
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

/// Two successive readings can agree on the start of a phrase and then
/// briefly disagree as the last syllable arrives. Hold that revision for
/// one tick. New words and changes to the last word appear immediately.
/// The state lives inside a single preview task and never feeds final ASR.
struct PreviewConsensus {
    private var frame = 0
    private var previous: [String] = []
    private var agreed = 0
    private var pending: String?

    mutating func update(_ text: String, startFrame: Int) -> String? {
        guard !text.isEmpty else { return finishPause() }
        let words = text.split(whereSeparator: \.isWhitespace).prefix(48).map {
            $0.trimmingCharacters(in: .punctuationCharacters).lowercased()
        }
        let sameWindow = frame == startFrame
        let common = sameWindow ? zip(previous, words).prefix { $0 == $1 }.count : 0
        if sameWindow && common < agreed && common + 1 < previous.count {
            agreed = 0
            pending = text
            return nil
        }
        pending = nil
        frame = startFrame
        previous = words
        agreed = common
        return text
    }

    mutating func finishPause() -> String? {
        defer { self = Self() }
        return pending
    }
}
