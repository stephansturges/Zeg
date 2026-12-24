import Foundation
import Observation

private final class BoundedDrainReply: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?

    init(_ continuation: CheckedContinuation<Void, Never>) {
        self.continuation = continuation
    }

    func finish() {
        let continuation = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume()
    }
}

@MainActor
@Observable
public final class DictationController {
    public static let maximumExternalAudioDuration: TimeInterval = 10 * 60
    public static let defaultLivePreviewInterval: Duration = .milliseconds(255)
    nonisolated public static let defaultLivePreviewWindow: TimeInterval = 8

    nonisolated static func defaultLivePreviewLatencyBudget(
        for interval: Duration
    ) -> Duration {
        max(.seconds(2), interval * 4)
    }

    public private(set) var state: DictationSessionState = .idle
    public private(set) var settings: AppSettings
    public private(set) var recordingStartedAt: Date?
    public private(set) var pendingTranscript: String?
    public private(set) var pendingInsertions = PendingInsertionStore()
    public private(set) var cleanupStatus: CleanupStatus = .disabled
    public private(set) var overlay: DictationOverlay? {
        didSet {
            if oldValue != overlay { onOverlayChange?(overlay) }
        }
    }

    public enum SmartRewrite: Sendable {
        case draft(String, warning: String? = nil)
        case originalOnly(String)
    }

    /// The stop action requests insertion. Only finished, checked text may
    /// take this route. A cancelled or failed rewrite never types anything.
    @ObservationIgnored
    public var onSmartRewrite: (@MainActor @Sendable (FinalTranscript) async -> SmartRewrite)?

    @ObservationIgnored
    public var onSmartModeChange: (@MainActor @Sendable (Bool) -> Void)?

    public private(set) var smartModeRequested = false {
        didSet {
            if oldValue != smartModeRequested { onSmartModeChange?(smartModeRequested) }
        }
    }

    /// Applies to the next microphone recording. An in-progress recording
    /// keeps its own choice, even if the user changes the default in the menu.
    public var smartModeByDefault = false {
        didSet {
            if oldValue != smartModeByDefault, currentSessionID == nil {
                updateOrdinaryCleanupResidency()
            }
        }
    }

    public var smartRecordingID: DictationSessionID? {
        guard settings.liveTranscriptOverlayEnabled, onSmartRewrite != nil,
              state == .recording || (state == .preparing && overlay == .starting) else { return nil }
        return currentSessionID
    }

    @discardableResult
    public func setSmartMode(_ enabled: Bool) -> Bool {
        guard smartRecordingID != nil else { return false }
        guard smartModeRequested != enabled else { return true }
        smartModeRequested = enabled
        updateOrdinaryCleanupResidency()
        return true
    }

    public var liveTranscriptPreview: String? {
        switch overlay {
        case .preview(let text), .finished(.some(let text), _, _): text
        case .listening where settings.liveTranscriptOverlayEnabled: ""
        default: nil
        }
    }

    @ObservationIgnored
    public var onOnboardingRequirement: (@MainActor @Sendable (OnboardingRequirement) -> Void)?

    /// Runs immediately after a dictation request is accepted and before the
    /// microphone starts. The app uses this for a short local acknowledgement
    /// tone so the cue itself is not included in captured audio.
    @ObservationIgnored
    public var onStartCue: (@MainActor @Sendable () async -> Void)?

    @ObservationIgnored
    public var onInputDeviceFallback: (@MainActor @Sendable () -> Void)?

    @ObservationIgnored
    public var onOverlayChange: (@MainActor @Sendable (DictationOverlay?) -> Void)?

    @ObservationIgnored
    public var onResultCountdown: (@MainActor @Sendable (ResultCountdown?) -> Void)?

    @ObservationIgnored
    public var onDictationProgress: (@MainActor @Sendable (DictationProgress) -> Void)?

    /// A transient, memory-only UI seam used by onboarding to compare the raw
    /// final transcript with the exact typed value selected for insertion.
    @ObservationIgnored
    public var onFinalSelection: (@MainActor @Sendable (
        FinalTranscript,
        InsertableTranscript,
        RecognizedDirective?
    ) -> Void)?

    @ObservationIgnored private let audioCapture: any AudioCapturing
    @ObservationIgnored private let transcriptionEngine: any LocalTranscriptionEngine
    @ObservationIgnored private let textInserter: any TextInserting
    @ObservationIgnored private var recordingDestination: (any TextInserting)?
    @ObservationIgnored private let hotkeyService: any GlobalHotkeyRegistering
    @ObservationIgnored private let pointerButtonService: any GlobalPointerButtonRegistering
    @ObservationIgnored private var isActive = false
    private typealias Recognition = (text: String, cleanup: QuickCleanup)
    @ObservationIgnored private var transcriptionTasks: [DictationSessionID: Task<Recognition, Error>] = [:]
    @ObservationIgnored private var enginePreparationTask: Task<Void, Error>?
    @ObservationIgnored private var enginePreparationModel: TranscriptionModel?
    @ObservationIgnored private var pendingTranscriptExpiryTask: Task<Void, Never>?
    @ObservationIgnored private var activationStartTask: Task<Void, Never>?
    @ObservationIgnored private var activationStopTask: Task<Void, Never>?
    @ObservationIgnored private var deferredStartTask: Task<Void, Never>?
    @ObservationIgnored private var livePreviewTask: Task<Void, Never>?
    @ObservationIgnored private var speechWindowTask: Task<PreparedSpeech?, Never>?
    @ObservationIgnored private var pendingPreviewJoin: Task<Void, Never>?
    @ObservationIgnored private var livePreviewDismissTask: Task<Void, Never>?
    // Exactly one note, owned by the bubble. No audio, history or chain
    // of previous results. Smart always starts from the original words.
    private struct Note {
        enum Delivery {
            case unwritten
            case inserted((any TextInserting)?)
            case manual
        }
        let transcript: InsertableTranscript
        let raw: String
        let smart: SmartResultNotice?
        let issue: PendingInsertionReason?
        var delivery: Delivery

        var destination: (any TextInserting)? {
            if case .inserted(let target) = delivery { return target }
            return nil
        }

        var maySendWholeNote: Bool {
            if case .unwritten = delivery { return true }
            return false
        }

        var previewTail: String {
            transcript.text.suffix(600).split(whereSeparator: \.isWhitespace).suffix(36).joined(separator: " ")
        }

        func payload(for result: InsertableTranscript) -> InsertableTranscript? {
            guard destination != nil, result.text.hasPrefix(transcript.text) else { return nil }
            let suffix = result.text.dropFirst(transcript.text.count)
            // A changed final word or digit is a revision, not an append.
            guard let first = suffix.first, first.isWhitespace || first.isPunctuation else { return nil }
            return InsertableTranscript(sessionID: result.sessionID, text: String(suffix),
                                        origin: result.origin, format: result.format)
        }
    }

    @ObservationIgnored private var resultNote: Note?
    @ObservationIgnored private var continuingNote: Note?
    private var overlayTranscript: InsertableTranscript? { resultNote?.transcript }
    @ObservationIgnored private var overlayIsHovered = false
    @ObservationIgnored private var microphoneStartTimeout: Task<Void, Never>?
    @ObservationIgnored private var modelMaintenanceTask: Task<Void, Never>?
    @ObservationIgnored private var cleanupIdleUnloadTask: Task<Void, Never>?
    @ObservationIgnored private var cleanupPressureRecoveryTask: Task<Void, Never>?
    @ObservationIgnored private var activationIsPressed = false
    @ObservationIgnored private var sessionEpoch = 0
    @ObservationIgnored private var currentSessionID: DictationSessionID? {
        didSet {
            guard currentSessionID != oldValue else { return }
            let restoreDefault = currentSessionID == nil && smartModeRequested != smartModeByDefault
            smartModeRequested = false
            if restoreDefault { updateOrdinaryCleanupResidency() }
        }
    }
    @ObservationIgnored private var cleanupCancellationTokens: [DictationSessionID: S1MiniCancellationToken] = [:]
    @ObservationIgnored private var explicitlyCancelledSessions: Set<DictationSessionID> = []
    @ObservationIgnored private var automaticInsertionSessions: Set<DictationSessionID> = []
    @ObservationIgnored private var automaticInsertionOrder: [DictationSessionID] = []
    @ObservationIgnored private var retryingSessions: Set<DictationSessionID> = []
    @ObservationIgnored private var recoveryReservations: Set<DictationSessionID> = []
    @ObservationIgnored private let pendingTranscriptLifetimeSeconds: TimeInterval
    @ObservationIgnored private let expediteRestartDelay: Duration
    @ObservationIgnored private let livePreviewInterval: Duration
    @ObservationIgnored private let livePreviewMinimumDuration: TimeInterval
    @ObservationIgnored private let livePreviewWindow: TimeInterval
    @ObservationIgnored private let livePreviewFinalVisibility: Duration?
    @ObservationIgnored private let resultFadeDuration: Duration
    @ObservationIgnored private let livePreviewLatencyBudget: Duration
    @ObservationIgnored private let activityScope: LifecycleActivityScope
    @ObservationIgnored private let recoveryPolicy = ModelRecoveryPolicy()
    @ObservationIgnored private let releasePooledBuffersWhenIdle: Bool
    @ObservationIgnored private let modelReloadOnStall: Bool
    @ObservationIgnored private let cleanupNormalizer: (any TranscriptNormalizing)?
    @ObservationIgnored private var cleanupModelURL: URL?
    @ObservationIgnored private var cleanupDisclosureVersion: Int
    @ObservationIgnored private let cleanupDeadlineMilliseconds: Int
    @ObservationIgnored private let cleanupIdleUnloadDelay: Duration
    @ObservationIgnored private let cleanupPressureCooldown: Duration
    @ObservationIgnored private var cleanupIsPrepared = false
    @ObservationIgnored private var cleanupPreparationEpoch = 0
    @ObservationIgnored private var cleanupPreparationInFlight = false
    @ObservationIgnored private var cleanupUnloadPending = false
    @ObservationIgnored private var cleanupEnablePending = false
    @ObservationIgnored private var cleanupPreparationSuppressedUntil: ContinuousClock.Instant?
    @ObservationIgnored private var cleanupMemoryPressureMonitor: CleanupMemoryPressureMonitor?
    @ObservationIgnored private var pathologicalPreviewCount = 0
    @ObservationIgnored private var modelRecoveryAttempted = false
    @ObservationIgnored private let logger = PrivacySafeLogger(category: "Dictation")
    @ObservationIgnored private let signposter = PrivacySafeSignposter(category: "Dictation")

