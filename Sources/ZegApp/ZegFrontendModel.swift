import AppKit
import ApplicationServices
@preconcurrency import AVFoundation
import Foundation
import Observation
import ServiceManagement
import struct SwiftUI.Binding
import ZegCore

enum PermissionPresentation: Equatable {
    case notDetermined
    case granted
    case denied

    var title: String {
        switch self {
        case .notDetermined: "Not requested"
        case .granted: "Allowed"
        case .denied: "Needs attention"
        }
    }

    var symbolName: String {
        switch self {
        case .notDetermined: "circle.dashed"
        case .granted: "checkmark.circle.fill"
        case .denied: "exclamationmark.circle.fill"
        }
    }
}

@Observable
@MainActor
final class ZegFrontendModel {
    private enum DefaultsKey {
        static let appSettings = "Zeg.appSettings.v1"
        static let completedOnboarding = "Zeg.completedOnboarding.v1"
        static let completedOnboardingBuild = "Zeg.completedOnboardingBuild.v1"
    }

    let controller: DictationController
    let smartEditor: SmartEditor?
    private(set) var smartByDefault = false
    var smartDefaultBinding: Binding<Bool> {
        Binding(get: { self.smartByDefault }, set: self.setSmartByDefault)
    }

    func setSmartByDefault(_ enabled: Bool) {
        guard !enabled || (smartEditor != nil && settings.liveTranscriptOverlayEnabled) else { return }
        smartByDefault = enabled
        controller.smartModeByDefault = enabled && !cleanupTrialIsActive
        defaults.set(enabled, forKey: "Zeg.smartByDefault")
    }
    var smartDoubleTap = true {
        didSet { defaults.set(smartDoubleTap, forKey: "Zeg.smartDoubleTap") }
    }
    var smartDoubleTapAvailable: Bool {
        smartEditor != nil && settings.hotkey.isFn && !settings.hotkey.holdToTalk && settings.liveTranscriptOverlayEnabled
    }

    private func wireSmartEditor(_ editor: SmartEditor) {
        let overlay = liveTranscriptOverlayController
        overlay.onSmart = { [weak controller] in
            guard let controller else { return }
            controller.setSmartMode(!controller.smartModeRequested)
        }
        controller.onSmartModeChange = { [weak overlay] active in overlay?.setSmart(active) }
        controller.onSmartRewrite = { transcript in
            do {
                let output = try await editor.edit(source: transcript.text)
                return .draft(output.text, warning: output.warning)
            } catch {
                return .originalOnly((error as? SmartFailure ?? .unavailable).rawValue)
            }
        }
        shortcutService?.fnRecordingID = { [weak self] in
            guard let self, self.smartDoubleTap, self.smartDoubleTapAvailable else { return nil }
            return self.controller.smartRecordingID
        }
        shortcutService?.armSmart = { [weak controller] in controller?.setSmartMode(true) == true }
    }

    private(set) var availableMicrophones: [AudioInputDevice] = []
    private(set) var microphonePermission: PermissionPresentation = .notDetermined
    private(set) var accessibilityPermission: PermissionPresentation = .notDetermined
    private(set) var interfaceError: String?
    private(set) var shortcutUnavailable = false
    private var shortcutFailure: String?
    private(set) var microphoneFallbackNotice: String?
    private(set) var cleanupDisclosureVersion: Int
    private(set) var verifiedCleanupModelURL: URL?
    private(set) var cleanupTrialComparison: CleanupTrialComparison?
    private(set) var recoveryNotice: String?

    var onboardingStep: OnboardingStep = .privacy
    var onboardingLaunchReason: OnboardingLaunchReason
    var selectedSettingsSection: SettingsSection = .dictation
    var hasCompletedOnboarding: Bool

    private let defaults: UserDefaults
    private let shortcutService: ZegShortcutService?
    private let audioCapture: AudioCaptureService
    private let startCuePlayer: DictationStartCuePlayer
    private let liveTranscriptOverlayController: LiveTranscriptOverlayController
    private let currentBuildIdentity: String
    @ObservationIgnored private var accessRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var shortcutRetry: Task<Void, Never>?
    @ObservationIgnored private var shortcutSetupReady = false
    @ObservationIgnored private weak var permissionWindow: NSWindow?
    private enum AccessRequest { case microphone, accessibility }
    @ObservationIgnored private var cleanupTrialIsActive = false {
        didSet { controller.smartModeByDefault = smartByDefault && !cleanupTrialIsActive }
    }
    @ObservationIgnored private var cleanupTrialCaptureIsArmed = false

