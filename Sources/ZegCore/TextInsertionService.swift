import AppKit
import ApplicationServices
import Foundation

protocol TextInsertionBackend: AnyObject, Sendable {
    var isAccessibilityTrusted: Bool { get }
    func replaceSelectedText(_ text: String) -> AccessibilityInsertionOutcome
    func postUnicodeText(_ text: String) throws -> Bool
    @MainActor func copyToClipboard(_ text: String) -> Bool
    @MainActor func pasteWithSafeClipboardRestore(_ text: String) async throws -> Bool
}

enum AccessibilityInsertionOutcome: Equatable, Sendable {
    case inserted
    case unavailable
    case ambiguous
}

public enum MultilineDestinationDisposition: Equatable, Sendable {
    case automaticInsertionAllowed
    case blockedTerminal
}

@MainActor
public protocol MultilineDestinationSafety: Sendable {
    var focusedProcessIdentifier: pid_t? { get }
    func dispositionForFocusedDestination() -> MultilineDestinationDisposition
}

public extension MultilineDestinationSafety {
    var focusedProcessIdentifier: pid_t? { nil }
}

@MainActor
private struct FixedTerminalDestinationSafety: MultilineDestinationSafety {
    static let blockedBundleIdentifiers: Set<String> = [
        "co.zeit.hyper",
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "dev.warp.Warp-Stable",
        "net.kovidgoyal.kitty",
        "org.alacritty",
    ]

    var focusedProcessIdentifier: pid_t? {
        NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    func dispositionForFocusedDestination() -> MultilineDestinationDisposition {
        guard let identifier = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else {
            return .automaticInsertionAllowed
        }
        return Self.blockedBundleIdentifiers.contains(identifier)
            ? .blockedTerminal
            : .automaticInsertionAllowed
    }
}

@MainActor
public final class TextInsertionService: TextInserting {
    private let backend: any TextInsertionBackend
    private let destinationSafety: any MultilineDestinationSafety
    private enum Target {
        case current
        case recording(NSRunningApplication?, BrowserDestination?)
    }

    private let target: Target
    private let recordingFocus: Task<BrowserDestination.Field?, Never>?
    private var appendPoint: Task<BrowserDestination.Field.AppendPoint?, Never>?
    public var smartDestination: SmartDestination {
        if case .recording(let app, _) = target, let id = app?.bundleIdentifier,
           FixedTerminalDestinationSafety.blockedBundleIdentifiers.contains(id) { return .terminal }
        if case .recording(_, .some) = target { return .browser }
        return .editor
    }
    private let logger = PrivacySafeLogger(category: "TextInsertion")
    private let signposter = PrivacySafeSignposter(category: "TextInsertion")

    public convenience init() {
        self.init(
            backend: MacTextInsertionBackend(),
            destinationSafety: FixedTerminalDestinationSafety()
        )
    }

    init(
        backend: any TextInsertionBackend,
        destinationSafety: any MultilineDestinationSafety,
        capture: Bool = false
    ) {
        self.backend = backend
        self.destinationSafety = destinationSafety
        if capture {
            let app = NSWorkspace.shared.frontmostApplication
            let browser = BrowserDestination(app)
            target = .recording(app, browser)
            if let app, browser == nil {
                let pid = app.processIdentifier
                recordingFocus = Task.detached { BrowserDestination.Field.focusedField(pid: pid) }
            } else { recordingFocus = nil }
        } else {
            target = .current
            recordingFocus = nil
        }
    }

    public func capturingDestination() -> any TextInserting {
        guard backend is MacTextInsertionBackend else { return self }
        return TextInsertionService(backend: backend, destinationSafety: destinationSafety, capture: true)
    }

