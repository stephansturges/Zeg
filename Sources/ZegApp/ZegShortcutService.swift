import AppKit
import ApplicationServices
import ZegCore

/// Keep regular combinations on Carbon. Fn alone has no keyDown and is a
/// modifier change, so listen only for flagsChanged while it is assigned.
@MainActor
final class ZegShortcutService: GlobalHotkeyRegistering {
    var fnRecordingID: (() -> DictationSessionID?)?
    var armSmart: (() -> Bool)?
    private var fnStart: (session: DictationSessionID, time: TimeInterval)?

    // The first Fn release starts the mic immediately. Only a second Fn
    // release in the very same recording can upgrade it to Smart Mode.
    func toggleFn(at time: TimeInterval, send: () -> Void) {
        let before = fnRecordingID?()
        let previous = fnStart
        fnStart = nil
        if let previous, before == previous.session, time > previous.time,
           time - previous.time <= 0.38, armSmart?() == true { return }
        send()
        if before == nil, let started = fnRecordingID?() { fnStart = (started, time) }
    }

    private let carbon = CarbonGlobalHotkeyService()
    private let globe: GlobeKeyAction
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var onEvent: (@MainActor @Sendable (GlobalHotkeyPhase) -> Void)?
    private var holdToTalk = false
    private var holdTask: Task<Void, Never>?
    private var keyCountAtPress: UInt32?
    private var holding = false
    private var isDown = false
    var editingShortcut = false { didSet { if editingShortcut { resetGesture() } } }

    init(globe: GlobeKeyAction) {
        self.globe = globe
    }

    func register(
        _ configuration: HotkeyConfiguration,
        onEvent: @escaping @MainActor @Sendable (GlobalHotkeyPhase) -> Void
    ) throws {
        if !configuration.isFn {
            try carbon.register(configuration) { [weak self] phase in
                guard self?.editingShortcut == false else { return }
                onEvent(phase)
            }
            stopMonitoring()
            return
        }
        guard AXIsProcessTrusted() else { throw GlobeKeyError.accessibility }
        if globalMonitor == nil {
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                self?.flagsChanged(event)
            }
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                self?.flagsChanged(event)
                return event
            }
        }
        do {
            guard globalMonitor != nil, localMonitor != nil else { throw GlobeKeyError.unavailable }
            try globe.acquire()
        } catch {
            stopMonitoring()
            throw error
        }
        carbon.unregister()
        resetGesture()
        holdToTalk = configuration.holdToTalk
        self.onEvent = onEvent
        PrivacySafeLogger(category: "Shortcut").info(.fnShortcutReady)
    }

    func unregister() {
        carbon.unregister()
        stopMonitoring()
    }

    private func stopMonitoring() {
        resetGesture()
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        onEvent = nil
        fnStart = nil
        globe.release()
    }

    private func resetGesture() {
        holdTask?.cancel()
        holdTask = nil
        isDown = false
        holding = false
        keyCountAtPress = nil
    }

    // An aggregate event count distinguishes a tap from Fn+E, Fn+arrows
    // and other chords without receiving the user's keyDown events.
    private var keyCount: UInt32 {
        CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
    }

    private func flagsChanged(_ event: NSEvent) {
        guard !editingShortcut, onEvent != nil else { return }
        handleFlags(key: event.keyCode, flags: event.modifierFlags, time: event.timestamp)
    }

    func handleFlags(key: UInt16, flags: NSEvent.ModifierFlags, time: TimeInterval) {
        guard key == HotkeyDescriptor.fn.keyCode else {
            keyCountAtPress = nil
            return
        }
        let down = flags.contains(.function)
        guard down != isDown else { return }
        isDown = down
        let alone = flags.intersection([.command, .option, .control, .shift]).isEmpty
        if down {
            guard alone else { return }
            keyCountAtPress = keyCount
            if holdToTalk {
                holdTask = Task { @MainActor [weak self] in
                    // Give a chord time to form before opening the mic.
                    do { try await Task.sleep(for: .milliseconds(110)) } catch { return }
                    guard let self, self.isDown, self.keyCountAtPress == self.keyCount else { return }
                    self.holding = true
                    self.onEvent?(.pressed)
                }
            }
        } else {
            let tap = alone && keyCountAtPress == keyCount
            let shouldToggle = !holdToTalk && tap
            let shouldRelease = holding
            resetGesture()
            if shouldToggle { toggleFn(at: time) { onEvent?(.toggle) } }
            if shouldRelease { onEvent?(.released) }
        }
    }
}
