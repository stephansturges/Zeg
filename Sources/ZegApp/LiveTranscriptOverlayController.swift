import AppKit
import Observation
import SwiftUI
import ZegCore

enum LiveTranscriptOverlayPresentation {
    // Keep a bounded tail across the rolling recognition window. Only the
    // rows that actually fit in the strip are drawn.
    static let maximumVisibleWords = 36
    static let initialSize = CGSize(width: 367, height: 44)
    static let compactSize = CGSize(width: 263, height: 44)
    static let footerHeight: CGFloat = 30

    static func height(rows: Int) -> CGFloat {
        rows == 0 ? initialSize.height : 41 + TranscriptStripView.rowHeight * CGFloat(rows)
    }

    static func displayText(for transcript: String, following previous: String? = nil) -> String {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Listening for speech…" }
        let words = trimmed.split(whereSeparator: \.isWhitespace)
        let latest = words.suffix(maximumVisibleWords).map(String.init)
        var line = latest
        if let previous, latest.count < maximumVisibleWords {
            let prior = previous.split(whereSeparator: \.isWhitespace).suffix(maximumVisibleWords).map(String.init)
            line = TranscriptTail.retainingContext(from: prior, for: latest)
            if line == prior { return previous }
        }
        let clipped = max(words.count, line.count) > maximumVisibleWords
        return (clipped ? "… " : "") + line.suffix(maximumVisibleWords).joined(separator: " ")
    }
}

struct OverlayPresentationDecision: Equatable {
    let applyText: Bool
    let present: Bool
    let reposition: Bool
}

enum OverlayPresentationPolicy {
    static func decide(
        isVisible: Bool,
        currentText: String,
        incomingText: String
    ) -> OverlayPresentationDecision {
        OverlayPresentationDecision(
            applyText: currentText != incomingText,
            present: !isVisible,
            reposition: !isVisible
        )
    }
}

@Observable
@MainActor
private final class LiveTranscriptOverlayState {
    var scale: CGFloat = 1
    var smartAvailable = false
    var smartArmed = false
    var smartResult: SmartResultNotice?
    var hasOriginal: Bool {
        if case .draft = smartResult { return true }
        return false
    }
    var session = 0
    var text = ""
    var status = ""
    var statusDescription: String?
    var isWorking = false
    var isRecording = false
    var usesTranscriptLine = false
    var showsWords = true
    var canCopy = false
    var canCancel = false
    var issue: PendingInsertionReason?
    var copySucceeded: Bool?
    var countdown: ResultCountdown?
    var rows = 0
    var hasFooter: Bool { usesTranscriptLine && !isRecording }
}

/// A click on a control never activates Zeg or changes the insertion
/// destination. Hover tracking is confined to this panel.
@MainActor
final class LiveTranscriptOverlayController: NSObject {
    private let state = LiveTranscriptOverlayState()
    private let panel: TranscriptPanel
    private var switchPanel: TranscriptPanel?
    private let logger = PrivacySafeLogger(category: "Overlay")
    private var progressTimeoutTask: Task<Void, Never>?
    private var growthTask: Task<Void, Never>?
    private var fadeTask: Task<Void, Never>?
    private var preferredScale: CGFloat = 1
    private var editingSize = false
    private var example: LiveTranscriptOverlayController?
    private var exampleTimeout: Task<Void, Never>?
    private var exitTask: Task<Void, Never>?
    var readLevel: @MainActor () async -> Float? = { nil }
    var onDismiss: (() -> Void)?
    var onStop: (() -> Void)?
    var onContinue: (() -> Void)?
    var onCopy: ((_ original: Bool) -> Bool)?
    var onHover: ((Bool) -> Void)?

    var onSmart: (() -> Void)? {
        didSet { state.smartAvailable = onSmart != nil }
    }

    func setSmart(_ active: Bool) { state.smartArmed = active }

    func setPreviewPercent(_ percent: Int, preview: Bool = false) {
        preferredScale = CGFloat(AppSettings.boundedPercent(percent)) / 100
        if panel.isVisible {
            repositionForSize()
        } else if preview {
            showSizeExample()
        }
    }

    func previewSizeEditing(_ editing: Bool) {
        guard editing || editingSize else { return }
        editingSize = editing
        if !panel.isVisible && (editing || example != nil) { showSizeExample() }
    }