    init(
        controller: DictationController? = nil,
        defaults: UserDefaults = .standard,
        audioCapture: AudioCaptureService = AudioCaptureService(),
        currentBuildIdentity: String = AppBuildIdentity.current,
        smartEditor: SmartEditor? = SmartEditor.bundled(),
        overlay: LiveTranscriptOverlayController = LiveTranscriptOverlayController()
    ) {
        self.defaults = defaults
        self.smartEditor = smartEditor
        self.audioCapture = audioCapture
        self.currentBuildIdentity = currentBuildIdentity
        let disclosureVersion = defaults.integer(forKey: CleanupDisclosure.defaultsKey)
        cleanupDisclosureVersion = disclosureVersion
        let verifiedModelURL = S1MiniModelAsset.verifiedBundledURL(
            resourceURL: Bundle.main.resourceURL
        )
        verifiedCleanupModelURL = verifiedModelURL
        let startCuePlayer = DictationStartCuePlayer()
        self.startCuePlayer = startCuePlayer
        let liveTranscriptOverlayController = overlay
        liveTranscriptOverlayController.readLevel = { await audioCapture.inputLevel() }
        self.liveTranscriptOverlayController = liveTranscriptOverlayController
        let launchReason = LaunchPresentationPolicy.reason(
            previouslyCompleted: defaults.bool(forKey: DefaultsKey.completedOnboarding),
            completedBuildIdentity: defaults.string(forKey: DefaultsKey.completedOnboardingBuild),
            currentBuildIdentity: currentBuildIdentity,
            cleanupDisclosureVersion: disclosureVersion
        )
        onboardingLaunchReason = launchReason ?? .manualReview
        hasCompletedOnboarding = launchReason == nil
        if launchReason == .updatedBuild {
            onboardingStep = .permissions
        } else if launchReason == .cleanupDisclosureRequired {
            onboardingStep = .cleanup
        }

        if let controller {
            shortcutService = nil
            self.controller = controller
        } else {
            let globe = GlobeKeyAction(defaults: defaults)
            let shortcut = ZegShortcutService(globe: globe)
            shortcutService = shortcut
            var settings = Self.loadSettings(from: defaults)
            if launchReason == .firstInstall, defaults.data(forKey: DefaultsKey.appSettings) == nil,
               globe.isAvailable {
                settings.hotkey = .fn
            }
            let engine = TranscribePsyEngine(
                multilingualModelDirectoryURL: Self.bundledModelDirectoryURL(for: .multilingual),
                compactModelDirectoryURL: Self.bundledModelDirectoryURL(for: .compact)
            )
            self.controller = DictationController(
                transcriptionEngine: engine,
                settings: settings,
                audioCapture: audioCapture,
                hotkeyService: shortcut,
                cleanupNormalizer: (smartEditor?.client as (any TranscriptNormalizing)?) ?? S1MiniNormalizer(),
                cleanupModelURL: verifiedModelURL,
                cleanupDisclosureVersion: disclosureVersion
            )
        }
        self.controller.configureCleanup(
            modelURL: verifiedModelURL,
            disclosureVersion: disclosureVersion
        )

        self.controller.onOnboardingRequirement = { [weak self] requirement in
            guard let self else { return }
            switch requirement {
            case .microphone:
                self.microphonePermission = .denied
            case .accessibility:
                self.accessibilityPermission = .denied
            }
        }
        if let smartEditor {
            smartByDefault = self.controller.settings.liveTranscriptOverlayEnabled
                && defaults.bool(forKey: "Zeg.smartByDefault")
            smartDoubleTap = defaults.object(forKey: "Zeg.smartDoubleTap") as? Bool ?? true
            wireSmartEditor(smartEditor)
            self.controller.smartModeByDefault = smartByDefault
        }
        self.controller.onStartCue = { [weak startCuePlayer] in
            await startCuePlayer?.play()
        }
        self.controller.onInputDeviceFallback = { [weak self] in
            self?.handleInputDeviceFallback()
        }
        liveTranscriptOverlayController.setPreviewPercent(self.controller.settings.previewPercent)
        liveTranscriptOverlayController.onStop = { [weak controller = self.controller] in
            controller?.requestStop()
        }
        liveTranscriptOverlayController.onContinue = { [weak controller = self.controller] in
            controller?.requestContinuation()
        }
        liveTranscriptOverlayController.onDismiss = { [weak controller = self.controller] in
            controller?.dismissOverlay()
        }
        liveTranscriptOverlayController.onHover = { [weak controller = self.controller] hovered in
            controller?.setOverlayHovered(hovered)
        }
        liveTranscriptOverlayController.onCopy = { [weak controller = self.controller] original in
            guard let controller else { return false }
            do {
                try controller.copyOverlayTranscript(original: original)
                ApplicationPresentation.announceRecovery(.copied)
                return true
            } catch {
                ApplicationPresentation.announceRecovery(.copyFailed)
                return false
            }
        }
        self.controller.onOverlayChange = { [weak self] content in
            guard let self else { return }
            if content == .starting {
                self.finishPermissionVisit()
                self.recoveryNotice = nil
            }
            self.liveTranscriptOverlayController.update(
                content, showsTranscript: self.settings.liveTranscriptOverlayEnabled
            )
        }
        self.controller.onResultCountdown = { [weak liveTranscriptOverlayController] timer in
            liveTranscriptOverlayController?.setCountdown(timer)
        }
        self.controller.onDictationProgress = { ApplicationPresentation.announce($0) }
        self.controller.onFinalSelection = { [weak self] original, selected, directive in
            guard let self,
                  self.cleanupTrialIsActive,
                  self.cleanupTrialCaptureIsArmed else { return }
            self.cleanupTrialCaptureIsArmed = false
            self.cleanupTrialComparison = CleanupTrialComparison(
                sessionID: original.sessionID,
                original: original.text,
                selected: selected.text,
                directive: directive
            )
        }

        shortcutSetupReady = controller != nil
        refreshPermissionStatus()
        if shortcutSetupReady && !self.settings.hotkey.isFn { retryShortcut() }
        Task { await refreshMicrophones() }
        // A cold Core ML compilation can take seconds. Cleanup uses its
        // own serial queue and can prepare while speech is loading.
        Task { await self.controller.prepareEngine() }
        Task(priority: .utility) { await self.controller.prepareCleanupModelIfEffective() }
    }

