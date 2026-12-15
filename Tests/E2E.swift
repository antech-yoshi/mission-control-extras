import Cocoa
import ApplicationServices

// End-to-end check against the running Mission Control Extras.
// Opens Mission Control, moves the pointer and presses keys, but only ever targets windows of its
// own test app (TestWin.app next to this binary). ⌥⌘H is not exercised: it would hide your apps.
// Usage: e2e [round1|round2|round3]

let here = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
let testAppBinary = here.appendingPathComponent("TestWin.app/Contents/MacOS/testwin")
let rounds = Set(CommandLine.arguments.dropFirst())
func runs(_ round: String) -> Bool { rounds.isEmpty || rounds.contains(round) }

func attr(_ e: AXUIElement, _ name: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}
func frame(_ e: AXUIElement) -> CGRect {
    var r = CGRect.zero
    if let v = attr(e, "AXFrame") { AXValueGetValue(v as! AXValue, .cgRect, &r) }
    return r
}
func log(_ s: String) { print(s); fflush(stdout) }
var failures = 0
func check(_ ok: Bool, _ what: String) {
    log((ok ? "  PASS " : "  FAIL ") + what)
    if !ok { failures += 1 }
}
let systemWide = AXUIElementCreateSystemWide()
func windowList() -> [[String: Any]] { CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [] }
func mcOpen() -> Bool {
    windowList().contains { ($0[kCGWindowOwnerName as String] as? String) == "WindowManager" && ($0[kCGWindowLayer as String] as? Int) == 19 }
}
func toggleMC() { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app")) }
func wait(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
func move(_ p: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap) }
func click(_ p: CGPoint) {
    move(p)
    usleep(120_000)
    for type in [CGEventType.leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
        usleep(40_000)
    }
}
func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        e.flags = flags
        e.post(tap: .cghidEventTap)
        usleep(30_000)
    }
}
var pointer: CGPoint { CGEvent(source: nil)?.location ?? .zero }
func center(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }
func extrasWindows(layer: Int) -> [CGRect] {
    windowList()
        .filter { ($0[kCGWindowOwnerName as String] as? String) == "Mission Control Extras" && ($0[kCGWindowLayer as String] as? Int) == layer }
        .compactMap { CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! CFDictionary) }
}
func openMC() -> Bool {
    if !mcOpen() { toggleMC() }
    for _ in 0..<20 {
        wait(0.1)
        if mcOpen() { wait(0.5); return true }
    }
    return false
}
func closeMC() {
    if mcOpen() { key(53) }
    for _ in 0..<15 {
        wait(0.1)
        if !mcOpen() { break }
    }
    if mcOpen() { toggleMC(); wait(0.8) }
}
func screenshot(_ rect: CGRect?, _ name: String) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    let out = here.appendingPathComponent(name).path
    if let rect {
        task.arguments = ["-x", "-R", "\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height))", out]
    } else {
        task.arguments = ["-x", "-D", "1", out]
    }
    try? task.run()
    task.waitUntilExit()
}
func defaults(_ args: [String]) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
    task.arguments = args
    task.standardError = FileHandle.nullDevice
    try? task.run()
    task.waitUntilExit()
}

final class TestApp {
    let process = Process()
    private(set) var output = ""

    init(simple: Bool = false) {
        if simple { process.environment = ["TW_SIMPLE": "1"] }
        process.executableURL = testAppBinary
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [unowned self] handle in
            if let s = String(data: handle.availableData, encoding: .utf8), !s.isEmpty {
                DispatchQueue.main.async { self.output += s }
            }
        }
        try! process.run()
        while !output.contains("ready") { wait(0.1) }
    }

    var pid: pid_t { process.processIdentifier }
    func saw(_ s: String) -> Bool { output.contains(s) }

    /// Window title → thumbnail frame, read from Mission Control's accessibility tree.
    func thumbnails() -> [String: CGRect] {
        var result: [String: CGRect] = [:]
        for w in windowList() where (w[kCGWindowOwnerPID as String] as? Int32) == pid {
            let r = CGRect(dictionaryRepresentation: w[kCGWindowBounds as String] as! CFDictionary)!
            var element: AXUIElement?
            guard r.width > 20, AXUIElementCopyElementAtPosition(systemWide, Float(r.midX), Float(r.midY), &element) == .success,
                  let element, attr(element, "wid") != nil else { continue }
            result[(attr(element, "AXTitle") as? String) ?? "?"] = frame(element)
        }
        return result
    }

    func stop() { if process.isRunning { process.terminate() } }
}