    public func destinationForContinuation() -> (any TextInserting)? {
        guard case .recording(let app?, let browser) = target, !app.isTerminated,
              app.processIdentifier != getpid() else { return nil }
        // This instance belongs to one recording. Pin the caret off the
        // critical path, after the receiving app has processed its events.
        appendPoint = Task.detached { [recordingFocus] in
            if let browser {
                guard let (field, position) = try? await browser.validatedField() else { return nil }
                return .init(field: field, position: position)
            }
            try? await Task.sleep(for: .milliseconds(50))
            guard let field = await recordingFocus?.value, field.isCurrent() else { return nil }
            return .init(field: field, position: field.position)
        }
        return self
    }

    private func append(_ transcript: InsertableTranscript, paste: Bool) async throws -> TextInsertionMethod {
        guard case .recording(let app?, let browser) = target, let point = await appendPoint?.value,
              !app.isTerminated, destinationSafety.focusedProcessIdentifier == app.processIdentifier,
              let mac = backend as? MacTextInsertionBackend else { throw TextInsertionError.destinationChanged }
        try Task.checkCancellation()
        let pid = app.processIdentifier
        if smartDestination == .editor {
            try await Task.detached(priority: .userInitiated) {
                try point.appendInEditor(transcript.text)
            }.value
            return .accessibility
        }
        let text: String
        if paste {
            text = Self.removingTrailingLineSeparators(transcript.text)
            guard !text.isEmpty, text.unicodeScalars.allSatisfy({
                $0.properties.generalCategory != .control || $0 == "\n" || $0 == "\r" || $0 == "\t"
            }) else { throw TextInsertionError.insertionFailed }
            guard try await mac.pasteWithSafeClipboardRestore(text, browser: browser,
                terminal: browser == nil ? (app, point.field) : nil, appendPoint: point)
            else { throw TextInsertionError.insertionFailed }
        } else {
            // A suffix includes its leading space. Preserve it when terminal
            // paragraph conversion removes line breaks.
            let line = try singleLinePayload(for: transcript, terminal: browser == nil)
            text = line == transcript.text || line.first?.isWhitespace == true ? line : " " + line
            try await Task.detached(priority: .userInitiated) {
                try mac.postUnicodeText(text, to: pid, checking: point.isCurrent)
            }.value
        }
        if browser != nil {
            try await point.field.checkEdit(from: point.position, units: text.utf16.count, pasted: paste)
        }
        return paste ? .clipboard : .unicodeEvents
    }

    public func insert(
        _ transcript: InsertableTranscript,
        clipboardFallbackEnabled: Bool
    ) async throws -> TextInsertionMethod {
        guard !transcript.text.isEmpty else { throw TextInsertionError.insertionFailed }
        if appendPoint != nil {
            let paste = smartDestination == .browser && clipboardFallbackEnabled && Self.containsLineSeparator(transcript.text)
            return try await append(transcript, paste: paste)
        }
        // Only a manual retry may choose a new destination. A missing or
        // terminated application at recording time must never become one.
        let destination: pid_t?
        let browser: BrowserDestination?
        switch target {
        case .current:
            destination = destinationSafety.focusedProcessIdentifier
            browser = backend is MacTextInsertionBackend
                ? BrowserDestination(NSWorkspace.shared.frontmostApplication) : nil
        case let .recording(app, field):
            guard let app, !app.isTerminated else {
                logger.info(.insertionDestinationChanged)
                throw TextInsertionError.destinationChanged
            }
            destination = app.processIdentifier
            browser = field
        }
        if let browser, let mac = backend as? MacTextInsertionBackend {
            let paste = clipboardFallbackEnabled && Self.containsLineSeparator(transcript.text)
            return try await insertInBrowser(transcript, browser: browser, mac: mac, paste: paste)
        }
        let text: String
        if destinationSafety.dispositionForFocusedDestination() == .blockedTerminal {
            text = try singleLinePayload(for: transcript, terminal: true)
            if let pid = destination, let mac = backend as? MacTextInsertionBackend,
               NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.Terminal" {
                return try await insertInAppleTerminal(text, pid: pid, mac: mac)
            }
        } else {
            text = transcript.text
        }
        let multiline = Self.containsLineSeparator(text)
        // Never send the fallback keystrokes to a different application if
        // focus moved during a slow Accessibility query.
        func checkDestination() throws {
            guard destination == destinationSafety.focusedProcessIdentifier else {
                logger.info(.insertionDestinationChanged)
                throw TextInsertionError.destinationChanged
            }
        }

