import Foundation

/// What can be done to the window (or its app) under the pointer in Mission Control.
enum WindowAction: String {
    case close, closeAll, minimize, hideApp, hideOthers, quitApp
}

/// Keyboard shortcuts available while Mission Control is showing. Each one can be switched off.
enum Shortcut: String, CaseIterable {
    case closeWindow = "CloseWindowHotKeyEnabled"
    case closeAllWindows = "CloseAllWindowsHotKeyEnabled"
    case minimizeWindow = "MinimizeWindowHotKeyEnabled"
    case hideApp = "HideAppHotKeyEnabled"
    case hideOtherApps = "HideOtherAppsHotKeyEnabled"
    case quitApp = "QuitAppHotKeyEnabled"

    var title: String {
        switch self {
        case .closeWindow: return L("⌘W Closes Window")
        case .closeAllWindows: return L("⌥⌘W Closes All Windows")
        case .minimizeWindow: return L("⌘M Minimizes Window")
        case .hideApp: return L("⌘H Hides App")
        case .hideOtherApps: return L("⌥⌘H Hides Other Apps")
        case .quitApp: return L("⌘Q Quits App")
        }
    }

    var action: WindowAction {
        switch self {
        case .closeWindow: return .close
        case .closeAllWindows: return .closeAll
        case .minimizeWindow: return .minimize
        case .hideApp: return .hideApp
        case .hideOtherApps: return .hideOthers
        case .quitApp: return .quitApp
        }
    }

    /// Matches a key press (base character, with or without ⌥; ⌘ is always required).
    static func match(character: String, option: Bool) -> Shortcut? {
        switch (character, option) {
        case ("w", false): return .closeWindow
        case ("w", true): return .closeAllWindows
        case ("m", false): return .minimizeWindow
        case ("h", false): return .hideApp
        case ("h", true): return .hideOtherApps
        case ("q", false): return .quitApp
        default: return nil
        }
    }
}

final class Preferences {
    static let shared = Preferences()

    private enum Key {
        static let showAppIcons = "ShowAppIconsUnderWindows"
        static let hideMenuBarItem = "HideMenuBarItem"
        static let hasLaunchedBefore = "HasLaunchedPreviously"
    }

    private let defaults = UserDefaults.standard

    private init() {
        var registered: [String: Any] = [
            Key.showAppIcons: false,
            Key.hideMenuBarItem: false,
            Key.hasLaunchedBefore: false,
        ]
        for shortcut in Shortcut.allCases { registered[shortcut.rawValue] = true }
        defaults.register(defaults: registered)
    }

    func isEnabled(_ shortcut: Shortcut) -> Bool { defaults.bool(forKey: shortcut.rawValue) }
    func setEnabled(_ shortcut: Shortcut, _ enabled: Bool) { defaults.set(enabled, forKey: shortcut.rawValue) }

    var showAppIcons: Bool {
        get { defaults.bool(forKey: Key.showAppIcons) }
        set { defaults.set(newValue, forKey: Key.showAppIcons) }
    }

    var hideMenuBarItem: Bool {
        get { defaults.bool(forKey: Key.hideMenuBarItem) }
        set { defaults.set(newValue, forKey: Key.hideMenuBarItem) }
    }

    var hasLaunchedBefore: Bool {
        get { defaults.bool(forKey: Key.hasLaunchedBefore) }
        set { defaults.set(newValue, forKey: Key.hasLaunchedBefore) }
    }

    /// Mission Control's own "Group windows by application" setting.
    var missionControlGroupsByApp: Bool {
        CFPreferencesAppSynchronize("com.apple.dock" as CFString)
        return (CFPreferencesCopyAppValue("expose-group-apps" as CFString, "com.apple.dock" as CFString) as? Bool) ?? false
    }
}