// MARK: - Preconditions

guard NSRunningApplication.runningApplications(withBundleIdentifier: "local.MissionControlExtras").first != nil else {
    log("Mission Control Extras is not running.")
    exit(2)
}
guard AXIsProcessTrusted() else {
    log("This process needs Accessibility access to drive the test.")
    exit(2)
}
guard FileManager.default.isExecutableFile(atPath: testAppBinary.path) else {
    log("Missing test app at \(testAppBinary.path)")
    exit(2)
}
let savedPointer = pointer
var th: [String: CGRect] = [:]

// MARK: - Round 1: close button, shortcuts on windows, arrows, Return

if runs("round1") {
    log("== Round 1")
    let app = TestApp()
    check(openMC(), "Mission Control opened")
    th = app.thumbnails()
    log("  test thumbnails: \(th.keys.sorted())")
    if let plain = th["TW-Plain"] {
        move(center(plain))
        wait(0.35)
        let button = extrasWindows(layer: 101).first ?? .zero
        let expected = CGPoint(x: plain.minX + 4, y: plain.minY + 4)
        check(button != .zero && abs(button.midX - expected.x) < 3 && abs(button.midY - expected.y) < 3,
              "T1 hover shows ✕ at the window's corner (button \(Int(button.midX)),\(Int(button.midY)), expected \(Int(expected.x)),\(Int(expected.y)))")
        screenshot(plain.insetBy(dx: -30, dy: -30), "hover.png")
        click(CGPoint(x: button.midX, y: button.midY))
        wait(0.7)
        check(app.saw("windowWillClose: TW-Plain"), "T2 clicking ✕ closed the window")
        check(mcOpen(), "T2 Mission Control stayed open")
    } else { check(false, "T1/T2 TW-Plain thumbnail found") }

    th = app.thumbnails()
    if let mini = th["TW-Mini"] {
        move(center(mini)); wait(0.3); key(46, .maskCommand); wait(0.8)
        check(app.saw("windowDidMiniaturize: TW-Mini"), "T3 ⌘M minimized the window")
        check(mcOpen(), "T3 Mission Control stayed open")
    } else { check(false, "T3 TW-Mini thumbnail found") }

    th = app.thumbnails()
    if let host = th["TW-SheetHost"] {
        move(center(host)); wait(0.3); key(13, .maskCommand); wait(0.7)
        check(app.saw("sheet ended 1001"), "T4 ⌘W cancelled the sheet")
        th = app.thumbnails()
        if let again = th["TW-SheetHost"] { move(center(again)); wait(0.3) }
        key(13, .maskCommand); wait(0.7)
        check(app.saw("windowWillClose: TW-SheetHost"), "T4 second ⌘W closed the window")
    } else { check(false, "T4 TW-SheetHost thumbnail found") }

    th = app.thumbnails()
    if let save = th.first(where: { $0.key.lowercased().contains("save") || $0.key.contains("保存") })?.value {
        move(center(save)); wait(0.3); key(13, .maskCommand); wait(0.7)
        check(app.saw("save panel ended 0"), "T5 ⌘W pressed Cancel on the save panel")
    } else { check(false, "T5 save panel thumbnail found (\(th.keys.sorted()))") }

    th = app.thumbnails()
    if let tab = th["TW-Tab1"] {
        move(center(tab)); wait(0.3)
        let before = pointer
        key(124); wait(0.3)
        let afterRight = pointer
        check(hypot(afterRight.x - before.x, afterRight.y - before.y) > 20, "T6 → moved to another window")
        var hit: AXUIElement?
        if AXUIElementCopyElementAtPosition(systemWide, Float(afterRight.x), Float(afterRight.y), &hit) == .success, let hit,
           attr(hit, "wid") != nil, let button = extrasWindows(layer: 101).first {
            let f = frame(hit)
            check(abs(button.midX - (f.minX + 4)) < 3 && abs(button.midY - (f.minY + 4)) < 3, "T6 ✕ followed the selection")
        } else { check(false, "T6 ✕ followed the selection") }
        key(123); wait(0.3)
        check(pointer.x < afterRight.x, "T6 ← moved back left")
        check(mcOpen(), "T6 Mission Control stayed open")
    } else { check(false, "T6 TW-Tab1 thumbnail found") }

    th = app.thumbnails()
    if let tab = th["TW-Tab1"] {
        move(center(tab)); wait(0.3); key(36); wait(1.0)
        check(!mcOpen(), "T7 Return left Mission Control")
        check(NSWorkspace.shared.frontmostApplication?.processIdentifier == app.pid, "T7 Return brought the window forward")
    } else { check(false, "T7 TW-Tab1 thumbnail found") }
    closeMC()

    wait(0.3)
    if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.pid && !mcOpen() {
        let before = app.output
        key(13, .maskCommand); wait(0.6)
        check(app.output.dropFirst(before.count).contains("windowWillClose: TW-Tab1"), "T8 ⌘W outside Mission Control reached the app")
    } else {
        check(false, "T8 precondition: test app frontmost (was \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "nil"))")
    }

    check(openMC(), "Mission Control reopened")
    th = app.thumbnails()
    if let tab2 = th["TW-Tab2"] {
        move(center(tab2)); wait(0.3); key(13, [.maskCommand, .maskAlternate]); wait(1.0)
        check(app.saw("windowWillClose: TW-Tab2"), "T9 ⌥⌘W closed the app's windows")
    } else { check(false, "T9 TW-Tab2 thumbnail found (\(th.keys.sorted()))") }
    closeMC()
    app.stop()
    wait(0.5)
}