        let backend = backend
        let isAccessibilityTrusted = await Task.detached(priority: .userInitiated) {
            backend.isAccessibilityTrusted
        }.value
        if isAccessibilityTrusted {
            try checkDestination()
            let outcome = await Task.detached(priority: .userInitiated) {
                backend.replaceSelectedText(text)
            }.value
            switch outcome {
            case .inserted:
                logger.info(.textInsertionCompleted)
                return .accessibility
            case .ambiguous:
                logger.info(.accessibilityInsertionUncertain)
                throw TextInsertionError.insertionUncertain
            case .unavailable:
                logger.info(.accessibilityInsertionUnavailable)
            }
        } else if !multiline {
            throw TextInsertionError.accessibilityPermissionRequired
        }

        if !multiline {
            try checkDestination()
            logger.info(.unicodeInsertionStarted)
            let unicodeInterval = signposter.begin(.unicodeInsertionStarted)
            defer { signposter.end(.unicodeInsertionDispatched, unicodeInterval) }
            let posted = try await Task.detached(priority: .userInitiated) {
                try backend.postUnicodeText(text)
            }.value
            if posted {
                // CGEvent posting confirms dispatch only. macOS provides no target
                // application acknowledgement for this fallback.
                logger.info(.unicodeInsertionDispatched)
                logger.info(.textInsertionCompleted)
                return .unicodeEvents
            }
        }

        guard clipboardFallbackEnabled else {
            throw multiline
                ? TextInsertionError.multilineClipboardFallbackDisabled
                : TextInsertionError.clipboardFallbackDisabled
        }
        try checkDestination()
        logger.info(.clipboardInsertionStarted)
        let clipboardInterval = signposter.begin(.clipboardInsertionStarted)
        defer { signposter.end(.clipboardInsertionCompleted, clipboardInterval) }
        guard try await backend.pasteWithSafeClipboardRestore(text) else {
            throw TextInsertionError.insertionFailed
        }
        logger.info(.clipboardInsertionCompleted)
        logger.info(.textInsertionCompleted)
        return .clipboard
    }

    // Terminal presents its scrollback as a read-only text area. One
    // process-directed event avoids sending a paragraph as many separate
    // keystrokes, potentially to different panes. Only an explicit retry
    // can capture a new destination. Never read or replace the scrollback.
    private func insertInAppleTerminal(
        _ text: String, pid: pid_t, mac: MacTextInsertionBackend
    ) async throws -> TextInsertionMethod {
        let captured: Task<BrowserDestination.Field?, Never>
        switch target {
        case .current:
            captured = Task.detached(priority: .userInitiated) { BrowserDestination.Field.focusedField(pid: pid) }
        case .recording:
            guard let recordingFocus else { throw TextInsertionError.destinationChanged }
            captured = recordingFocus
        }
        do {
            guard let field = await captured.value else {
                let trusted = await Task.detached { mac.isAccessibilityTrusted }.value
                throw trusted ? TextInsertionError.destinationChanged : TextInsertionError.accessibilityPermissionRequired
            }
            try Task.checkCancellation()
            guard destinationSafety.focusedProcessIdentifier == pid else { throw TextInsertionError.destinationChanged }
            logger.info(.unicodeInsertionStarted)
            let interval = signposter.begin(.unicodeInsertionStarted)
            defer { signposter.end(.unicodeInsertionDispatched, interval) }
            let delivery = Task.detached(priority: .userInitiated) {
                try mac.postUnicodeText(text, to: pid, checking: field.isCurrent)
            }
            try await withTaskCancellationHandler {
                try await delivery.value
            } onCancel: { delivery.cancel() }
            // No receiver acknowledgement. Never automatically retry this edit.
            logger.info(.unicodeInsertionDispatched)
            logger.info(.textInsertionCompleted)
            return .unicodeEvents
        } catch TextInsertionError.destinationChanged {
            logger.info(.insertionDestinationChanged)
            throw TextInsertionError.destinationChanged
        }
    }

