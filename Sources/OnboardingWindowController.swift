import Cocoa

/// First-run window: grant Accessibility and choose whether to start at login.
@MainActor
final class OnboardingWindowController: NSWindowController, NSWindowDelegate {
    var onAccessibilityGranted: (() -> Void)?

    private let allowButton = NSButton(title: L("Allow…"), target: nil, action: nil)
    private let allowedLabel = NSTextField(labelWithString: "✓ " + L("Allowed"))
    private let loginSwitch = NSSwitch()
    private let footer = NSTextField(labelWithString: "")
    private let doneButton = NSButton(title: L("Done"), target: nil, action: nil)
    private var pollTimer: Timer?
    private var dragPanel: AccessibilityDragPanel?
    private var wasTrusted = AX.isTrusted

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 480),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.title = L("Welcome to Mission Control Extras")
        self.init(window: window)
        window.delegate = self
        buildContent()
    }

    func present() {
        refresh()
        startPolling()
        if let window, !window.isVisible { window.center() }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func refresh() {
        let trusted = AX.isTrusted
        allowButton.isHidden = trusted
        allowedLabel.isHidden = !trusted
        loginSwitch.state = LaunchAtLogin.isEnabled ? .on : .off
        footer.stringValue = trusted ? L("Ready whenever you open Mission Control") : L("Allow Accessibility access to get started.")
        footer.textColor = trusted ? .systemGreen : .secondaryLabelColor
        if trusted && !wasTrusted {
            wasTrusted = true
            dragPanel?.orderOut(nil)
            dragPanel = nil
            onAccessibilityGranted?()
            // Come back to the front so the user sees it worked.
            NSApp.activate()
            window?.makeKeyAndOrderFront(nil)
        }
    }

    private func startPolling() {
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    func windowWillClose(_ notification: Notification) {
        pollTimer?.invalidate()
        pollTimer = nil
        dragPanel?.orderOut(nil)
        dragPanel = nil
    }

    // MARK: - Actions

    @objc private func allowAccessibility() {
        AX.requestTrust()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
            self?.showDragPanel()
        }
    }

    private func showDragPanel() {
        guard !AX.isTrusted else { return }
        let panel = dragPanel ?? AccessibilityDragPanel()
        panel.onClose = { [weak self] in
            self?.dragPanel?.orderOut(nil)
            self?.dragPanel = nil
        }
        dragPanel = panel
        panel.present()
    }

    @objc private func toggleLogin() {
        LaunchAtLogin.setEnabled(loginSwitch.state == .on)
        if LaunchAtLogin.needsApproval { LaunchAtLogin.openSystemSettings() }
        refresh()
    }

    @objc private func done() {
        window?.close()
    }

    // MARK: - Layout

    private func buildContent() {
        guard let window else { return }
        let content = NSVisualEffectView()
        content.material = .windowBackground
        content.blendingMode = .behindWindow
        content.state = .active
        window.contentView = content

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 84).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 84).isActive = true

        let title = NSTextField(labelWithString: L("Welcome to Mission Control Extras"))
        title.font = .systemFont(ofSize: 24, weight: .bold)
        title.alignment = .center

        let subtitle = NSTextField(labelWithString: L("Two quick steps and you're ready to go."))
        subtitle.font = .systemFont(ofSize: 14)
        subtitle.textColor = .secondaryLabelColor
        subtitle.alignment = .center

        allowButton.bezelStyle = .push
        allowButton.controlSize = .large
        allowButton.target = self
        allowButton.action = #selector(allowAccessibility)
        allowedLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        allowedLabel.textColor = .systemGreen
        let accessibilityAccessory = NSStackView(views: [allowButton, allowedLabel])
        accessibilityAccessory.orientation = .horizontal

        loginSwitch.target = self
        loginSwitch.action = #selector(toggleLogin)

        let accessibilityRow = OnboardingRow(symbol: "accessibility", tint: .systemBlue, title: L("Accessibility"),
                                             detail: L("Needed to find and close windows in Mission Control."), accessory: accessibilityAccessory)
        let loginRow = OnboardingRow(symbol: "power", tint: .systemGreen, title: L("Start at Login"),
                                     detail: L("Mission Control Extras works best when it starts at login, so it can automatically detect when Mission Control is shown."),
                                     accessory: loginSwitch)
        let card = OnboardingCard(rows: [accessibilityRow, loginRow])

        footer.font = .systemFont(ofSize: 13, weight: .medium)
        footer.alignment = .center

        doneButton.bezelStyle = .push
        doneButton.controlSize = .large
        doneButton.keyEquivalent = "\r"
        doneButton.target = self
        doneButton.action = #selector(done)

        let stack = NSStackView(views: [icon, title, subtitle, card, footer, doneButton])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 8
        stack.setCustomSpacing(14, after: icon)
        stack.setCustomSpacing(22, after: subtitle)
        stack.setCustomSpacing(18, after: card)
        stack.setCustomSpacing(14, after: footer)
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            content.widthAnchor.constraint(equalToConstant: 560),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 44),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -32),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -26),
            card.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        content.layoutSubtreeIfNeeded()
        window.setContentSize(content.fittingSize)
    }
}

/// A rounded card holding the onboarding rows.
private final class OnboardingCard: NSBox {
    init(rows: [NSView]) {
        super.init(frame: .zero)
        boxType = .custom
        cornerRadius = 12
        borderWidth = 1
        borderColor = .separatorColor
        fillColor = .controlBackgroundColor
        titlePosition = .noTitle
        contentViewMargins = .zero
        translatesAutoresizingMaskIntoConstraints = false
        var views: [NSView] = []
        for (index, row) in rows.enumerated() {
            if index > 0 {
                let divider = NSBox()
                divider.boxType = .separator
                views.append(divider)
            }
            views.append(row)
        }
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView?.addSubview(stack)
        if let contentView {
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
                stack.topAnchor.constraint(equalTo: contentView.topAnchor),
                stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            ])
        }
        for view in views {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

private final class OnboardingRow: NSView {
    init(symbol: String, tint: NSColor, title: String, detail: String, accessory: NSView) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let circle = IconCircle(symbol: symbol, tint: tint)
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        let detailLabel = NSTextField(wrappingLabelWithString: detail)
        detailLabel.font = .systemFont(ofSize: 12)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.preferredMaxLayoutWidth = 290
        detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let texts = NSStackView(views: [titleLabel, detailLabel])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 3

        accessory.setContentHuggingPriority(.required, for: .horizontal)
        accessory.setContentCompressionResistancePriority(.required, for: .horizontal)

        let row = NSStackView(views: [circle, texts, accessory])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 14
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

private final class IconCircle: NSView {
    private let tint: NSColor

    init(symbol: String, tint: NSColor) {
        self.tint = tint
        super.init(frame: NSRect(x: 0, y: 0, width: 36, height: 36))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 36).isActive = true
        heightAnchor.constraint(equalToConstant: 36).isActive = true
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        let imageView = NSImageView(image: image ?? NSImage())
        imageView.contentTintColor = .white
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ dirtyRect: NSRect) {
        tint.setFill()
        NSBezierPath(ovalIn: bounds).fill()
    }
}
