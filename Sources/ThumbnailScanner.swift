import Cocoa

/// A window as laid out by Mission Control.
struct Thumbnail: Equatable {
    let windowID: CGWindowID
    /// Thumbnail frame in Quartz global coordinates (top-left origin).
    let frame: CGRect
    let title: String
    /// e.g. "com.google.Chrome.space.1"
    let identifier: String
    let pid: pid_t
    /// Mission Control's accessibility element for the thumbnail (pressing it opens the window).
    let element: AXUIElement?

    var center: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }

    var bundleIdentifier: String? {
        guard let range = identifier.range(of: ".space.", options: .backwards) else { return nil }
        return String(identifier[..<range.lowerBound])
    }

    static func == (a: Thumbnail, b: Thumbnail) -> Bool {
        a.windowID == b.windowID && a.frame == b.frame && a.pid == b.pid
    }
}

/// Reads Mission Control's window thumbnails through the accessibility API.
///
/// While Mission Control is showing, WindowManager exposes one `AXGroup` per display
/// (identifier `mc.display`) whose children are `AXButton`s, one per window, carrying the
/// thumbnail frame and a `wid` attribute with the real window number.
///
/// Not thread-safe: use it from a single serial queue.
final class ThumbnailScanner {
    private var groups: [AXUIElement] = []
    private let ownPID = getpid()

    func reset() { groups = [] }

    func scan(displays: [CGRect]) -> [Thumbnail] {
        if groups.isEmpty || !groupsAreValid() {
            groups = findDisplayGroups(displays: displays)
        }
        guard !groups.isEmpty else { return [] }
        let owners = WindowServer.windowOwners()
        var thumbnails: [Thumbnail] = []
        for group in groups {
            for child in AX.elements(group, kAXChildrenAttribute) {
                if let thumbnail = makeThumbnail(child, owners: owners) { thumbnails.append(thumbnail) }
            }
        }
        return thumbnails
    }

    /// Exact hit test against Mission Control at a point (one accessibility round trip).
    /// Safe to call from any thread.
    static func hitTest(_ point: CGPoint) -> Thumbnail? {
        guard var element = AX.element(at: point), AX.pid(element) != getpid() else { return nil }
        for _ in 0..<3 {
            if let thumbnail = makeThumbnail(element, owners: nil) { return thumbnail }
            guard let parent = AX.element(element, kAXParentAttribute) else { break }
            element = parent
        }
        return nil
    }

    private func makeThumbnail(_ element: AXUIElement, owners: [CGWindowID: pid_t]?) -> Thumbnail? {
        Self.makeThumbnail(element, owners: owners)
    }

    private static func makeThumbnail(_ element: AXUIElement, owners: [CGWindowID: pid_t]?) -> Thumbnail? {
        let values = AX.values(element, ["wid", "AXFrame", kAXTitleAttribute, kAXIdentifierAttribute])
        guard let number = values[0] as? NSNumber, number.uint32Value != 0, let frame = AX.rect(from: values[1]) ?? AX.frame(element) else { return nil }
        let windowID = CGWindowID(number.uint32Value)
        let identifier = values[3] as? String ?? ""
        var pid = owners?[windowID] ?? WindowServer.ownerPID(of: windowID) ?? 0
        if pid == 0, let range = identifier.range(of: ".space.", options: .backwards),
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: String(identifier[..<range.lowerBound])).first {
            pid = app.processIdentifier
        }
        return Thumbnail(windowID: windowID, frame: frame, title: values[2] as? String ?? "", identifier: identifier, pid: pid, element: element)
    }

    private func groupsAreValid() -> Bool {
        groups.allSatisfy { AX.string($0, kAXRoleAttribute) != nil }
    }

    private func findDisplayGroups(displays: [CGRect]) -> [AXUIElement] {
        var found: [AXUIElement] = []
        var foundFrames: [CGRect] = []
        for d in displays {
            let probes = [
                CGPoint(x: d.midX, y: d.minY + 140), CGPoint(x: d.minX + 40, y: d.minY + 140), CGPoint(x: d.maxX - 40, y: d.minY + 140),
                CGPoint(x: d.midX, y: d.midY), CGPoint(x: d.minX + 40, y: d.midY), CGPoint(x: d.maxX - 40, y: d.midY),
                CGPoint(x: d.midX, y: d.minY + 15),
            ]
            for point in probes {
                guard let hit = AX.element(at: point), AX.pid(hit) != ownPID, let group = displayGroup(containing: hit) else { continue }
                let frame = AX.frame(group) ?? .zero
                if !foundFrames.contains(frame) {
                    found.append(group)
                    foundFrames.append(frame)
                }
                break
            }
        }
        return found
    }

    private func displayGroup(containing element: AXUIElement) -> AXUIElement? {
        var current: AXUIElement? = element
        for _ in 0..<6 {
            guard let c = current else { return nil }
            if AX.string(c, kAXIdentifierAttribute) == "mc.display" { return c }
            current = AX.element(c, kAXParentAttribute)
        }
        return nil
    }
}