    private func insertInBrowser(
        _ transcript: InsertableTranscript,
        browser: BrowserDestination,
        mac: MacTextInsertionBackend,
        paste: Bool,
        confirmedPayload: String? = nil
    ) async throws -> TextInsertionMethod {
        do {
            let (field, position) = try await browser.validatedField()
            try Task.checkCancellation()
            guard destinationSafety.focusedProcessIdentifier == browser.pid else {
                throw TextInsertionError.destinationChanged
            }
            let payload: String
            if paste {
                payload = confirmedPayload ?? transcript.text
                logger.info(.clipboardInsertionStarted)
                guard try await mac.pasteWithSafeClipboardRestore(payload, browser: browser) else {
                    throw TextInsertionError.insertionFailed
                }
                logger.info(.clipboardInsertionCompleted)
            } else {
                payload = try singleLinePayload(for: transcript, terminal: false)
                logger.info(.unicodeInsertionStarted)
                try await Task.detached(priority: .userInitiated) {
                    try mac.postUnicodeText(payload, to: browser.pid, checking: field.isCurrent)
                }.value
                logger.info(.unicodeInsertionDispatched)
            }
            try await field.checkEdit(from: position, units: payload.utf16.count, pasted: paste)
            logger.info(.browserEditObserved)
            logger.info(.textInsertionCompleted)
            return paste ? .clipboard : .unicodeEvents
        } catch TextInsertionError.destinationChanged {
            logger.info(.insertionDestinationChanged)
            throw TextInsertionError.destinationChanged
        } catch TextInsertionError.insertionUncertain {
            logger.info(.browserEditUncertain)
            throw TextInsertionError.insertionUncertain
        }
    }

    // Shells and web editors can treat keyboard line breaks as Submit.
    // Only reshape ordinary prose, and only for this write. Copy keeps the original.
    func singleLinePayload(for transcript: InsertableTranscript, terminal: Bool) throws -> String {
        let text = transcript.text
        let controls = text.unicodeScalars.filter { $0.properties.generalCategory == .control }
        guard controls.allSatisfy(\.properties.isWhitespace) else {
            throw TextInsertionError.insertionFailed
        }
        guard !controls.isEmpty || Self.containsLineSeparator(text) else { return text }
        guard transcript.format == .proseGeneral else {
            logger.info(.multilineInsertionBlocked)
            throw terminal ? TextInsertionError.blockedMultilineDestination
                : TextInsertionError.multilineClipboardFallbackDisabled
        }
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !line.isEmpty else { throw TextInsertionError.insertionFailed }
        logger.info(terminal ? .terminalProseJoined : .browserProseJoined)
        return line
    }

    public func copyToClipboard(_ transcript: InsertableTranscript) throws {
        guard !transcript.text.isEmpty,
              backend.copyToClipboard(transcript.text) else {
            throw TextInsertionError.clipboardWriteFailed
        }
    }