    func applicationDidLaunch() {
        // AppKit monitors registered before didFinishLaunching can be inert
        // even though registration returned a non-nil token.
        shortcutSetupReady = true
        refreshPermissionStatus()
        if !settings.hotkey.isFn { retryShortcut() }
        if settings.hotkey.isFn && shortcutUnavailable { retryFnAfterLaunch() }
    }

    private func retryFnAfterLaunch() {
        guard shortcutRetry == nil else { return }
        shortcutRetry = Task { @MainActor [weak self] in
            defer { self?.shortcutRetry = nil }
            for delay in [250, 750, 2_000, 5_000, 10_000] {
                do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                guard let self, self.settings.hotkey.isFn, self.shortcutUnavailable else { return }
                self.refreshPermissionStatus()
            }
        }
    }

    var sessionState: SessionPresentationState {
        // A preferences error must never hide an active recording or its Stop action.
        if let interfaceError, controller.state == .idle || isFailureState {
            return .error(interfaceError)
        }

        switch controller.state {
        case .idle:
            return .idle
        case .recording:
            return .listening
        case .preparing:
            return controller.overlay == .starting ? .starting : .idle
        case .transcribing:
            return .finalizing
        case let .cleaning(format):
            return .cleaning(format)
        case .inserting:
            return .inserting
        case let .failed(failure):
            return .error(Self.userFacingMessage(for: failure))
        }
    }

    var settings: AppSettings {
        controller.settings
    }

    var hasPendingTranscript: Bool {
        controller.pendingTranscript != nil
    }

    var pendingInsertionPresentations: [PendingInsertionPresentation] {
        let entries = controller.pendingInsertions.entries
        return entries.enumerated().map { index, entry in
            PendingInsertionPresentation(
                id: entry.id,
                position: index + 1,
                total: entries.count,
                reason: entry.reason
            )
        }
    }

    var cleanupEnablement: CleanupEnablement {
        controller.cleanupEnablement
    }

    private var hasDictationAccess: Bool {
        microphonePermission == .granted && accessibilityPermission == .granted
    }