    // An inert example uses the same rendering and screen limits as a real
    // result. It never opens the mic, starts a dictation or owns the paste target.
    private func showSizeExample() {
        exampleTimeout?.cancel()
        let demo = example ?? LiveTranscriptOverlayController()
        if example == nil {
            example = demo
            demo.preferredScale = preferredScale
            demo.panel.ignoresMouseEvents = true
            demo.panel.setAccessibilityElement(false)
            demo.update(.finished(
                text: "Here’s how your dictation will look. Drag the slider until the words feel comfortable to read, or click the percentage to return to 100%.",
                issue: nil, smart: nil
            ))
        }
        demo.preferredScale = preferredScale
        demo.positionOnActiveScreen()
        demo.avoidSlider()
        if !editingSize {
            exampleTimeout = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
                self?.hideExample()
            }
        }
    }

    private func avoidSlider() {
        guard let screen = activeScreenFrame,
              let menu = NSApp.windows.first(where: {
                  $0 !== panel && $0.isVisible && $0.frame.contains(NSEvent.mouseLocation)
              })?.frame else { return }
        var frame = panel.frame
        let fullHeight = LiveTranscriptOverlayPresentation.height(rows: 3)
            + LiveTranscriptOverlayPresentation.footerHeight
        let space = menu.insetBy(dx: -10, dy: -10)
        if frame.maxX > space.minX && frame.minX < space.maxX {
            if space.minX - frame.width >= screen.minX {
                frame.origin.x = space.minX - frame.width
            } else if space.maxX + frame.width <= screen.maxX {
                frame.origin.x = space.maxX
            } else if space.minY - fullHeight * state.scale >= screen.minY {
                frame.origin.y = space.minY - frame.height
            }
            panel.setFrame(frame, display: true)
        }
    }

    private func hideExample() {
        exampleTimeout?.cancel()
        exampleTimeout = nil
        example?.update(nil)
        example = nil
    }

    override init() {
        panel = TranscriptPanel(size: LiveTranscriptOverlayPresentation.initialSize)
        super.init()
        let host = OverlayHost(rootView: LiveTranscriptOverlayView(
            state: state,
            buttonsChanged: { [weak panel] in panel?.buttons = $0 },
            readLevel: { [weak self] in await self?.readLevel() },
            rowsChanged: { [weak self] count, session in
                // The strip measures its rows inside an NSView layout pass.
                // Do not resize the window recursively in that pass.
                Task { @MainActor [weak self] in self?.grow(to: count, session: session) }
            },
            smart: { [weak self] in self?.onSmart?() },
            stop: { [weak self] in
                guard let self, self.state.isRecording else { return }
                self.onStop?()
            },
            dismiss: { [weak self] in self?.onDismiss?() },
            resume: { [weak self] in
                guard let self, self.state.canCopy else { return }
                self.onContinue?()
            },
            copy: { [weak self] original in
                guard let self, self.state.canCopy else { return }
                self.state.copySucceeded = self.onCopy?(original)
            }
        ))
        host.sizingOptions = []
        host.onHover = { [weak self] hovered in
            guard let self, !self.panel.dragging else { return }
            self.onHover?(hovered)
        }
        panel.dismiss = { [weak self] in self?.onDismiss?() }
        panel.hover = { [weak self] hovered in self?.onHover?(hovered) }
        panel.contentView = host
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersDidChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    deinit {
        progressTimeoutTask?.cancel()
        growthTask?.cancel()
        fadeTask?.cancel()
        exampleTimeout?.cancel()
        exitTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    func update(_ content: DictationOverlay?, showsTranscript: Bool = true) {
        if example != nil { hideExample() }
        if panel.swipingAway, content == nil {
            animateDismissal()
            return
        }
        if exitTask != nil {
            exitTask?.cancel()
            exitTask = nil
            panel.orderOut(nil)
            panel.ignoresMouseEvents = false
            panel.alphaValue = 1
            resetRows()
        }
        if case .starting = content {
            panel.resetDrag()
            dismissSwitch()
        }
        let hadFooter = state.hasFooter
        let hadResult = state.canCopy
        var preview: String?
        if showsTranscript, case .preview(let text) = content {
            let previous = state.usesTranscriptLine && state.isRecording ? state.text : nil
            preview = LiveTranscriptOverlayPresentation.displayText(for: text, following: previous)
            if preview == previous { return }
        }
        progressTimeoutTask?.cancel()
        progressTimeoutTask = nil
        // Keep only the bounded preview that was already on screen. Final ASR
        // stays private until the controller selects a result. An external
        // audio submission can go straight from a result to finalizing.
        let holdPreview = showsTranscript && state.usesTranscriptLine && !state.canCopy
        state.statusDescription = nil
        state.isWorking = false
        state.isRecording = false
        state.canCancel = false
        state.canCopy = false
        state.usesTranscriptLine = false
        state.issue = nil
        state.smartResult = nil
        state.copySucceeded = nil
        guard let content else {
            panel.resetDrag()
            setCountdown(nil)
            resetRows()
            state.text = ""
            state.status = ""
            guard panel.isVisible else { return }
            panel.orderOut(nil)
            logger.info(.overlayHidden)
            return
        }

        var displayText: String
        switch content {
        case .starting:
            setCountdown(nil)
            state.canCancel = true
            state.isWorking = true
            displayText = "Starting microphone…"
        case .listening, .preview:
            state.canCancel = true
            state.isRecording = true
            if let preview {
                state.usesTranscriptLine = true
                displayText = preview
            } else {
                displayText = "Listening for speech…"
            }
        case .progress(let progress):
            if case .finalizing = progress { setCountdown(nil) }
            state.canCancel = true
            state.usesTranscriptLine = holdPreview
            switch progress {
            case .finalizing:
                state.isWorking = true
                displayText = "Finishing…"
            case .cleaning(let format):
                state.isWorking = true
                state.statusDescription = CleanupProgressPresentation.cleaningDetail(for: format)
                displayText = switch format {
                case .proseGeneral: "Cleaning up…"
                case .listGeneral: "Formatting list…"
                case .proseEmail: "Formatting email…"
                }
                scheduleIndependentCleanupTimeout()
            case .fallingBack(let format, let reason):
                state.isWorking = true
                let detail = CleanupProgressPresentation.fallbackDetail(format: format, reason: reason)
                state.statusDescription = detail
                displayText = showsTranscript ? detail : (format == .proseGeneral
                    ? "Using original transcript" : "Inserting without the command")
            case .formattedTextReady:
                displayText = "Text available in Zeg"
            }
        case .rewriting:
            state.isWorking = true
            state.canCancel = true
            state.usesTranscriptLine = holdPreview
            displayText = "Smart cleanup…"
        case .inserting:
            state.isWorking = true
            state.usesTranscriptLine = holdPreview
            displayText = state.status.isEmpty ? "Finishing…" : state.status
        case let .finished(text, issue, smart):
            state.canCopy = true
            state.issue = issue
            state.smartResult = smart
            if issue == .continuedNote {
                displayText = "Copy full note"
                state.statusDescription = "Check the field first. Copy replaces the clipboard with the full note, including earlier text."
            } else if issue == .insertionUncertain {
                displayText = "Check paste"
                state.statusDescription = "Check the destination before pasting to avoid a duplicate."
            } else if issue == .destinationChanged {
                displayText = "Check the field"
                state.statusDescription = "Zeg couldn’t confirm the original field. Copy or retry in the Zeg menu."
            } else if issue != nil {
                displayText = "Paste manually"
            } else if case .originalOnly(let reason) = smart {
                displayText = "No rewrite"
                state.statusDescription = reason
            } else if case .draft(let warning?) = smart {
                displayText = warning.localizedCaseInsensitiveContains("number") ? "Check numbers" : "Check wording"
                state.statusDescription = warning + " Right-click Copy for the original."
            } else {
                displayText = ""
            }
            state.status = displayText
            if showsTranscript, let text {
                state.usesTranscriptLine = true
                displayText = LiveTranscriptOverlayPresentation.displayText(for: text)
            }
        }
        if !state.canCopy {
            state.status = state.isRecording ? "Listening" : displayText
            if state.usesTranscriptLine && !state.isRecording {
                state.statusDescription = state.statusDescription ?? displayText
                displayText = state.text
            }
        }
        let decision = OverlayPresentationPolicy.decide(
            isVisible: panel.isVisible, currentText: state.text, incomingText: displayText
        )
        if decision.applyText {
            state.text = displayText
            logger.info(.overlayTextApplied)
        }
        let reset = !state.usesTranscriptLine && state.rows > 0
        if !state.usesTranscriptLine { resetRows() }
        let resized = state.showsWords != showsTranscript
        state.showsWords = showsTranscript
        if decision.reposition || resized || (!showsTranscript && hadResult != state.canCopy) {
            positionOnActiveScreen()
        } else if reset || state.hasFooter != hadFooter {
            resizePanel(animated: state.hasFooter)
        }
        if decision.present {
            logger.info(.overlayOrderFrontStarted)
            panel.orderFrontRegardless()
            logger.info(.overlayOrderFrontCompleted)
        }
        // The pointer can already be over the panel at completion.
        if state.canCopy && !panel.dragging {
            onHover?(panel.frame.contains(NSEvent.mouseLocation))
        }
    }

    func setCountdown(_ timer: ResultCountdown?) {
        fadeTask?.cancel()
        fadeTask = nil
        panel.alphaValue = 1
        state.countdown = timer
        guard let timer else { return }
        fadeTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(until: timer.fadeStarts, clock: .continuous) } catch { return }
            let duration = timer.fadeStarts.duration(to: timer.expires)
            while !Task.isCancelled {
                guard let self, self.state.canCopy else { return }
                let progress = min(1, max(0, timer.fadeStarts.duration(to: .now) / duration))
                // Keep the entire panel hit-testable through the last frame.
                self.panel.alphaValue = max(0.06, 1 - progress)
                if progress >= 1 { return }
                do { try await Task.sleep(for: .milliseconds(32)) } catch { return }
            }
        }
    }

    // The controller has already cancelled recording or released the note.
    // Only the outgoing visual stays for the final fraction of a swipe.
    private func animateDismissal() {
        growthTask?.cancel()
        progressTimeoutTask?.cancel()
        fadeTask?.cancel()
        panel.ignoresMouseEvents = true
        let frame = panel.frame
        let start = CACurrentMediaTime()
        exitTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                let t = min(1, (CACurrentMediaTime() - start) / 0.13)
                self.panel.setFrameOrigin(NSPoint(x: frame.minX + frame.width * t, y: frame.minY))
                self.panel.alphaValue = 1 - t
                if t >= 1 {
                    self.update(nil)
                    return
                }
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            }
        }
    }

    private func resetRows() {
        growthTask?.cancel()
        growthTask = nil
        state.rows = 0
        state.session &+= 1
    }

    // Anchor to the current panel, even if the pointer moved to another
    // display since the shortcut. A correction never shrinks the preview.
    private func setHeight(_ height: CGFloat) {
        var frame = panel.frame
        frame.origin.y = frame.maxY - height
        frame.size.height = height
        panel.setFrame(frame, display: true)
    }

    private func grow(to count: Int, session: Int) {
        guard state.session == session, state.usesTranscriptLine, state.showsWords,
              panel.isVisible, count > state.rows else { return }
        state.rows = count
        resizePanel(animated: true)
    }

    private var targetHeight: CGFloat {
        LiveTranscriptOverlayPresentation.height(rows: state.rows)
            + (state.hasFooter ? LiveTranscriptOverlayPresentation.footerHeight : 0)
    }

    private func resizePanel(animated: Bool) {
        let end = ceil(targetHeight * state.scale)
        growthTask?.cancel()
        if !animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            setHeight(end)
            return
        }
        let start = panel.frame.height
        let time = CACurrentMediaTime()
        growthTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let t = min(1, (CACurrentMediaTime() - time) / 0.18)
                self?.setHeight((start + (end - start) * (1 - pow(1 - t, 3))).rounded())
                if t >= 1 { return }
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            }
        }
    }

    private func scheduleIndependentCleanupTimeout() {
        progressTimeoutTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.state.isWorking = false
            self.state.status = "Cleanup is taking longer…"
            self.state.statusDescription = "Cleanup is taking longer…"
            if !self.state.usesTranscriptLine { self.state.text = "Cleanup is taking longer…" }
        }
    }

    /// Keep a pending Copy result and its hover timer independent of
    /// switching. Starting a recording takes priority over this notice.
    func showSwitch(
        to model: TranscriptionModel,
        prepare: @MainActor () async -> Bool
    ) async {
        dismissSwitch()
        let notice = TranscriptPanel(size: CGSize(width: 249, height: 44))
        switchPanel = notice
        let name = model == .compact ? "Compact" : "Multilingual"
        let host = OverlayHost(rootView: ModelSwitchNotice(name: name, success: nil) { [weak self, weak notice] in
            guard let self, self.switchPanel === notice else { return }
            self.dismissSwitch()
        })
        host.sizingOptions = []
        notice.contentView = host
        positionSwitch()
        notice.orderFrontRegardless()
        let ready = await prepare()
        guard switchPanel === notice else { return }
        host.rootView = ModelSwitchNotice(name: name, success: ready, dismiss: host.rootView.dismiss)
        // A fast cached switch should still be legible. Never delay model
        // availability or microphone capture to keep the feedback visible.
        try? await Task.sleep(for: ready ? .milliseconds(700) : .seconds(3))
        if switchPanel === notice { dismissSwitch() }
    }

    private func dismissSwitch() {
        switchPanel?.orderOut(nil)
        switchPanel = nil
    }

    private func positionSwitch() {
        guard let switchPanel, let visible = activeScreenFrame else { return }
        var frame = switchPanel.frame
        frame.origin.x = visible.maxX - frame.width - 14
        frame.origin.y = visible.maxY - frame.height - 14
        if panel.isVisible && panel.frame.intersects(frame) {
            frame.origin.y = panel.frame.minY - frame.height - 6
        }
        switchPanel.setFrame(frame, display: true)
    }

    private var activeScreenFrame: NSRect? {
        let pointer = NSEvent.mouseLocation
        let screens = NSScreen.screens
        let screen = screens.first(where: { $0.frame.contains(pointer) })
            ?? NSScreen.main ?? screens.first
        return screen?.visibleFrame
    }

    private func positionOnActiveScreen() {
        logger.info(.overlayScreenQueryStarted)
        let visibleFrame = activeScreenFrame
        logger.info(.overlayScreenQueryCompleted)
        guard let visibleFrame else { return }
        position(in: visibleFrame)
    }

    private func repositionForSize() {
        guard let screen = panel.screen?.visibleFrame ?? activeScreenFrame else { return }
        position(in: screen)
        if state.canCopy { onHover?(panel.frame.contains(NSEvent.mouseLocation)) }
        positionSwitch()
    }

    private func position(in visibleFrame: CGRect) {
        growthTask?.cancel()
        panel.resetDrag()
        let size = state.showsWords
            ? LiveTranscriptOverlayPresentation.initialSize
            : LiveTranscriptOverlayPresentation.compactSize
        let compactResult = !state.showsWords && state.canCopy
        let baseWidth = compactResult ? 288 : size.width
        let fullHeight = LiveTranscriptOverlayPresentation.height(rows: 3)
            + LiveTranscriptOverlayPresentation.footerHeight
        // Reserve room for all three rows and the controls before recording.
        // Do not change magnification when the footer appears.
        state.scale = min(preferredScale, max(1, visibleFrame.width - 28) / baseWidth,
                          max(1, visibleFrame.height - 28) / fullHeight)
        let width = ceil(baseWidth * state.scale)
        let height = ceil(targetHeight * state.scale)
        panel.setFrame(NSRect(
            x: visibleFrame.maxX - width - 14,
            y: visibleFrame.maxY - height - 14,
            width: width,
            height: height
        ), display: true)
        logger.info(.overlayPositionApplied)
    }

    @objc private func screenParametersDidChange() {
        if panel.isVisible {
            positionOnActiveScreen()
            onHover?(panel.frame.contains(NSEvent.mouseLocation))
        }
        positionSwitch()
    }
}