// MARK: - Round 2: hide and quit the app

if runs("round2") {
    log("== Round 2")
    let app = TestApp(simple: true)
    check(openMC(), "Mission Control opened")
    th = app.thumbnails()
    if let plain = th["TW-Plain"] {
        move(center(plain)); wait(0.3); key(4, .maskCommand); wait(0.8)
        let hidden = app.saw("testwin hidden")
        check(hidden, "T10 ⌘H hid the app")
        check(mcOpen(), "T10 Mission Control stayed open")
        closeMC()
        NSRunningApplication(processIdentifier: app.pid)?.unhide()
        wait(0.6)
        if hidden {
            check(openMC(), "Mission Control reopened")
            th = app.thumbnails()
            if let again = th["TW-Plain"] {
                move(center(again)); wait(0.3); key(12, .maskCommand); wait(1.0)
                check(app.saw("testwin terminating"), "T11 ⌘Q quit the app")
                check(mcOpen(), "T11 Mission Control stayed open")
            } else { check(false, "T11 TW-Plain thumbnail found") }
        } else {
            log("  SKIP T11 (⌘H failed, not sending ⌘Q)")
        }
    } else { check(false, "T10 TW-Plain thumbnail found") }
    closeMC()
    app.stop()
    wait(0.5)
}

// MARK: - Round 3: app icons under windows

if runs("round3") {
    log("== Round 3")
    defaults(["write", "local.MissionControlExtras", "ShowAppIconsUnderWindows", "-bool", "true"])
    wait(0.5)
    let app = TestApp()
    check(openMC(), "Mission Control opened")
    wait(0.6)
    check(!extrasWindows(layer: 1).isEmpty, "T12 app icons shown under windows")
    th = app.thumbnails()
    if let plain = th["TW-Plain"] { screenshot(CGRect(x: plain.minX - 60, y: plain.minY - 30, width: plain.width + 120, height: plain.height + 110), "icons.png") }
    closeMC()
    wait(0.4)
    check(extrasWindows(layer: 1).isEmpty, "T12 icons hidden after Mission Control closed")
    defaults(["delete", "local.MissionControlExtras", "ShowAppIconsUnderWindows"])
    app.stop()
}

move(savedPointer)
log("== \(failures == 0 ? "ALL PASSED" : "\(failures) FAILURE(S)")")
exit(failures == 0 ? 0 : 1)