    public func insertConfirmedMultiline(
        _ transcript: InsertableTranscript
    ) async throws -> TextInsertionMethod {
        guard Self.containsLineSeparator(transcript.text) else {
            throw TextInsertionError.insertionFailed
        }
        if appendPoint != nil { return try await append(transcript, paste: true) }
        logger.info(.multilineRecoveryOverride)
        let payload = Self.removingTrailingLineSeparators(transcript.text)
        guard !payload.isEmpty, payload.unicodeScalars.allSatisfy({
            $0.properties.generalCategory != .control || $0 == "\n" || $0 == "\r" || $0 == "\t"
        }) else { throw TextInsertionError.insertionFailed }
        // Smart insertion retains the recording target, unlike a later manual
        // recovery action. Recheck that exact window and field after rewriting.
        if case .recording(let app, let browser) = target {
            guard let app, !app.isTerminated,
                  destinationSafety.focusedProcessIdentifier == app.processIdentifier,
                  let mac = backend as? MacTextInsertionBackend else {
                throw TextInsertionError.destinationChanged
            }
            if let browser {
                return try await insertInBrowser(transcript, browser: browser, mac: mac,
                                                 paste: true, confirmedPayload: payload)
            }
            guard smartDestination == .terminal, let field = await recordingFocus?.value, !app.isTerminated else {
                throw TextInsertionError.destinationChanged
            }
            try Task.checkCancellation()
            guard try await mac.pasteWithSafeClipboardRestore(payload, browser: nil, terminal: (app, field))
            else { throw TextInsertionError.insertionFailed }
            return .clipboard
        }
        if let mac = backend as? MacTextInsertionBackend,
           let browser = BrowserDestination(NSWorkspace.shared.frontmostApplication) {
            return try await insertInBrowser(transcript, browser: browser, mac: mac,
                                             paste: true, confirmedPayload: payload)
        }
        logger.info(.clipboardInsertionStarted)
        let interval = signposter.begin(.clipboardInsertionStarted)
        defer { signposter.end(.clipboardInsertionCompleted, interval) }
        guard try await backend.pasteWithSafeClipboardRestore(payload) else {
            throw TextInsertionError.insertionFailed
        }
        logger.info(.clipboardInsertionCompleted)
        logger.info(.textInsertionCompleted)
        return .clipboard
    }

    static func containsLineSeparator(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            scalar == "\n" || scalar == "\r" || scalar.value == 0x85
                || scalar.value == 0x2028 || scalar.value == 0x2029
        }
    }

    static func removingTrailingLineSeparators(_ text: String) -> String {
        let scalars = text.unicodeScalars
        var end = scalars.endIndex
        while end > scalars.startIndex {
            let previous = scalars.index(before: end)
            let scalar = scalars[previous]
            guard scalar == "\n" || scalar == "\r" || scalar.value == 0x85
                    || scalar.value == 0x2028 || scalar.value == 0x2029 else {
                break
            }
            end = previous
        }
        return String(scalars[..<end])
    }
}

enum DiagnosticInsertionMode: Equatable, Sendable {
    case accessibilityFirst
    case unicodeFirst
}

struct AccessibilityMessaging: @unchecked Sendable {
    let setMessagingTimeout: (AXUIElement, Float) -> AXError
    let copyFocusedElement: (AXUIElement) -> (AXError, AXUIElement?)
    let isSelectedTextSettable: (AXUIElement) -> (AXError, Bool)
    let setSelectedText: (AXUIElement, String) -> AXError

    static let live = AccessibilityMessaging(
        setMessagingTimeout: { element, timeout in
            AXUIElementSetMessagingTimeout(element, timeout)
        },
        copyFocusedElement: { systemWideElement in
            var focusedValue: AnyObject?
            let status = AXUIElementCopyAttributeValue(
                systemWideElement,
                kAXFocusedUIElementAttribute as CFString,
                &focusedValue
            )
            guard status == .success,
                  let focusedValue,
                  CFGetTypeID(focusedValue) == AXUIElementGetTypeID() else {
                return (status, nil)
            }
            return (status, (focusedValue as! AXUIElement))
        },
        isSelectedTextSettable: { focusedElement in
            var isSettable = DarwinBoolean(false)
            let status = AXUIElementIsAttributeSettable(
                focusedElement,
                kAXSelectedTextAttribute as CFString,
                &isSettable
            )
            return (status, isSettable.boolValue)
        },
        setSelectedText: { focusedElement, text in
            AXUIElementSetAttributeValue(
                focusedElement,
                kAXSelectedTextAttribute as CFString,
                text as CFTypeRef
            )
        }
    )
}

