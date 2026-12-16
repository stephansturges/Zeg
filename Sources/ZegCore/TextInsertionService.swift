import AppKit
import ApplicationServices
import Foundation

protocol TextInsertionBackend: AnyObject, Sendable {
    var isAccessibilityTrusted: Bool { get }
    func replaceSelectedText(_ text: String) -> AccessibilityInsertionOutcome
    func postUnicodeText(_ text: String) -> Bool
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
    private static let blockedBundleIdentifiers: Set<String> = [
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
        destinationSafety: any MultilineDestinationSafety
    ) {
        self.backend = backend
        self.destinationSafety = destinationSafety
    }

    public func insert(
        _ transcript: InsertableTranscript,
        clipboardFallbackEnabled: Bool
    ) async throws -> TextInsertionMethod {
        guard !transcript.text.isEmpty else { throw TextInsertionError.insertionFailed }
        let destination = destinationSafety.focusedProcessIdentifier
        let text: String
        if destinationSafety.dispositionForFocusedDestination() == .blockedTerminal {
            text = try terminalPayload(for: transcript)
        } else {
            text = transcript.text
        }
        let multiline = Self.containsLineSeparator(text)
        // Never send the fallback keystrokes to a different application if
        // focus moved during a slow Accessibility query.
        func checkDestination() throws {
            guard destination == destinationSafety.focusedProcessIdentifier else {
                logger.info(.insertionDestinationChanged)
                throw TextInsertionError.insertionFailed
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
            let posted = await Task.detached(priority: .userInitiated) {
                backend.postUnicodeText(text)
            }.value
            if posted {
                // CGEvent posting confirms dispatch only. macOS provides no target
                // application acknowledgement for this fallback.
                signposter.end(.unicodeInsertionDispatched, unicodeInterval)
                logger.info(.unicodeInsertionDispatched)
                logger.info(.textInsertionCompleted)
                return .unicodeEvents
            }
            signposter.end(.unicodeInsertionDispatched, unicodeInterval)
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

    // A terminal can interpret a paragraph break as Return. Only reshape
    // ordinary prose, and only for this write. Copy keeps every paragraph.
    private func terminalPayload(for transcript: InsertableTranscript) throws -> String {
        let text = transcript.text
        let controls = text.unicodeScalars.filter { $0.properties.generalCategory == .control }
        guard controls.allSatisfy(\.properties.isWhitespace) else {
            throw TextInsertionError.insertionFailed
        }
        guard !controls.isEmpty || Self.containsLineSeparator(text) else { return text }
        guard transcript.format == .proseGeneral else {
            logger.info(.multilineInsertionBlocked)
            throw TextInsertionError.blockedMultilineDestination
        }
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !line.isEmpty else { throw TextInsertionError.insertionFailed }
        logger.info(.terminalProseJoined)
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
        logger.info(.multilineRecoveryOverride)
        let payload = Self.removingTrailingLineSeparators(transcript.text)
        guard !payload.isEmpty else { throw TextInsertionError.insertionFailed }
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

    func postUnicodeText(_ text: String) -> Bool {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return false }
        for chunk in Self.unicodeChunks(text, maximumUTF16Units: Self.unicodeChunkSize) {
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
                  ) else { return false }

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
            keyDown.post(tap: .cghidEventTap)
            keyUp.post(tap: .cghidEventTap)
        }
        return true
    }

    @MainActor
    func copyToClipboard(_ text: String) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    @MainActor
    func pasteWithSafeClipboardRestore(_ text: String) async throws -> Bool {
        let pasteboard = NSPasteboard.general
        let snapshot = try PasteboardSnapshot(pasteboard: pasteboard)

        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            _ = snapshot.restore(to: pasteboard)
            throw TextInsertionError.clipboardWriteFailed
        }
        let ownedChangeCount = pasteboard.changeCount

        guard Self.postCommandV() else {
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
            throw TextInsertionError.clipboardWriteFailed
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

    private static func postCommandV() -> Bool {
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
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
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
