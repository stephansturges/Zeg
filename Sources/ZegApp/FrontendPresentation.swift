import AppKit
import SwiftUI
import ZegCore

enum MenuBarLayoutPresentation {
    static let mainMenuMinimumHeight: CGFloat = 504
    static let mainMenuIdealHeight: CGFloat = 586
    static let mainMenuMaximumHeight: CGFloat = 670
}

enum SessionPresentationState: Equatable, Sendable {
    case idle
    case listening
    case starting
    case finalizing
    case cleaning(CleanupFormat)
    case inserting
    case error(String)

    var title: String {
        switch self {
        case .starting:
            "Starting microphone"
        case .idle:
            "Ready"
        case .listening:
            "Listening"
        case .finalizing:
            "Transcribing on this Mac"
        case .cleaning:
            "Cleaning up on this Mac"
        case .inserting:
            "Inserting text"
        case .error:
            "Dictation unavailable"
        }
    }

    var detail: String {
        switch self {
        case .idle:
            "Use your shortcut to dictate anywhere."
        case .starting:
            "Wait for the listening indicator before speaking."
        case .listening:
            "Release the shortcut or choose Stop & Transcribe."
        case .finalizing:
            "Audio is being processed by the bundled local model."
        case let .cleaning(format):
            CleanupProgressPresentation.cleaningDetail(for: format)
        case .inserting:
            "The selected text is being placed in the focused field."
        case let .error(message):
            message
        }
    }

    var tint: Color {
        switch self {
        case .listening:
            .zegRecording
        case .idle, .starting, .finalizing, .cleaning, .inserting:
            .zegInk
        case .error:
            .red
        }
    }

    var isBusy: Bool {
        switch self {
        case .starting, .finalizing, .cleaning, .inserting: true
        case .idle, .listening, .error: false
        }
    }

    var primaryActionTitle: String {
        switch self {
        case .listening:
            "Stop & Transcribe"
        case .starting:
            "Starting microphone…"
        case .finalizing:
            "Finishing transcription…"
        case .cleaning:
            "Cleaning up…"
        case .inserting:
            "Inserting…"
        case .idle, .error:
            "Start Dictation"
        }
    }

    var canCancelCurrentSession: Bool {
        switch self {
        case .starting, .listening, .finalizing, .cleaning:
            true
        case .idle, .inserting, .error:
            false
        }
    }
}

enum CleanupProgressPresentation {
    static func cleaningDetail(for format: CleanupFormat) -> String {
        switch format {
        case .proseGeneral:
            "Cleaning up with S1-mini by Superwhisper…"
        case .listGeneral:
            "Formatting list with S1-mini by Superwhisper…"
        case .proseEmail:
            "Formatting email with S1-mini by Superwhisper…"
        }
    }

    static func fallbackDetail(
        format: CleanupFormat,
        reason: CleanupFallbackReason
    ) -> String {
        if reason == .inputTooLong, format == .proseGeneral {
            return "Too long to clean up — using original transcript"
        }
        if reason == .inputTooLong, format != .proseGeneral {
            return "Too long to format — inserted without the command"
        }
        switch format {
        case .proseGeneral:
            return "Cleanup skipped — using original transcript"
        case .listGeneral:
            return "Formatting skipped — inserted without the “list” command"
        case .proseEmail:
            return "Formatting skipped — inserted without the “email” command"
        }
    }
}

extension ZegFrontendModel {
    var cleanupBinding: Binding<Bool> {
        Binding(get: { self.settings.cleanup.isEnabled }, set: self.setCleanupEnabled)
    }
}

enum CleanupSettingsPresentation {
    static let toggleTitle = "Quick cleanup"
    static let quickTitle = "Quick cleanup when Smart Mode is off"
    static let quickDetail = "Removes fillers like “um” and “uh”"
    static let smartDetail = "AI rewrites and organizes your text"
    static let languageDisclosure = "Zeg removes common hesitations in English, French, German and Dutch. English also gets punctuation and style edits. Longer passages can get paragraph breaks in other languages."
    static let smartDisclosure = "Smart Mode uses local AI to rewrite your words, even with Quick cleanup off. When you stop, Zeg inserts the finished text automatically."

    static func menuDetail(_ reason: CleanupIneffectiveReason?) -> String {
        switch reason {
        case .disclosureRequired: "Finish setup in Settings → Cleanup"
        case .modelUnavailable: "Cleanup model unavailable"
        case .disabled, nil: quickDetail
        }
    }

    static let lengthDisclosure = "Long dictations can still get paragraph breaks and simple filler removal when they exceed the English model’s limit. If Zeg is unsure of the language, it keeps your words."