    var onboardingCanAdvance: Bool {
        switch onboardingStep {
        case .privacy, .cleanup:
            true
        case .permissions:
            hasDictationAccess
        case .tryIt:
            !controller.state.isBusy
        }
    }

    func primaryDictationAction() {
        interfaceError = nil
        switch controller.state {
        case .recording:
            controller.requestStop()
        case .preparing:
            if controller.overlay != .starting { controller.requestStart() }
        case .transcribing, .cleaning, .inserting:
            break
        case .idle, .failed:
            controller.requestStart()
        }
    }

    func cancelDictation() {
        controller.requestCancel()
    }

    func retryPendingInsertion() {
        Task { await controller.retryPendingInsertion() }
    }

    func retryPendingInsertion(sessionID: DictationSessionID) {
        recoveryNotice = nil
        Task { await controller.retryPendingInsertion(sessionID: sessionID) }
    }

    func copyPendingInsertion(sessionID: DictationSessionID) {
        do {
            try controller.copyPendingInsertion(sessionID: sessionID)
            recoveryNotice = "Copied. The text will remain on the clipboard until another app replaces it."
            ApplicationPresentation.announceRecovery(.copied)
        } catch {
            recoveryNotice = "Zeg could not copy that text."
            ApplicationPresentation.announceRecovery(.copyFailed)
        }
    }

    func insertPendingAnyway(sessionID: DictationSessionID) {
        recoveryNotice = nil
        Task { await controller.insertPendingAnyway(sessionID: sessionID) }
    }

    func discardPendingInsertion(sessionID: DictationSessionID) {
        controller.discardPendingInsertion(sessionID: sessionID)
        recoveryNotice = "Discarded the selected in-memory dictation."
        ApplicationPresentation.announceRecovery(.discarded)
    }

    func discardPendingTranscript() {
        controller.discardPendingTranscript()
    }

    func advanceOnboarding() {
        guard onboardingCanAdvance else { return }
        // Privacy settings can change while setup is open, including during
        // the dictation trial or a post-update cleanup disclosure.
        if onboardingStep == .permissions || onboardingStep == .tryIt || onboardingLaunchReason == .updatedBuild {
            refreshPermissionStatus()
            guard hasDictationAccess else {
                onboardingStep = .permissions
                return
            }
        }
        finishPermissionVisit()
        if onboardingLaunchReason == .updatedBuild && onboardingStep == .permissions {
            if cleanupDisclosureVersion < CleanupDisclosure.requiredVersion {
                onboardingStep = .cleanup
            } else {
                completeOnboarding()
            }
            return
        }
        if onboardingStep == .cleanup {
            completeCleanupDisclosure()
            if onboardingLaunchReason == .updatedBuild {
                completeOnboarding()
                return
            }
        }
        guard let next = OnboardingStep(rawValue: onboardingStep.rawValue + 1) else {
            completeOnboarding()
            return
        }
        onboardingStep = next
        if next == .permissions && settings.hotkey.isFn { retryShortcut() }
    }

    func moveBackInOnboarding() {
        finishPermissionVisit()
        if onboardingLaunchReason == .updatedBuild {
            onboardingStep = .permissions
            return
        }
        guard let previous = OnboardingStep(rawValue: onboardingStep.rawValue - 1) else { return }
        onboardingStep = previous
    }

    func completeOnboarding() {
        finishPermissionVisit()
        cleanupTrialIsActive = false
        cleanupTrialCaptureIsArmed = false
        cleanupTrialComparison = nil
        hasCompletedOnboarding = true
        setEditingShortcut(false)
        refreshPermissionStatus()
        if settings.hotkey.isFn && shortcutUnavailable { retryFnAfterLaunch() }
        try? Self.persist(settings, to: defaults)
        defaults.set(true, forKey: DefaultsKey.completedOnboarding)
        defaults.set(currentBuildIdentity, forKey: DefaultsKey.completedOnboardingBuild)
    }

    func completeCleanupDisclosure() {
        cleanupDisclosureVersion = CleanupDisclosure.requiredVersion
        defaults.set(
            CleanupDisclosure.requiredVersion,
            forKey: CleanupDisclosure.defaultsKey
        )
        controller.configureCleanup(
            modelURL: verifiedCleanupModelURL,
            disclosureVersion: cleanupDisclosureVersion
        )
        Task { await controller.prepareCleanupModelIfEffective() }
    }

