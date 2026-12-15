import Cocoa

// Test app for the end-to-end check: a plain window, a window with two tabs, a window with a sheet,
// a window to minimize and a save panel. Prints what happens to stdout.
// TW_SIMPLE=1 skips the sheet and the save panel (apps refuse to quit while those are open).
final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var windows: [NSWindow] = []

    func make(_ title: String, _ rect: NSRect) -> NSWindow {
        let window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.delegate = self
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 40, weight: .bold)
        label.frame = NSRect(x: 20, y: 20, width: rect.width - 40, height: 60)
        window.contentView?.addSubview(label)
        windows.append(window)
        return window
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let simple = ProcessInfo.processInfo.environment["TW_SIMPLE"] != nil
        make("TW-Plain", NSRect(x: 100, y: 500, width: 500, height: 320)).makeKeyAndOrderFront(nil)
        let tab1 = make("TW-Tab1", NSRect(x: 700, y: 500, width: 500, height: 320))
        tab1.tabbingMode = .preferred
        tab1.tabbingIdentifier = "tw"
        tab1.makeKeyAndOrderFront(nil)
        let tab2 = make("TW-Tab2", NSRect(x: 700, y: 500, width: 500, height: 320))
        tab2.tabbingMode = .preferred
        tab2.tabbingIdentifier = "tw"
        tab1.addTabbedWindow(tab2, ordered: .above)
        tab1.makeKeyAndOrderFront(nil)
        let sheetHost = make("TW-SheetHost", NSRect(x: 100, y: 100, width: 500, height: 320))
        sheetHost.makeKeyAndOrderFront(nil)
        if !simple {
            let alert = NSAlert()
            alert.messageText = "TW sheet"
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Cancel")
            alert.beginSheetModal(for: sheetHost) { response in print("sheet ended \(response.rawValue)"); fflush(stdout) }
        }
        make("TW-Mini", NSRect(x: 700, y: 100, width: 400, height: 260)).makeKeyAndOrderFront(nil)
        if !simple {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "tw-test.txt"
            panel.begin { response in print("save panel ended \(response.rawValue)"); fflush(stdout) }
        }
        NSApp.activate()
        print("ready pid=\(getpid())")
        fflush(stdout)
    }

    func windowWillClose(_ notification: Notification) { say("windowWillClose: \((notification.object as! NSWindow).title)") }
    func windowDidMiniaturize(_ notification: Notification) { say("windowDidMiniaturize: \((notification.object as! NSWindow).title)") }
    func applicationDidHide(_ notification: Notification) { say("testwin hidden") }
    func applicationWillTerminate(_ notification: Notification) { say("testwin terminating") }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func say(_ text: String) {
        print(text)
        fflush(stdout)
    }
}

let delegate = Delegate()
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let mainMenu = NSMenu()
let appItem = NSMenuItem()
mainMenu.addItem(appItem)
let appMenu = NSMenu()
appMenu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
appItem.submenu = appMenu
let fileItem = NSMenuItem()
mainMenu.addItem(fileItem)
let fileMenu = NSMenu(title: "File")
fileMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
fileItem.submenu = fileMenu
app.mainMenu = mainMenu
app.delegate = delegate
app.run()