final class MacTextInsertionBackend: TextInsertionBackend, @unchecked Sendable {
    private static let unicodeChunkSize = 32
    private static let clipboardRestoreDelay: Duration = .milliseconds(120)
    static let accessibilityQueryTimeout: Float = 0.35
    static let accessibilitySetTimeout: Float = 0.60

    private let messaging: AccessibilityMessaging
    private let insertionMode: DiagnosticInsertionMode
    private let logger = PrivacySafeLogger(category: "TextInsertion")
    private let signposter = PrivacySafeSignposter(category: "TextInsertion")

    init(
        messaging: AccessibilityMessaging = .live,
        mode: DiagnosticInsertionMode? = nil
    ) {
        self.messaging = messaging
        if let mode {
            insertionMode = mode
        } else if UserDefaults.standard.string(
            forKey: "Zeg.diagnostics.insertionMode"
        ) == "unicode-first" {
            insertionMode = .unicodeFirst
        } else {
            insertionMode = .accessibilityFirst
        }
    }

    var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    func replaceSelectedText(_ text: String) -> AccessibilityInsertionOutcome {
        guard insertionMode == .accessibilityFirst else { return .unavailable }

        let systemWideElement = AXUIElementCreateSystemWide()
        guard messaging.setMessagingTimeout(
            systemWideElement,
            Self.accessibilityQueryTimeout
        ) == .success else {
            return .unavailable
        }
        defer { _ = messaging.setMessagingTimeout(systemWideElement, 0) }

        logger.info(.accessibilityFocusQueryStarted)
        let focusInterval = signposter.begin(.accessibilityFocusQueryStarted)
        let (focusStatus, focusedElement) = messaging.copyFocusedElement(systemWideElement)
        signposter.end(.accessibilityFocusQueryCompleted, focusInterval)
        logger.info(.accessibilityFocusQueryCompleted)
        guard focusStatus == .success, let focusedElement else {
            return .unavailable
        }

        let mutateFocusedElement = { [self] in
            replaceSelectedText(text, in: focusedElement)
        }
        if Self.processIdentifier(of: focusedElement) == getpid(),
           !Thread.isMainThread {
            // AX normally crosses into another process and must stay off main.
            // The setup test field belongs to Zeg, though, so AppKit
            // services the AX mutation in-process and requires the main queue.
            return DispatchQueue.main.sync(execute: mutateFocusedElement)
        }
        return mutateFocusedElement()
    }

    private func replaceSelectedText(
        _ text: String,
        in focusedElement: AXUIElement
    ) -> AccessibilityInsertionOutcome {

        guard messaging.setMessagingTimeout(
            focusedElement,
            Self.accessibilityQueryTimeout
        ) == .success else {
            return .unavailable
        }

        logger.info(.accessibilitySettableQueryStarted)
        let settableInterval = signposter.begin(.accessibilitySettableQueryStarted)
        let (settableStatus, isSettable) = messaging.isSelectedTextSettable(focusedElement)
        signposter.end(.accessibilitySettableQueryCompleted, settableInterval)
        logger.info(.accessibilitySettableQueryCompleted)
        guard settableStatus == .success, isSettable else {
            return .unavailable
        }

        guard messaging.setMessagingTimeout(
            focusedElement,
            Self.accessibilitySetTimeout
        ) == .success else {
            return .unavailable
        }

        logger.info(.accessibilitySetValueStarted)
        let setValueInterval = signposter.begin(.accessibilitySetValueStarted)
        let setValueStatus = messaging.setSelectedText(focusedElement, text)
        signposter.end(.accessibilitySetValueCompleted, setValueInterval)
        logger.info(.accessibilitySetValueCompleted)

        let outcome = Self.classifySetOutcome(setValueStatus)
        switch outcome {
        case .inserted:
            break
        case .ambiguous:
            logger.info(.accessibilitySetValueTimedOut)
        case .unavailable:
            logger.info(.accessibilitySetValueRefused)
        }
        return outcome
    }

