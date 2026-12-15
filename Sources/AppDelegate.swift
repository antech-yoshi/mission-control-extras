import Cocoa

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let prefs = Preferences.shared
    private let monitor = MissionControlMonitor()
    private lazy var controller = MissionControlController(monitor: monitor)
    private let statusMenu = StatusMenuController()
    private var onboarding: OnboardingWindowController?
    private var trustTimer: Timer?
    private var sync: SettingsSync?

    func applicationDidFinishLaunching(_ notification: Notification) {
        ProcessInfo.processInfo.disableAutomaticTermination("Watches for Mission Control")
        guard resolveOtherInstances() else { return }
        // Updates from GitHub Releases and settings sync through iCloud Drive (Sources/AppCommon, copied from app-common)
        AppCommon.configure(AppIdentity(
            displayName: "Mission Control Extras", appBundleName: "Mission Control Extras.app",
            assetName: "MissionControlExtras.zip", supportFolderName: "Mission Control Extras",
            settingsName: "MissionControlExtras"
        ))

        statusMenu.onShowSetup = { [weak self] in self?.showOnboarding() }
        statusMenu.onPreferencesChanged = { [weak self] in
            self?.controller.preferencesChanged()
            self?.sync?.localDidChange()
        }
        statusMenu.install()

        let firstLaunch = !prefs.hasLaunchedBefore
        if firstLaunch {
            prefs.hasLaunchedBefore = true
            LaunchAtLogin.setEnabled(true)
        }
        let started = startController()
        if !started || firstLaunch { showOnboarding() }

        startSync()
        Updater.shared.start()
    }

    /// Settings shared with other Macs through iCloud Drive ("Mac アプリの設定/MissionControlExtras.json").
    /// Open at Login, the hidden menu bar item and the first-launch flag stay per Mac.
    private struct SyncedSettings: Codable {
        /// On/off per shortcut, keyed by its defaults key (Shortcut.rawValue)
        var shortcuts: [String: Bool]
        var showAppIcons: Bool
    }

    private func startSync() {
        let prefs = self.prefs
        let sync = SettingsSync(
            snapshot: {
                let shortcuts = Dictionary(uniqueKeysWithValues: Shortcut.allCases.map { ($0.rawValue, prefs.isEnabled($0)) })
                return try? JSONEncoder().encode(SyncedSettings(shortcuts: shortcuts, showAppIcons: prefs.showAppIcons))
            },
            apply: { [weak self] data in
                let settings = try JSONDecoder().decode(SyncedSettings.self, from: data)
                for shortcut in Shortcut.allCases {
                    if let enabled = settings.shortcuts[shortcut.rawValue] { prefs.setEnabled(shortcut, enabled) }
                }
                prefs.showAppIcons = settings.showAppIcons
                self?.controller.preferencesChanged()
            },
            // Untouched settings take what iCloud has without asking on the first sync
            isPristine: { Shortcut.allCases.allSatisfy { prefs.isEnabled($0) } && !prefs.showAppIcons }
        )
        sync.start()
        self.sync = sync
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if prefs.hideMenuBarItem {
            prefs.hideMenuBarItem = false
            statusMenu.show()
        }
        if !controller.isRunning || !AX.isTrusted { showOnboarding() }
        return false
    }

    @discardableResult
    private func startController() -> Bool {
        if AX.isTrusted && controller.start() {
            trustTimer?.invalidate()
            trustTimer = nil
            return true
        }
        waitForTrust()
        return false
    }

    /// Accessibility can be granted while we are running; start as soon as it is.
    private func waitForTrust() {
        guard trustTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, AX.isTrusted else { return }
                if self.controller.start() {
                    self.trustTimer?.invalidate()
                    self.trustTimer = nil
                    self.onboarding?.refresh()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        trustTimer = timer
    }

    private func showOnboarding() {
        if onboarding == nil {
            let controller = OnboardingWindowController()
            controller.onAccessibilityGranted = { [weak self] in self?.startController() }
            onboarding = controller
        }
        onboarding?.present()
    }

    /// Returns false if this instance is quitting.
    private func resolveOtherInstances() -> Bool {
        let me = NSRunningApplication.current.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0.processIdentifier != me }
        guard !others.isEmpty else { return true }
        let alert = NSAlert()
        alert.messageText = String(format: L("There are %d other instances of Mission Control Extras currently running."), others.count)
        alert.informativeText = L("Mission Control Extras only operates correctly if there is exactly one running instance.")
        alert.addButton(withTitle: L("Kill Other Instances"))
        alert.addButton(withTitle: L("Quit"))
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            others.forEach { $0.forceTerminate() }
            return true
        }
        NSApp.terminate(nil)
        return false
    }
}