    public init(
        transcriptionEngine: any LocalTranscriptionEngine,
        settings: AppSettings = .default,
        audioCapture: any AudioCapturing = AudioCaptureService(),
        textInserter: any TextInserting = TextInsertionService(),
        hotkeyService: any GlobalHotkeyRegistering = CarbonGlobalHotkeyService(),
        pointerButtonService: any GlobalPointerButtonRegistering = GlobalPointerButtonService(),
        pendingTranscriptLifetime: Duration = .seconds(120),
        expediteRestartDelay: Duration = .milliseconds(100),
        livePreviewInterval: Duration = defaultLivePreviewInterval,
        livePreviewMinimumDuration: TimeInterval = 0.20,
        livePreviewWindow: TimeInterval = defaultLivePreviewWindow,
        livePreviewFinalVisibility: Duration? = nil,
        resultFadeDuration: Duration = .seconds(3),
        livePreviewLatencyBudget: Duration? = nil,
        lifecycleActivityAsserter: (any LifecycleActivityAsserting)? = nil,
        releasePooledBuffersWhenIdle: Bool? = nil,
        modelReloadOnStall: Bool? = nil,
        cleanupNormalizer: (any TranscriptNormalizing)? = nil,
        cleanupModelURL: URL? = nil,
        cleanupDisclosureVersion: Int = 0,
        cleanupDeadlineMilliseconds: Int = CleanupRuntimeLimits.productionDeadlineMilliseconds,
        cleanupIdleUnloadDelay: Duration = .seconds(15 * 60),
        cleanupPressureCooldown: Duration = .seconds(5 * 60),
        monitorCleanupMemoryPressure: Bool = true
    ) {
        precondition(cleanupDeadlineMilliseconds > 0)
        self.transcriptionEngine = transcriptionEngine
        self.settings = settings.normalizedForSelectedModel()
        self.audioCapture = audioCapture
        self.textInserter = textInserter
        self.hotkeyService = hotkeyService
        self.pointerButtonService = pointerButtonService
        pendingTranscriptLifetimeSeconds = Self.seconds(pendingTranscriptLifetime)
        self.expediteRestartDelay = expediteRestartDelay
        self.livePreviewInterval = livePreviewInterval
        self.livePreviewMinimumDuration = livePreviewMinimumDuration
        self.livePreviewWindow = livePreviewWindow
        self.livePreviewFinalVisibility = livePreviewFinalVisibility
        self.resultFadeDuration = resultFadeDuration
        self.livePreviewLatencyBudget = livePreviewLatencyBudget
            ?? Self.defaultLivePreviewLatencyBudget(for: livePreviewInterval)
        activityScope = LifecycleActivityScope(asserter: lifecycleActivityAsserter)
        self.releasePooledBuffersWhenIdle = releasePooledBuffersWhenIdle
            ?? UserDefaults.standard.bool(
                forKey: "Zeg.diagnostics.releasePooledArrays"
            )
        self.modelReloadOnStall = modelReloadOnStall
            ?? UserDefaults.standard.bool(
                forKey: "Zeg.diagnostics.modelReloadOnStall"
            )
        self.cleanupNormalizer = cleanupNormalizer
        self.cleanupModelURL = cleanupModelURL
        self.cleanupDisclosureVersion = cleanupDisclosureVersion
        self.cleanupDeadlineMilliseconds = cleanupDeadlineMilliseconds
        self.cleanupIdleUnloadDelay = cleanupIdleUnloadDelay
        self.cleanupPressureCooldown = cleanupPressureCooldown
        cleanupStatus = cleanupEnablement.isEffective && ordinaryCleanupWanted ? .preparing : .disabled
        if cleanupNormalizer != nil, monitorCleanupMemoryPressure {
            cleanupMemoryPressureMonitor = CleanupMemoryPressureMonitor { [weak self] level in
                Task { @MainActor [weak self] in
                    self?.handleCleanupMemoryPressure(level)
                }
            }
        }
    }

    deinit {
        transcriptionTasks.values.forEach { $0.cancel() }
        cleanupCancellationTokens.values.forEach { $0.cancel() }
        enginePreparationTask?.cancel()
        pendingTranscriptExpiryTask?.cancel()
        activationStartTask?.cancel()
        activationStopTask?.cancel()
        deferredStartTask?.cancel()
        microphoneStartTimeout?.cancel()
        livePreviewTask?.cancel()
        speechWindowTask?.cancel()
        pendingPreviewJoin?.cancel()
        livePreviewDismissTask?.cancel()
        modelMaintenanceTask?.cancel()
        cleanupIdleUnloadTask?.cancel()
        cleanupPressureRecoveryTask?.cancel()
    }

    public func activate() throws {
        guard !isActive else { return }
        try registerHotkey(settings.hotkey)
        registerPointerButton(settings.pointerButton)
        isActive = true
    }

    public func deactivate() {
        unregisterShortcuts()
        requestCancel()
        activityScope.end()
    }

    /// Losing Accessibility while using a modifier-only shortcut must not
    /// destroy a pending result or leave the keyboard preference claimed.
    public func unregisterShortcuts() {
        hotkeyService.unregister()
        pointerButtonService.unregister()
        activationIsPressed = false
        isActive = false
    }

    public func applySettings(_ settings: AppSettings) throws {
        let settings = settings.normalizedForSelectedModel()
        let previousSettings = self.settings
        let wasEditorEnabled = editorEnabled
        if isActive, settings.hotkey != previousSettings.hotkey {
            do {
                try registerHotkey(settings.hotkey)
            } catch {
                try? registerHotkey(previousSettings.hotkey)
                throw error
            }
        }
        if isActive, settings.pointerButton != previousSettings.pointerButton {
            registerPointerButton(settings.pointerButton)
        }
        self.settings = settings
        if settings.copyDelaySeconds != previousSettings.copyDelaySeconds, overlayTranscript != nil {
            scheduleResultDismissal()
        }
        if !editorEnabled {
            cleanupEnablePending = false
            cleanupIdleUnloadTask?.cancel()
            cleanupPressureRecoveryTask?.cancel()
            cleanupPreparationSuppressedUntil = nil
            cleanupPreparationEpoch &+= 1
            cleanupIsPrepared = false
            if !Self.isCleanupActive(cleanupStatus) {
                cleanupStatus = .disabled
            }
            if wasEditorEnabled, let cleanupNormalizer {
                unloadCleanup(cleanupNormalizer)
            }
        } else if !wasEditorEnabled {
            cleanupEnablePending = true
            prepareNewlyEnabledCleanup()
        } else if settings.language.canUseEnglishEditor != previousSettings.language.canUseEnglishEditor {
            updateOrdinaryCleanupResidency()
        }
        if editorEnabled, settings.cleanup.isEnabled != previousSettings.cleanup.isEnabled,
           !Self.isCleanupActive(cleanupStatus) {
            cleanupStatus = cleanupEnablement.isEffective ? (cleanupIsPrepared ? .ready : .preparing) : .disabled
        }
        if settings.transcriptionModel != previousSettings.transcriptionModel {
            enginePreparationModel = nil
        }
        if settings.liveTranscriptOverlayEnabled != previousSettings.liveTranscriptOverlayEnabled {
            Task { [weak self] in
                guard let self else { return }
                await self.transcriptionEngine.setPreviewEnabled(self.settings.liveTranscriptOverlayEnabled)
            }
            // Hiding the overlay cancels an active Smart rewrite, including its pending insertion.
            if !settings.liveTranscriptOverlayEnabled && smartModeRequested {
                requestCancel()
                return
            }
            if state == .recording {
                if settings.liveTranscriptOverlayEnabled {
                    beginLiveTranscriptPreview()
                } else {
                    retainPreviewJoin(stopLiveTranscriptPreview())
                    overlay = .listening
                }
            } else if case .finished = overlay, let note = resultNote {
                // Changing visibility keeps the result, its mode and its existing deadline.
                overlay = .finished(text: settings.liveTranscriptOverlayEnabled ? note.transcript.text : nil,
                                    issue: note.issue, smart: note.smart)
            }
        }
    }

    public var cleanupEnablement: CleanupEnablement {
        CleanupEnablement.resolve(
            settings: settings,
            disclosureVersion: cleanupDisclosureVersion,
            modelAssetVerified: cleanupNormalizer != nil && cleanupModelURL != nil
        )
    }

    public func configureCleanup(
        modelURL: URL?,
        disclosureVersion: Int
    ) {
        if cleanupModelURL != modelURL {
            cleanupIsPrepared = false
            cleanupPreparationEpoch &+= 1
        }
        cleanupModelURL = modelURL
        cleanupDisclosureVersion = disclosureVersion
        if !cleanupEnablement.isEffective, !Self.isCleanupActive(cleanupStatus) {
            cleanupStatus = .disabled
        }
    }

    public func prepareCleanupModelIfEffective() async {
        await prepareCleanupModelIfEffective(allowDuringRecording: false)
    }