    func dismissCleanupDisclosureForThisLaunch() {
        guard onboardingLaunchReason == .cleanupDisclosureRequired else { return }
        cleanupTrialIsActive = false
        cleanupTrialCaptureIsArmed = false
        cleanupTrialComparison = nil
        hasCompletedOnboarding = true
    }

    func beginCleanupTrial() {
        cleanupTrialIsActive = true
        cleanupTrialCaptureIsArmed = true
        cleanupTrialComparison = nil
    }

    func clearCleanupTrial() async {
        cleanupTrialCaptureIsArmed = false
        if controller.state.isBusy {
            await controller.cancelDictation()
        }
        guard cleanupTrialIsActive else { return }
        cleanupTrialComparison = nil
        cleanupTrialCaptureIsArmed = true
    }

    func endCleanupTrial() {
        cleanupTrialIsActive = false
        cleanupTrialCaptureIsArmed = false
        Task {
            if controller.state.isBusy {
                await controller.cancelDictation()
            }
            cleanupTrialComparison = nil
        }
    }

    func completeCleanupSetupFromSettings() {
        onboardingStep = .cleanup
        onboardingLaunchReason = .cleanupDisclosureRequired
        hasCompletedOnboarding = false
    }

    func restartOnboarding() {
        finishPermissionVisit()
        onboardingStep = .privacy
        onboardingLaunchReason = .manualReview
        hasCompletedOnboarding = false
        defaults.set(false, forKey: DefaultsKey.completedOnboarding)
    }

    func manageMicrophoneAccess() {
        refreshPermissionStatus()
        beginPermissionVisit()
        if microphonePermission != .notDetermined {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"),
               NSWorkspace.shared.open(url) {
                watchForAccessChanges(.microphone)
            } else {
                finishPermissionVisit()
                interfaceError = "Open System Settings → Privacy & Security → Microphone."
            }
            return
        }
        accessRefreshTask = Task { [weak self] in
            let allowed = await AudioCaptureService.requestMicrophonePermission()
            guard !Task.isCancelled, let self else { return }
            self.microphonePermission = allowed ? .granted : .denied
            // TCC can answer before macOS has finished dismissing its dialog.
            await self.returnFromPermissionVisit()
            if allowed { await self.refreshMicrophones() }
        }
    }

    func revealApplicationInFinder() {
        ApplicationPresentation.revealApplicationInFinder()
    }

    func openAccessibilitySettings() {
        // Opening the pane is the sole action. Asking AX to prompt as well
        // leaves a second system dialog over setup when the user returns.
        beginPermissionVisit()
        guard ApplicationPresentation.openAccessibilitySettings() else {
            finishPermissionVisit()
            interfaceError = "System Settings could not be opened. Go to Privacy & Security → Accessibility."
            return
        }
        interfaceError = nil
        watchForAccessChanges(.accessibility)
    }

    private func beginPermissionVisit() {
        finishPermissionVisit()
        permissionWindow = ApplicationPresentation.configurationWindow
        interfaceError = nil
    }

    private func finishPermissionVisit() {
        accessRefreshTask?.cancel()
        accessRefreshTask = nil
        permissionWindow = nil
    }

    func configurationBecameActive() {
        refreshPermissionStatus()
        guard let window = permissionWindow, !controller.state.isBusy else { return }
        guard window.isVisible, !window.isMiniaturized else {
            finishPermissionVisit()
            return
        }
        // The user can come back before granting access, for example to
        // check the instructions for removing an old Accessibility entry.
        ApplicationPresentation.restoreConfigurationWindow(window)
    }

    private func returnFromPermissionVisit() async {
        do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
        guard !Task.isCancelled else { return }
        let window = permissionWindow
        permissionWindow = nil
        accessRefreshTask = nil
        if let window, !controller.state.isBusy {
            ApplicationPresentation.restoreConfigurationWindow(window)
        }
    }

    private func watchForAccessChanges(_ request: AccessRequest) {
        let initial = request == .microphone ? microphonePermission : accessibilityPermission
        accessRefreshTask = Task { [weak self] in
            // An update can start with a stale grant. Do not steal focus
            // while the user is still removing and replacing the old entry.
            var previous = initial
            for _ in 0..<180 {
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                guard !Task.isCancelled, let self else { return }
                guard self.permissionWindow?.isVisible == true else { break }
                self.refreshPermissionStatus()
                let now = request == .microphone ? self.microphonePermission : self.accessibilityPermission
                if previous != .granted, now == .granted {
                    await self.returnFromPermissionVisit()
                    if request == .microphone { await self.refreshMicrophones() }
                    return
                }
                previous = now
            }
            self?.finishPermissionVisit()
        }
    }