    static var modelPayloadSize: String {
        let bytes = Int64(S1MiniModelAsset.byteCount)
        let decimal = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        let mebibytes = Double(bytes) / 1_048_576
        return "\(decimal) (\(String(format: "%.0f", mebibytes)) MiB)"
    }

    static func ineffectiveReason(_ reason: CleanupIneffectiveReason?) -> String? {
        switch reason {
        case .disabled?:
            "Quick cleanup is off. Ordinary dictation keeps your words as spoken."
        case .disclosureRequired?:
            "Finish setup to turn on Quick cleanup."
        case .modelUnavailable?:
            "The bundled S1-mini model is unavailable, so Zeg will use the original transcript."
        case nil:
            nil
        }
    }
}

enum PrivacySettingsPresentation {
    static let localPreferences = "Shortcut and recording mode, selected microphone identifier, selected speech model, launch-at-login choice, live-preview choice and size, countdown duration, clipboard-fallback choice, cleanup choice/style, Smart Mode and double-tap preferences, saved list/email prefix choices from older builds, and onboarding/disclosure completion."
}

struct ThirdPartyLicensePresentation: Equatable {
    let name: String
    let terms: String
    let note: String

    static let cleanupDependencies = [
        ThirdPartyLicensePresentation(
            name: "S1-mini by Superwhisper",
            terms: "Apache-2.0 AND LicenseRef-S1-mini-Naming-Clause",
            note: "Edits English dictation and powers Smart Mode with a local adapter when installed."
        ),
        ThirdPartyLicensePresentation(
            name: "Qwen3-0.6B",
            terms: "Apache License 2.0",
            note: "The base language model for S1-mini."
        ),
        ThirdPartyLicensePresentation(
            name: "llama.cpp",
            terms: "MIT License",
            note: "Runs S1-mini locally on the CPU or with Metal."
        ),
    ]
}

enum RecoveryActionPresentation {
    static let busyHint = "Available after the current dictation finishes"

    static func insertionIsEnabled(for state: DictationSessionState) -> Bool {
        !state.isBusy
    }
}

struct PendingInsertionPresentation: Identifiable, Equatable, Sendable {
    let id: DictationSessionID
    let position: Int
    let total: Int
    let reason: PendingInsertionReason

    var title: String {
        total == 1 ? "Previous dictation" : "Previous dictation \(position) of \(total)"
    }

    var detail: String {
        switch reason {
        case .destinationChanged:
            "Zeg couldn’t confirm the original destination. Click the intended field, then retry or copy before the bubble closes."
        case .insertionFailed:
            "The destination refused the text. Choose a text field, then retry, copy, or discard it. Copy before the bubble closes."
        case .insertionUncertain:
            "Zeg could not confirm whether the destination received the text. Check it before retrying to avoid a duplicate. Copy before the bubble closes."
        case .continuedNote:
            "The earlier text may already be in the field. Copy the full note and replace it manually."
        case .multilineClipboardDisabled:
            "The formatted text needs multiline paste, but clipboard compatibility is off. Copy it, insert it once with confirmation, or discard it. Copy before the bubble closes."
        case .blockedTerminal:
            "This terminal may run pasted lines as commands. Copy the formatted text, insert it once with confirmation, or discard it. Copy before the bubble closes."
        }
    }

    var allowsRetry: Bool {
        reason == .destinationChanged || reason == .insertionFailed || reason == .insertionUncertain
    }

    var retryNeedsConfirmation: Bool { reason == .insertionUncertain }

    var allowsInsertAnyway: Bool {
        reason == .multilineClipboardDisabled || reason == .blockedTerminal
    }

    var insertAnywayWarning: String {
        switch reason {
        case .blockedTerminal:
            "This destination may run pasted lines as commands. Insert anyway? Zeg will remove trailing line breaks, but the destination may still execute earlier lines."
        case .multilineClipboardDisabled:
            "Insert this formatted text once using a temporary clipboard paste? Your clipboard-compatibility setting will remain off."
        case .destinationChanged, .insertionFailed, .insertionUncertain, .continuedNote:
            ""
        }
    }
}

extension CleanupStyling {
    var displayName: String {
        switch self {
        case .casual: "Casual"
        case .semiCasual: "Semi-casual"
        case .semiFormal: "Semi-formal"
        case .formal: "Formal"
        }
    }
}