    private static func processIdentifier(of element: AXUIElement) -> pid_t? {
        var processIdentifier: pid_t = 0
        guard AXUIElementGetPid(element, &processIdentifier) == .success else {
            return nil
        }
        return processIdentifier
    }

    static func classifySetOutcome(_ status: AXError) -> AccessibilityInsertionOutcome {
        switch status {
        case .success:
            .inserted
        case .cannotComplete:
            .ambiguous
        default:
            .unavailable
        }
    }

    func postUnicodeText(_ text: String) throws -> Bool {
        do {
            try postUnicodeText(text, to: nil, checking: { true })
            return true
        } catch TextInsertionError.unicodeEventCreationFailed {
            // A clipboard fallback is safe only if no events were posted.
            return false
        }
    }

    func postUnicodeText(_ text: String, to pid: pid_t?, checking isCurrent: () -> Bool) throws {
        guard let source = CGEventSource(stateID: pid == nil ? .combinedSessionState : .privateState) else {
            throw TextInsertionError.unicodeEventCreationFailed
        }
        // A web page can move focus in its first input handler. Apple
        // Terminal can redirect later frames to a different pane. Give
        // these verified targets one edit, scoped to the original process.
        guard pid == nil || text.utf16.count <= Int(UInt16.max) else {
            throw TextInsertionError.unicodeEventCreationFailed
        }
        let chunks = pid == nil ? Self.unicodeChunks(text, maximumUTF16Units: Self.unicodeChunkSize) : [text]
        for (index, chunk) in chunks.enumerated() {
            let utf16 = Array(chunk.utf16)
            guard !utf16.isEmpty,
                  let keyDown = CGEvent(
                      keyboardEventSource: source,
                      virtualKey: 0,
                      keyDown: true
                  ),
                  let keyUp = CGEvent(
                      keyboardEventSource: source,
                      virtualKey: 0,
                      keyDown: false
                  ) else {
                throw index == 0 ? TextInsertionError.unicodeEventCreationFailed : TextInsertionError.insertionUncertain
            }

            utf16.withUnsafeBufferPointer { characters in
                guard let baseAddress = characters.baseAddress else { return }
                keyDown.keyboardSetUnicodeString(
                    stringLength: characters.count,
                    unicodeString: baseAddress
                )
                keyUp.keyboardSetUnicodeString(
                    stringLength: characters.count,
                    unicodeString: baseAddress
                )
            }
            keyDown.flags = []
            keyUp.flags = []
            if let pid {
                // Quartz can silently reject an oversized Unicode payload.
                // Fail before dispatch so the full result stays recoverable.
                var encoded = 0
                keyDown.keyboardGetUnicodeString(maxStringLength: 0, actualStringLength: &encoded, unicodeString: nil)
                guard encoded == utf16.count else { throw TextInsertionError.unicodeEventCreationFailed }
                guard isCurrent() else { throw TextInsertionError.destinationChanged }
                try Task.checkCancellation()
                keyDown.postToPid(pid)
                keyUp.postToPid(pid)
            } else {
                keyDown.post(tap: .cghidEventTap)
                keyUp.post(tap: .cghidEventTap)
            }
        }
    }

    @MainActor
    func copyToClipboard(_ text: String) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    @MainActor
    func pasteWithSafeClipboardRestore(_ text: String) async throws -> Bool {
        try await pasteWithSafeClipboardRestore(text, browser: nil)
    }

