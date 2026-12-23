import AppKit
import SwiftUI
import ZegCore

struct MenuBarContentView: View {
    @Bindable var model: ZegFrontendModel
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @State private var recoveryConfirmation: RecoveryConfirmation?
    @State private var showsModelLanguages = false

    var body: some View {
        Group {
            if model.hasCompletedOnboarding {
                mainMenu
                    .frame(width: 350)
                    .zegMenuBackground()
            } else {
                VStack(alignment: .leading, spacing: 15) {
                    HStack {
                        ZegWordmark()
                        Spacer()
                        Button("Quit Zeg") { NSApplication.shared.terminate(nil) }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                    }
                    Text("Finish setup to dictate into other apps.")
                        .foregroundStyle(.secondary)
                    Button {
                        openWindow(id: "onboarding")
                        ApplicationPresentation.presentOnboardingAfterOpening()
                    } label: {
                        Text("Continue Setup").frame(maxWidth: .infinity)
                    }
                    .zegPrimaryAction()
                }
                .padding(20)
                .frame(width: 310)
                .zegMenuBackground()
            }
        }
        .font(.system(.body))
        .onAppear(perform: model.refreshPermissionStatus)
    }

    private var mainMenu: some View {
        VStack(spacing: 0) {
            HStack {
                ZegWordmark()
                Spacer()
                status
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(model.pendingInsertionPresentations) { pending in
                        recoveryActions(pending)
                    }
                    if let notice = model.recoveryNotice {
                        Text(notice)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    dictationControls
                    Divider()
                    MicrophonePicker(model: model, inline: true)
                    if let notice = model.microphoneFallbackNotice {
                        Text(notice)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    speechModelControls
                    menuSwitch(
                        model.smartEditor == nil ? CleanupSettingsPresentation.toggleTitle : CleanupSettingsPresentation.quickTitle,
                        icon: "text.alignleft",
                        detail: CleanupSettingsPresentation.menuDetail(model.cleanupEnablement.ineffectiveReason),
                        isOn: model.cleanupBinding
                    )
                    .disabled(model.sessionState.isBusy)
                    .help(CleanupSettingsPresentation.languageDisclosure)
                    if model.smartEditor != nil {
                        menuSwitch(
                            "Smart Mode by default", icon: "sparkles",
                            detail: model.settings.liveTranscriptOverlayEnabled
                                ? CleanupSettingsPresentation.smartDetail : "Turn on Show live words first",
                            isOn: model.smartDefaultBinding
                        )
                        .disabled(!model.settings.liveTranscriptOverlayEnabled || model.controller.state.isBusy)
                        .help(CleanupSettingsPresentation.smartDisclosure)
                    }
                    if model.smartEditor != nil && model.settings.hotkey.isFn && !model.settings.hotkey.holdToTalk {
                        menuSwitch(
                            "Double-tap Fn for Smart Mode", icon: "keyboard",
                            detail: model.settings.liveTranscriptOverlayEnabled
                                ? "Lists, emails and longer notes" : "Turn on Show live words first",
                            isOn: Binding(get: { model.smartDoubleTap }, set: { model.smartDoubleTap = $0 })
                        )
                        .disabled(!model.smartDoubleTapAvailable || model.sessionState.isBusy)
                    }
                    menuSwitch(
                        "Show live words", icon: "captions.bubble",
                        detail: model.smartByDefault ? "Turning off also disables Smart Mode" : "Visible when sharing your screen", isOn: liveTranscriptOverlayBinding
                    )
                    .help("Show a live preview in the corner of the screen")
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 11) {
                        GridRow {
                            Image(systemName: "textformat.size")
                                .frame(width: 19)
                                .accessibilityHidden(true)
                            Text("Preview size").fixedSize()
                            PreviewSizeSlider(model: model)
                        }
                        GridRow {
                            Image(systemName: "timer")
                                .frame(width: 19)
                                .accessibilityHidden(true)
                            Text("Preview cooldown").fixedSize()
                            PreviewCooldownSlider(model: model)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)

            Divider()
            HStack(spacing: 14) {
                Button {
                    model.selectedSettingsSection = .dictation
                    openSettings()
                    ApplicationPresentation.presentSettingsAfterOpening()
                } label: {
                    Label("Settings…", systemImage: "gearshape")
                }
                .keyboardShortcut(",", modifiers: .command)
                Spacer()
                Button("Quit Zeg") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q", modifiers: .command)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .frame(
            minHeight: MenuBarLayoutPresentation.mainMenuMinimumHeight,
            idealHeight: MenuBarLayoutPresentation.mainMenuIdealHeight + extraHeight,
            maxHeight: MenuBarLayoutPresentation.mainMenuMaximumHeight
        )
        .confirmationDialog(
            recoveryConfirmation?.title ?? "Confirm recovery action",
            isPresented: Binding(
                get: { recoveryConfirmation != nil },
                set: { if !$0 { recoveryConfirmation = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let confirmation = recoveryConfirmation {
                Button(confirmation.actionTitle, role: confirmation.role) {
                    perform(confirmation)
                    recoveryConfirmation = nil
                }
                Button("Cancel", role: .cancel) {
                    recoveryConfirmation = nil
                }
            }
        } message: {
            Text(recoveryConfirmation?.message ?? "")
        }
    }

    private func menuSwitch(_ title: String, icon: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .frame(width: 19)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .toggleStyle(ZegSwitchStyle())
        .controlSize(.small)
        .accessibilityLabel(Text(title))
        .accessibilityHint(Text(detail))
    }

    private var extraHeight: CGFloat {
        var height: CGFloat = 0
        if showsModelLanguages { height += 142 }
        if model.hasPendingTranscript { height += 160 }
        if model.shortcutUnavailable { height += 44 }
        if model.microphoneFallbackNotice != nil || model.recoveryNotice != nil { height += 45 }
        if case .error = model.sessionState, !model.hasPendingTranscript { height += 50 }
        return min(height, MenuBarLayoutPresentation.mainMenuMaximumHeight - MenuBarLayoutPresentation.mainMenuIdealHeight)
    }

    private var speechModelControls: some View {
        let selection = model.settings.transcriptionModel
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "globe")
                    .frame(width: 19)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Speech model")
                    Button {
                        showsModelLanguages.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Text("Auto · \(selection.supportedLanguages.count) languages")
                            Image(systemName: showsModelLanguages ? "chevron.down" : "chevron.right")
                                .imageScale(.small)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Compare the languages both models recognize automatically")
                    .accessibilityLabel("Automatically detects \(selection.supportedLanguages.count) languages")
                    .accessibilityHint(showsModelLanguages ? "Hide language comparison" : "Compare supported languages")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                SpeechModelPicker(model: model)
                    .labelsHidden()
                    .fixedSize()
            }
            if showsModelLanguages {
                SupportedLanguages()
                    .padding(.leading, 29)
            }
        }
    }

    @ViewBuilder private var status: some View {
        HStack(spacing: 6) {
            if model.sessionState == .listening {
                Circle()
                    .fill(Color.zegRecording)
                    .frame(width: 8, height: 8)
                Text("Listening")
                if let started = model.controller.recordingStartedAt {
                    Text(started, style: .timer)
                        .monospacedDigit()
                        .fixedSize()
                }
            } else if model.sessionState.isBusy {
                ProgressView().controlSize(.small)
                Text(model.sessionState.title)
            } else if model.hasPendingTranscript {
                Text("Text to recover")
            } else {
                Text(model.sessionState.title)
            }
        }
        .font(.callout.weight(.medium))
        .foregroundStyle(model.sessionState == .listening ? Color.zegInk : Color.secondary)
    }

    private var dictationControls: some View {
        VStack(spacing: 13) {
            if case .error(let message) = model.sessionState, !model.hasPendingTranscript {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HotkeyRecorderView(
                hotkey: model.hotkeyDescriptor,
                instructions: shortcutDetail,
                onChange: model.setHotkey,
                editingChanged: model.setEditingShortcut,
                featured: true
            )
            .disabled(model.controller.state.isBusy)
            if model.shortcutUnavailable {
                Button("Retry shortcut", action: model.retryShortcut)
            }

            HStack(spacing: 12) {
                Button(action: model.primaryDictationAction) {
                    HStack(spacing: 7) {
                        if model.sessionState == .listening {
                            Image(systemName: "stop.fill")
                                .foregroundStyle(Color.zegRecording)
                        } else {
                            Image(systemName: "mic.fill")
                        }
                        Text(model.sessionState.primaryActionTitle)
                    }
                    .frame(maxWidth: .infinity, minHeight: 38)
                }
                .zegPrimaryAction()
                .disabled(model.sessionState.isBusy)

                if model.sessionState.canCancelCurrentSession {
                    Button(action: model.cancelDictation) {
                        Image(systemName: "xmark")
                            .frame(width: 32, height: 32)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Cancel dictation")
                    .help("Cancel without inserting")
                }
            }
        }
        .padding(.top, 3)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity)
    }

    private var shortcutDetail: String {
        if model.shortcutUnavailable { return model.shortcutInstructions }
        switch model.sessionState {
        case .idle, .error:
            return model.shortcutSummary
        case .listening:
            return model.settings.hotkey.holdToTalk
                ? "Release or use Stop & Transcribe."
                : "Press again to finish."
        default:
            return model.sessionDetail
        }
    }

    private func recoveryActions(_ pending: PendingInsertionPresentation) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(pending.title, systemImage: "doc.on.clipboard")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.zegInk)

            Text(pending.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Copy") {
                    model.copyPendingInsertion(sessionID: pending.id)
                }
                .buttonStyle(.bordered)
                .fontWeight(.semibold)
                .accessibilityLabel("Copy \(pending.title) to the clipboard")

                if pending.allowsRetry {
                    Button("Retry") {
                        if pending.retryNeedsConfirmation {
                            recoveryConfirmation = .retry(pending)
                        } else {
                            model.retryPendingInsertion(sessionID: pending.id)
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(!RecoveryActionPresentation.insertionIsEnabled(
                        for: model.controller.state
                    ))
                    .accessibilityLabel("Retry inserting \(pending.title)")
                    .accessibilityHint(RecoveryActionPresentation.busyHint)
                }

                if pending.allowsInsertAnyway {
                    Button("Insert Anyway") {
                        recoveryConfirmation = .insertAnyway(pending)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!RecoveryActionPresentation.insertionIsEnabled(
                        for: model.controller.state
                    ))
                    .accessibilityLabel("Insert \(pending.title) once using the clipboard")
                    .accessibilityHint(RecoveryActionPresentation.busyHint)
                }

                Button("Discard", role: .destructive) {
                    model.discardPendingInsertion(sessionID: pending.id)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Discard \(pending.title) from memory")
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.zegInk.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
    }

    private var liveTranscriptOverlayBinding: Binding<Bool> {
        Binding(
            get: { model.settings.liveTranscriptOverlayEnabled },
            set: { model.setLiveTranscriptOverlay($0) }
        )
    }

    private func perform(_ confirmation: RecoveryConfirmation) {
        switch confirmation.action {
        case .retry:
            model.retryPendingInsertion(sessionID: confirmation.sessionID)
        case .insertAnyway:
            model.insertPendingAnyway(sessionID: confirmation.sessionID)
        }
    }

}

private struct RecoveryConfirmation: Identifiable {
    enum Action {
        case retry
        case insertAnyway
    }

    let id = UUID()
    let sessionID: DictationSessionID
    let title: String
    let message: String
    let actionTitle: String
    let role: ButtonRole?
    let action: Action

    static func retry(_ pending: PendingInsertionPresentation) -> Self {
        Self(
            sessionID: pending.id,
            title: "Retry insertion?",
            message: "Zeg could not confirm whether the text was already inserted. Check the destination first to avoid a duplicate.",
            actionTitle: "Retry",
            role: nil,
            action: .retry
        )
    }

    static func insertAnyway(_ pending: PendingInsertionPresentation) -> Self {
        Self(
            sessionID: pending.id,
            title: "Insert formatted text anyway?",
            message: pending.insertAnywayWarning,
            actionTitle: "Insert Anyway",
            role: .destructive,
            action: .insertAnyway
        )
    }
}
