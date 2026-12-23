import AppKit
import SwiftUI
import ZegCore

struct SettingsRootView: View {
    @Bindable var model: ZegFrontendModel

    var body: some View {
        TabView(selection: $model.selectedSettingsSection) {
            DictationSettingsView(model: model)
                .tabItem { Label { Text("Dictation") } icon: { Image(nsImage: WaveformMark.toolbarIcon) } }
                .tag(SettingsSection.dictation)
            CleanupSettingsView(model: model)
                .tabItem { Label("Cleanup", systemImage: "text.alignleft") }
                .tag(SettingsSection.cleanup)
            PrivacySettingsView(model: model)
                .tabItem { Label("Privacy", systemImage: "hand.raised") }
                .tag(SettingsSection.privacy)
            AboutView()
                .tabItem { Label("About", systemImage: "info.circle") }
                .tag(SettingsSection.about)
            LicensesView()
                .tabItem { Label("Licenses", systemImage: "doc.text") }
                .tag(SettingsSection.licenses)
        }
        .formStyle(.grouped)
        .toggleStyle(ZegSwitchStyle())
        .frame(width: 640, height: 550)
        .zegWindowBackground()
        .onAppear {
            ApplicationPresentation.presentSettingsAfterOpening()
            model.refreshPermissionStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.configurationBecameActive()
        }
    }
}

private struct DictationSettingsView: View {
    let model: ZegFrontendModel

