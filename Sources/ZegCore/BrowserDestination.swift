import AppKit
import ApplicationServices

/// Chromium can advertise writable AXSelectedText and return success without
/// changing the page. Use AX for identity and progress, never for that write.
/// No field contents, titles, URLs or document trees are requested.
struct BrowserDestination: Sendable {
    private static let chromiumIDs: Set<String> = [
        "com.brave.browser", "com.brave.browser.beta", "com.brave.browser.nightly",
        "com.google.chrome", "com.google.chrome.beta", "com.google.chrome.canary",
        "com.google.chrome.dev", "com.microsoft.edgemac", "com.microsoft.edgemac.beta",
        "com.microsoft.edgemac.dev", "com.microsoft.edgemac.canary", "org.chromium.chromium",
        "company.thebrowser.browser", "company.thebrowser.dia", "com.vivaldi.vivaldi",
        "com.operasoftware.opera",
    ]

    let pid: pid_t
    private let captured: Task<Field, Error>

    @MainActor init?(_ application: NSRunningApplication?) {
        guard let application, let id = application.bundleIdentifier?.lowercased(),
              Self.chromiumIDs.contains(id) else { return nil }
        let pid = application.processIdentifier
        self.pid = pid
        // Start the AX handshake while the microphone opens. Asking for the
        // application's role wakes up Chromium's initially sparse AX tree.
        captured = Task.detached(priority: .userInitiated) {
            guard AXIsProcessTrusted() else { throw TextInsertionError.accessibilityPermissionRequired }
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.12)
            _ = Field.attribute(app, kAXRoleAttribute)
            return try await Field.capture(in: app)
        }
    }

    /// The references live only for this recording. Keep all cross-process
    /// calls off the main actor and compare AX identities, not labels.
    struct Field: @unchecked Sendable {
        private let app: AXUIElement
        private let window: AXUIElement
        private let editor: AXUIElement

        fileprivate static func attribute(_ element: AXUIElement, _ key: String) -> AnyObject? {
            var value: AnyObject?
            guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
            return value
        }

        private static func element(_ app: AXUIElement, _ key: String) -> AXUIElement? {
            guard let value = attribute(app, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return (value as! AXUIElement)
        }

        // A terminal may expose a group instead of an editable text role.
        // Only capture identity for the pending edit. Never request a
        // terminal’s contents, title or scrollback.
        static func focusedField(pid: pid_t) -> Self? {
            guard AXIsProcessTrusted() else { return nil }
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.12)
            guard let window = element(app, kAXFocusedWindowAttribute),
                  let editor = element(app, kAXFocusedUIElementAttribute) else { return nil }
            AXUIElementSetMessagingTimeout(editor, 0.12)
            let field = Self(app: app, window: window, editor: editor)
            return field.isCurrent() ? field : nil
        }

        fileprivate static func capture(in app: AXUIElement) async throws -> Self {
            var firstWindow: AXUIElement?
            // A new Chromium tab can expose its window before the page's
            // focused element. Wait during microphone startup only. Never
            // follow a window switch or wait for a password field to change.
            for delay in [0, 20, 40, 80, 120] {
                if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
                guard let window = element(app, kAXFocusedWindowAttribute) else { continue }
                if let firstWindow, firstWindow != window { break }
                firstWindow = window
                guard let editor = element(app, kAXFocusedUIElementAttribute) else { continue }
                AXUIElementSetMessagingTimeout(editor, 0.12)
                guard let role = attribute(editor, kAXRoleAttribute) as? String,
                      [kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole].contains(role) else { continue }
                let field = Self(app: app, window: window, editor: editor)
                guard field.acceptsText else { break }
                return field
            }
            throw TextInsertionError.destinationChanged
        }

        private var acceptsText: Bool {
            Self.attribute(editor, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole
                && Self.attribute(editor, kAXEnabledAttribute) as? Bool != false
        }

        func isCurrent() -> Bool {
            Self.attribute(app, kAXFrontmostAttribute) as? Bool == true
                && Self.element(app, kAXFocusedWindowAttribute) == window
                && Self.element(app, kAXFocusedUIElementAttribute) == editor
                && acceptsText
        }

        private var count: Int? { Self.attribute(editor, kAXNumberOfCharactersAttribute) as? Int }

        private var selection: CFRange? {
            guard let object = Self.attribute(editor, kAXSelectedTextRangeAttribute),
                  CFGetTypeID(object) == AXValueGetTypeID() else { return nil }
            var value = CFRange()
            guard AXValueGetValue(object as! AXValue, .cfRange, &value),
                  value.location >= 0, value.length >= 0 else { return nil }
            return value
        }

        struct Position: Sendable {
            let count: Int?
            let range: CFRange?
        }

        var position: Position { Position(count: count, range: selection) }

        /// No text or selection contents. Absence of a readable insertion
        /// point means we can't safely append, even in the same window.
        struct AppendPoint: Sendable {
            let field: Field
            let position: Position

            func isCurrent() -> Bool {
                guard field.isCurrent(), let caret = position.range, caret.length == 0 else { return false }
                let now = field.position
                return now.range?.location == caret.location && now.range?.length == 0 && now.count == position.count
            }

            func appendInEditor(_ text: String) throws {
                guard isCurrent() else { throw TextInsertionError.destinationChanged }
                guard AXUIElementSetAttributeValue(field.editor, kAXSelectedTextAttribute as CFString,
                                                   text as CFString) == .success else {
                    throw TextInsertionError.insertionUncertain
                }
            }
        }

        func checkEdit(from start: Position, units: Int, pasted: Bool) async throws {
            // Browser edits arrive asynchronously. A dropped or truncated
            // dispatch must never trigger a second, possibly duplicate write.
            for delay in [0, 12, 24, 48, 80] {
                if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                // Chromium can cap AXNumberOfCharacters on long text areas
                // while reporting the complete UTF-16 caret position.
                if let range = start.range, let end = selection,
                   end.location - range.location == units, end.length == 0 { return }
                if let before = start.count, let after = count {
                    if let range = start.range {
                        // Rich editors represent pasted line breaks in different
                        // ways. For paste, look for movement rather than length.
                        if pasted && after != before { return }
                        if after != before && after - before == units - range.length { return }
                    } else if after != before { return }
                }
            }
            throw TextInsertionError.insertionUncertain
        }
    }

    func validatedField() async throws -> (Field, Field.Position) {
        let field = try await captured.value
        return try await Task.detached(priority: .userInitiated) {
            // Allow transient focus gaps during a notification, without
            // activating a window or ever retargeting the dictation.
            for delay in [0, 35, 65] {
                if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
                if field.isCurrent() { return (field, field.position) }
            }
            throw TextInsertionError.destinationChanged
        }.value
    }
}