private final class TranscriptPanel: NSPanel {
    var dismiss: (() -> Void)?
    var hover: ((Bool) -> Void)?
    var buttons: [CGRect] = []
    private var press: NSPoint?
    private var homeX: CGFloat = 0
    private var spring: Task<Void, Never>?
    var dragging: Bool { press != nil || spring != nil }
    private(set) var swipingAway = false

    // Observe only this nonactivating panel. Button bounds include their
    // expanded hover states, and a drag never becomes a click on release.
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown where dismiss != nil && !buttons.isEmpty:
            let point = event.locationInWindow
            let hit = CGPoint(x: point.x, y: frame.height - point.y)
            guard !buttons.contains(where: { $0.insetBy(dx: -2, dy: -2).contains(hit) }) else {
                super.sendEvent(event)
                return
            }
            resetDrag()
            press = convertPoint(toScreen: point)
            homeX = frame.minX
            hover?(true)
        case .leftMouseDragged, .leftMouseUp:
            guard let press else {
                super.sendEvent(event)
                return
            }
            let point = convertPoint(toScreen: event.locationInWindow)
            let dx = point.x - press.x
            let horizontal = dx > abs(point.y - press.y) * 1.4
            if event.type == .leftMouseDragged {
                moveTo(x: homeX + (horizontal ? max(0, dx - 3) : 0))
            } else if horizontal && dx >= max(40, min(110, frame.width * 0.22)) {
                // Commit through the same action as × immediately. Never leave
                // a delayed cancellation that could affect the next recording.
                self.press = nil
                swipingAway = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                dismiss?()
                swipingAway = false
            } else {
                springBack()
            }
        default:
            super.sendEvent(event)
        }
    }

    private func moveTo(x: CGFloat) {
        setFrameOrigin(NSPoint(x: x, y: frame.minY))
    }

    func resetDrag() {
        guard dragging else { return }
        spring?.cancel()
        spring = nil
        press = nil
        if frame.minX != homeX { moveTo(x: homeX) }
    }

    private func springBack() {
        let offset = frame.minX - homeX
        if offset < 1 || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            resetDrag()
            hover?(frame.contains(NSEvent.mouseLocation))
            return
        }
        press = nil
        let start = CACurrentMediaTime()
        spring = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                let t = min(1, (CACurrentMediaTime() - start) / 0.15)
                self.moveTo(x: self.homeX + offset * pow(1 - t, 3))
                if t >= 1 {
                    self.spring = nil
                    self.hover?(self.frame.contains(NSEvent.mouseLocation))
                    return
                }
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            }
        }
    }

    convenience init(size: CGSize) {
        self.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        appearance = NSAppearance(named: .darkAqua)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class OverlayHost<Content: View>: NSHostingView<Content> {
    var onHover: ((Bool) -> Void)?
    private var hoverArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(
            rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited],
            owner: self, userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        if event.trackingArea === hoverArea { onHover?(true) }
        else { super.mouseEntered(with: event) }
    }

    override func mouseExited(with event: NSEvent) {
        if event.trackingArea === hoverArea { onHover?(false) }
        else { super.mouseExited(with: event) }
    }
}