struct HotkeyDescriptor: Codable, Equatable, Sendable {
    static let fn = HotkeyDescriptor(keyCode: UInt16(HotkeyConfiguration.fn.keyCode), modifierRawValue: 0)
    static let optionSpace = HotkeyDescriptor(
        keyCode: 49,
        modifierRawValue: NSEvent.ModifierFlags.option.rawValue
    )

    let keyCode: UInt16
    let modifierRawValue: UInt

    var modifiers: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifierRawValue)
            .intersection(.deviceIndependentFlagsMask)
    }

    var displayName: String {
        Self.modifierDisplay(modifiers) + Self.keyDisplay(keyCode)
    }

    var isSuitableGlobalShortcut: Bool {
        self == .fn || !modifiers.intersection([.command, .control, .option]).isEmpty
            || Self.unmodifiedAccessoryKeys.contains(keyCode)
    }

    /// F13-F20 are intentionally accepted without modifiers. They are rarely
    /// present on compact keyboards and are conventional safe targets for USB
    /// macro buttons, headset utilities, and mouse remapping software.
    private static let unmodifiedAccessoryKeys: Set<UInt16> = [
        105, 107, 113, 106, 64, 79, 80, 90,
    ]

    static func modifierDisplay(_ modifiers: NSEvent.ModifierFlags) -> String {
        var result = ""
        if modifiers.contains(.control) { result += "⌃" }
        if modifiers.contains(.option) { result += "⌥" }
        if modifiers.contains(.shift) { result += "⇧" }
        if modifiers.contains(.command) { result += "⌘" }
        return result
    }

    static func keyDisplay(_ keyCode: UInt16) -> String {
        let knownKeys: [UInt16: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
            8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
            16: "Y", 17: "T", 31: "O", 32: "U", 34: "I", 35: "P", 37: "L",
            38: "J", 40: "K", 45: "N", 46: "M", 36: "Return", 48: "Tab",
            49: "Space", 51: "Delete", 53: "Escape", 63: "Fn", 123: "←", 124: "→",
            125: "↓", 126: "↑", 105: "F13", 107: "F14", 113: "F15",
            106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
        ]
        return knownKeys[keyCode] ?? "Key \(keyCode)"
    }
}

struct MicrophoneChoice: Identifiable, Equatable, Sendable {
    static let systemDefault = MicrophoneChoice(
        id: "system-default",
        name: "System Default",
        detail: "Follow the input selected in System Settings"
    )

    let id: String
    let name: String
    let detail: String?
}

enum SettingsSection: Hashable {
    case dictation
    case cleanup
    case privacy
    case about
    case licenses
}

enum AccessibilityRecoveryGuidance {
    static let settingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    )!

    static let updateExplanation =
        "macOS can keep the old permission after an update. Zeg cannot add or approve the new build itself."

    static let recoverySteps = [
        "Open System Settings → Privacy & Security → Accessibility.",
        "Select the old Zeg and press − to remove it first. Switching it off won’t replace it.",
        "Then press +, choose Zeg.app in Applications and turn it on.",
        "Return here to check access. If needed, quit and reopen Zeg.",
    ]
}

enum OnboardingLaunchReason: Equatable {
    case firstInstall
    case updatedBuild
    case cleanupDisclosureRequired
    case manualReview
}

enum LaunchPresentationPolicy {
    static func reason(
        previouslyCompleted: Bool,
        completedBuildIdentity: String?,
        currentBuildIdentity: String,
        cleanupDisclosureVersion: Int = CleanupDisclosure.requiredVersion
    ) -> OnboardingLaunchReason? {
        guard previouslyCompleted else { return .firstInstall }
        guard completedBuildIdentity == currentBuildIdentity else { return .updatedBuild }
        guard cleanupDisclosureVersion >= CleanupDisclosure.requiredVersion else {
            return .cleanupDisclosureRequired
        }
        return nil
    }
}

enum AppBuildIdentity {
    static var current: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "development"
        let build = info?["CFBundleVersion"] as? String ?? "unversioned"
        return "\(version) (\(build))"
    }
}

enum AppInstancePolicy {
    static func shouldTerminateNewInstance(
        currentProcessIdentifier: Int32,
        runningProcessIdentifiers: [Int32]
    ) -> Bool {
        runningProcessIdentifiers.contains {
            $0 != currentProcessIdentifier && $0 < currentProcessIdentifier
        }
    }
}

enum OnboardingStep: Int, CaseIterable {
    case privacy
    case cleanup
    case permissions
    case tryIt

    var title: String {
        switch self {
        case .privacy: "Dictate where you type"
        case .cleanup: "Quick cleanup"
        case .permissions: "Microphone and Accessibility"
        case .tryIt: "Try your shortcut"
        }
    }
}