    var body: some View {
        Form {
            Section("Recording") {
                LabeledContent("Keyboard shortcut") {
                    HotkeyRecorderView(
                        hotkey: model.hotkeyDescriptor,
                        instructions: model.shortcutInstructions,
                        onChange: model.setHotkey,
                        editingChanged: model.setEditingShortcut
                    )
                    .frame(width: 318)
                    .disabled(model.controller.state.isBusy)
                }
                if model.shortcutUnavailable {
                    Button("Retry shortcut", action: model.retryShortcut)
                }
                if let error = model.interfaceError {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 12) {
                    Button(model.settings.hotkey.isFn ? "Use ⌥Space" : "Use Fn", action: model.switchShortcutPreset)
                        .zegSecondaryAction()
                        .disabled(model.controller.state.isBusy)
                    Text("While Fn is assigned, Zeg pauses the macOS emoji picker for that key. Control–Command–Space still opens it.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Toggle("Hold the keyboard shortcut while speaking", isOn: Binding(
                    get: { model.settings.hotkey.holdToTalk },
                    set: model.setHoldToTalk
                ))
                .toggleStyle(.checkbox)
                .disabled(model.controller.state.isBusy)

                MicrophonePicker(model: model)
                MicrophoneModeControl(recording: model.sessionState == .listening)
                if let notice = model.microphoneFallbackNotice {
                    Label(notice, systemImage: "arrow.triangle.2.circlepath")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                LabeledContent("Mouse or accessory") {
                    PointerButtonRecorderView(
                        buttonNumber: model.settings.pointerButton,
                        displayName: model.pointerButtonDisplayName,
                        onChange: model.setPointerButton
                    )
                    .frame(width: 360)
                    .disabled(model.controller.state.isBusy)
                }
            }

            Section("Live preview") {
                Toggle("Show live transcript overlay", isOn: Binding(
                    get: { model.settings.liveTranscriptOverlayEnabled },
                    set: model.setLiveTranscriptOverlay
                ))
                LabeledContent("Preview size") {
                    PreviewSizeSlider(model: model).frame(width: 216)
                }
                LabeledContent("Preview cooldown") {
                    PreviewCooldownSlider(model: model).frame(width: 216)
                }
                Text("Live words are visible during screen sharing. Click the percentage to reset the size. Hover over the result to pause the countdown and three-second fade. Drag the preview right to dismiss it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("Speech recognition") {
                SpeechModelPicker(model: model)
                VStack(alignment: .leading, spacing: 10) {
                    Text(model.settings.transcriptionModel.detail)
                    SupportedLanguages()
                }
            }

            Section {
                Toggle("Launch Zeg at login", isOn: Binding(
                    get: { model.settings.launchAtLogin },
                    set: model.setLaunchAtLogin
                ))
            }

            if case .error(let message) = model.sessionState {
                Label(message, systemImage: "exclamationmark.circle")
            }
        }
    }
}

struct PreviewSizeSlider: View {
    let model: ZegFrontendModel

    var body: some View {
        let percent = model.settings.previewPercent
        let range = AppSettings.previewPercentRange
        HStack(spacing: 8) {
            Slider(value: Binding(
                get: { Double(model.settings.previewPercent) },
                set: { model.setPreviewPercent(Int($0.rounded())) }
            ), in: Double(range.lowerBound)...Double(range.upperBound), step: 10) {
                Text("Preview size")
            } onEditingChanged: { editing in
                model.previewSizeEditing(editing)
            }
            .labelsHidden()
            .tint(Color.zegRecording)
            .accessibilityLabel("Preview size")
            .accessibilityValue(Text("\(percent) percent"))
            Button {
                model.setPreviewPercent(AppSettings.defaultPreviewPercent)
            } label: {
                Text("\(percent)%")
                    .monospacedDigit()
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Color.zegRecording)
                    .frame(width: 41, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reset preview size to 100 percent")
            .help("Reset to 100%")
        }
        .help("Resize the preview from 80% to 200%")
        .onDisappear { model.previewSizeEditing(false) }
    }
}

struct PreviewCooldownSlider: View {
    let model: ZegFrontendModel

    var body: some View {
        let seconds = model.settings.copyDelaySeconds
        let range = AppSettings.copyDelayRange
        HStack(spacing: 8) {
            Slider(value: Binding(
                get: { Double(model.settings.copyDelaySeconds) },
                set: { value in
                    let next = Int(value.rounded())
                    if next != model.settings.copyDelaySeconds { model.setCopyDelay(next) }
                }
            ), in: Double(range.lowerBound)...Double(range.upperBound), step: 1) {
                Text("Preview cooldown")
            }
            .labelsHidden()
            .tint(Color.zegRecording)
            .accessibilityLabel("Preview cooldown")
            .accessibilityValue(Text(seconds == 1 ? "1 second" : "\(seconds) seconds"))
            Text("\(seconds) s")
                .monospacedDigit()
                .font(.callout.weight(.medium))
                .foregroundStyle(Color.zegRecording)
                .frame(width: 41, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .help("One to ten seconds before fading. Hover to keep the result open.")
    }
}

struct SpeechModelPicker: View {
    let model: ZegFrontendModel

    var body: some View {
        Picker("Speech model", selection: Binding(
            get: { model.settings.transcriptionModel },
            set: model.setTranscriptionModel
        )) {
            ForEach(TranscriptionModel.allCases) { speechModel in
                Text(speechModel.displayName).tag(speechModel)
            }
        }
        .pickerStyle(.menu)
        .disabled(model.controller.state.isBusy)
    }
}

struct SupportedLanguages: View {
    private static let shared = TranscriptionModel.compact.supportedLanguages
    private static let additional = TranscriptionModel.multilingual.supportedLanguages
        .filter { !shared.contains($0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            group("Both models · \(Self.shared.count) languages", Self.shared)
            group("Multilingual adds \(Self.additional.count) more", Self.additional)
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func group(_ title: String, _ languages: [DictationLanguage]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).fontWeight(.medium)
            Text(languages.map(\.displayName).joined(separator: ", "))
                .foregroundStyle(.secondary)
        }
    }
}

private struct CleanupSettingsView: View {
    let model: ZegFrontendModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            Section("Ordinary dictation") {
                Toggle(model.smartEditor == nil ? CleanupSettingsPresentation.toggleTitle : CleanupSettingsPresentation.quickTitle,
                       isOn: model.cleanupBinding)
                    .disabled(model.sessionState.isBusy)
                Text(CleanupSettingsPresentation.quickDetail)
                    .fixedSize(horizontal: false, vertical: true)
                Text(CleanupSettingsPresentation.languageDisclosure)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let reason = CleanupSettingsPresentation.ineffectiveReason(
                    model.cleanupEnablement.ineffectiveReason
                ) {
                    Label(reason, systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if model.cleanupEnablement.ineffectiveReason == .disclosureRequired {
                    Button("Complete cleanup setup") {
                        model.completeCleanupSetupFromSettings()
                        openWindow(id: "onboarding")
                        ApplicationPresentation.presentOnboardingAfterOpening()
                    }
                }
                Picker("English writing style", selection: Binding(
                    get: { model.settings.cleanup.styling },
                    set: model.setCleanupStyling
                )) {
                    ForEach(CleanupStyling.allCases, id: \.self) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .disabled(!model.cleanupEnablement.isEffective)
            }

            if model.smartEditor != nil {
                Section("Smart Mode · Multilingual preview") {
                    Toggle("Smart Mode by default", isOn: model.smartDefaultBinding)
                        .disabled(!model.settings.liveTranscriptOverlayEnabled || model.controller.state.isBusy)
                    Text(CleanupSettingsPresentation.smartDisclosure)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Click the sparkles while recording to switch modes. Orange means Smart Mode is on.")
                        .fixedSize(horizontal: false, vertical: true)
                    Toggle("Double-tap Fn for Smart Mode", isOn: Binding(
                        get: { model.smartDoubleTap }, set: { model.smartDoubleTap = $0 }
                    ))
                    .disabled(!model.smartDoubleTapAvailable || model.sessionState.isBusy)
                    if !model.smartDoubleTapAvailable {
                        Text("For double-tap, use Fn in toggle mode and enable Show live words. With other shortcuts, click the sparkles in the preview.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Results vary by language. Zeg runs one local pass with S1-mini by Superwhisper and a 20 MB adapter. Continue dictation runs it again on all your original words. Right-click Copy for the original.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if model.smartEditor == nil {
                Section("English voice commands") {
                    Toggle("Start with “list” to format three or more items", isOn: Binding(
                        get: { model.settings.cleanup.listDirectiveEnabled },
                        set: model.setListDirectiveEnabled
                    ))
                    Toggle("Start with “email” to format a greeting, body and sign-off", isOn: Binding(
                        get: { model.settings.cleanup.emailDirectiveEnabled },
                        set: model.setEmailDirectiveEnabled
                    ))
                    Text("These commands need Quick cleanup. Turn a command off to keep its opening word.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .disabled(!model.cleanupEnablement.isEffective)

            }

            Section("How it works") {
                Text("For English, S1-mini by Superwhisper (\(CleanupSettingsPresentation.modelPayloadSize) before packaging) runs on your Mac. It uses extra memory and adds a short delay after you stop.")
                Text(CleanupSettingsPresentation.lengthDisclosure)
                Text("Ordinary dictation joins paragraphs in terminals. Copy keeps the original formatting.")
                if model.smartEditor != nil {
                    Text("Smart Mode keeps line breaks. In terminals and supported browsers, stopping dictation pastes multiline text automatically. A shell may run pasted lines.")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }
}

private struct PrivacySettingsView: View {
    let model: ZegFrontendModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            Section("On this Mac") {
                Text("Zeg runs offline. It has no accounts, telemetry, plug-ins or automatic updates. Audio stays in memory during dictation. The destination app can save or share the inserted text.")
                Text("Zeg saves no history. You can copy a result until the bubble closes. Anything you copy stays on the clipboard.")
            }
            .font(.callout)

            Section("Access") {
                LabeledContent("Microphone") {
                    PermissionControls.microphone(model)
                }

                LabeledContent("Accessibility") {
                    PermissionControls.accessibility(model)
                }

                DisclosureGroup("If Zeg can’t insert text") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(AccessibilityRecoveryGuidance.updateExplanation)
                        AccessibilitySteps()
                        HStack {
                            Button("Refresh permissions", action: model.refreshPermissionStatus)
                            Button("Show Zeg in Finder", action: model.revealApplicationInFinder)
                        }
                    }
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("Clipboard") {
                Toggle("Allow clipboard compatibility fallback", isOn: Binding(
                    get: { model.settings.clipboardCompatibilityEnabled },
                    set: model.setClipboardCompatibility
                ))
                Text("For ordinary dictation in Chrome, Brave and similar browsers, turn this on to paste paragraphs. With it off, Zeg joins prose into one line.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if model.smartEditor != nil {
                    Text("Smart Mode automatically pastes multiline text in terminals and supported browsers using the clipboard once, even with fallback off. A shell can run pasted lines.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Text("Automatic fallback is off by default. Clipboard managers and Universal Clipboard can see temporary text before restoration. Copy puts the full note on the clipboard until you copy something else.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("Saved preferences") {
                Text(PrivacySettingsPresentation.localPreferences)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Review setup") {
                    let settingsWindow = NSApplication.shared.keyWindow
                    model.restartOnboarding()
                    openWindow(id: "onboarding")
                    settingsWindow?.close()
                    ApplicationPresentation.presentOnboardingAfterOpening()
                }
            }
        }
    }
}

private struct AboutView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: Bundle.main.url(forResource: "Zeg", withExtension: "icns").flatMap(NSImage.init(contentsOf:)) ?? NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 100, height: 100)
                .accessibilityHidden(true)
            Text("Zeg")
                .font(.system(size: 34, weight: .semibold))
                .tracking(-1)
            Text("Dutch for “say”")
                .font(.title3)
                .foregroundStyle(.secondary)
            Text("Offline dictation for Apple silicon Macs.")
            Text("Version \(AppBuildIdentity.current)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct LicensesView: View {
    var body: some View {
        Form {
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Zeg").font(.headline)
                        Text("GNU General Public License v3.0 or later")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let folder = Bundle.main.url(forResource: "Legal", withExtension: nil) {
                        Button("Show Licenses in Finder") {
                            NSWorkspace.shared.open(folder)
                        }
                        .zegSecondaryAction()
                    }
                }
            }

            Section("Speech recognition") {
                license(
                    "FluidAudio",
                    terms: "Apache License 2.0",
                    note: "Runs speech recognition on your Mac using Core ML."
                )
                license(
                    "QVAC TranscribePsy2",
                    terms: "Apache License 2.0",
                    note: "Zeg converts the 0.6B and 250M EU models from Tether Data to Core ML."
                )
                license(
                    "NVIDIA Parakeet",
                    terms: "Creative Commons Attribution 4.0",
                    note: "The multilingual model builds on NVIDIA Parakeet. Compact was distilled from it."
                )
            }

            if SmartEditor.bundled() != nil {
                Section("Smart Mode") {
                    license("S1-mini by Superwhisper", terms: "Apache-2.0 and S1-mini naming clause", note: "Smart Mode uses the same local model with a Zeg adapter trained on synthetic dictations.")
                    license("llama.cpp", terms: "MIT License", note: "Runs the local rewrite on Metal.")
                }
            }
            Section("Text cleanup") {
                ForEach(ThirdPartyLicensePresentation.cleanupDependencies, id: \.name) { entry in
                    license(entry.name, terms: entry.terms, note: entry.note)
                }
            }
        }
        .scrollIndicators(.visible)
    }

    private func license(_ name: String, terms: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent {
                Text(terms).font(.subheadline)
            } label: {
                Text(name).font(.headline)
            }
            Text(note)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