struct OverlayCloseButton: View {
    var scale: CGFloat = 1
    let canCancel: Bool
    let dismiss: () -> Void
    @State private var hoveringClose = false

    var body: some View {
        Button(action: dismiss) {
            Image(systemName: "xmark")
                .font(.system(size: 9 * scale, weight: .bold))
                .frame(width: 17 * scale, height: 17 * scale)
                .background(Color.zegRecording.opacity(hoveringClose ? 0.25 : 0.08), in: Circle())
                .frame(width: 23 * scale, height: 24 * scale)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoveringClose = $0 }
        .foregroundStyle(Color.zegRecording)
        .accessibilityLabel(canCancel ? "Cancel dictation" : "Dismiss")
        .help(canCancel ? "Cancel without inserting" : "Dismiss")
    }
}

/// The panel never becomes key. Keep the two expanding controls responsive
/// while the insertion target owns focus, including during a width change.
private struct RecordingHoverArea: NSViewRepresentable {
    @Binding var hovered: Bool

    final class Area: NSView {
        var update: ((Bool) -> Void)?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func mouseEntered(with event: NSEvent) { update?(true) }
        override func mouseExited(with event: NSEvent) { update?(false) }
    }

    func makeNSView(context: Context) -> Area {
        let view = Area()
        view.addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited],
            owner: view, userInfo: nil
        ))
        return view
    }

    func updateNSView(_ view: Area, context: Context) {
        view.update = { hovered = $0 }
    }
}