    // The menu can enable cleanup mid-recording, including while a previous
    // load or unload is finishing. Keep just the latest request until both
    // are clear. Warming the editor never sends it live dictation.
    private func prepareNewlyEnabledCleanup() {
        guard cleanupEnablePending, !cleanupUnloadPending, !cleanupPreparationInFlight else { return }
        cleanupEnablePending = false
        let epoch = cleanupPreparationEpoch
        Task(priority: .utility) { [weak self] in
            guard let self, self.cleanupPreparationEpoch == epoch else { return }
            await self.prepareCleanupModelIfEffective(allowDuringRecording: true)
        }
    }

    private func unloadCleanup(_ normalizer: any TranscriptNormalizing) {
        guard !cleanupUnloadPending else { return }
        cleanupUnloadPending = true
        Task(priority: .utility) { [weak self] in
            await normalizer.unload()
            self?.cleanupUnloadPending = false
            self?.prepareNewlyEnabledCleanup()
        }
    }

    // Quick's preference gates ordinary edits only. While Smart is available
    // both modes can reuse the same warmed base, including in other languages.
    private var editorEnabled: Bool {
        cleanupEnablement.isEffective || (cleanupNormalizer?.sharesSmartModel == true
            && onSmartRewrite != nil && settings.liveTranscriptOverlayEnabled && cleanupModelURL != nil)
    }

    private var ordinaryCleanupWanted: Bool {
        if cleanupNormalizer?.sharesSmartModel == true { return true }
        return settings.language.canUseEnglishEditor && (currentSessionID == nil ? !smartModeByDefault : !smartModeRequested)
    }

    private func updateOrdinaryCleanupResidency() {
        guard editorEnabled, let cleanupNormalizer else { return }
        if ordinaryCleanupWanted {
            cleanupEnablePending = true
            prepareNewlyEnabledCleanup()
            return
        }
        cleanupIdleUnloadTask?.cancel()
        cleanupEnablePending = false
        // An expedited start can overlap an earlier ordinary transcription.
        // Let it select its result before releasing its editor.
        guard !transcriptionTasks.keys.contains(where: { $0 != currentSessionID }) else { return }
        cleanupPreparationEpoch &+= 1
        let needsUnload = cleanupIsPrepared || cleanupPreparationInFlight
        cleanupIsPrepared = false
        cleanupStatus = .disabled
        if needsUnload { unloadCleanup(cleanupNormalizer) }
    }

    private var canStartCleanupPreparation: Bool {
        guard ordinaryCleanupWanted else { return false }
        guard !cleanupIsPrepared, !cleanupPreparationInFlight, !cleanupUnloadPending else { return false }
        return cleanupPreparationSuppressedUntil.map { ContinuousClock.now >= $0 } ?? true
    }

    private func prepareCleanupModelIfEffective(allowDuringRecording: Bool) async {
        guard editorEnabled,
              let cleanupNormalizer,
              let cleanupModelURL else {
            cleanupStatus = .disabled
            return
        }
        // Launch, settings and delayed warm-up tasks all pass this check.
        // Memory pressure can arrive after a warm-up has been scheduled.
        guard canStartCleanupPreparation else { return }
        guard state == .idle || state == .preparing
                || Self.isFailureState(state)
                || (allowDuringRecording && (state == .recording || state == .transcribing)) else { return }
        let preparationEpoch = cleanupPreparationEpoch
        cleanupPreparationInFlight = true
        defer {
            cleanupPreparationInFlight = false
            prepareNewlyEnabledCleanup()
        }
        cleanupStatus = cleanupEnablement.isEffective ? .preparing : .disabled
        do {
            // First-time Metal device discovery can initialize llama.cpp.
            // Keep it off the event loop used by the hotkey and panel.
            let selection = await Task.detached(priority: .utility) {
                QuickCleanup.warmUp()
                return LlamaBackendSelection.production()
            }.value
            guard preparationEpoch == cleanupPreparationEpoch, editorEnabled else { return }
            _ = try await cleanupNormalizer.prepare(
                modelURL: cleanupModelURL,
                selection: selection,
                warmUp: true,
                deadlineMilliseconds: 30_000
            )
            guard preparationEpoch == cleanupPreparationEpoch,
                  editorEnabled else {
                cleanupIsPrepared = false
                if !editorEnabled { cleanupStatus = .disabled }
                return
            }
            cleanupIsPrepared = true
            if !Self.isCleanupActive(cleanupStatus) {
                cleanupStatus = cleanupEnablement.isEffective ? .ready : .disabled
            }
            scheduleCleanupIdleUnloadIfNeeded()
        } catch {
            cleanupIsPrepared = false
            logger.error(.operationFailed, error: error)
            cleanupStatus = .disabled
        }
    }

