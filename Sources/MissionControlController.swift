import Cocoa

/// Runs everything that happens while Mission Control is on screen: the ✕ button on the window
/// under the pointer, the keyboard shortcuts, arrow-key navigation and the app icon overlay.
@MainActor
final class MissionControlController {
    private let monitor: MissionControlMonitor
    private let prefs = Preferences.shared
    private let axQueue = DispatchQueue(label: "local.MissionControlExtras.accessibility", qos: .userInteractive)
    private let scanner = ThumbnailScanner()
    private let closeButton = CloseButton()
    private let iconOverlay = AppIconOverlay()
    private var keyTap: EventTap?
    private var mouseTap: EventTap?

    private var thumbnails: [Thumbnail] = []
    private var thumbnailsTime: TimeInterval = 0
    private var scanInFlight = false
    private var scanQueued = false
    private var hoverTarget: Thumbnail?
    private var swallowedKeyUps = Set<Int64>()
    private var sessionStart: TimeInterval = 0
    private var groupsByApp = false
    private var tickCount = 0

    private(set) var isRunning = false

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    init(monitor: MissionControlMonitor) {
        self.monitor = monitor
        monitor.onChange = { [weak self] active in self?.missionControlChanged(active) }
        monitor.onActiveTick = { [weak self] in self?.activeTick() }
        monitor.onLayoutChange = { [weak self] in self?.requestScan() }
        closeButton.onClick = { [weak self] in self?.closeButtonClicked() }
    }

    /// Installs the event taps. Fails until the app is trusted for accessibility.
    @discardableResult
    func start() -> Bool {
        guard !isRunning else { return true }
        let keyTap = EventTap(events: [.keyDown, .keyUp], listenOnly: false) { [weak self] type, event in
            guard let self else { return Unmanaged.passUnretained(event) }
            let swallow = MainActor.assumeIsolated { self.handleKey(type, event) }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }
        guard keyTap.start() else {
            Log.error("could not create the keyboard event tap (accessibility not granted?)")
            return false
        }
        let mouseTap = EventTap(events: [.mouseMoved, .leftMouseDown, .leftMouseDragged, .rightMouseDown], listenOnly: true) { [weak self] type, event in
            if let self { MainActor.assumeIsolated { self.handleMouse(type, event) } }
            return Unmanaged.passUnretained(event)
        }
        mouseTap.isEnabled = false
        if !mouseTap.start() { Log.error("could not create the mouse event tap") }
        self.keyTap = keyTap
        self.mouseTap = mouseTap
        isRunning = true
        monitor.start()
        if monitor.isActive { missionControlChanged(true) }
        Log.info("started")
        return true
    }

    // MARK: - Mission Control session

    private func missionControlChanged(_ active: Bool) {
        let scanner = self.scanner
        axQueue.async { scanner.reset() }
        thumbnails = []
        thumbnailsTime = 0
        hoverTarget = nil
        if active {
            sessionStart = now
            tickCount = 0
            groupsByApp = prefs.missionControlGroupsByApp
            mouseTap?.isEnabled = true
            requestScan()
        } else {
            mouseTap?.isEnabled = false
            closeButton.hide(animated: false)
            iconOverlay.hide(animated: true)
        }
    }

    private func activeTick() {
        // Layout changes trigger scans via onLayoutChange; this is only a slow safety net.
        tickCount += 1
        if tickCount % 10 == 0 { requestScan() }
    }

    private func requestScan() {
        guard monitor.isActive else { return }
        if scanInFlight {
            scanQueued = true
            return
        }
        scanInFlight = true
        let displays = Geometry.displays().map(\.bounds)
        let scanner = self.scanner
        axQueue.async { [weak self] in
            let result = scanner.scan(displays: displays)
            DispatchQueue.main.async {
                guard let self else { return }
                self.scanInFlight = false
                guard self.monitor.isActive else { return }
                self.apply(result)
                if self.scanQueued {
                    self.scanQueued = false
                    self.requestScan()
                }
            }
        }
    }

    private func apply(_ result: [Thumbnail]) {
        thumbnails = result
        thumbnailsTime = now
        let pointer = Geometry.mouseLocation
        if let target = hoverTarget {
            if let updated = result.first(where: { $0.windowID == target.windowID }) {
                if closeButton.buttonContains(pointer) {
                    // Keep the button with its window, even if the window moved.
                    if updated != target {
                        hoverTarget = updated
                        closeButton.show(for: updated.frame, windowID: updated.windowID)
                    }
                    updateIconOverlay()
                    return
                }
            } else {
                hoverTarget = nil
                closeButton.hide(animated: true)
            }
        }
        updateHover(at: pointer)
        updateIconOverlay()
    }

