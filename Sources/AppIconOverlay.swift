import Cocoa

/// Shows each window's app icon and name under its thumbnail, for when Mission Control does not
/// group windows by application. One click-through panel per display.
final class AppIconOverlay {
    private var panels: [CGDirectDisplayID: IconOverlayPanel] = [:]
    private(set) var isShown = false

    func update(thumbnails: [Thumbnail]) {
        let displays = Geometry.displays()
        var byDisplay: [CGDirectDisplayID: [Thumbnail]] = [:]
        for thumbnail in thumbnails {
            if let display = displays.first(where: { $0.bounds.contains(thumbnail.center) }) {
                byDisplay[display.id, default: []].append(thumbnail)
            }
        }
        let appearing = !isShown
        isShown = true
        for display in displays {
            let panel = panels[display.id] ?? {
                let p = IconOverlayPanel()
                panels[display.id] = p
                return p
            }()
            let frame = Geometry.cocoaRect(fromCG: display.bounds)
            if panel.frame != frame { panel.setFrame(frame, display: false) }
            panel.layoutTiles(for: byDisplay[display.id] ?? [], displayBounds: display.bounds, animated: !appearing)
            if appearing {
                panel.alphaValue = 0
                panel.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    panel.animator().alphaValue = 1
                }
            } else {
                panel.orderFrontRegardless()
            }
        }
        for (id, panel) in panels where !displays.contains(where: { $0.id == id }) {
            panel.orderOut(nil)
            panels[id] = nil
        }
        if appearing { Log.info("showing app icon overlay on \(displays.count) screens") }
    }

    func hide(animated: Bool) {
        guard isShown else { return }
        isShown = false
        for panel in panels.values {
            guard animated else {
                panel.orderOut(nil)
                panel.removeAllTiles()
                continue
            }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.15
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self, weak panel] in
                guard let self, let panel, !self.isShown else { return }
                panel.orderOut(nil)
                panel.removeAllTiles()
            })
        }
    }
}

private final class IconOverlayPanel: NSPanel {
    private var tiles: [CGWindowID: AppIconTile] = [:]

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Above the thumbnails (layer 0) but below Mission Control's title badge (layer 2) and the Dock.
        level = NSWindow.Level(rawValue: 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        ignoresMouseEvents = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        let content = NSView()
        content.wantsLayer = true
        contentView = content
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func removeAllTiles() {
        tiles.values.forEach { $0.removeFromSuperview() }
        tiles.removeAll()
    }

    func layoutTiles(for thumbnails: [Thumbnail], displayBounds: CGRect, animated: Bool) {
        guard let content = contentView else { return }
        var seen = Set<CGWindowID>()
        for thumbnail in thumbnails {
            seen.insert(thumbnail.windowID)
            let tile: AppIconTile
            if let existing = tiles[thumbnail.windowID], existing.pid == thumbnail.pid {
                tile = existing
            } else {
                tiles[thumbnail.windowID]?.removeFromSuperview()
                tile = AppIconTile(pid: thumbnail.pid, bundleIdentifier: thumbnail.bundleIdentifier)
                tiles[thumbnail.windowID] = tile
            }
            let iconSize: CGFloat = thumbnail.frame.width < 160 ? 34 : 46
            let size = tile.layout(iconSize: iconSize, maxWidth: max(120, min(240, thumbnail.frame.width + 40)))
            // Icon centre sits on the bottom edge of the thumbnail; the name goes underneath.
            let topCG = thumbnail.frame.maxY - iconSize / 2
            let localX = thumbnail.frame.midX - displayBounds.minX - size.width / 2
            let localYFromTop = topCG - displayBounds.minY
            let frame = NSRect(x: localX.rounded(), y: (displayBounds.height - localYFromTop - size.height).rounded(), width: size.width, height: size.height)
            if tile.superview == nil {
                tile.frame = frame
                content.addSubview(tile)
            } else if tile.frame != frame {
                if animated {
                    NSAnimationContext.runAnimationGroup { context in
                        context.duration = 0.2
                        tile.animator().frame = frame
                    }
                } else {
                    tile.frame = frame
                }
            }
        }
        for (id, tile) in tiles where !seen.contains(id) {
            tile.removeFromSuperview()
            tiles[id] = nil
        }
    }
}

private final class AppIconTile: NSView {
    let pid: pid_t
    private let imageView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let labelBackground = NSView()

    init(pid: pid_t, bundleIdentifier: String?) {
        self.pid = pid
        super.init(frame: .zero)
        let app = NSRunningApplication(processIdentifier: pid)
        var icon = app?.icon
        var name = app?.localizedName
        if icon == nil || name == nil, let bundleIdentifier,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            icon = icon ?? NSWorkspace.shared.icon(forFile: url.path)
            name = name ?? FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        imageView.image = icon ?? NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.shadow = {
            let s = NSShadow()
            s.shadowBlurRadius = 6
            s.shadowOffset = NSSize(width: 0, height: -2)
            s.shadowColor = NSColor.black.withAlphaComponent(0.55)
            return s
        }()
        label.stringValue = name ?? ""
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .white
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        labelBackground.wantsLayer = true
        labelBackground.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        labelBackground.layer?.cornerRadius = 6
        addSubview(imageView)
        addSubview(labelBackground)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Lays out subviews and returns the tile size.
    func layout(iconSize: CGFloat, maxWidth: CGFloat) -> NSSize {
        let hasName = !label.stringValue.isEmpty
        // Let the text field measure itself (its cell adds padding around the glyphs).
        label.sizeToFit()
        let natural = label.frame.size
        let textWidth = hasName ? min(ceil(natural.width) + 2, maxWidth - 16) : 0
        let textHeight = ceil(natural.height)
        let pillWidth = hasName ? textWidth + 12 : 0
        let pillHeight: CGFloat = hasName ? textHeight + 4 : 0
        let gap: CGFloat = hasName ? 3 : 0
        let width = max(iconSize, pillWidth)
        let height = iconSize + gap + pillHeight
        imageView.frame = NSRect(x: (width - iconSize) / 2, y: height - iconSize, width: iconSize, height: iconSize)
        if hasName {
            labelBackground.frame = NSRect(x: (width - pillWidth) / 2, y: 0, width: pillWidth, height: pillHeight)
            label.frame = NSRect(x: (width - textWidth) / 2, y: 2, width: textWidth, height: textHeight)
        }
        return NSSize(width: ceil(width), height: ceil(height))
    }
}