    @MainActor
    func pasteWithSafeClipboardRestore(
        _ text: String, browser: BrowserDestination?,
        terminal: (app: NSRunningApplication, field: BrowserDestination.Field)? = nil,
        appendPoint: BrowserDestination.Field.AppendPoint? = nil
    ) async throws -> Bool {
        let pasteboard = NSPasteboard.general
        let previousCount = pasteboard.changeCount
        let snapshot = try PasteboardSnapshot(pasteboard: pasteboard)
        if let browser {
            _ = try await browser.validatedField()
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == browser.pid else {
                throw TextInsertionError.destinationChanged
            }
        }
        // A clipboard provider can take time to materialize the snapshot.
        // Revalidate the exact terminal pane after that work, before writing.
        if let (app, field) = terminal {
            guard await Task.detached(priority: .userInitiated, operation: { field.isCurrent() }).value,
                  !app.isTerminated, NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
            else { throw TextInsertionError.destinationChanged }
        }
        if let appendPoint, !(await Task.detached(priority: .userInitiated) { appendPoint.isCurrent() }.value) {
            throw TextInsertionError.destinationChanged
        }
        try Task.checkCancellation()
        guard pasteboard.changeCount == previousCount else { throw TextInsertionError.clipboardSnapshotFailed }

        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            _ = snapshot.restore(to: pasteboard)
            throw TextInsertionError.clipboardWriteFailed
        }
        let ownedChangeCount = pasteboard.changeCount

        guard Self.postCommandV(to: browser?.pid ?? terminal?.app.processIdentifier) else {
            if pasteboard.changeCount == ownedChangeCount {
                _ = snapshot.restore(to: pasteboard)
            }
            throw TextInsertionError.pasteEventCreationFailed
        }

        try? await Task.sleep(for: Self.clipboardRestoreDelay)
        // Another app or the user changed the clipboard after our write. Their
        // newer content wins; restoring here would destroy it.
        guard pasteboard.changeCount == ownedChangeCount else { return true }
        guard snapshot.restore(to: pasteboard) else {
            // Command-V was already dispatched. A failed restoration must
            // never turn that into an automatic resend on Continue.
            throw TextInsertionError.insertionUncertain
        }
        return true
    }

    static func unicodeChunks(
        _ text: String,
        maximumUTF16Units: Int
    ) -> [String] {
        guard maximumUTF16Units > 0, !text.isEmpty else { return [] }
        var chunks: [String] = []
        var current = ""
        var currentCount = 0

        for character in text {
            let characterText = String(character)
            let count = characterText.utf16.count
            if currentCount > 0, currentCount + count > maximumUTF16Units {
                chunks.append(current)
                current = ""
                currentCount = 0
            }
            current.append(character)
            currentCount += count
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }

    private static func postCommandV(to pid: pid_t?) -> Bool {
        guard let source = CGEventSource(stateID: .combinedSessionState),
              let keyDown = CGEvent(
                  keyboardEventSource: source,
                  virtualKey: 9,
                  keyDown: true
              ),
              let keyUp = CGEvent(
                  keyboardEventSource: source,
                  virtualKey: 9,
                  keyDown: false
              ) else { return false }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        if let pid {
            keyDown.postToPid(pid)
            keyUp.postToPid(pid)
        } else {
            keyDown.post(tap: .cghidEventTap)
            keyUp.post(tap: .cghidEventTap)
        }
        return true
    }
}

struct PasteboardSnapshot {
    typealias Item = [(type: NSPasteboard.PasteboardType, data: Data)]
    let items: [Item]

    @MainActor
    init(pasteboard: NSPasteboard) throws {
        try self.init(items: pasteboard.pasteboardItems ?? [])
    }

    init(items pasteboardItems: [NSPasteboardItem]) throws {
        items = try pasteboardItems.map { pasteboardItem in
            try pasteboardItem.types.map { type in
                guard let data = pasteboardItem.data(forType: type) else {
                    throw TextInsertionError.clipboardSnapshotFailed
                }
                return (type, data)
            }
        }
    }

    @MainActor
    @discardableResult
    func restore(to pasteboard: NSPasteboard) -> Bool {
        pasteboard.clearContents()
        guard !items.isEmpty else { return true }

        return pasteboard.writeObjects(makePasteboardItems())
    }

    func makePasteboardItems() -> [NSPasteboardItem] {
        items.map { snapshotItem in
            let pasteboardItem = NSPasteboardItem()
            for entry in snapshotItem {
                pasteboardItem.setData(entry.data, forType: entry.type)
            }
            return pasteboardItem
        }
    }
}