    func refreshPermissionStatus() {
        switch AudioCaptureService.microphonePermission {
        case .granted:
            microphonePermission = .granted
        case .denied:
            microphonePermission = .denied
        case .undetermined:
            microphonePermission = .notDetermined
        @unknown default:
            microphonePermission = .denied
        }
        let prior = accessibilityPermission
        accessibilityPermission = AXIsProcessTrusted() ? .granted : .notDetermined
        if settings.hotkey.isFn {
            if prior == .granted && accessibilityPermission != .granted {
                controller.unregisterShortcuts()
            }
            // A trust transition is not guaranteed (in particular on an
            // update). activate() is idempotent for a live registration.
            retryShortcut()
        }
    }

    func refreshMicrophones(resetMissingSelection: Bool = true) async {
        let devices = await audioCapture.availableInputDevices()
        availableMicrophones = devices
        if resetMissingSelection, let selectedUID = settings.inputDeviceUID,
           !devices.contains(where: { $0.uid == selectedUID }) {
            var next = settings
            next.inputDeviceUID = nil
            apply(next)
            microphoneFallbackNotice = Self.microphoneFallbackMessage
        }
    }

    func retryShortcut() {
        guard shortcutSetupReady else { return }
        if settings.hotkey.isFn {
            // Show the keyboard change and let a new user choose Option–
            // Space before claiming Globe, even if access is already granted.
            if !hasCompletedOnboarding && onboardingLaunchReason == .firstInstall
                && (onboardingStep == .privacy || onboardingStep == .cleanup) { return }
            if accessibilityPermission != .granted {
                shortcutUnavailable = true
                shortcutFailure = GlobeKeyError.accessibility.errorDescription
                return
            }
        }
        do {
            try controller.activate()
            shortcutUnavailable = false
            shortcutFailure = nil
        } catch {
            shortcutUnavailable = true
            shortcutFailure = (error as? GlobeKeyError)?.errorDescription
            // A fresh install can encounter an unavailable Globe action
            // or a launcher already registered on Option-Space.
            if settings.hotkey.isFn, let failure = error as? GlobeKeyError,
               failure == .accessibility || failure == .unavailable {
                retryFnAfterLaunch()
                return
            }
            if onboardingLaunchReason == .firstInstall,
               defaults.data(forKey: DefaultsKey.appSettings) == nil {
                var fallback = settings
                for key in [HotkeyConfiguration.optionSpace, .controlOptionSpace] where key != settings.hotkey {
                    fallback.hotkey = key
                    do {
                        try controller.applySettings(fallback)
                        try controller.activate()
                        try Self.persist(fallback, to: defaults)
                        shortcutUnavailable = false
                        shortcutFailure = nil
                        break
                    } catch { shortcutFailure = nil }
                }
            }
        }
    }

    func setEditingShortcut(_ editing: Bool) {
        shortcutService?.editingShortcut = editing
    }

    func setHotkey(_ descriptor: HotkeyDescriptor) {
        guard descriptor.isSuitableGlobalShortcut else { return }
        var next = settings
        next.hotkey = HotkeyConfiguration(
            keyCode: UInt32(descriptor.keyCode),
            modifiers: Self.coreModifiers(from: descriptor.modifiers),
            holdToTalk: settings.hotkey.holdToTalk
        )
        if next.hotkey.isFn, accessibilityPermission != .granted {
            // The Access screen can select Fn before the new build is
            // trusted. Register it automatically when permission arrives.
            controller.unregisterShortcuts()
        }
        apply(next)
    }

    func switchShortcutPreset() {
        setHotkey(settings.hotkey.isFn ? .optionSpace : .fn)
    }

    func setHoldToTalk(_ enabled: Bool) {
        var next = settings
        next.hotkey.holdToTalk = enabled
        apply(next)
    }

    var stopInstruction: String {
        if settings.hotkey.holdToTalk {
            return "Release to insert."
        }
        return "Press again to insert."
    }

