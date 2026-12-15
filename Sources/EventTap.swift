import Cocoa

/// A Quartz event tap installed on the main run loop.
final class EventTap {
    /// Return nil to swallow the event (ignored for listen-only taps).
    typealias Handler = (CGEventType, CGEvent) -> Unmanaged<CGEvent>?

    private let mask: CGEventMask
    private let listenOnly: Bool
    private let handler: Handler
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var wantsEnabled = true

    init(events: [CGEventType], listenOnly: Bool, handler: @escaping Handler) {
        self.mask = events.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        self.listenOnly = listenOnly
        self.handler = handler
    }

    deinit { stop() }

    /// Fails when the app is not trusted for accessibility.
    func start() -> Bool {
        guard port == nil else { return true }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                           place: .headInsertEventTap,
                                           options: listenOnly ? .listenOnly : .defaultTap,
                                           eventsOfInterest: mask,
                                           callback: eventTapCallback,
                                           userInfo: refcon) else { return false }
        self.port = port
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.source = source
        CGEvent.tapEnable(tap: port, enable: wantsEnabled)
        return true
    }

    func stop() {
        if let port { CGEvent.tapEnable(tap: port, enable: false); CFMachPortInvalidate(port) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        port = nil
        source = nil
    }

    var isEnabled: Bool {
        get { wantsEnabled }
        set {
            wantsEnabled = newValue
            if let port { CGEvent.tapEnable(tap: port, enable: newValue) }
        }
    }

    fileprivate func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Also delivered when we disable the tap ourselves; only revive taps that should be on.
            if let port, wantsEnabled {
                Log.info("event tap was disabled by the system (\(type == .tapDisabledByTimeout ? "timeout" : "user input")), re-enabling")
                CGEvent.tapEnable(tap: port, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }
        return handler(type, event)
    }
}

private func eventTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<EventTap>.fromOpaque(refcon).takeUnretainedValue()
    return tap.handle(type, event)
}