/// Run an opacity animation on the button label only. Redrawing the
/// waveform or transcript on each tick would compete with recognition.
private struct RecordingPulse: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var dimmed = false

    func body(content: Content) -> some View {
        let animate = active && !reduceMotion && contrast != .increased
        content
            .opacity(dimmed ? 0.74 : 1)
            .onChange(of: animate, initial: true) { _, enabled in
                withAnimation(enabled
                    ? .easeInOut(duration: 1.65).repeatForever(autoreverses: true)
                    : .linear(duration: reduceMotion ? 0 : 0.12)) {
                    dimmed = enabled
                }
            }
    }
}

private struct MicrophoneStop: View {
    var scale: CGFloat = 1
    let stop: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        Button(action: stop) {
            HStack(spacing: 5 * scale) {
                Image(systemName: hovered ? "stop.fill" : "mic.fill")
                    .font(.system(size: (hovered ? 9 : 12) * scale, weight: .semibold))
                    .frame(width: 12 * scale)
                if hovered {
                    Text("Stop dictation")
                        .font(.system(size: 10.5 * scale, weight: .semibold))
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, (hovered ? 8 : 4.5) * scale)
            .frame(height: 21 * scale)
            .foregroundStyle(hovered ? Color.zegGraphite : Color.zegRecording)
            .background(Color.zegRecording.opacity(hovered ? 1 : 0.10), in: Capsule())
            .fixedSize()
            .modifier(RecordingPulse(active: !hovered))
            .frame(minWidth: 23 * scale, minHeight: 24 * scale)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(RecordingHoverArea(hovered: $hovered))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: hovered)
        .help("Stop dictation and transcribe")
        .accessibilityLabel("Stop dictation")
        .accessibilityHint("Finish recording and transcribe the audio")
    }
}

