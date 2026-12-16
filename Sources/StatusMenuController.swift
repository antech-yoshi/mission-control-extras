import Cocoa

/// The menu bar icon and its menu.
@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    var onShowSetup: (() -> Void)?
    var onPreferencesChanged: (() -> Void)?

    private let prefs = Preferences.shared
    private let menu = NSMenu()
    private var statusItem: NSStatusItem?

    override init() {
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
    }

    func install() {
        if !prefs.hideMenuBarItem { show() }
    }

    func show() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.statusImage()
        // アイコンにはヒント（toolTip）を付けない。macOS 27.2 では、メニューバーのアイコンのヒントが画面に残り、付け直すとポインターの位置へ移って、画面の途中に出たままになることがあるため
        item.menu = menu
        statusItem = item
    }

    func hide() {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }

    private static func statusImage() -> NSImage {
        for name in ["rectangle.3.group", "square.grid.3x2", "macwindow"] {
            guard let image = NSImage(systemSymbolName: name, accessibilityDescription: "Mission Control Extras") else { continue }
            let configured = image.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)) ?? image
            configured.isTemplate = true
            return configured
        }
        return NSImage()
    }

    func menuNeedsUpdate(_ menu: NSMenu) { rebuild() }

    private func rebuild() {
        menu.removeAllItems()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let header = NSMenuItem(title: String(format: L("Mission Control Extras v%@"), version), action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        if !AX.isTrusted {
            menu.addItem(item(L("⚠️ Enable Accessibility"), #selector(showSetup)))
        }
        menu.addItem(.separator())

        let preferences = NSMenuItem(title: L("Preferences"), action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        for shortcut in Shortcut.allCases {
            let entry = item(shortcut.title, #selector(toggleShortcut(_:)))
            entry.representedObject = shortcut.rawValue
            entry.state = prefs.isEnabled(shortcut) ? .on : .off
            submenu.addItem(entry)
        }
        submenu.addItem(.separator())
        let icons = item(L("Show App Icons Under Windows"), #selector(toggleAppIcons))
        icons.state = prefs.showAppIcons ? .on : .off
        icons.toolTip = L("When Mission Control doesn't group windows by application")
        submenu.addItem(icons)
        submenu.addItem(.separator())
        let login = item(L("Open at Login"), #selector(toggleOpenAtLogin))
        login.state = LaunchAtLogin.isEnabled ? .on : (LaunchAtLogin.needsApproval ? .mixed : .off)
        submenu.addItem(login)
        submenu.addItem(.separator())
        submenu.addItem(item(L("Hide this menu item"), #selector(hideMenuItem)))
        preferences.submenu = submenu
        menu.addItem(preferences)

        menu.addItem(item(L("Setup Guide…"), #selector(showSetup)))
        menu.addItem(.separator())
        // Settings sync and updates (Sources/AppCommon; these menus are in Japanese only)
        if let sync = AppCommonMenu.syncItem() { menu.addItem(sync) }
        menu.addItem(AppCommonMenu.updateItem())
        menu.addItem(.separator())
        let quit = item(L("Quit"), #selector(quit))
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func toggleShortcut(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let shortcut = Shortcut(rawValue: raw) else { return }
        prefs.setEnabled(shortcut, !prefs.isEnabled(shortcut))
        onPreferencesChanged?()
    }

    @objc private func toggleAppIcons() {
        prefs.showAppIcons.toggle()
        onPreferencesChanged?()
    }

    @objc private func toggleOpenAtLogin() {
        if LaunchAtLogin.needsApproval {
            LaunchAtLogin.openSystemSettings()
            return
        }
        LaunchAtLogin.setEnabled(!LaunchAtLogin.isEnabled)
        if LaunchAtLogin.needsApproval { LaunchAtLogin.openSystemSettings() }
    }

    @objc private func hideMenuItem() {
        let alert = NSAlert()
        alert.messageText = L("Hide the menu bar item?")
        alert.informativeText = L("To show it again, open Mission Control Extras again from the Applications folder.")
        alert.addButton(withTitle: L("Hide"))
        alert.addButton(withTitle: L("Cancel"))
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        prefs.hideMenuBarItem = true
        hide()
    }

    @objc private func showSetup() { onShowSetup?() }

    @objc private func quit() { NSApp.terminate(nil) }
}
