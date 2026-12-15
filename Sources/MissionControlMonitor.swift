import Cocoa

/// Detects whether Mission Control is on screen.
///
/// On current macOS, Mission Control is drawn by the WindowManager process. While it is showing,
/// WindowManager puts a full-screen "shield" window at the utility window level (19) on every display.
/// Only window owner/level/bounds are read, so no Screen Recording permission is needed.
@MainActor
final class MissionControlMonitor {
    private(set) var isActive = false
    private(set) var lastCheck: TimeInterval = 0

    /// Called on the main thread when Mission Control appears or disappears.
    var onChange: ((Bool) -> Void)?
    /// Called on the main thread after every periodic check while Mission Control is showing.
    var onActiveTick: (() -> Void)?

    private var timer: Timer?
    private var windowManager: NSRunningApplication?
    private let shieldLevel = Int(CGWindowLevelForKey(.utilityWindow))

    func start() {
        guard timer == nil else { return }
        check()
        schedule()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func schedule() {
        timer?.invalidate()
        // Poll slowly while idle, quickly while Mission Control is open so we notice it closing.
        let interval: TimeInterval = isActive ? 0.1 : 0.25
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.check()
                if self.isActive { self.onActiveTick?() }
            }
        }
        timer.tolerance = interval * 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Performs a fresh check (about half a millisecond) and returns the current state.
    @discardableResult
    func check() -> Bool {
        let active = detect()
        lastCheck = ProcessInfo.processInfo.systemUptime
        if active != isActive {
            isActive = active
            Log.info("Mission Control \(active ? "shown" : "hidden")")
            if timer != nil { schedule() }
            onChange?(active)
        }
        return active
    }

    /// Re-checks only if the last check is older than `maxAge` seconds.
    @discardableResult
    func check(ifOlderThan maxAge: TimeInterval) -> Bool {
        if ProcessInfo.processInfo.systemUptime - lastCheck > maxAge { return check() }
        return isActive
    }

    private var windowManagerPID: pid_t? {
        if let app = windowManager, !app.isTerminated { return app.processIdentifier }
        windowManager = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first
        return windowManager?.processIdentifier
    }

    /// Fingerprint of where windows are drawn. In Mission Control the window server reports each
    /// window's on-screen (scaled) bounds, so this changes whenever Mission Control re-arranges them.
    private(set) var layoutSignature = 0
    /// Called on the main thread when Mission Control moves windows around (e.g. after one closes).
    var onLayoutChange: (() -> Void)?
    private let ownPID = getpid()

    private func detect() -> Bool {
        // Read the list as NSArray/NSDictionary: bridging every entry to Swift dictionaries costs
        // more than the call itself, and this runs several times a second.
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as NSArray? else { return false }
        let wmPID = windowManagerPID
        let wantsLayout = isActive
        var active = false
        var hasher = Hasher()
        for case let info as NSDictionary in list {
            let layer = (info[kCGWindowLayer] as? NSNumber)?.intValue ?? -1
            // Windows come front to back by level, so nothing further down can be the shield.
            if !wantsLayout && layer < shieldLevel { break }
            guard layer == shieldLevel || (wantsLayout && layer == 0) else { continue }
            let pid = (info[kCGWindowOwnerPID] as? NSNumber)?.int32Value
            let isWindowManager = (wmPID != nil && pid == wmPID) || (info[kCGWindowOwnerName] as? String) == "WindowManager"
            guard let dict = info[kCGWindowBounds] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict as CFDictionary) else { continue }
            if layer == shieldLevel {
                if isWindowManager && bounds.width >= 300 && bounds.height >= 300 { active = true }
            } else if !isWindowManager && pid != ownPID {
                hasher.combine((info[kCGWindowNumber] as? NSNumber)?.intValue ?? 0)
                hasher.combine(Int(bounds.minX.rounded()))
                hasher.combine(Int(bounds.minY.rounded()))
                hasher.combine(Int(bounds.width.rounded()))
                hasher.combine(Int(bounds.height.rounded()))
            }
        }
        let signature = hasher.finalize()
        if active && isActive && signature != layoutSignature {
            layoutSignature = signature
            onLayoutChange?()
        } else {
            layoutSignature = signature
        }
        return active
    }
}
