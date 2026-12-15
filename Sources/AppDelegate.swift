import Cocoa

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let prefs = Preferences.shared
    private let monitor = MissionControlMonitor()
    private lazy var controller = MissionControlController(monitor: monitor)
    private let statusMenu = StatusMenuController()
    private var onboarding: OnboardingWindowController?
    private var trustTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        ProcessInfo.processInfo.disableAutomaticTermination("Watches for Mission Control")
        guard resolveOtherInstances() else { return }

        statusMenu.onShowSetup = { [weak self] in self?.showOnboarding() }
        statusMenu.onPreferencesChanged = { [weak self] in self?.controller.preferencesChanged() }
        statusMenu.install()

        let firstLaunch = !prefs.hasLaunchedBefore
        if firstLaunch {
            prefs.hasLaunchedBefore = true
            LaunchAtLogin.setEnabled(true)
        }
        let started = startController()
        if !started || firstLaunch { showOnboarding() }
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