private struct SmartSwitch: View {
    var scale: CGFloat = 1
    let active: Bool
    let toggle: () -> Void
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let expanded = active || hovered
        Button(action: toggle) {
            HStack(spacing: 4 * scale) {
                if expanded {
                    Text(active ? "Smart Mode on" : "Activate Smart Mode")
                        .transition(.opacity)
                }
                Image(systemName: "sparkles")
                    .frame(width: 13 * scale)
            }
            .font(.system(size: 10.5 * scale, weight: .semibold))
            .padding(.horizontal, (expanded ? 8 : 2) * scale)
            .frame(height: (expanded ? 21 : 17) * scale)
            .foregroundStyle(active ? Color.zegGraphite : Color(white: hovered ? 0.97 : 0.80))
            .background(active ? Color.zegRecording : Color.gray.opacity(hovered ? 0.37 : 0.24), in: Capsule())
            .fixedSize()
            .modifier(RecordingPulse(active: active && !hovered))
            .frame(minWidth: 23 * scale, minHeight: 24 * scale)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(RecordingHoverArea(hovered: $hovered))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: expanded)
        .help(active ? "Turn off Smart Mode for this recording" : "Activate Smart Mode")
        .accessibilityLabel("Smart Mode for this recording")
        .accessibilityValue(active ? "On" : "Off")
        .accessibilityHint(active ? "Return to ordinary dictation" : "Activate Smart Mode")
    }
}

private struct ModelSwitchNotice: View {
    let name: String
    let success: Bool?
    let dismiss: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinning = false

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let success {
                    Image(systemName: success ? "checkmark" : "exclamationmark.circle")
                        .foregroundStyle(success ? Color.zegWarmWhite : .zegRecording)
                } else {
                    Circle()
                        .trim(from: 0.06, to: 0.82)
                        .stroke(Color.zegRecording, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .frame(width: 13, height: 13)
                        .rotationEffect(.degrees(spinning && !reduceMotion ? 360 : 0))
                        .animation(reduceMotion ? nil : .linear(duration: 0.9).repeatForever(autoreverses: false),
                                   value: spinning)
                        .onAppear { spinning = true }
                }
            }
            .accessibilityHidden(true)
            .frame(width: 16)
            Text(message)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            OverlayCloseButton(canCancel: false, dismiss: dismiss)
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Color.white)
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ZegSurface())
        .padding(2)
    }

    private var message: String {
        switch success {
        case nil: "Switching to \(name)…"
        case true: "Using \(name)"
        case false: "Couldn’t load \(name)"
        }
    }
}

private struct TranscriptLine: NSViewRepresentable {
    let text: String
    let scale: CGFloat
    let phase: TranscriptStripView.Phase
    let animated: Bool
    let rowsChanged: (Int) -> Void

    func makeNSView(context: Context) -> TranscriptStripView { TranscriptStripView(frame: .zero) }

    func updateNSView(_ view: TranscriptStripView, context: Context) {
        view.onRowCountChange = rowsChanged
        view.previewScale = scale
        let words = text.split(whereSeparator: \.isWhitespace)
            .suffix(LiveTranscriptOverlayPresentation.maximumVisibleWords).map(String.init)
        view.display(words, phase: phase, animated: animated)
    }

    static func dismantleNSView(_ view: TranscriptStripView, coordinator: ()) {
        view.onRowCountChange = nil
        view.display([], animated: false)
    }
}

private struct PreviewButtons: PreferenceKey {
    static let defaultValue = [CGRect]()
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) {
        value += nextValue()
    }
}