    // MARK: - Pointer

    private func handleMouse(_ type: CGEventType, _ event: CGEvent) {
        guard monitor.isActive else { return }
        let location = event.location
        switch type {
        case .mouseMoved, .leftMouseDragged:
            updateHover(at: location)
        case .leftMouseDown, .rightMouseDown:
            if closeButton.buttonContains(location) { return }
            if type == .leftMouseDown, cachedThumbnail(at: location) != nil {
                // Clicking a window leaves Mission Control.
                closeButton.hide(animated: false)
            }
            scheduleStateChecks()
        default:
            break
        }
    }

    private func updateHover(at point: CGPoint) {
        guard monitor.isActive else { return }
        if closeButton.buttonContains(point) { return }
        if now - thumbnailsTime > 0.3 { requestScan() }
        guard let thumbnail = cachedThumbnail(at: point) else {
            if hoverTarget != nil { Log.debug("hover: none at \(Int(point.x)),\(Int(point.y))") }
            hoverTarget = nil
            closeButton.hide(animated: true)
            return
        }
        if thumbnail != hoverTarget || !closeButton.isShown {
            Log.debug("hover: window \(thumbnail.windowID) '\(thumbnail.title)' frame \(Int(thumbnail.frame.minX)),\(Int(thumbnail.frame.minY)) \(Int(thumbnail.frame.width))x\(Int(thumbnail.frame.height))")
            hoverTarget = thumbnail
            closeButton.show(for: thumbnail.frame, windowID: thumbnail.windowID)
        }
    }

