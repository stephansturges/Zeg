import AppKit
import SwiftUI
import ZegCore

struct OnboardingView: View {
    static let width: CGFloat = 540
    static let height: CGFloat = 534

    @Bindable var model: ZegFrontendModel
    @State private var testText = ""
    @FocusState private var testFieldFocused: Bool

    private var isUpdate: Bool { model.onboardingLaunchReason == .updatedBuild }
    private var isUpdateAccess: Bool { isUpdate && model.onboardingStep == .permissions }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                ZegWordmark()
                Spacer()
                if isUpdate {
                    Label("App update", systemImage: "arrow.down.app")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    progress
                }
            }
            .padding(.horizontal, 30)
            .padding(.top, 21)
            .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.onboardingStep != .privacy && !isUpdateAccess {
                        Text(model.onboardingStep.title)
                            .font(.system(size: 24, weight: .semibold))
                            .tracking(-0.65)
                            .accessibilityAddTraits(.isHeader)
                    }
                    switch model.onboardingStep {
                    case .privacy: privacyStep
                    case .cleanup: cleanupStep
                    case .permissions:
                        if isUpdate { updateStep } else { permissionsStep }
                    case .tryIt: tryItStep
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 30)
                .padding(.vertical, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .id(model.onboardingStep)
            Divider()
            navigation
                .padding(.vertical, 16)
                .padding(.horizontal, 26)
        }
        .frame(width: Self.width, height: Self.height)
        .zegWindowBackground()
        .onAppear(perform: model.refreshPermissionStatus)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.configurationBecameActive()
        }
    }

    private var progress: some View {
        HStack(spacing: 6) {
            Text("Step \(model.onboardingStep.rawValue + 1) of \(OnboardingStep.allCases.count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.trailing, 4)
            ForEach(OnboardingStep.allCases, id: \.rawValue) { step in
                Capsule()
                    .fill(Color.zegInk.opacity(step.rawValue <= model.onboardingStep.rawValue ? 0.9 : 0.16))
                    .frame(width: step == model.onboardingStep ? 15 : 5, height: 5)
                    .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder private var privacyStep: some View {
        VStack(spacing: 12) {
            WelcomeWaveform()
                .frame(width: 336, height: 74)
                .padding(.bottom, 4)
            Text(model.onboardingStep.title)
                .font(.system(size: 27, weight: .semibold))
                .tracking(-0.8)
                .accessibilityAddTraits(.isHeader)
            if model.shortcutUnavailable {
                Text("Your shortcut is in use. You can change it during setup.")
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 7) {
                    Text(model.settings.hotkey.holdToTalk ? "Hold" : "Press")
                    ShortcutKeys(descriptor: model.hotkeyDescriptor)
                    Text("to speak. \(model.stopInstruction)")
                }
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(model.shortcutInstructions)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 10)

        infoRow("On this Mac", "Speech recognition works offline. No account or API key is needed.",
                icon: "laptopcomputer")
        infoRow("No saved history", "Audio stays in memory. Hover over the bubble to keep it open. Copy your text before it disappears.",
                icon: "clock")
        infoRow("You choose the destination", "Zeg inserts text at the cursor. The receiving app can save or share it.",
                icon: "text.cursor")
    }

    @ViewBuilder private var cleanupStep: some View {
        Text(CleanupSettingsPresentation.languageDisclosure)
            .fixedSize(horizontal: false, vertical: true)

        VStack(alignment: .leading, spacing: 12) {
            Toggle(model.smartEditor == nil ? CleanupSettingsPresentation.toggleTitle : CleanupSettingsPresentation.quickTitle, isOn: model.cleanupBinding)
                .fontWeight(.medium)
                .toggleStyle(ZegSwitchStyle())
                .controlSize(.small)
            Divider()
            Group {
                Picker("English writing style", selection: Binding(
                    get: { model.settings.cleanup.styling },
                    set: model.setCleanupStyling
                )) {
                    ForEach(CleanupStyling.allCases, id: \.self) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                if model.smartEditor == nil {
                    Toggle("Start with “list” to format three or more items", isOn: Binding(
                        get: { model.settings.cleanup.listDirectiveEnabled },
                        set: model.setListDirectiveEnabled
                    ))
                    Toggle("Start with “email” to format a greeting, body and sign-off", isOn: Binding(
                        get: { model.settings.cleanup.emailDirectiveEnabled },
                        set: model.setEmailDirectiveEnabled
                    ))
                }
            }
            .disabled(!model.settings.cleanup.isEnabled)
            Text(model.smartEditor == nil ? "With Quick cleanup on, English commands remove the opening word." : CleanupSettingsPresentation.smartDisclosure)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(Color.zegInk.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))

        VStack(alignment: .leading, spacing: 9) {
            Text("For English, Zeg uses S1-mini by Superwhisper. It is \(CleanupSettingsPresentation.modelPayloadSize) before packaging. If enabled, it loads after you continue, uses extra memory and processing, and adds a short delay.")
            Text(CleanupSettingsPresentation.lengthDisclosure)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var updateStep: some View {
        Text(model.onboardingCanAdvance ? "Both permissions are enabled" : "Check permissions")
            .font(.system(size: 24, weight: .semibold))
            .tracking(-0.65)
            .accessibilityAddTraits(.isHeader)

        permissionRows
        Divider()
        if model.accessibilityPermission == .granted {
            DisclosureGroup("If text won’t insert, replace the old Accessibility entry") {
                VStack(alignment: .leading, spacing: 12) {
                    AccessibilitySteps()
                    showInFinder
                }
                .padding(.top, 10)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Replace the old Accessibility entry")
                        .fontWeight(.semibold)
                    Spacer()
                    showInFinder
                }
                Text(AccessibilityRecoveryGuidance.updateExplanation)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                AccessibilitySteps()
                    .font(.callout)
            }
        }
        Divider()
        HStack {
            ShortcutKeys(descriptor: model.hotkeyDescriptor)
            Text(model.shortcutSummary)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            shortcutPreset
        }
        Text("Fn pauses the Globe key’s emoji action while Zeg runs. Quitting restores it.")
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        if model.smartEditor != nil, model.onboardingCanAdvance {
            Divider()
            infoRow("Try multilingual Smart Mode",
                    (model.smartDoubleTapAvailable && model.smartDoubleTap
                     ? "Double-tap Fn or click the gray sparkles while recording. "
                     : "With live words on, click the gray sparkles while recording. ")
                    + "Stop to insert the rewrite automatically. In terminals, pasted lines can run commands.",
                    icon: "sparkles")
        }
        if let message = model.interfaceError {
            Text(message).font(.callout).foregroundStyle(.secondary)
        }
    }

    private var showInFinder: some View {
        Button("Show Zeg in Finder", action: model.revealApplicationInFinder)
            .zegSecondaryAction()
    }

    private var permissionRows: some View {
        VStack(spacing: 15) {
            HStack {
                infoRow("Microphone", model.microphonePermission == .denied
                        ? "Turn on Zeg in System Settings." : "Records only while you dictate.", icon: "mic")
                Spacer(minLength: 4)
                PermissionControls.microphone(model)
                    .zegSecondaryAction()
            }
            Divider()
            HStack {
                infoRow("Accessibility", "Inserts the words at your cursor.", icon: "accessibility")
                Spacer(minLength: 4)
                PermissionControls.accessibility(model)
                    .zegSecondaryAction()
            }
        }
    }

    @ViewBuilder private var permissionsStep: some View {
        Text(model.onboardingCanAdvance
             ? "Both permissions are enabled. You can try your shortcut next."
             : "Choose each permission below. You can change access later in System Settings.")
            .foregroundStyle(.secondary)
        permissionRows
            .padding(.vertical, 12)

        HStack(spacing: 12) {
            Text(model.settings.hotkey.isFn
                 ? "Fn starts dictation. Zeg pauses the Globe key’s emoji action while it runs."
                 : "Your shortcut is \(model.hotkeyDescriptor.displayName). You can change it later in Settings.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            shortcutPreset
        }

        if model.accessibilityPermission != .granted {
            Text("In Accessibility, remove any old Zeg entry with − first. Then press +, choose Zeg.app in Applications and turn it on.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            showInFinder
        }
        if !model.onboardingCanAdvance {
            Button("Refresh permissions", action: model.refreshPermissionStatus)
                .buttonStyle(.borderless)
        }
    }

    private var shortcutPreset: some View {
        Button(model.settings.hotkey.isFn ? "Use ⌥Space" : "Use Fn", action: model.switchShortcutPreset)
            .zegSecondaryAction()
            .disabled(model.controller.state.isBusy)
            .help("Zeg pauses the Fn emoji shortcut while it uses that key. Quitting restores it.")
    }

    private var tryItStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.shortcutUnavailable {
                HotkeyRecorderView(hotkey: model.hotkeyDescriptor, instructions: model.shortcutInstructions,
                                   onChange: model.setHotkey, editingChanged: model.setEditingShortcut)
                Button("Retry shortcut", action: model.retryShortcut)
            } else {
                Text("Click the field. \(model.shortcutInstructions)")
                    .fixedSize(horizontal: false, vertical: true)
            }

            TextEditor(text: $testText)
                .font(.system(size: 15))
                .scrollContentBackground(.hidden)
                .padding(9)
                .frame(height: 106)
                .background(Color(nsColor: .textBackgroundColor).opacity(0.7),
                            in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.zegInk.opacity(testFieldFocused ? 0.50 : 0.15))
                }
                .focused($testFieldFocused)
                .accessibilityLabel("Dictation test")
                .overlay(alignment: .topLeading) {
                    if testText.isEmpty {
                        Text("Your dictation will appear here.")
                            .foregroundStyle(.secondary)
                            .padding(14)
                            .allowsHitTesting(false)
                    }
                }

            HStack {
                Label { Text(model.sessionState.title) } icon: { Image(nsImage: WaveformMark.menuIcon) }
                    .foregroundStyle(model.sessionState.tint)
                Spacer()
                Button("Clear") {
                    Task { @MainActor in
                        await model.clearCleanupTrial()
                        testText = ""
                        testFieldFocused = true
                    }
                }
                .keyboardShortcut(.delete, modifiers: [.command])
                Button("Focus field") { testFieldFocused = true }
            }
            .controlSize(.small)
            .font(.callout)

            VStack(alignment: .leading, spacing: 5) {
                Toggle("Show live words in the top-right bubble", isOn: Binding(
                    get: { model.settings.liveTranscriptOverlayEnabled },
                    set: model.setLiveTranscriptOverlay
                ))
                Text("People nearby and anyone viewing your screen can see the words.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)

            if let comparison = model.cleanupTrialComparison {
                VStack(alignment: .leading, spacing: 9) {
                    Text(comparison.modeDescription).font(.callout)
                    HStack(alignment: .top, spacing: 12) {
                        comparisonColumn("Recognized", text: comparison.original)
                        comparisonColumn("Result", text: comparison.selected)
                    }
                }
                .accessibilityElement(children: .contain)
            }

            Divider()
            DisclosureGroup("See formatting examples") {
                VStack(alignment: .leading, spacing: 14) {
                    Text("These examples are illustrative. They don’t run the model.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(CleanupExamples.all.filter { model.smartEditor != nil || $0.id == "ordinary" }) { example in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(example.title).fontWeight(.medium)
                            Text(example.original).foregroundStyle(.secondary)
                            Text(example.cleaned)
                            Text(example.note).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.top, 10)
            }
            .font(.callout)
        }
        .onAppear {
            model.beginCleanupTrial()
            testFieldFocused = true
        }
        .onDisappear(perform: model.endCleanupTrial)
    }

    private var navigation: some View {
        HStack(spacing: 16) {
            if model.onboardingStep == .cleanup, model.onboardingLaunchReason == .cleanupDisclosureRequired {
                Button("Not now", action: model.dismissCleanupDisclosureForThisLaunch)
                    .buttonStyle(.borderless)
                    .keyboardShortcut(.cancelAction)
            }
            if model.onboardingStep != .privacy && !isUpdateAccess {
                Button("Back", action: model.moveBackInOnboarding)
                    .buttonStyle(.borderless)
            }
            if isUpdateAccess {
                Button(action: model.refreshPermissionStatus) {
                    Label("Check again", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
            }
            Spacer()
            Button(advanceTitle, action: model.advanceOnboarding)
                .zegPrimaryAction()
                .keyboardShortcut(model.onboardingStep == .tryIt ? nil : .defaultAction)
                .disabled(!model.onboardingCanAdvance)
        }
    }

    private var advanceTitle: String {
        if isUpdate, !isUpdateAccess || model.cleanupDisclosureVersion >= CleanupDisclosure.requiredVersion {
            return "Done"
        }
        return model.onboardingStep == .tryIt ? "Start Using Zeg" : "Continue"
    }

    private func comparisonColumn(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(text)
                .font(.callout)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func infoRow(_ title: String, _ detail: String, icon: String) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 17))
                .frame(width: 24, height: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body.weight(.medium))
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Keep the same access controls available in setup and Privacy settings.
struct PermissionControls: View {
    private let status: PermissionPresentation
    private let requestTitle: String
    private let settingsTitle: String
    private let action: () -> Void

    static func microphone(_ model: ZegFrontendModel) -> Self {
        Self(status: model.microphonePermission, requestTitle: "Allow Microphone",
             settingsTitle: "Open Microphone Settings", action: model.manageMicrophoneAccess)
    }

    static func accessibility(_ model: ZegFrontendModel) -> Self {
        Self(status: model.accessibilityPermission, requestTitle: "Set Up Accessibility",
             settingsTitle: "Open Accessibility", action: model.openAccessibilitySettings)
    }

    var body: some View {
        let title = status == .notDetermined ? requestTitle : settingsTitle
        HStack(spacing: 10) {
            if status == .granted {
                Label(status.title, systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            } else if status == .denied {
                Label("Off", systemImage: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
            }
            Button(status == .granted ? "Open Settings" : title, action: action)
                .accessibilityLabel(title)
                .help(title)
        }
        .fixedSize()
    }
}

struct AccessibilitySteps: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            ForEach(Array(AccessibilityRecoveryGuidance.recoverySteps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "\(index + 1).circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(index == 1 ? Color.zegRecording : .secondary)
                        .accessibilityHidden(true)
                    Text(step)
                        .fontWeight(index == 1 ? .medium : .regular)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