private extension View {
    func previewButton() -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(key: PreviewButtons.self, value: [proxy.frame(in: .named("preview"))])
            }
            .allowsHitTesting(false)
        }
    }
}

private struct LiveTranscriptOverlayView: View {
    let state: LiveTranscriptOverlayState
    let buttonsChanged: ([CGRect]) -> Void
    let readLevel: @MainActor () async -> Float?
    let rowsChanged: (Int, Int) -> Void
    let smart: () -> Void
    let stop: () -> Void
    let dismiss: () -> Void
    let resume: () -> Void
    let copy: (Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveringCopy = false
    @State private var hoveringContinue = false

    private var scale: CGFloat { state.scale }

    var body: some View {
        let session = state.session
        return HStack(spacing: 6 * scale) {
            if state.isRecording || state.hasFooter {
                if state.isRecording {
                    MicrophoneStop(scale: scale, stop: stop).previewButton()
                } else {
                    Color.clear.frame(width: 15 * scale, height: 1 * scale)
                }
                if !state.showsWords { status }
                InputTrace(scale: scale, readLevel: readLevel, reduceMotion: reduceMotion, recording: state.isRecording)
                    .frame(height: 13 * scale)
                    .opacity(state.isRecording ? 1 : 0.48)
                if state.isRecording && state.showsWords && state.smartAvailable {
                    SmartSwitch(scale: scale, active: state.smartArmed, toggle: smart).previewButton()
                }
            } else {
                footer
            }
            OverlayCloseButton(scale: scale, canCancel: state.canCancel, dismiss: dismiss).previewButton()
        }
        .font(.system(size: 10 * scale, weight: .medium))
        .frame(height: 24 * scale)
        .padding(.horizontal, 10 * scale)
        .padding(.top, 8 * scale)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .top) {
            // Reserve a stable coordinate space for every row. The window
            // reveals it from the top without rewrapping the transcript.
            if state.showsWords && state.usesTranscriptLine {
                GeometryReader { frame in
                    TranscriptLine(
                        text: state.text,
                        scale: state.scale,
                        phase: state.canCopy ? .result : state.isRecording ? .live : .holding,
                        animated: !reduceMotion,
                        rowsChanged: { rowsChanged($0, session) }
                    )
                    .id(session)
                    .frame(width: frame.size.width / scale, height: TranscriptStripView.stripHeight)
                    .accessibilityLabel(state.text)
                    .scaleEffect(scale, anchor: .topLeading)
                }
                .padding(.horizontal, 14 * scale)
                .offset(y: 32 * scale)
                .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topTrailing) {
            if state.hasFooter {
                GeometryReader { frame in
                    // Reveal the caption only once a whole line fits inside
                    // the growing glass. Insertion never waits for this.
                    let top = 37 + CGFloat(max(1, state.rows)) * TranscriptStripView.rowHeight
                    let available = frame.size.height / scale - top
                    footer
                        .padding(.horizontal, 12 * scale)
                        .offset(y: top * scale)
                        .opacity(min(1, max(0, Double(available - 24) / 6)))
                }
            }
        }
        .foregroundStyle(Color.white)
        .background(ZegSurface(scale: scale))
        .padding(2 * scale)
        .coordinateSpace(name: "preview")
        .onPreferenceChange(PreviewButtons.self, perform: buttonsChanged)
    }

    private var footer: some View {
        HStack(spacing: 5 * scale) {
            if state.canCopy {
                if !state.status.isEmpty, state.copySucceeded != true {
                    Image(systemName: "exclamationmark.circle")
                        .foregroundStyle(Color.zegRecording)
                        .accessibilityLabel(state.statusDescription ?? state.status)
                        .help(state.statusDescription ?? state.status)
                    if state.hasFooter { status.help(state.statusDescription ?? state.status) }
                }
                Spacer(minLength: 0)
                ResultRing(scale: scale, timer: state.countdown, reduceMotion: reduceMotion)
                continueButton.previewButton()
                copyButton.previewButton()
            } else {
                if state.hasFooter { Spacer(minLength: 0) }
                if state.isWorking && !reduceMotion {
                    PulsingStatus(text: state.status)
                        .id(state.status)
                        .accessibilityLabel(state.statusDescription ?? state.status)
                } else {
                    status
                }
                if !state.hasFooter { Spacer(minLength: 0) }
            }
        }
        .font(.system(size: 10.5 * scale, weight: .medium))
        .frame(height: 24 * scale)
    }

    private var status: some View {
        Text(state.status)
            .foregroundStyle(.white.opacity(0.9))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .layoutPriority(1)
            .accessibilityLabel(state.statusDescription ?? state.status)
    }

    private var continueButton: some View {
        let unavailable = state.smartResult != nil && !state.showsWords
        return Button(action: resume) {
            HStack(spacing: 4 * scale) {
                Image(systemName: "waveform.badge.plus")
                Text("Continue dictation")
            }
            .font(.system(size: 10.5 * scale, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(Color.zegRecording)
            .frame(width: 125 * scale, height: 24 * scale)
            .background(Color.zegRecording.opacity(hoveringContinue ? 0.26 : 0.13), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.zegRecording.opacity(0.44), lineWidth: 0.7 * scale))
            .clipShape(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(unavailable)
        .onHover { hoveringContinue = $0 }
        .accessibilityLabel("Continue dictation")
        .help(unavailable ? "Turn on live words to continue in Smart Mode." :
              state.smartResult != nil ? "Keep talking. Smart Mode will rewrite the full original dictation." :
              "Keep talking and add to this note.")
    }

    private var copyButton: some View {
        Button(action: { copy(false) }) {
            HStack(spacing: 4 * scale) {
                Image(systemName: state.copySucceeded == true ? "checkmark" : "doc.on.doc")
                Text(state.copySucceeded == true ? "Copied" :
                        state.copySucceeded == false ? "Retry" : "Copy")
            }
            .font(.system(size: 10.5 * scale, weight: .semibold))
            .frame(width: 64 * scale, height: 24 * scale)
            .background(.white.opacity(hoveringCopy ? 0.24 : 0.13), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.30), lineWidth: 0.7 * scale))
            .clipShape(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hoveringCopy = $0 }
        .accessibilityLabel(state.copySucceeded == true ? "Copied" : "Copy")
        .help(state.hasOriginal ? "Copy the rewrite. Right-click for the original." : "Copy the full text, including line breaks")
        .contextMenu {
            if state.hasOriginal {
                Button("Copy original") { copy(true) }
            }
        }
    }
}

/// Keep level changes local to this view. The transcript never participates
/// in meter redraws, and removing the meter cancels sampling immediately.
private struct InputTrace: View {
    let scale: CGFloat
    let readLevel: @MainActor () async -> Float?
    let reduceMotion: Bool
    let recording: Bool
    @State private var levels = [CGFloat](repeating: 0, count: 81)
    @State private var updatedAt = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || !recording)) { timeline in
            Canvas { context, size in
                let t = min(1, max(0, timeline.date.timeIntervalSince(updatedAt) / 0.05))
                let step = size.width / CGFloat(levels.count - 1)
                let width = min(1.7 * scale, step * 0.62)
                for (i, level) in levels.enumerated() {
                    let x = step * (CGFloat(i) + 0.5 - (reduceMotion ? 1 : t))
                    let height = max(width, size.height * level)
                    let rect = CGRect(x: x - width / 2, y: (size.height - height) / 2, width: width, height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: width / 2),
                                 with: .color(Color.zegRecording.opacity(0.30 + level * 0.63)))
                }
            }
        }
        .clipped()
        .accessibilityHidden(true)
        .task(id: recording) {
            guard recording else { return }
            levels = [CGFloat](repeating: 0, count: levels.count)
            var quietTicks = 0
            var peak: Float = 0.035
            while !Task.isCancelled {
                let rms = await readLevel()
                guard !Task.isCancelled else { break }
                quietTicks = rms == nil ? quietTicks + 1 : 0
                // Some Bluetooth inputs deliver buffers in bursts. Smooth a
                // single missed tick, then decay to silence if input stops.
                let last = levels.last ?? 0
                let amplitude = max(0, (rms ?? 0) - 0.0015)
                // Headsets and built-in mics have very different gains.
                // Track a slowly decaying peak without amplifying silence.
                peak = max(0.035, peak * 0.988, amplitude)
                let normalized = CGFloat(amplitude / peak)
                let level = max(normalized, last * (quietTicks == 1 ? 0.80 : 0.34))
                levels.removeFirst()
                levels.append(level)
                updatedAt = Date()
                do { try await Task.sleep(for: .milliseconds(50)) } catch { break }
            }
        }
    }
}

