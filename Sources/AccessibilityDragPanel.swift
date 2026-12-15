import Cocoa

/// A small floating helper shown next to System Settings: drag the app icon into the
/// Accessibility list if the app is not listed there yet.
@MainActor
final class AccessibilityDragPanel: NSPanel {
    var onClose: (() -> Void)?
    private var repositionTimer: Timer?
    private var repositionCount = 0
    private static let size = NSSize(width: 470, height: 92)

    init() {
        super.init(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: Self.size))
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 14
        background.layer?.masksToBounds = true
        contentView = background

        let tile = DragTile()
        let text = NSTextField(wrappingLabelWithString: String(format: L("Drag %1$@ to the list above to allow %2$@"), "Mission Control Extras", L("Accessibility")))
        text.font = .systemFont(ofSize: 13, weight: .medium)
        text.preferredMaxLayoutWidth = 280
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let close = NSButton(title: L("Close"), target: self, action: #selector(closePanel))
        close.bezelStyle = .push
        close.setContentHuggingPriority(.required, for: .horizontal)

        let stack = NSStackView(views: [tile, text, close])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -16),
            stack.centerYAnchor.constraint(equalTo: background.centerYAnchor),
        ])
    }

    override var canBecomeKey: Bool { false }

    func present() {
        reposition()
        orderFrontRegardless()
        // System Settings takes a moment to open (and may move); follow it for a few seconds.
        repositionTimer?.invalidate()
        repositionCount = 0
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.repositionCount += 1
                self.reposition()
                if self.repositionCount >= 12 { timer.invalidate() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        repositionTimer = timer
    }

    override func orderOut(_ sender: Any?) {
        repositionTimer?.invalidate()
        repositionTimer = nil
        super.orderOut(sender)
    }

    @objc private func closePanel() {
        orderOut(nil)
        onClose?()
    }

    private func reposition() {
        let size = frame.size
        var settingsBounds: CGRect?
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences") {
            for window in WindowServer.windows(ownedBy: app.processIdentifier) where window.layer == 0 {
                if window.bounds.width > 300 && window.bounds.height > 300 {
                    settingsBounds = window.bounds
                    break
                }
            }
            if settingsBounds != nil { break }
        }
        var rect: CGRect
        if let settings = settingsBounds {
            rect = CGRect(x: settings.midX - size.width / 2, y: settings.maxY + 10, width: size.width, height: size.height)
            if let screen = Geometry.displayBounds(containing: CGPoint(x: settings.midX, y: settings.midY)), rect.maxY > screen.maxY - 8 {
                rect.origin.y = settings.maxY - size.height - 16
            }
        } else {
            let main = CGDisplayBounds(CGMainDisplayID())
            rect = CGRect(x: main.midX - size.width / 2, y: main.maxY - size.height - 140, width: size.width, height: size.height)
        }
        setFrame(Geometry.cocoaRect(fromCG: rect), display: true)
    }
}

/// The draggable app icon (dragging it drops the app bundle URL).
private final class DragTile: NSView, NSDraggingSource {
    private let imageView = NSImageView(image: NSApp.applicationIconImage)

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 56, height: 56))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 56).isActive = true
        heightAnchor.constraint(equalToConstant: 56).isActive = true
        imageView.frame = bounds
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.autoresizingMask = [.width, .height]
        addSubview(imageView)
        toolTip = "Mission Control Extras"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
        item.setDraggingFrame(bounds, contents: NSApp.applicationIconImage)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}
