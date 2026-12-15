import Cocoa

/// The ✕ button shown on the top-left corner of the window under the pointer in Mission Control.
///
/// While Mission Control is up, the window server animates any of our windows that change position
/// (it slides for about half a second, and clicks land where it is drawn). So instead of moving one
/// window around, every new position gets a fresh panel and the old one is ordered out.
@MainActor
final class CloseButton {
    static let diameter: CGFloat = 28
    fileprivate static let padding: CGFloat = 6
    static var side: CGFloat { diameter + padding * 2 }

    var onClick: (() -> Void)?
    private(set) var isShown = false
    private(set) var targetWindowID: CGWindowID?
    private var panel: CloseButtonPanel?
    private var panelFrame: CGRect = .zero

    /// Whether a point (Quartz coordinates) is on the visible button.
    func buttonContains(_ point: CGPoint) -> Bool {
        guard isShown else { return false }
        let radius = Self.diameter / 2 + 3
        return hypot(point.x - panelFrame.midX, point.y - panelFrame.midY) <= radius
    }

    /// Shows the button centred near the top-left corner of `thumbnailFrame` (Quartz coordinates).
    func show(for thumbnailFrame: CGRect, windowID: CGWindowID) {
        targetWindowID = windowID
        let side = Self.side
        let inset: CGFloat = 4
        var rect = CGRect(x: thumbnailFrame.minX + inset - side / 2, y: thumbnailFrame.minY + inset - side / 2, width: side, height: side)
        if let screen = Geometry.displayBounds(containing: CGPoint(x: thumbnailFrame.midX, y: thumbnailFrame.midY)) {
            rect.origin.x = min(max(rect.minX, screen.minX - Self.padding + 2), screen.maxX - side)
            rect.origin.y = min(max(rect.minY, screen.minY - Self.padding + 2), screen.maxY - side)
        }
        rect.origin = CGPoint(x: rect.minX.rounded(), y: rect.minY.rounded())
        if isShown, let panel, rect == panelFrame {
            panel.syncHoverWithPointer()
            return
        }
        let appearing = !isShown
        panel?.orderOut(nil)
        let fresh = CloseButtonPanel(frame: Geometry.cocoaRect(fromCG: rect))
        fresh.onClick = { [weak self] in self?.onClick?() }
        fresh.alphaValue = appearing ? 0 : 1
        fresh.orderFrontRegardless()
        fresh.syncHoverWithPointer()
        panel = fresh
        panelFrame = rect
        isShown = true
        if appearing {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                fresh.animator().alphaValue = 1
            }
        }
    }

    func hide(animated: Bool) {
        guard isShown else { return }
        isShown = false
        targetWindowID = nil
        guard let old = panel else { return }
        panel = nil
        guard animated else {
            old.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.1
            old.animator().alphaValue = 0
        }, completionHandler: {
            old.orderOut(nil)
        })
    }
}

/// A borderless, non-activating panel: clicking it does not take focus away from Mission Control.
/// `.stationary` keeps Mission Control from shrinking it into a thumbnail of its own.
private final class CloseButtonPanel: NSPanel {
    var onClick: (() -> Void)?
    private let button: CloseButtonView

    init(frame: NSRect) {
        button = CloseButtonView(frame: NSRect(origin: .zero, size: frame.size), diameter: CloseButton.diameter)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = true
        isExcludedFromWindowsMenu = true
        contentView = button
        button.onClick = { [weak self] in self?.onClick?() }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func syncHoverWithPointer() { button.syncHoverWithPointer() }
}

/// Draws the round close button and tracks hover/press.
final class CloseButtonView: NSView {
    var onClick: (() -> Void)?
    private let diameter: CGFloat
    private var hovered = false { didSet { if hovered != oldValue { needsDisplay = true } } }
    private var pressed = false { didSet { if pressed != oldValue { needsDisplay = true } } }
    private var trackingArea: NSTrackingArea?

    init(frame: NSRect, diameter: CGFloat) {
        self.diameter = diameter
        super.init(frame: frame)
        setAccessibilityRole(.button)
        setAccessibilityLabel(L("Close Window"))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var circle: NSRect {
        NSRect(x: (bounds.width - diameter) / 2, y: (bounds.height - diameter) / 2, width: diameter, height: diameter)
    }

    private func isInside(_ point: NSPoint) -> Bool {
        let c = NSPoint(x: circle.midX, y: circle.midY)
        return hypot(point.x - c.x, point.y - c.y) <= diameter / 2 + 3
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    func syncHoverWithPointer() {
        pressed = false
        guard let window else { return }
        hovered = isInside(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovered = isInside(convert(event.locationInWindow, from: nil)) }
    override func mouseMoved(with event: NSEvent) { hovered = isInside(convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview else { return nil }
        return isInside(convert(point, from: superview)) ? self : nil
    }

    override func mouseDown(with event: NSEvent) { pressed = true }

    override func mouseDragged(with event: NSEvent) {
        pressed = isInside(convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        let inside = isInside(convert(event.locationInWindow, from: nil))
        pressed = false
        if inside { onClick?() }
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = circle.insetBy(dx: 1, dy: 1)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 5
        shadow.shadowOffset = NSSize(width: 0, height: -1.5)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.5)
        shadow.set()
        let fill: NSColor
        if pressed {
            fill = NSColor(srgbRed: 0.72, green: 0.16, blue: 0.14, alpha: 1)
        } else if hovered {
            fill = NSColor(srgbRed: 0.94, green: 0.27, blue: 0.23, alpha: 1)
        } else {
            fill = NSColor(srgbRed: 0.13, green: 0.13, blue: 0.14, alpha: 0.94)
        }
        fill.setFill()
        NSBezierPath(ovalIn: r).fill()
        NSGraphicsContext.restoreGraphicsState()

        let rim = NSBezierPath(ovalIn: r.insetBy(dx: 0.75, dy: 0.75))
        rim.lineWidth = 1.5
        NSColor.white.withAlphaComponent(0.92).setStroke()
        rim.stroke()

        let inset = r.width * 0.33
        let cross = NSBezierPath()
        cross.move(to: NSPoint(x: r.minX + inset, y: r.minY + inset))
        cross.line(to: NSPoint(x: r.maxX - inset, y: r.maxY - inset))
        cross.move(to: NSPoint(x: r.minX + inset, y: r.maxY - inset))
        cross.line(to: NSPoint(x: r.maxX - inset, y: r.minY + inset))
        cross.lineWidth = 2.2
        cross.lineCapStyle = .round
        NSColor.white.setStroke()
        cross.stroke()
    }
}
