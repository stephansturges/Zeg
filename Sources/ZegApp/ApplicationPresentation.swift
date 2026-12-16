import AppKit
import ZegCore

enum RecoveryAccessibilityAnnouncement {
    case copied
    case copyFailed
    case discarded
}

@MainActor
enum ApplicationPresentation {
    static func announce(_ progress: DictationProgress) {
        let announcement: String?
        switch progress {
        case .finalizing:
            announcement = nil
        case let .cleaning(format):
            announcement = CleanupProgressPresentation.cleaningDetail(for: format)
        case let .fallingBack(format, reason):
            announcement = CleanupProgressPresentation.fallbackDetail(
                format: format,
                reason: reason
            )
        case let .formattedTextReady(reason):
            announcement = reason == .insertionUncertain
                ? "Check the destination before retrying. You can copy the transcription until the bubble closes."
                : "The text was not inserted. Copy the transcription before the bubble closes."
        }
        guard let announcement else { return }
        NSAccessibility.post(
            element: NSApplication.shared,
            notification: .announcementRequested,
            userInfo: [
                .announcement: announcement,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
    }

    static func announceRecovery(_ event: RecoveryAccessibilityAnnouncement) {
        let announcement = switch event {
        case .copied:
            "Copied. The text remains on the clipboard."
        case .copyFailed:
            "The text could not be copied."
        case .discarded:
            "The in-memory dictation was discarded."
        }
        postAnnouncement(announcement)
    }

    private static func postAnnouncement(_ announcement: String) {
        NSAccessibility.post(
            element: NSApplication.shared,
            notification: .announcementRequested,
            userInfo: [
                .announcement: announcement,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
    }

    static func openAccessibilitySettings() -> Bool {
        NSWorkspace.shared.open(AccessibilityRecoveryGuidance.settingsURL)
    }

    static func revealApplicationInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    // Capture the actual scene before leaving Zeg. Neither the menu bar
    // popover nor the nonactivating transcript panel can be the destination.
    static var configurationWindow: NSWindow? {
        let app = NSApplication.shared
        return [app.keyWindow, app.mainWindow].compactMap { $0 }.first {
            $0.isVisible && $0.styleMask.contains(.titled) && $0.canBecomeKey && !($0 is NSPanel)
        }
    }

    static func restoreConfigurationWindow(_ window: NSWindow) {
        let app = NSApplication.shared
        guard window.isVisible, !window.isMiniaturized, window.isOnActiveSpace,
              !app.isHidden, window.attachedSheet == nil else { return }
        if app.isActive, let other = configurationWindow, other !== window { return }
        if !app.isActive { app.activate(ignoringOtherApps: true) }
        window.makeKeyAndOrderFront(nil)
        // An accessory app may be active while still ordered behind the
        // app that was frontmost before the system permission dialog.
        window.orderFrontRegardless()
    }

    static func presentSettingsAfterOpening() {
        presentWindow(onboarding: false)
    }

    static func presentOnboardingAfterOpening() {
        presentWindow(onboarding: true)
    }

    // SwiftUI can create a scene one turn after openSettings/openWindow.
    // Once it is visible, leave focus alone, especially when the user has
    // already followed the link to System Settings.
    private static func presentWindow(onboarding: Bool) {
        let app = NSApplication.shared
        Task { @MainActor in
            await Task.yield()
            for attempt in 0...1 {
                if let window = app.windows.first(where: {
                    $0.isVisible && $0.canBecomeKey && $0.styleMask.contains(.titled)
                        && !($0 is NSPanel) && ($0.title == "Welcome to Zeg") == onboarding
                }) {
                    // This is an accessory app. A plain activate() can leave
                    // the visible scene inactive, with greyed-out controls.
                    if !app.isActive { app.activate(ignoringOtherApps: true) }
                    if !window.isKeyWindow { window.makeKeyAndOrderFront(nil) }
                    return
                }
                if attempt == 0 { try? await Task.sleep(for: .milliseconds(120)) }
            }
        }
    }
}
