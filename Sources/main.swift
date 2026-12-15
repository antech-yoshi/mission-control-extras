import Cocoa

// Entry point. The app is a menu bar agent (LSUIElement), so there is no main menu or Dock icon.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) {
        app.run()
    }
}