private struct PulsingStatus: View {
    let text: String
    @State private var dimmed = false

    var body: some View {
        Text(text)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .foregroundStyle(.white.opacity(dimmed ? 0.48 : 0.78))
            .animation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true), value: dimmed)
            .onAppear { dimmed = true }
    }
}

struct ResultRing: View {
    var scale: CGFloat = 1
    let timer: ResultCountdown?
    let reduceMotion: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 1 : 1 / 30, paused: timer == nil)) { _ in
            let remaining = timer.map { max(0, ContinuousClock.now.duration(to: $0.fadeStarts) / .seconds(1)) }
            let seconds = Int(ceil(remaining ?? 0))
            let fill = remaining.map { $0 > 0 && !reduceMotion ? Double(seconds) - $0 : 1 } ?? 1
            ZStack {
                Circle().stroke(.white.opacity(0.18), lineWidth: 1.4 * scale)
                Circle().trim(from: 0, to: fill)
                    .stroke(Color.zegRecording, style: StrokeStyle(lineWidth: 1.4 * scale, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if timer == nil {
                    Image(systemName: "pause.fill").font(.system(size: 7 * scale))
                } else {
                    Text(String(seconds))
                        .font(.system(size: 9 * scale, weight: .semibold).monospacedDigit())
                }
            }
            .foregroundStyle(.white.opacity(0.82))
            .frame(width: 19 * scale, height: 19 * scale)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(timer == nil ? "Held open" : seconds == 0 ? "Fading" : "\(seconds) seconds until fade")
        }
    }
}