    public func handleCleanupMemoryPressure(_ level: CleanupMemoryPressureLevel) {
        guard let cleanupNormalizer else { return }
        if level == .critical, let currentSessionID {
            cleanupCancellationTokens[currentSessionID]?.cancel()
        }
        let now = ContinuousClock.now
        cleanupPreparationEpoch &+= 1
        cleanupPreparationSuppressedUntil = now + cleanupPressureCooldown
        cleanupPressureRecoveryTask?.cancel()
        cleanupPressureRecoveryTask = Task(priority: .utility) { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: self.cleanupPressureCooldown)
            guard !Task.isCancelled else { return }
            self.cleanupPreparationSuppressedUntil = nil
            await self.prepareCleanupModelIfEffective()
        }
        let shouldUnload = !cleanupUnloadPending
            && (cleanupIsPrepared || cleanupPreparationInFlight
                || cleanupStatus == .preparing
                || Self.isCleanupActive(cleanupStatus))
        guard shouldUnload else { return }
        cleanupIsPrepared = false
        if !Self.isCleanupActive(cleanupStatus) {
            cleanupStatus = cleanupEnablement.isEffective && ordinaryCleanupWanted ? .preparing : .disabled
        }
        unloadCleanup(cleanupNormalizer)
    }

    /// Drains cleanup work on application termination, but never makes Quit
    /// wait indefinitely for a non-cooperative native call.
    public func shutdownCleanup(deadline: Duration = .seconds(2)) async {
        cleanupEnablePending = false
        cleanupIdleUnloadTask?.cancel()
        cleanupPressureRecoveryTask?.cancel()
        cleanupCancellationTokens.values.forEach { $0.cancel() }
        cleanupPreparationEpoch &+= 1
        cleanupIsPrepared = false
        guard let cleanupNormalizer else { return }
        await withCheckedContinuation { continuation in
            let reply = BoundedDrainReply(continuation)
            Task(priority: .utility) {
                await cleanupNormalizer.unload()
                reply.finish()
            }
            Task(priority: .utility) {
                try? await Task.sleep(for: deadline)
                reply.finish()
            }
        }
    }

    /// One shared load. Recording can begin while Core ML prepares, but both
    /// consumers of the audio must wait for that load before using the engine.
    private func prepareSelectedModel() -> Task<Void, Error> {
        let model = settings.transcriptionModel
        if let enginePreparationTask, enginePreparationModel == model {
            return enginePreparationTask
        }
        let previous = enginePreparationTask
        let engine = transcriptionEngine
        let task = Task(priority: .userInitiated) { [weak self, logger, signposter] in
            _ = await previous?.result
            try Task.checkCancellation()
            if let self { await engine.setPreviewEnabled(self.settings.liveTranscriptOverlayEnabled) }
            try Task.checkCancellation()
            logger.info(.modelPreparationStarted)
            let interval = signposter.begin(.modelPreparationStarted)
            defer {
                signposter.end(.modelPreparationCompleted, interval)
                logger.info(.modelPreparationCompleted)
            }
            try await engine.prepare(model: model)
        }
        enginePreparationTask = task
        enginePreparationModel = model
        return task
    }

    public func prepareEngine() async {
        guard state == .idle || Self.isFailureState(state) else { return }
        let epoch = sessionEpoch
        transition(to: .preparing)
        let task = prepareSelectedModel()
        let result = await task.result
        guard epoch == sessionEpoch else { return }
        if case .failure(let error) = result {
            enginePreparationTask = nil
            logger.error(.operationFailed, error: error)
            transition(to: .failed(.modelUnavailable))
        } else {
            transition(to: .idle)
        }
    }

    public func startDictation() async {
        guard requestStart(), let task = activationStartTask else { return }
        await task.value
    }

    /// Accepts the start in the caller's current MainActor turn, before any
    /// preparation work is queued. This is the hotkey/UI control-plane seam.
    @discardableResult
    public func requestStart() -> Bool {
        guard !smartModeRequested else { return false }
        expirePendingInsertions()
        if Self.isFinalizingState(state) {
            guard activationIsPressed else { return false }
            requestExpeditedStart()
            return true
        }
        return acceptStart(waitForPriorStop: true)
    }

    /// Only this explicit button can extend a note. Fn still starts fresh.
    @discardableResult
    public func requestContinuation() -> Bool {
        guard currentSessionID == nil, case .finished = overlay, let note = resultNote,
              note.smart == nil || (settings.liveTranscriptOverlayEnabled && onSmartRewrite != nil)
        else { return false }
        return acceptStart(waitForPriorStop: true, continuing: note)
    }

    private func acceptStart(waitForPriorStop: Bool, continuing note: Note? = nil) -> Bool {
        let backgroundPreparationInProgress = state == .preparing
            && currentSessionID == nil
            && enginePreparationTask != nil
        let concurrentFinalization = !waitForPriorStop && Self.isFinalizingState(state)
        guard state == .idle
            || Self.isFailureState(state)
            || backgroundPreparationInProgress
            || concurrentFinalization else { return false }
        let replaced = note.flatMap { pendingInsertions.entry(for: $0.transcript.sessionID) }
        guard pendingInsertions.entries.count + recoveryReservations.count - (replaced == nil ? 0 : 1)
                < pendingInsertions.capacity else {
            transition(to: .failed(.recoveryRequired))
            return false
        }
        if let replaced { removePendingInsertion(sessionID: replaced.id, dismissResult: false) }
        continuingNote = note
        modelMaintenanceTask?.cancel()
        modelMaintenanceTask = nil
        cleanupIdleUnloadTask?.cancel()
        cleanupIdleUnloadTask = nil
        let predecessorStart = activationStartTask
        let predecessorStop = activationStopTask
        if !waitForPriorStop {
            // A new recording may open immediately. Only ASR waits for an
            // overlapping inference, and cancelling this new session must
            // never cancel a previous session's cleanup or delivery.
            if state == .transcribing { retainPreviewJoin(predecessorStop) }
            activationStopTask = nil
        }
        predecessorStart?.cancel()
        sessionEpoch &+= 1
        let epoch = sessionEpoch
        let sessionID = DictationSessionID()
        currentSessionID = sessionID
        recordingDestination = note?.destination ?? textInserter.capturingDestination()
        recoveryReservations.insert(sessionID)
        pathologicalPreviewCount = 0
        activityScope.beginAudioCritical()
        transition(to: .preparing)
        beginOverlay(.starting)
        if note.map({ $0.smart != nil }) ?? smartModeByDefault { setSmartMode(true) }
        microphoneStartTimeout?.cancel()
        microphoneStartTimeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(10)) } catch { return }
            guard let self, self.sessionEpoch == epoch, self.state == .preparing else { return }
            self.cancelAcceptedStart()
            self.transition(to: .failed(.microphoneUnavailable))
        }
        logger.info(.dictationStartAccepted)

        activationStartTask = Task(priority: .userInitiated) { [weak self] in
            await predecessorStart?.value
            if waitForPriorStop {
                await predecessorStop?.value
            }
            guard let self else { return }
            guard self.sessionEpoch == epoch else {
                self.recoveryReservations.remove(sessionID)
                self.logger.info(.dictationStartAbandoned)
                return
            }
            await self.runAcceptedStart(epoch: epoch, sessionID: sessionID)
        }
        return true
    }

    private func requestExpeditedStart(requiresHold: Bool = true) {
        guard !smartModeRequested, continuingNote == nil, deferredStartTask == nil else { return }
        logger.info(.cleanupExpediteRequested)
        if let currentSessionID {
            cleanupCancellationTokens[currentSessionID]?.cancel()
            if case let .cleaning(format) = state {
                let fallback = CleanupFallbackReason.cancelled
                cleanupStatus = .fallingBack(currentSessionID, fallback)
                publishProgress(.fallingBack(format, fallback), for: currentSessionID)
            }
        }
        let delay = expediteRestartDelay
        deferredStartTask = Task(priority: .userInitiated) { [weak self, delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.deferredStartTask = nil
            guard !requiresHold || self.activationIsPressed else { return }
            self.logger.info(.cleanupExpediteRestarted)
            _ = self.acceptStart(waitForPriorStop: false)
        }
    }

    private func runAcceptedStart(
        epoch: Int,
        sessionID: DictationSessionID
    ) async {
        defer {
            if epoch == sessionEpoch {
                activationStartTask = nil
            }
        }
        do {
            let preparation = prepareSelectedModel()
            try Task.checkCancellation()
            let cue = Task(priority: .userInitiated) { [onStartCue, logger] in
                guard !Task.isCancelled else { return }
                logger.info(.startCueStarted)
                await onStartCue?()
                logger.info(.startCueCompleted)
            }
            defer { cue.cancel() }
            let inputSelection = try await audioCapture.start(
                inputDeviceUID: settings.inputDeviceUID,
                after: cue,
                maximumDurationReached: { [weak self] in
                    await self?.stopCaptureIfCurrent(sessionID)
                }
            )
            try Task.checkCancellation()
            guard epoch == sessionEpoch, state == .preparing else {
                await audioCapture.cancel()
                recoveryReservations.remove(sessionID)
                logger.info(.dictationStartAbandoned)
                return
            }
            if inputSelection == .fellBackToSystemDefault {
                settings.inputDeviceUID = nil
                onInputDeviceFallback?()
            }
            microphoneStartTimeout?.cancel()
            microphoneStartTimeout = nil
            // Audio arriving during a cold load counts towards the first
            // preview and the first complete window.
            let startedAt = ContinuousClock.now
            recordingStartedAt = Date()
            transition(to: .recording)
            if let continuingNote, settings.liveTranscriptOverlayEnabled {
                overlay = .preview(continuingNote.previewTail)
            } else {
                overlay = .listening
            }
            Task { [weak self] in
                let result = await preparation.result
                guard let self, self.currentSessionID == sessionID, self.state == .recording else { return }
                switch result {
                case .success:
                    self.prepareSpeechWindows(startedAt: startedAt)
                    self.beginLiveTranscriptPreview(startedAt: startedAt)
                    self.scheduleCleanupPreparationForActiveCaptureIfNeeded()
                case .failure(let error):
                    self.logger.error(.operationFailed, error: error)
                    self.enginePreparationTask = nil
                    let previous = self.continuingNote
                    let cancellation = self.requestCancel()
                    let cancellationEpoch = self.sessionEpoch
                    await cancellation.value
                    guard self.sessionEpoch == cancellationEpoch else { return }
                    if let previous { self.showResult(previous) }
                    self.transition(to: .failed(.modelUnavailable))
                }
            }
        } catch is CancellationError {
            await audioCapture.cancel()
            recoveryReservations.remove(sessionID)
            guard epoch == sessionEpoch else {
                logger.info(.dictationStartAbandoned)
                return
            }
            recordingStartedAt = nil
            currentSessionID = nil
            transition(to: .idle)
        } catch {
            await audioCapture.cancel()
            recoveryReservations.remove(sessionID)
            guard epoch == sessionEpoch else {
                logger.info(.dictationStartAbandoned)
                return
            }
            recordingStartedAt = nil
            if Task.isCancelled {
                currentSessionID = nil
                transition(to: .idle)
            } else {
                currentSessionID = nil
                handleStartError(error)
            }
        }
    }

    private func stopCaptureIfCurrent(_ sessionID: DictationSessionID) {
        guard currentSessionID == sessionID else { return }
        requestStop()
    }

    public func stopDictation() async {
        guard requestStop(), let task = activationStopTask else { return }
        await task.value
    }

    /// Accepts the stop synchronously so the UI and duplicate-event guard no
    /// longer wait behind preview or overlay MainActor work.
    @discardableResult
    public func requestStop() -> Bool {
        guard state == .recording, let sessionID = currentSessionID,
              let destination = recordingDestination else { return false }
        recordingDestination = nil
        sessionEpoch &+= 1
        let epoch = sessionEpoch
        logger.info(.dictationStopAccepted)
        transition(to: .transcribing)
        publishProgress(.finalizing, for: sessionID)
        recordingStartedAt = nil
        let windows = speechWindowTask
        windows?.cancel()
        speechWindowTask = nil
        let cancelledPreviewTask = mergePreviewJoins(
            pendingPreviewJoin,
            stopLiveTranscriptPreview()
        )
        pendingPreviewJoin = nil

        let preparation = enginePreparationTask
        activationStopTask = Task(priority: .userInitiated) { [weak self] in
            await self?.runAcceptedStop(
                epoch: epoch,
                sessionID: sessionID,
                destination: destination,
                joining: cancelledPreviewTask,
                windows: windows,
                preparation: preparation
            )
        }
        return true
    }

    private func runAcceptedStop(
        epoch: Int,
        sessionID: DictationSessionID,
        destination: any TextInserting,
        joining cancelledPreviewTask: Task<Void, Never>?,
        windows: Task<PreparedSpeech?, Never>?,
        preparation: Task<Void, Error>?
    ) async {
        defer {
            if epoch == sessionEpoch {
                activationStopTask = nil
            }
        }
        do {
            // Release the tap and AVAudioEngine before waiting for an in-flight
            // preview. The microphone indicator should react immediately even
            // when Core ML takes time to acknowledge cancellation.
            let audio: CapturedAudio
            do {
                audio = try await audioCapture.stop()
            } catch {
                // Preserve the join even on a tap that produced no frames.
                // The visible failure can be reported immediately.
                retainPreviewJoin(cancelledPreviewTask)
                throw error
            }
            if currentSessionID == sessionID {
                activityScope.narrowToUserInitiated()
            }
            // The speech engine actor can re-enter while awaiting Core ML. Joining the
            // cancelled preview prevents final inference from overlapping it.
            if let cancelledPreviewTask {
                await cancelledPreviewTask.value
                logger.info(.livePreviewCancellationJoined)
            }
            try Task.checkCancellation()
            try await preparation?.value
            let prepared = await windows?.value
            try Task.checkCancellation()
            await transcribeAndInsert(audio, sessionID: sessionID, destination: destination, prepared: prepared)
        } catch is CancellationError {
            transcriptionTasks[sessionID] = nil
            recoveryReservations.remove(sessionID)
            if currentSessionID == sessionID {
                finishSessionReturningToIdle(sessionID: sessionID)
            }
        } catch {
            transcriptionTasks[sessionID] = nil
            recoveryReservations.remove(sessionID)
            handleCompletionError(error, for: sessionID)
        }
    }

    /// Accepts PCM captured by a directly connected local accessory, without
    /// opening the Mac microphone or playing the microphone-start cue.
    ///
    /// The caller remains responsible for authenticating the accessory,
    /// bounding the transfer, validating packet integrity, and releasing its
    /// transport buffers. Once accepted, audio follows the same in-memory
    /// transcription and insertion path as microphone dictation.
    @discardableResult
    public func submitExternalAudio(
        _ audio: CapturedAudio
    ) async -> ExternalAudioSubmissionResult {
        expirePendingInsertions()
        guard state == .idle || Self.isFailureState(state) else { return .busy }
        guard pendingInsertions.entries.count + recoveryReservations.count
                < pendingInsertions.capacity else {
            transition(to: .failed(.recoveryRequired))
            return .busy
        }
        guard audio.sampleRate.isFinite,
              audio.sampleRate > 0,
              audio.sampleRate <= 192_000,
              !audio.samples.isEmpty,
              audio.duration <= Self.maximumExternalAudioDuration,
              audio.samples.allSatisfy(\.isFinite) else {
            return .invalidAudio
        }

        let sessionID = DictationSessionID()
        sessionEpoch &+= 1
        let epoch = sessionEpoch
        currentSessionID = sessionID
        recoveryReservations.insert(sessionID)
        recordingStartedAt = nil
        activityScope.beginUserInitiated()
        let destination = textInserter.capturingDestination()
        transition(to: .transcribing)
        // Submitted audio uses the ordinary dictation path. It can still
        // prewarm the ordinary editor while recognition is running.
        if smartModeByDefault { updateOrdinaryCleanupResidency() }
        beginOverlay(.progress(.finalizing))
        let predecessor = pendingPreviewJoin
        pendingPreviewJoin = nil
        let submission = Task(priority: .userInitiated) { [self] in
            await predecessor?.value
            guard !Task.isCancelled else {
                finishSessionReturningToIdle(sessionID: sessionID)
                return
            }
            await transcribeAndInsert(audio, sessionID: sessionID, destination: destination)
        }
        activationStopTask = submission
        await submission.value
        if epoch == sessionEpoch { activationStopTask = nil }
        return .accepted
    }

    /// Retries insertion of an in-memory transcript retained after a destination
    /// app rejected it. Nothing is written to disk.
    public func retryPendingInsertion() async {
        guard let sessionID = pendingInsertions.entries.first?.id else { return }
        await retryPendingInsertion(sessionID: sessionID)
    }

    public func retryPendingInsertion(sessionID: DictationSessionID) async {
        guard state == .idle || Self.isFailureState(state) else { return }
        expirePendingInsertions()
        guard let entry = pendingInsertions.entry(for: sessionID),
              retryingSessions.insert(sessionID).inserted else { return }
        recoveryReservations.insert(sessionID)
        removePendingInsertion(sessionID: sessionID)
        defer {
            retryingSessions.remove(sessionID)
            recoveryReservations.remove(sessionID)
        }
        activityScope.beginUserInitiated()
        transition(to: .inserting)
        do {
            _ = try await textInserter.insert(
                entry.transcript,
                clipboardFallbackEnabled: settings.clipboardCompatibilityEnabled
            )
            removePendingInsertion(sessionID: sessionID)
            if currentSessionID == nil, state == .inserting {
                transition(to: .idle)
            }
        } catch {
            let reason = entry.reason == .insertionUncertain ? entry.reason : pendingReason(for: error)
            retainPendingTranscript(entry.transcript, reason: reason, raw: entry.raw, smart: entry.smart)
            handleCompletionError(error, for: sessionID)
        }
    }

    public func discardPendingTranscript() {
        guard let sessionID = pendingInsertions.entries.first?.id else { return }
        discardPendingInsertion(sessionID: sessionID)
    }

    public func discardPendingInsertion(sessionID: DictationSessionID) {
        removePendingInsertion(sessionID: sessionID)
        if Self.isFailureState(state) {
            transition(to: .idle)
        }
    }

    public func copyPendingInsertion(sessionID: DictationSessionID) throws {
        expirePendingInsertions()
        guard let entry = pendingInsertions.entry(for: sessionID) else { return }
        try textInserter.copyToClipboard(entry.transcript)
        removePendingInsertion(sessionID: sessionID)
        if Self.isFailureState(state) {
            transition(to: .idle)
        }
    }

    public func insertPendingAnyway(sessionID: DictationSessionID) async {
        guard state == .idle || Self.isFailureState(state) else { return }
        expirePendingInsertions()
        guard let entry = pendingInsertions.entry(for: sessionID),
              entry.reason == .blockedTerminal
                || entry.reason == .multilineClipboardDisabled,
              retryingSessions.insert(sessionID).inserted else { return }
        recoveryReservations.insert(sessionID)
        removePendingInsertion(sessionID: sessionID)
        defer {
            retryingSessions.remove(sessionID)
            recoveryReservations.remove(sessionID)
        }
        activityScope.beginUserInitiated()
        transition(to: .inserting)
        do {
            _ = try await textInserter.insertConfirmedMultiline(entry.transcript)
            removePendingInsertion(sessionID: sessionID)
            if currentSessionID == nil, state == .inserting {
                transition(to: .idle)
            }
        } catch {
            let reason = (error as? TextInsertionError) == .insertionUncertain
                ? PendingInsertionReason.insertionUncertain : entry.reason
            retainPendingTranscript(entry.transcript, reason: reason, raw: entry.raw, smart: entry.smart)
            handleCompletionError(error, for: sessionID)
        }
    }

    public func cancelDictation() async {
        await requestCancel().value
    }

    /// The panel must close and invalidate pending writes in the same event
    /// turn as the click. Only the microphone and task joins are asynchronous.
    @discardableResult
    public func requestCancel() -> Task<Void, Never> {
        continuingNote = nil
        speechWindowTask?.cancel()
        speechWindowTask = nil
        if state == .preparing, currentSessionID != nil, let activationStartTask {
            cancelAcceptedStart()
            return activationStartTask
        }
        clearOverlay()
        microphoneStartTimeout?.cancel()
        sessionEpoch &+= 1
        let epoch = sessionEpoch
        let cancelledSessionID = currentSessionID
        let cancelledSessionHasNoCompletionWork = state == .preparing || state == .recording
        if state == .recording {
            // Close the preview publication gate before awaiting cancellation;
            // an in-flight snapshot must not repopulate an overlay already
            // cleared by this whole-session cancel.
            transition(to: .transcribing)
        }
        if let cancelledSessionID {
            explicitlyCancelledSessions.insert(cancelledSessionID)
            cleanupCancellationTokens[cancelledSessionID]?.cancel()
            transcriptionTasks[cancelledSessionID]?.cancel()
        }
        let cancelledStartTask = activationStartTask
        let cancelledStopTask = activationStopTask
        cancelledStartTask?.cancel()
        cancelledStopTask?.cancel()
        deferredStartTask?.cancel()
        deferredStartTask = nil
        let cancelledPreviewTask = mergePreviewJoins(
            pendingPreviewJoin,
            stopLiveTranscriptPreview()
        )
        pendingPreviewJoin = nil
        return Task(priority: .userInitiated) { [self] in
            await audioCapture.cancel()
            await cancelledPreviewTask?.value
            await cancelledStartTask?.value
            await cancelledStopTask?.value
            guard epoch == sessionEpoch else {
                if cancelledSessionHasNoCompletionWork, let cancelledSessionID {
                    recoveryReservations.remove(cancelledSessionID)
                    cleanupCancellationTokens[cancelledSessionID] = nil
                    explicitlyCancelledSessions.remove(cancelledSessionID)
                } else if let cancelledSessionID,
                          transcriptionTasks[cancelledSessionID] == nil,
                          cleanupCancellationTokens[cancelledSessionID] == nil,
                          !automaticInsertionSessions.contains(cancelledSessionID),
                          !retryingSessions.contains(cancelledSessionID) {
                    // The stop/start tasks have been joined, so a marker with no
                    // remaining keyed completion work cannot be observed again.
                    explicitlyCancelledSessions.remove(cancelledSessionID)
                }
                logger.info(.dictationStopAbandoned)
                return
            }
            recordingStartedAt = nil
            if let cancelledSessionID {
                recoveryReservations.remove(cancelledSessionID)
                cleanupCancellationTokens[cancelledSessionID] = nil
                transcriptionTasks[cancelledSessionID] = nil
                explicitlyCancelledSessions.remove(cancelledSessionID)
            }
            currentSessionID = nil
            cleanupStatus = cleanupEnablement.isEffective && ordinaryCleanupWanted
                ? (cleanupIsPrepared ? .ready : .preparing)
                : .disabled
            transition(to: .idle)
        }
    }

    private func retainPendingTranscript(
        _ transcript: InsertableTranscript,
        reason: PendingInsertionReason,
        raw: String, smart: SmartResultNotice?
    ) {
        let retained = pendingInsertions.retain(
            transcript,
            reason: reason,
            lifetime: pendingTranscriptLifetimeSeconds,
            raw: raw, smart: smart
        )
        precondition(retained, "recovery reservation must prevent pending text loss")
        logger.info(.pendingInsertionRetained, sessionID: transcript.sessionID)
        recoveryReservations.remove(transcript.sessionID)
        synchronizePendingPresentation()
        schedulePendingExpiry()
        // A failed manual retry or a late answer from an overlapping write
        // must never turn into a hidden menu-only transcript.
        if overlay == nil, currentSessionID == nil, let entry = pendingInsertions.entry(for: transcript.sessionID) {
            showPendingResult(entry)
        }
    }

    private func removePendingInsertion(sessionID: DictationSessionID, dismissResult: Bool = true) {
        if pendingInsertions.remove(sessionID: sessionID) != nil {
            if dismissResult, overlayTranscript?.sessionID == sessionID {
                if let remaining = pendingInsertions.entries.last {
                    showPendingResult(remaining)
                } else {
                    clearOverlay()
                }
            }
            logger.info(.pendingInsertionRemoved, sessionID: sessionID)
        }
        synchronizePendingPresentation()
        schedulePendingExpiry()
        scheduleCleanupIdleUnloadIfNeeded()
    }

    private func expirePendingInsertions(now: Date = Date()) {
        let expired = pendingInsertions.expire(at: now)
        guard !expired.isEmpty else { return }
        // Menu recovery and the visible Copy button have separate lifetimes.
        // Expiring a retry must not take the result out from under the pointer.
        for entry in expired {
            logger.info(.pendingInsertionExpired, sessionID: entry.id)
        }
        synchronizePendingPresentation()
        schedulePendingExpiry()
        if pendingInsertions.entries.isEmpty, Self.isFailureState(state) {
            transition(to: .idle)
        }
        scheduleCleanupIdleUnloadIfNeeded()
    }

    private func synchronizePendingPresentation() {
        pendingTranscript = pendingInsertions.entries.first?.text
    }

    private func schedulePendingExpiry() {
        pendingTranscriptExpiryTask?.cancel()
        pendingTranscriptExpiryTask = nil
        guard let expiry = pendingInsertions.entries.map(\.expiresAt).min() else { return }
        let delay = max(0, expiry.timeIntervalSinceNow)
        pendingTranscriptExpiryTask = Task { [weak self, delay] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.expirePendingInsertions()
        }
    }

    private static func join(_ prefix: String?, _ segment: String) -> String {
        guard let prefix, let last = prefix.last, let first = segment.first else { return prefix ?? segment }
        let separator = last.isWhitespace || first.isWhitespace || ".,!?;:…)]}".contains(first) ? "" : " "
        return prefix + separator + segment
    }

    private func transcribeAndInsert(
        _ audio: CapturedAudio,
        sessionID: DictationSessionID,
        destination: any TextInserting,
        prepared: PreparedSpeech? = nil
    ) async {
        defer {
            if currentSessionID != sessionID, !ordinaryCleanupWanted,
               cleanupIsPrepared || cleanupPreparationInFlight {
                updateOrdinaryCleanupResidency()
            }
        }
        let previous = currentSessionID == sessionID ? continuingNote : nil
        let maySendWholeNote = previous?.maySendWholeNote ?? true
        var smartNotice: SmartResultNotice?
        var rawText = ""
        var transcriptForRecovery: InsertableTranscript?
        do {
            let selectedLanguage = settings.language
            let selectedModel = settings.transcriptionModel
            let rewrite = currentSessionID == sessionID && smartModeRequested ? onSmartRewrite : nil
            logger.info(.finalTranscriptionStarted)
            let task = Task<Recognition, Error>(priority: .userInitiated) {
                let text: String
                if let prepared, prepared.language == selectedLanguage, prepared.model == selectedModel {
                    text = try await prepared.finish(audio)
                } else {
                    text = try await transcriptionEngine.transcribe(
                        audio,
                        language: selectedLanguage,
                        model: selectedModel
                    )
                }
                logger.info(.finalTranscriptionCompleted)
                // Keep the final language check inside the same cancellable
                // task. Dismissing the bubble must also stop this step.
                try Task.checkCancellation()
                guard !text.isEmpty, rewrite == nil, cleanupEnablement.isEffective else {
                    return (text, .unchanged)
                }
                let cleanup = await QuickCleanup.prepare(text, language: selectedLanguage)
                try Task.checkCancellation()
                return (text, cleanup)
            }
            transcriptionTasks[sessionID] = task
            let (transcript, cleanup) = try await task.value
            transcriptionTasks[sessionID] = nil

            guard recoveryReservations.contains(sessionID), !explicitlyCancelledSessions.contains(sessionID) else {
                finishSessionReturningToIdle(sessionID: sessionID)
                return
            }

            guard !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                finishSessionReturningToIdle(sessionID: sessionID)
                return
            }
            rawText = Self.join(previous?.raw, transcript)
            let original = FinalTranscript(sessionID: sessionID, text: rawText)
            // Quick Cleanup only edits the new speech. Smart Mode needs the
            // full raw input, including earlier words it may have removed.
            let finalTranscript = rewrite == nil ? FinalTranscript(sessionID: sessionID, text: transcript) : original
            let policy = CleanupPolicy()
            let enablement = cleanupEnablement
            var insertableTranscript: InsertableTranscript
            let recognizedDirective: RecognizedDirective?
            if let rewrite {
                guard currentSessionID == sessionID, overlay != nil, settings.liveTranscriptOverlayEnabled else {
                    finishSessionReturningToIdle(sessionID: sessionID)
                    return
                }
                transition(to: .cleaning(.proseGeneral), for: sessionID)
                overlay = .rewriting
                let result = await rewrite(finalTranscript)
                guard !Task.isCancelled, currentSessionID == sessionID,
                      !explicitlyCancelledSessions.contains(sessionID), overlay != nil,
                      settings.liveTranscriptOverlayEnabled else {
                    finishSessionReturningToIdle(sessionID: sessionID)
                    return
                }
                recognizedDirective = nil
                let raw = policy.passthrough(finalTranscript)
                switch result {
                case .originalOnly(let reason):
                    presentResult(raw, raw: rawText, smart: .originalOnly(reason),
                                  delivery: maySendWholeNote ? .unwritten : .manual)
                    finishSessionReturningToIdle(sessionID: sessionID)
                    return
                case .draft(let text, let warning):
                    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        presentResult(raw, raw: rawText, smart: .originalOnly("No rewrite was produced."),
                                      delivery: maySendWholeNote ? .unwritten : .manual)
                        finishSessionReturningToIdle(sessionID: sessionID)
                        return
                    }
                    smartNotice = .draft(warning: warning)
                    let list = text.range(of: #"(?m)^\s*(?:1[.)]|[-•])\s+.+\n\s*(?:2[.)]|[-•])\s+"#,
                                          options: .regularExpression) != nil
                    insertableTranscript = InsertableTranscript(
                        sessionID: sessionID, text: text, origin: .cleaned,
                        format: list ? .listGeneral : .proseGeneral
                    )
                }
            } else if enablement.isEffective, case .edited(let text) = cleanup {
                insertableTranscript = InsertableTranscript(
                    sessionID: sessionID, text: text, origin: .cleaned, format: .proseGeneral
                )
                recognizedDirective = nil
            } else if enablement.isEffective, case .english = cleanup {
                // Keep the original commands for builds without the adapter.
                // With Smart Mode installed, ordinary dictation keeps the words
                // “list” and “email”. Only Smart Mode infers formatting.
                let legacyCommands = onSmartRewrite == nil
                let parse = CleanupDirectiveParser().parse(
                    finalTranscript,
                    listEnabled: legacyCommands && enablement.listDirectiveEnabled,
                    emailEnabled: legacyCommands && enablement.emailDirectiveEnabled
                )
                let input = NormalizationInput(parse: parse)
                if cleanupIsPrepared, let cleanupNormalizer {
                    let cancellation = S1MiniCancellationToken()
                    cleanupCancellationTokens[sessionID] = cancellation
                    transition(to: .cleaning(parse.format), for: sessionID)
                    publishProgress(.cleaning(parse.format), for: sessionID)
                    logger.info(.cleanupGenerationStarted, format: parse.format)
                    setCleanupStatus(.cleaning(sessionID), for: sessionID)
                    let outcome = await cleanupNormalizer.normalize(
                        input,
                        settings: settings.cleanup,
                        cancellation: cancellation,
                        deadlineMilliseconds: cleanupDeadlineMilliseconds
                    )
                    cleanupCancellationTokens[sessionID] = nil
                    guard !explicitlyCancelledSessions.contains(sessionID) else {
                        finishSessionReturningToIdle(sessionID: sessionID)
                        return
                    }
                    switch outcome {
                    case let .insert(selected):
                        insertableTranscript = selected
                    case let .recover(fallback, reason):
                        setCleanupStatus(.fallingBack(sessionID, reason), for: sessionID)
                        publishProgress(.fallingBack(parse.format, reason), for: sessionID)
                        insertableTranscript = fallback
                    case .cancelled:
                        let reason = CleanupFallbackReason.cancelled
                        setCleanupStatus(.fallingBack(sessionID, reason), for: sessionID)
                        publishProgress(.fallingBack(parse.format, reason), for: sessionID)
                        insertableTranscript = policy.fallback(for: input, reason: reason)
                    }
                } else {
                    let reason = CleanupFallbackReason.modelUnavailable
                    setCleanupStatus(.fallingBack(sessionID, reason), for: sessionID)
                    publishProgress(.fallingBack(parse.format, reason), for: sessionID)
                    insertableTranscript = policy.fallback(for: input, reason: reason)
                }
                recognizedDirective = parse.directive
            } else {
                insertableTranscript = policy.passthrough(finalTranscript)
                recognizedDirective = nil
            }
            if let previous, rewrite == nil, !insertableTranscript.text.isEmpty {
                insertableTranscript = InsertableTranscript(
                    sessionID: sessionID, text: Self.join(previous.transcript.text, insertableTranscript.text),
                    origin: insertableTranscript.origin, format: insertableTranscript.format
                )
            }
            transcriptForRecovery = insertableTranscript
            if currentSessionID == sessionID {
                onFinalSelection?(original, insertableTranscript, recognizedDirective)
            }
            guard beginAutomaticInsertion(for: sessionID) else {
                finishSessionReturningToIdle(sessionID: sessionID)
                return
            }
            if insertableTranscript.text.isEmpty {
                removePendingInsertion(sessionID: sessionID)
                finishSessionReturningToIdle(sessionID: sessionID)
                return
            }
            let payload: InsertableTranscript
            if let previous, !maySendWholeNote {
                // Never backspace over a user's edits or replay the original
                // paste. A rewrite that revises earlier text is copy-only.
                guard let suffix = previous.payload(for: insertableTranscript) else {
                    if previous.destination != nil && previous.transcript.text == insertableTranscript.text {
                        presentResult(insertableTranscript, raw: rawText, smart: smartNotice, delivery: previous.delivery)
                    } else {
                        presentResult(insertableTranscript, raw: rawText, smart: smartNotice,
                                      issue: .continuedNote, delivery: .manual)
                    }
                    finishSessionReturningToIdle(sessionID: sessionID)
                    return
                }
                payload = suffix
            } else {
                payload = insertableTranscript
            }
            transition(to: .inserting, for: sessionID)
            if currentSessionID == sessionID, overlay != nil { overlay = .inserting }
            logger.info(.textInsertionStarted)
            if rewrite != nil && destination.smartDestination.needsFormattedPaste(payload.text) {
                _ = try await destination.insertConfirmedMultiline(payload)
            } else {
                _ = try await destination.insert(
                    payload,
                    clipboardFallbackEnabled: settings.clipboardCompatibilityEnabled
                )
            }
            removePendingInsertion(sessionID: sessionID)
            presentResult(insertableTranscript, raw: rawText, smart: smartNotice,
                          delivery: .inserted(destination.destinationForContinuation()))
            finishSessionReturningToIdle(sessionID: sessionID)
        } catch is CancellationError {
            transcriptionTasks[sessionID] = nil
            recoveryReservations.remove(sessionID)
            finishSessionReturningToIdle(sessionID: sessionID)
        } catch {
            transcriptionTasks[sessionID] = nil
            if let transcriptForRecovery, overlay != nil || currentSessionID != sessionID {
                if !maySendWholeNote {
                    presentResult(transcriptForRecovery, raw: rawText, smart: smartNotice,
                                  issue: .continuedNote, delivery: .manual)
                    finishSessionReturningToIdle(sessionID: sessionID)
                    return
                }
                let reason = pendingReason(for: error)
                retainPendingTranscript(
                    transcriptForRecovery,
                    reason: reason, raw: rawText, smart: smartNotice
                )
                publishProgress(.formattedTextReady(reason), for: sessionID)
                presentResult(transcriptForRecovery, raw: rawText, smart: smartNotice, issue: reason,
                              delivery: reason == .insertionUncertain ? .manual : .unwritten)
            } else {
                recoveryReservations.remove(sessionID)
            }
            handleCompletionError(error, for: sessionID)
        }
    }

    private func prepareSpeechWindows(startedAt: ContinuousClock.Instant) {
        guard let capture = audioCapture as? any WindowedAudioCapturing,
              let engine = transcriptionEngine as? any SpeechWindowPreparing else { return }
        let language = settings.language
        let model = settings.transcriptionModel
        speechWindowTask = Task(priority: .medium) {
            await engine.prepareSpeech(from: capture, startedAt: startedAt, language: language, model: model)
        }
    }

    private func beginLiveTranscriptPreview(startedAt: ContinuousClock.Instant = .now) {
        guard settings.liveTranscriptOverlayEnabled, state == .recording else { return }
        let predecessor = mergePreviewJoins(
            pendingPreviewJoin,
            stopLiveTranscriptPreview()
        )
        pendingPreviewJoin = nil
        let epoch = sessionEpoch

        let priorTail = continuingNote?.previewTail
        let session = LivePreviewSession(
            audioCapture: audioCapture,
            transcriptionEngine: transcriptionEngine,
            interval: livePreviewInterval,
            maximumWindow: livePreviewWindow,
            minimumDuration: livePreviewMinimumDuration,
            language: settings.language,
            model: settings.transcriptionModel,
            latencyBudget: livePreviewLatencyBudget,
            publish: { [weak self] text in
                guard let self,
                      self.sessionEpoch == epoch,
                      !Task.isCancelled,
                      self.state == .recording,
                      self.settings.liveTranscriptOverlayEnabled,
                      !text.isEmpty else { return }
                self.logger.info(.livePreviewActorEntered)
                self.overlay = .preview(Self.join(priorTail, text))
                self.logger.info(.livePreviewPublished)
            },
            circuitOpened: { [weak self] in
                self?.pathologicalPreviewCount += 1
            }
        )
        let preparation = enginePreparationTask
        livePreviewTask = Task(priority: .medium) {
            await predecessor?.value
            if case .failure = await preparation?.result { return }
            guard !Task.isCancelled else { return }
            await session.run(startedAt: startedAt)
        }
    }

    @discardableResult
    private func stopLiveTranscriptPreview() -> Task<Void, Never>? {
        let task = livePreviewTask
        if task != nil {
            logger.info(.livePreviewCancellationRequested)
        }
        task?.cancel()
        livePreviewTask = nil
        return task
    }

    private func retainPreviewJoin(_ task: Task<Void, Never>?) {
        pendingPreviewJoin = mergePreviewJoins(pendingPreviewJoin, task)
    }

    private func mergePreviewJoins(
        _ first: Task<Void, Never>?,
        _ second: Task<Void, Never>?
    ) -> Task<Void, Never>? {
        guard first != nil || second != nil else { return nil }
        return Task(priority: .medium) {
            await first?.value
            await second?.value
        }
    }

    private func releaseResult() {
        livePreviewDismissTask?.cancel()
        livePreviewDismissTask = nil
        resultNote = nil
        overlayIsHovered = false
    }

    private func beginOverlay(_ content: DictationOverlay) {
        releaseResult()
        overlay = content
    }

    private func clearOverlay() {
        continuingNote = nil
        let hadResult = overlayTranscript != nil
        releaseResult()
        // A second recording can replace the contents in place before a
        // failed paste is resolved. Keep the bounded retry queue while
        // that panel stays open, and retire it when the panel closes.
        if overlay != nil, !pendingInsertions.entries.isEmpty {
            for entry in pendingInsertions.entries {
                removePendingInsertion(sessionID: entry.id, dismissResult: false)
            }
        }
        overlay = nil
        if hadResult, Self.isFailureState(state) { transition(to: .idle) }
    }

    private func presentResult(
        _ transcript: InsertableTranscript, raw: String, smart: SmartResultNotice?,
        issue: PendingInsertionReason? = nil, delivery: Note.Delivery
    ) {
        guard currentSessionID == transcript.sessionID, overlay != nil,
              !explicitlyCancelledSessions.contains(transcript.sessionID) else { return }
        showResult(Note(transcript: transcript, raw: raw, smart: smart, issue: issue, delivery: delivery))
    }

    private func showPendingResult(_ entry: PendingInsertionEntry) {
        showResult(Note(transcript: entry.transcript, raw: entry.raw, smart: entry.smart, issue: entry.reason,
                        delivery: entry.reason == .insertionUncertain ? .manual : .unwritten))
    }

    private func showResult(_ note: Note) {
        resultNote = note
        overlay = .finished(
            text: settings.liveTranscriptOverlayEnabled ? note.transcript.text : nil,
            issue: note.issue, smart: note.smart
        )
        scheduleResultDismissal()
    }

    public func setOverlayHovered(_ hovered: Bool) {
        guard overlayTranscript != nil, hovered != overlayIsHovered else { return }
        overlayIsHovered = hovered
        scheduleResultDismissal(fadeNow: !hovered)
    }

    private func scheduleResultDismissal(fadeNow: Bool = false) {
        livePreviewDismissTask?.cancel()
        livePreviewDismissTask = nil
        guard !overlayIsHovered, let id = overlayTranscript?.sessionID else {
            onResultCountdown?(nil)
            return
        }
        let delay = livePreviewFinalVisibility ?? .seconds(settings.copyDelaySeconds)
        let timer = ResultCountdown(delay: fadeNow ? .zero : delay, fade: resultFadeDuration)
        onResultCountdown?(timer)
        livePreviewDismissTask = Task { [weak self] in
            do { try await Task.sleep(until: timer.expires, clock: .continuous) } catch { return }
            guard !Task.isCancelled, let self,
                  self.overlayTranscript?.sessionID == id, !self.overlayIsHovered else { return }
            self.clearOverlay()
        }
    }

    public func copyOverlayTranscript(original: Bool = false) throws {
        expirePendingInsertions()
        guard let note = resultNote else { throw TextInsertionError.insertionFailed }
        let transcript = note.transcript
        if original {
            guard case .draft = note.smart else { throw TextInsertionError.insertionFailed }
            try textInserter.copyToClipboard(CleanupPolicy().passthrough(
                FinalTranscript(sessionID: transcript.sessionID, text: note.raw)
            ))
            if note.maySendWholeNote { resultNote?.delivery = .manual }
            return
        }
        try textInserter.copyToClipboard(transcript)
        if note.maySendWholeNote { resultNote?.delivery = .manual }
        if pendingInsertions.entries.contains(where: { $0.id == transcript.sessionID }) {
            removePendingInsertion(sessionID: transcript.sessionID, dismissResult: false)
            if Self.isFailureState(state) { transition(to: .idle) }
        }
    }

    public func dismissOverlay() {
        guard overlay != nil else { return }
        continuingNote = nil
        if overlayTranscript != nil {
            clearOverlay()
            return
        }
        switch state {
        case .preparing:
            cancelAcceptedStart()
        case .recording, .transcribing, .cleaning:
            requestCancel()
        case .inserting, .idle, .failed:
            // A write already dispatched to another app cannot be recalled.
            // Its late failure must not reopen an explicitly dismissed panel.
            clearOverlay()
        }
    }

    public func toggleDictation() {
        if deferredStartTask != nil {
            deferredStartTask?.cancel()
            deferredStartTask = nil
            return
        }
        switch state {
        case .idle, .failed:
            requestStart()
        case .recording:
            requestStop()
        case .preparing:
            if currentSessionID == nil { requestStart() }
            else { cancelAcceptedStart() }
        case .transcribing, .cleaning, .inserting:
            requestExpeditedStart(requiresHold: false)
        }
    }

    private func registerHotkey(_ configuration: HotkeyConfiguration) throws {
        try hotkeyService.register(configuration) { [weak self] phase in
            self?.handleActivation(phase)
        }
    }

    private func registerPointerButton(_ buttonNumber: UInt32?) {
        pointerButtonService.register(buttonNumber: buttonNumber) { [weak self] phase in
            self?.handleActivation(phase)
        }
    }

    private func handleActivation(_ phase: GlobalHotkeyPhase) {
        logger.info(.activationHandlingStarted)
        let activationInterval = signposter.begin(.activationHandlingStarted)
        defer {
            signposter.end(.activationHandlingCompleted, activationInterval)
            logger.info(.activationHandlingCompleted)
        }
        switch phase {
        case .toggle:
            guard !activationIsPressed else { return }
            toggleDictation()
        case .pressed:
            guard !activationIsPressed else { return }
            activationIsPressed = true
            if !requestStart() { activationIsPressed = false }
        case .released:
            guard activationIsPressed else { return }
            activationIsPressed = false
            switch state {
            case .preparing:
                cancelAcceptedStart()
            case .recording:
                requestStop()
            case .idle, .transcribing, .cleaning, .inserting, .failed:
                deferredStartTask?.cancel()
                deferredStartTask = nil
                break
            }
        }
    }

    private func cancelAcceptedStart() {
        guard let activationStartTask, let currentSessionID else { return }
        sessionEpoch &+= 1
        activationStartTask.cancel()
        recoveryReservations.remove(currentSessionID)
        recordingStartedAt = nil
        self.currentSessionID = nil
        transition(to: .idle)
    }

    private func handleStartError(_ error: any Error) {
        logger.error(.operationFailed, error: error)
        switch error {
        case AudioCaptureError.microphonePermissionDenied:
            transition(to: .failed(.microphonePermissionDenied))
            onOnboardingRequirement?(.microphone)
        case AudioCaptureError.microphoneUnavailable,
             AudioCaptureError.engineStartFailed,
             AudioCaptureError.invalidInputFormat:
            transition(to: .failed(.microphoneUnavailable))
        case is TranscribePsyEngineError:
            transition(to: .failed(.modelUnavailable))
        default:
            transition(to: .failed(.recordingFailed))
        }
    }

    private func handleCompletionError(
        _ error: any Error,
        for sessionID: DictationSessionID
    ) {
        logger.error(.operationFailed, error: error)
        let ownsPresentation = currentSessionID == sessionID
            || (currentSessionID == nil && state == .inserting)
        guard ownsPresentation else { return }
        if currentSessionID == sessionID {
            currentSessionID = nil
        }
        switch error {
        case AudioCaptureError.noAudioCaptured:
            transition(to: .failed(.noAudioCaptured))
        case TextInsertionError.accessibilityPermissionRequired:
            transition(to: .failed(.accessibilityPermissionRequired))
            onOnboardingRequirement?(.accessibility)
        case TextInsertionError.insertionUncertain:
            transition(to: .failed(.insertionUncertain))
        case is TextInsertionError:
            transition(to: .failed(.insertionFailed))
        case TranscribePsyEngineError.modelLoadFailed, TranscribePsyEngineError.missingModelAsset:
            enginePreparationTask = nil
            transition(to: .failed(.modelUnavailable))
        case is TranscribePsyEngineError:
            transition(to: .failed(.transcriptionFailed))
        default:
            transition(to: .failed(.transcriptionFailed))
        }
    }

    private func transition(to newState: DictationSessionState) {
        state = newState
        switch newState {
        case .idle, .failed:
            recordingDestination = nil
            microphoneStartTimeout?.cancel()
            // A silent segment, microphone failure or recognition error
            // shouldn't cost the user the note they were extending.
            if let previous = continuingNote, resultNote == nil, overlay != nil {
                showResult(previous)
                if previous.maySendWholeNote, let issue = previous.issue {
                    retainPendingTranscript(previous.transcript, reason: issue, raw: previous.raw, smart: previous.smart)
                }
            }
            continuingNote = nil
            if overlayTranscript == nil { clearOverlay() }
            activityScope.end()
        case .preparing, .recording, .transcribing, .cleaning, .inserting:
            break
        }
    }

    private func transition(
        to newState: DictationSessionState,
        for sessionID: DictationSessionID
    ) {
        guard currentSessionID == sessionID else { return }
        transition(to: newState)
    }

    private func finishSessionReturningToIdle(sessionID: DictationSessionID) {
        recoveryReservations.remove(sessionID)
        cleanupCancellationTokens[sessionID] = nil
        explicitlyCancelledSessions.remove(sessionID)
        guard currentSessionID == sessionID else { return }
        currentSessionID = nil
        cleanupStatus = cleanupEnablement.isEffective && ordinaryCleanupWanted
            ? (cleanupIsPrepared ? .ready : .preparing)
            : .disabled
        transition(to: .idle)
        logger.info(.sessionReturnedToIdle)
        scheduleIdleModelMaintenance()
        scheduleCleanupPreparationIfNeeded()
        scheduleCleanupIdleUnloadIfNeeded()
    }

    private func beginAutomaticInsertion(for sessionID: DictationSessionID) -> Bool {
        guard automaticInsertionSessions.insert(sessionID).inserted else { return false }
        automaticInsertionOrder.append(sessionID)
        if automaticInsertionOrder.count > 64 {
            let expired = automaticInsertionOrder.removeFirst()
            automaticInsertionSessions.remove(expired)
        }
        return true
    }

    private func setCleanupStatus(
        _ status: CleanupStatus,
        for sessionID: DictationSessionID
    ) {
        guard currentSessionID == sessionID else { return }
        cleanupStatus = status
    }

    private func publishProgress(
        _ progress: DictationProgress,
        for sessionID: DictationSessionID
    ) {
        guard currentSessionID == sessionID else { return }
        onDictationProgress?(progress)
        if case .formattedTextReady = progress { return }
        if overlay != nil { overlay = .progress(progress) }
    }

    private func pendingReason(for error: any Error) -> PendingInsertionReason {
        switch error {
        case TextInsertionError.destinationChanged:
            .destinationChanged
        case TextInsertionError.insertionUncertain:
            .insertionUncertain
        case TextInsertionError.multilineClipboardFallbackDisabled:
            .multilineClipboardDisabled
        case TextInsertionError.blockedMultilineDestination:
            .blockedTerminal
        default:
            .insertionFailed
        }
    }

    private func scheduleIdleModelMaintenance() {
        let shouldRecover = recoveryPolicy.shouldAttemptRecovery(
            state: state,
            pathologicalEventCount: pathologicalPreviewCount,
            alreadyAttempted: modelRecoveryAttempted
        )
        if pathologicalPreviewCount > 0 {
            logger.info(.modelRecoveryConsidered)
            if !modelReloadOnStall || !shouldRecover {
                logger.info(.modelRecoverySkipped)
            }
        }

        let performRecovery = modelReloadOnStall && shouldRecover
        guard releasePooledBuffersWhenIdle || performRecovery else { return }
        if performRecovery {
            modelRecoveryAttempted = true
        }
        let selectedModel = settings.transcriptionModel
        let engine = transcriptionEngine
        let logger = logger
        let releasePooledBuffersWhenIdle = releasePooledBuffersWhenIdle
        modelMaintenanceTask?.cancel()
        modelMaintenanceTask = Task(priority: .utility) { [weak self] in
            await Task.yield()
            guard !Task.isCancelled, let self, self.state == .idle else {
                if performRecovery { logger.info(.modelRecoverySkipped) }
                return
            }
            if releasePooledBuffersWhenIdle {
                await engine.releasePooledBuffers()
            }
            guard performRecovery, !Task.isCancelled, self.state == .idle else { return }
            logger.info(.modelRecoveryStarted)
            do {
                try await engine.recover(model: selectedModel)
                logger.info(.modelRecoveryCompleted)
            } catch {
                logger.error(.operationFailed, error: error)
            }
        }
    }

    private func scheduleCleanupPreparationIfNeeded() {
        guard editorEnabled, canStartCleanupPreparation else { return }
        Task(priority: .utility) { [weak self] in
            await Task.yield()
            guard let self, self.state == .idle else { return }
            await self.prepareCleanupModelIfEffective()
        }
    }

    private func scheduleCleanupPreparationForActiveCaptureIfNeeded() {
        guard editorEnabled, canStartCleanupPreparation else { return }
        Task(priority: .utility) { [weak self] in
            await Task.yield()
            guard let self, self.state == .recording else { return }
            await self.prepareCleanupModelIfEffective(allowDuringRecording: true)
        }
    }

    private func scheduleCleanupIdleUnloadIfNeeded() {
        cleanupIdleUnloadTask?.cancel()
        cleanupIdleUnloadTask = nil
        guard editorEnabled,
              cleanupIsPrepared,
              pendingInsertions.entries.isEmpty,
              let cleanupNormalizer else { return }
        let delay = cleanupIdleUnloadDelay
        cleanupIdleUnloadTask = Task(priority: .utility) { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled,
                  let self,
                  self.state == .idle,
                  self.pendingInsertions.entries.isEmpty,
                  self.editorEnabled,
                  self.cleanupIsPrepared else { return }
            self.cleanupIsPrepared = false
            self.cleanupStatus = self.cleanupEnablement.isEffective ? .preparing : .disabled
            await cleanupNormalizer.unload()
            self.cleanupIdleUnloadTask = nil
        }
    }

    private static func isFailureState(_ state: DictationSessionState) -> Bool {
        if case .failed = state { return true }
        return false
    }

    private static func isFinalizingState(_ state: DictationSessionState) -> Bool {
        switch state {
        case .transcribing, .cleaning, .inserting: true
        case .idle, .preparing, .recording, .failed: false
        }
    }

    private static func isCleanupActive(_ status: CleanupStatus) -> Bool {
        switch status {
        case .cleaning, .fallingBack: true
        case .disabled, .preparing, .ready: false
        }
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        let components = duration.components
        return max(
            0,
            TimeInterval(components.seconds)
                + TimeInterval(components.attoseconds) / 1_000_000_000_000_000_000
        )
    }
}