    var shortcutSummary: String {
        if shortcutUnavailable { return shortcutInstructions }
        let start = settings.hotkey.holdToTalk ? "Hold to speak." : "Press to start."
        return "\(start) \(stopInstruction)"
    }

    var shortcutInstructions: String {
        let shortcut = hotkeyDescriptor.displayName
        if shortcutUnavailable {
            return shortcutFailure ?? "\(shortcut) is unavailable. Quit the app using it and retry, or choose another shortcut."
        }
        let start = settings.hotkey.holdToTalk ? "Hold \(shortcut) to speak." : "Press \(shortcut) to start."
        return "\(start) \(stopInstruction)"
    }

    var sessionDetail: String {
        switch sessionState {
        case .idle: shortcutInstructions
        case .listening where !settings.hotkey.holdToTalk:
            "Press \(hotkeyDescriptor.displayName) again or choose Stop & Transcribe."
        default: sessionState.detail
        }
    }

    func setPointerButton(_ buttonNumber: UInt32?) {
        var next = settings
        next.pointerButton = buttonNumber
        apply(next)
    }

    func setInputDevice(uid: String?) {
        var next = settings
        next.inputDeviceUID = uid
        apply(next)
        microphoneFallbackNotice = nil
    }

    func setTranscriptionModel(_ transcriptionModel: TranscriptionModel) {
        guard controller.state == .idle || isFailureState,
              transcriptionModel != settings.transcriptionModel || isFailureState else { return }
        var next = settings
        next.transcriptionModel = transcriptionModel
        next.language = .automatic
        apply(next)
        Task { [weak self] in
            guard let self, self.settings.transcriptionModel == transcriptionModel,
                  self.controller.state == .idle || self.isFailureState else { return }
            await self.liveTranscriptOverlayController.showSwitch(to: transcriptionModel) {
                await self.controller.prepareEngine()
                return self.controller.state == .idle
            }
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        Task {
            do {
                let service = SMAppService.mainApp
                if enabled {
                    if service.status == .notRegistered || service.status == .notFound {
                        try service.register()
                    }
                } else if service.status != .notRegistered {
                    try await service.unregister()
                }

                var next = settings
                next.launchAtLogin = enabled
                apply(next)
            } catch {
                interfaceError = "Launch at login could not be updated: \(error.localizedDescription)"
            }
        }
    }

    func setLiveTranscriptOverlay(_ enabled: Bool) {
        var next = settings
        next.liveTranscriptOverlayEnabled = enabled
        apply(next)
        if !settings.liveTranscriptOverlayEnabled && smartByDefault { setSmartByDefault(false) }
        // Progress itself doesn't change when visibility is switched off.
        // Drop the held line immediately, even during a long cleanup.
        if !settings.liveTranscriptOverlayEnabled, let overlay = controller.overlay {
            switch overlay {
            case .progress, .rewriting, .inserting:
                liveTranscriptOverlayController.update(overlay, showsTranscript: false)
            default:
                break
            }
        }
    }

    func setCopyDelay(_ seconds: Int) {
        var next = settings
        next.copyDelaySeconds = seconds
        apply(next)
    }

    func setPreviewPercent(_ percent: Int) {
        var next = settings
        next.previewPercent = AppSettings.boundedPercent(percent)
        if next != settings { apply(next) }
        liveTranscriptOverlayController.setPreviewPercent(settings.previewPercent, preview: true)
    }

    func previewSizeEditing(_ editing: Bool) {
        liveTranscriptOverlayController.previewSizeEditing(editing)
    }

    func setClipboardCompatibility(_ enabled: Bool) {
        var next = settings
        next.clipboardCompatibilityEnabled = enabled
        apply(next)
    }

    func setCleanupEnabled(_ enabled: Bool) {
        var next = settings
        next.cleanup.isEnabled = enabled
        apply(next)
    }

    func setCleanupStyling(_ styling: CleanupStyling) {
        var next = settings
        next.cleanup.styling = styling
        apply(next)
    }

    func setListDirectiveEnabled(_ enabled: Bool) {
        var next = settings
        next.cleanup.listDirectiveEnabled = enabled
        apply(next)
    }

    func setEmailDirectiveEnabled(_ enabled: Bool) {
        var next = settings
        next.cleanup.emailDirectiveEnabled = enabled
        apply(next)
    }

    var hotkeyDescriptor: HotkeyDescriptor {
        HotkeyDescriptor(
            keyCode: UInt16(clamping: settings.hotkey.keyCode),
            modifierRawValue: Self.appKitModifiers(from: settings.hotkey.modifiers).rawValue
        )
    }

    var pointerButtonDisplayName: String {
        guard let buttonNumber = settings.pointerButton else { return "Not configured" }
        switch buttonNumber {
        case 2: return "Middle mouse button"
        default: return "Mouse/accessory button \(buttonNumber + 1)"
        }
    }

    private func apply(_ settings: AppSettings) {
        do {
            try controller.applySettings(settings)
            try Self.persist(settings, to: defaults)
            // Initial registration can fail if another app owns the shortcut.
            // Applying preferences alone cannot register an inactive controller.
            retryShortcut()
            interfaceError = nil
        } catch {
            interfaceError = Self.userFacingMessage(for: error)
        }
    }

    private func handleInputDeviceFallback() {
        do {
            try Self.persist(controller.settings, to: defaults)
            microphoneFallbackNotice = Self.microphoneFallbackMessage
            interfaceError = nil
        } catch {
            interfaceError = Self.userFacingMessage(for: error)
        }
    }

    private static let microphoneFallbackMessage =
        "The selected microphone became unavailable. Zeg switched to System Default."

    private static func loadSettings(from defaults: UserDefaults) -> AppSettings {
        guard let data = defaults.data(forKey: DefaultsKey.appSettings),
              var settings = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return .default
        }
        // Earlier builds persisted a forced language, usually the default
        // English. Never carry that restriction into automatic dictation.
        settings.language = .automatic
        return settings
    }

