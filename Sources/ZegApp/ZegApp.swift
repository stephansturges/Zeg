import AppKit
import SwiftUI
import ZegCore

@main
@MainActor
struct ZegApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model: ZegFrontendModel

    init() {
        if !AppDelegate.hasEarlierInstance {
            GlobeKeyAction(defaults: .standard).recoverIfNeeded()
        }
        let model = ZegFrontendModel()
        _model = State(initialValue: model)
        AppLifecycle.onLaunch = { [weak model] in model?.applicationDidLaunch() }
        AppLifecycle.onQuit = { [weak model] in
            model?.controller.deactivate()
            await model?.controller.shutdownCleanup()
        }
    }

    var body: some Scene {
        Window("Welcome to Zeg", id: "onboarding") {
            OnboardingWindowView(model: model)
        }
        .defaultSize(width: OnboardingView.width, height: OnboardingView.height)
        .windowResizability(.contentSize)

        MenuBarExtra {
            MenuBarContentView(model: model)
        } label: {
            Image(nsImage: WaveformMark.statusIcon(for: model.sessionState))
            .accessibilityLabel("\(AppIdentity.name): \(model.sessionState.title)")
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsRootView(model: model)
        }
    }
}

@MainActor
private enum AppLifecycle {
    static var onLaunch: (@MainActor () -> Void)?
    static var onQuit: (@MainActor @Sendable () async -> Void)?
}

@MainActor
private struct OnboardingWindowView: View {
    @Bindable var model: ZegFrontendModel
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Group {
            if !model.hasCompletedOnboarding {
                OnboardingView(model: model)
                    .onAppear {
                        ApplicationPresentation.presentOnboardingAfterOpening()
                    }
            } else {
                Color.clear
                    .frame(width: 1, height: 1)
                    .onAppear(perform: dismissOnboardingWindow)
            }
        }
        .onChange(of: model.hasCompletedOnboarding) { _, completed in
            if completed {
                dismissOnboardingWindow()
            }
        }
    }

    private func dismissOnboardingWindow() {
        dismissWindow(id: "onboarding")
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private var terminationIsPending = false

    static var hasEarlierInstance: Bool {
        let currentProcessIdentifier = ProcessInfo.processInfo.processIdentifier
        let bundleIdentifier = Bundle.main.bundleIdentifier ?? AppIdentity.bundleIdentifier
        let runningProcessIdentifiers = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleIdentifier)
            .map(\.processIdentifier)

        return AppInstancePolicy.shouldTerminateNewInstance(
            currentProcessIdentifier: currentProcessIdentifier,
            runningProcessIdentifiers: runningProcessIdentifiers
        )
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Self.hasEarlierInstance {
            NSApplication.shared.terminate(nil)
            return
        }

        NSApplication.shared.setActivationPolicy(.accessory)
        AppLifecycle.onLaunch?()
        AppLifecycle.onLaunch = nil
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let handler = AppLifecycle.onQuit else { return .terminateNow }
        guard !terminationIsPending else { return .terminateLater }
        terminationIsPending = true
        Task { @MainActor in
            await handler()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
