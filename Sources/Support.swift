import Cocoa
import ApplicationServices
import os

// MARK: - Logging

enum Log {
    private static let logger = Logger(subsystem: "local.MissionControlExtras", category: "app")
    /// Set MCE_DEBUG=1 in the environment to mirror log lines to stderr while developing.
    private static let mirrorToStderr = ProcessInfo.processInfo.environment["MCE_DEBUG"] != nil

    static func info(_ message: @autoclosure () -> String) {
        let text = message()
        logger.info("\(text, privacy: .public)")
        mirror(text)
    }

    /// Development-only detail (stderr with MCE_DEBUG=1; not sent to the system log).
    static func debug(_ message: @autoclosure () -> String) {
        guard mirrorToStderr else { return }
        mirror(message())
    }

    static func error(_ message: @autoclosure () -> String) {
        let text = message()
        logger.error("\(text, privacy: .public)")
        mirror("ERROR " + text)
    }

    private static func mirror(_ text: String) {
        guard mirrorToStderr else { return }
        let stamp = String(format: "%.3f", ProcessInfo.processInfo.systemUptime)
        FileHandle.standardError.write(Data("[\(stamp)] \(text)\n".utf8))
    }
}

func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }

// MARK: - Geometry

/// Quartz ("CG") global coordinates have their origin at the top-left of the main display with y growing
/// downwards; AppKit uses the bottom-left of the main display with y growing upwards.
enum Geometry {
    static var mainDisplayHeight: CGFloat { CGDisplayBounds(CGMainDisplayID()).height }

    static func cocoaRect(fromCG r: CGRect) -> NSRect {
        NSRect(x: r.minX, y: mainDisplayHeight - r.maxY, width: r.width, height: r.height)
    }

    static func cgRect(fromCocoa r: NSRect) -> CGRect {
        CGRect(x: r.minX, y: mainDisplayHeight - r.maxY, width: r.width, height: r.height)
    }

    static func displays() -> [(id: CGDirectDisplayID, bounds: CGRect)] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { ($0, CGDisplayBounds($0)) }
    }

    static func displayBounds(containing point: CGPoint) -> CGRect? {
        displays().first { $0.bounds.contains(point) }?.bounds
    }

    static var mouseLocation: CGPoint { CGEvent(source: nil)?.location ?? .zero }
}

// MARK: - Accessibility helpers

@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ windowID: UnsafeMutablePointer<CGWindowID>) -> AXError

enum AX {
    /// Shared system-wide element used for hit testing. A short messaging timeout keeps a hung app
    /// from stalling us.
    nonisolated(unsafe) static let systemWide: AXUIElement = {
        let element = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(element, 1.0)
        return element
    }()

    static func application(_ pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 1.0)
        return element
    }

    static func raw(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        raw(element, attribute) as? String
    }

    static func bool(_ element: AXUIElement, _ attribute: String) -> Bool? {
        (raw(element, attribute) as? NSNumber)?.boolValue
    }

    static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let value = raw(element, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    static func elements(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
        guard let array = raw(element, attribute) as? [AnyObject] else { return [] }
        return array.compactMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
    }

    static func rect(from value: CFTypeRef?) -> CGRect? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let axValue = value as! AXValue
        guard AXValueGetType(axValue) == .cgRect else { return nil }
        var rect = CGRect.zero
        return AXValueGetValue(axValue, .cgRect, &rect) ? rect : nil
    }

    static func frame(_ element: AXUIElement) -> CGRect? {
        if let rect = rect(from: raw(element, "AXFrame")) { return rect }
        guard let p = raw(element, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
              let s = raw(element, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    /// Fetches several attributes in one round trip. Missing attributes come back as nil.
    static func values(_ element: AXUIElement, _ attributes: [String]) -> [CFTypeRef?] {
        var result: CFArray?
        let error = AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &result)
        guard error == .success, let array = result as [AnyObject]?, array.count == attributes.count else {
            return attributes.map { raw(element, $0) }
        }
        return array.map { value in
            if CFGetTypeID(value) == AXValueGetTypeID(), AXValueGetType(value as! AXValue) == .axError { return nil }
            if value is NSNull { return nil }
            return value
        }
    }

    static func windowID(_ element: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        guard _AXUIElementGetWindow(element, &id) == .success, id != 0 else { return nil }
        return id
    }

    static func pid(_ element: AXUIElement) -> pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        return pid
    }

    static func element(at point: CGPoint) -> AXUIElement? {
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &element) == .success else { return nil }
        return element
    }

    @discardableResult
    static func press(_ element: AXUIElement) -> Bool {
        AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }

    @discardableResult
    static func set(_ element: AXUIElement, _ attribute: String, _ value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(element, attribute as CFString, value) == .success
    }

    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt (and adds the app to the Accessibility list) if not yet trusted.
    @discardableResult
    static func requestTrust() -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
}

// MARK: - Window server helpers

enum WindowServer {
    /// Owner PID of each on-screen window.
    static func windowOwners() -> [CGWindowID: pid_t] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as NSArray? else { return [:] }
        var owners: [CGWindowID: pid_t] = [:]
        for case let info as NSDictionary in list {
            if let number = info[kCGWindowNumber] as? NSNumber, let pid = info[kCGWindowOwnerPID] as? NSNumber {
                owners[number.uint32Value] = pid.int32Value
            }
        }
        return owners
    }

    static func ownerPID(of windowID: CGWindowID) -> pid_t? {
        guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], windowID) as? [[String: Any]],
              let info = list.first, let pid = info[kCGWindowOwnerPID as String] as? Int else { return nil }
        return pid_t(pid)
    }

    static func windows(ownedBy pid: pid_t) -> [(id: CGWindowID, bounds: CGRect, layer: Int)] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap { info in
            guard (info[kCGWindowOwnerPID as String] as? Int).map(pid_t.init) == pid,
                  let number = info[kCGWindowNumber as String] as? Int,
                  let dict = info[kCGWindowBounds as String],
                  let bounds = CGRect(dictionaryRepresentation: dict as! CFDictionary) else { return nil }
            return (CGWindowID(number), bounds, info[kCGWindowLayer as String] as? Int ?? 0)
        }
    }
}
