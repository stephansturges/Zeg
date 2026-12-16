import AppKit
import Carbon.HIToolbox

/// macOS handles the standalone Globe action independently of the app's
/// modifier events. Change only the emoji setting, and only while Fn is
/// registered. Never replace an input-source switch or Apple Dictation.
@MainActor
final class GlobeKeyAction {
    struct System {
        let current: () -> Int32
        let update: (Int32) -> Void
        let hasExplicitValue: () -> Bool
        let restoreDefault: () -> Void

        /// These two HIToolbox exports are undocumented. Look them up in
        /// the already linked system framework. A missing symbol disables
        /// the preset instead of making the app fail to launch.
        static func macOS() -> System? {
            guard let bundle = CFBundleGetBundleWithIdentifier("com.apple.HIToolbox" as CFString),
                  CFBundleIsExecutableLoaded(bundle),
                  let getter = CFBundleGetFunctionPointerForName(bundle, "TISGetFnUsageType" as CFString),
                  let setter = CFBundleGetFunctionPointerForName(bundle, "TISUpdateFnUsageType" as CFString)
            else { return nil }
            let get = unsafeBitCast(getter, to: (@convention(c) () -> Int32).self)
            let set = unsafeBitCast(setter, to: (@convention(c) (Int32) -> Void).self)
            let domain = "com.apple.HIToolbox" as CFString
            let key = "AppleFnUsageType" as CFString
            return System(current: { get() }, update: { set($0) }, hasExplicitValue: {
                CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
                return CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) != nil
            }, restoreDefault: {
                CFPreferencesSetValue(key, nil, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
                CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            })
        }
    }

    private let system: System?
    private let defaults: UserDefaults
    private let marker = "Zeg.restoreGlobeEmojiAction.v1"
    private let emoji: Int32 = 2
    private let doNothing: Int32 = 0
    private var ownsAction = false

    init(defaults: UserDefaults, system: System? = .macOS()) {
        self.defaults = defaults
        self.system = system
    }

    var isAvailable: Bool {
        guard let value = system?.current() else { return false }
        return value == doNothing || value == emoji
    }

    /// Also used after an interrupted run. Never undo a subsequent choice
    /// the user made in System Settings.
    func recoverIfNeeded() {
        guard let system, let wasExplicit = defaults.object(forKey: marker) as? Bool else { return }
        if system.current() == doNothing {
            system.update(emoji)
            guard system.current() == emoji else { return }
            if !wasExplicit { system.restoreDefault() }
        }
        defaults.removeObject(forKey: marker)
    }

    func acquire() throws {
        guard let system else { throw GlobeKeyError.unsupported }
        let action = system.current()
        if action == doNothing { return }
        guard action == emoji else { throw GlobeKeyError.assigned }
        // A missing preference on a Mac with a Globe key can mean emoji.
        // Save that distinction before changing the live system setting.
        defaults.set(system.hasExplicitValue(), forKey: marker)
        guard defaults.synchronize() else {
            defaults.removeObject(forKey: marker)
            throw GlobeKeyError.unavailable
        }
        system.update(doNothing)
        guard system.current() == doNothing else {
            recoverIfNeeded()
            throw GlobeKeyError.unavailable
        }
        ownsAction = true
    }

    func release() {
        guard ownsAction else { return }
        ownsAction = false
        recoverIfNeeded()
    }
}

enum GlobeKeyError: LocalizedError {
    case accessibility, unsupported, assigned, unavailable

    var errorDescription: String? {
        switch self {
        case .accessibility:
            "Allow Zeg in Accessibility to use Fn."
        case .unsupported:
            "This version of macOS doesn’t support automatic Fn setup. Use another shortcut."
        case .assigned:
            "Fn already has another action. To use it here, choose Do Nothing for the Globe key in System Settings → Keyboard."
        case .unavailable:
            "Zeg couldn’t set up Fn. Try again or choose another shortcut."
        }
    }
}