    private func cachedThumbnail(at point: CGPoint) -> Thumbnail? {
        thumbnails
            .filter { $0.frame.contains(point) }
            .min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    /// The window the user is pointing at (or whose ✕ they are on).
    private func target(at point: CGPoint) -> Thumbnail? {
        if closeButton.buttonContains(point), let hoverTarget { return hoverTarget }
        if let thumbnail = cachedThumbnail(at: point) { return thumbnail }
        // The cache may be empty or stale: ask Mission Control directly.
        return ThumbnailScanner.hitTest(point)
    }

    private func closeButtonClicked() {
        guard let target = hoverTarget, target.windowID == closeButton.targetWindowID else { return }
        Log.info("will close window \(target.windowID) using mouse click")
        perform(.close, on: target, verifyAt: nil)
    }

    // MARK: - Keyboard

    /// Returns true to swallow the event.
    private func handleKey(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyUp { return swallowedKeyUps.remove(keyCode) != nil }
        guard type == .keyDown else { return false }
        let flags = event.flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

        if flags.contains(.maskCommand) {
            guard !flags.contains(.maskControl), !flags.contains(.maskShift),
                  let shortcut = Shortcut.match(character: Self.baseCharacter(of: event), option: flags.contains(.maskAlternate)),
                  prefs.isEnabled(shortcut) else { return false }
            // Never take a shortcut away from other apps: re-check Mission Control right now.
            guard monitor.check() else { return false }
            let pointer = Geometry.mouseLocation
            guard let target = target(at: pointer) else { return false }
            swallowedKeyUps.insert(keyCode)
            if !isRepeat {
                Log.info("\(shortcut.rawValue) on window \(target.windowID)")
                perform(shortcut.action, on: target, verifyAt: pointer)
            }
            return true
        }

        guard flags.isEmpty, monitor.isActive else { return false }
        switch keyCode {
        case 123, 124, 125, 126: // ← → ↓ ↑
            guard monitor.check(), !thumbnails.isEmpty else { return false }
            navigate(keyCode: keyCode)
            swallowedKeyUps.insert(keyCode)
            return true
        case 36, 76: // Return, Enter
            guard monitor.check(), let target = target(at: Geometry.mouseLocation) else { return false }
            swallowedKeyUps.insert(keyCode)
            if !isRepeat { open(target) }
            return true
        case 53: // Escape closes Mission Control.
            closeButton.hide(animated: false)
            iconOverlay.hide(animated: true)
            scheduleStateChecks()
            return false
        default:
            return false
        }
    }

    private static func baseCharacter(of event: CGEvent) -> String {
        if let nsEvent = NSEvent(cgEvent: event), let chars = nsEvent.charactersIgnoringModifiers?.lowercased(),
           chars.count == 1, chars.unicodeScalars.allSatisfy({ $0.isASCII }) {
            return chars
        }
        // Non-Latin input sources: fall back to the physical key.
        switch event.getIntegerValueField(.keyboardEventKeycode) {
        case 13: return "w"
        case 46: return "m"
        case 4: return "h"
        case 12: return "q"
        default: return ""
        }
    }

    // MARK: - Arrow-key navigation

    private func navigate(keyCode: Int64) {
        let pointer = Geometry.mouseLocation
        let current = target(at: pointer)
        let origin = current?.center ?? pointer
        let candidates = thumbnails.filter { $0.windowID != current?.windowID }
        var next = Self.neighbor(of: origin, keyCode: keyCode, among: candidates)
        if next == nil, current == nil {
            next = thumbnails.min { hypot($0.center.x - pointer.x, $0.center.y - pointer.y) < hypot($1.center.x - pointer.x, $1.center.y - pointer.y) }
        }
        guard let next else { return }
        movePointer(to: next.center)
    }

    static func neighbor(of origin: CGPoint, keyCode: Int64, among items: [Thumbnail]) -> Thumbnail? {
        var best: (thumbnail: Thumbnail, score: CGFloat)?
        for item in items {
            let dx = item.center.x - origin.x
            let dy = item.center.y - origin.y
            let primary: CGFloat
            let secondary: CGFloat
            switch keyCode {
            case 123: primary = -dx; secondary = abs(dy) // left
            case 124: primary = dx; secondary = abs(dy)  // right
            case 125: primary = dy; secondary = abs(dx)  // down (Quartz y grows downwards)
            default: primary = -dy; secondary = abs(dx)  // up
            }
            guard primary > 4 else { continue }
            let score = primary + secondary * 2
            if best == nil || score < best!.score { best = (item, score) }
        }
        return best?.thumbnail
    }

    /// Moves the pointer so Mission Control highlights the window and shows our ✕ on it.
    private func movePointer(to point: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        updateHover(at: point)
    }

    private func open(_ target: Thumbnail) {
        closeButton.hide(animated: false)
        iconOverlay.hide(animated: true)
        let element = target.element
        let center = target.center
        axQueue.async {
            if let element, AX.press(element) { return }
            DispatchQueue.main.async {
                for type in [CGEventType.leftMouseDown, .leftMouseUp] {
                    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: center, mouseButton: .left)?.post(tap: .cghidEventTap)
                }
            }
        }
        scheduleStateChecks()
    }

    // MARK: - Actions

    private func perform(_ action: WindowAction, on target: Thumbnail, verifyAt pointer: CGPoint?) {
        closeButton.hide(animated: false)
        hoverTarget = nil
        axQueue.async { [weak self] in
            var windowID = target.windowID
            var pid = target.pid
            if let pointer, let hit = ThumbnailScanner.hitTest(pointer), hit.windowID != windowID {
                Log.info("pointer is over window \(hit.windowID), not \(windowID); acting on it instead")
                windowID = hit.windowID
                pid = hit.pid
            }
            let ok = WindowActions.perform(action, windowID: windowID, pid: pid)
            DispatchQueue.main.async {
                if !ok { NSSound.beep() }
                self?.followLayoutChanges()
            }
        }
    }

    /// Mission Control re-arranges the remaining windows after one goes away; follow along.
    private func followLayoutChanges() {
        for delay in [0.12, 0.3, 0.6, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.monitor.check() else { return }
                self.requestScan()
            }
        }
    }

    private func scheduleStateChecks() {
        for delay in [0.05, 0.15, 0.35] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.monitor.check()
            }
        }
    }

    // MARK: - App icons

    func preferencesChanged() {
        if monitor.isActive { updateIconOverlay() }
    }

    private func updateIconOverlay() {
        guard prefs.showAppIcons, !groupsByApp, monitor.isActive else {
            iconOverlay.hide(animated: true)
            return
        }
        // Let Mission Control's opening animation settle before fading in.
        let age = now - sessionStart
        if !iconOverlay.isShown && age < 0.3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + (0.3 - age)) { [weak self] in self?.updateIconOverlay() }
            return
        }
        iconOverlay.update(thumbnails: thumbnails)
    }
}