    private static func persist(_ settings: AppSettings, to defaults: UserDefaults) throws {
        defaults.set(try JSONEncoder().encode(settings), forKey: DefaultsKey.appSettings)
    }

    private var isFailureState: Bool {
        if case .failed = controller.state { return true }
        return false
    }

    private static func bundledModelDirectoryURL(for model: TranscriptionModel) -> URL {
        if let explicitURL = Bundle.main.url(
            forResource: model.rawValue,
            withExtension: nil
        ) {
            return explicitURL
        }
        return (Bundle.main.resourceURL ?? Bundle.main.bundleURL)
            .appendingPathComponent("Models", isDirectory: true)
            .appendingPathComponent(model.rawValue, isDirectory: true)
    }

    private static func appKitModifiers(from modifiers: HotkeyModifiers) -> NSEvent.ModifierFlags {
        var result: NSEvent.ModifierFlags = []
        if modifiers.contains(.control) { result.insert(.control) }
        if modifiers.contains(.option) { result.insert(.option) }
        if modifiers.contains(.shift) { result.insert(.shift) }
        if modifiers.contains(.command) { result.insert(.command) }
        return result
    }

    private static func coreModifiers(from modifiers: NSEvent.ModifierFlags) -> HotkeyModifiers {
        var result: HotkeyModifiers = []
        if modifiers.contains(.control) { result.insert(.control) }
        if modifiers.contains(.option) { result.insert(.option) }
        if modifiers.contains(.shift) { result.insert(.shift) }
        if modifiers.contains(.command) { result.insert(.command) }
        return result
    }

    private static func userFacingMessage(for error: Error) -> String {
        if error is GlobalHotkeyError {
            return "This shortcut is unavailable. Try a different key combination."
        }
        if let failure = error as? DictationFailure {
            return userFacingMessage(for: failure)
        }
        return error.localizedDescription
    }

    private static func userFacingMessage(for failure: DictationFailure) -> String {
        switch failure {
        case .microphonePermissionDenied:
            "Allow microphone access to begin dictating."
        case .microphoneUnavailable:
            "No usable microphone is available."
        case .modelUnavailable:
            "The bundled local speech model could not be loaded."
        case .recordingFailed:
            "Zeg could not start recording from this microphone."
        case .noAudioCaptured:
            "No speech was captured. Check the microphone and try again."
        case .transcriptionFailed:
            "The local speech model could not transcribe that recording."
        case .accessibilityPermissionRequired:
            "Allow Accessibility access so Zeg can insert text."
        case .insertionFailed:
            "The destination app did not accept the transcription."
        case .insertionUncertain:
            "Zeg could not confirm the text was inserted. Check the field, then retry or discard the in-memory transcript."
        case .recoveryRequired:
            "Resolve an earlier transcript before starting another dictation."
        }
    }
}
