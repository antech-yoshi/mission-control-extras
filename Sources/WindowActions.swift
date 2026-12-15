import Cocoa

/// Performs window/app actions through the accessibility API.
/// Window-level actions run on the caller's (background) queue; app-level ones hop to the main thread.
enum WindowActions {
    private static let cancelTitles: Set<String> = [
        "cancel", "キャンセル", "abbrechen", "annuler", "annulla", "cancelar", "取消", "취소",
        "отменить", "annuleren", "anuluj", "скасувати", "avbryt", "annuller", "peruuta", "zrušit", "iptal",
    ]

    /// Returns false when nothing could be done (the caller beeps).
    static func perform(_ action: WindowAction, windowID: CGWindowID, pid: pid_t) -> Bool {
        guard pid > 0 else { return false }
        switch action {
        case .close:
            guard let window = axWindow(pid: pid, windowID: windowID) else {
                Log.error("close: no AX window \(windowID) for pid \(pid)")
                return false
            }
            let ok = close(window)
            Log.info("close window \(windowID) (pid \(pid)) -> \(ok)")
            return ok
        case .closeAll:
            let count = closeAll(pid: pid)
            Log.info("closed \(count) windows of pid \(pid)")
            return count > 0
        case .minimize:
            guard let window = axWindow(pid: pid, windowID: windowID) else { return false }
            let ok = minimize(window)
            Log.info("minimize window \(windowID) -> \(ok)")
            return ok
        case .hideApp:
            DispatchQueue.main.async {
                let ok = NSRunningApplication(processIdentifier: pid)?.hide() ?? false
                Log.info("hide pid \(pid) -> \(ok)")
            }
            return true
        case .hideOthers:
            DispatchQueue.main.async {
                let me = NSRunningApplication.current.processIdentifier
                for app in NSWorkspace.shared.runningApplications
                where app.activationPolicy == .regular && app.processIdentifier != pid && app.processIdentifier != me && !app.isHidden {
                    app.hide()
                }
                Log.info("hid apps other than pid \(pid)")
            }
            return true
        case .quitApp:
            guard let app = NSRunningApplication(processIdentifier: pid),
                  app.bundleIdentifier != "com.apple.finder",
                  app.processIdentifier != NSRunningApplication.current.processIdentifier else { return false }
            DispatchQueue.main.async {
                let ok = app.terminate()
                Log.info("quit \(app.bundleIdentifier ?? "\(pid)") -> \(ok)")
            }
            return true
        }
    }

    // MARK: - Window lookup

    static func axWindow(pid: pid_t, windowID: CGWindowID) -> AXUIElement? {
        let app = AX.application(pid)
        return AX.elements(app, kAXWindowsAttribute).first { AX.windowID($0) == windowID }
    }

    // MARK: - Close

    /// Closes a window the way ⌘W would: a sheet on top is cancelled first; a window without a
    /// close button (open/save panels, dialogs) has its Cancel button pressed.
    static func close(_ window: AXUIElement) -> Bool {
        for child in AX.elements(window, kAXChildrenAttribute) where AX.string(child, kAXRoleAttribute) == kAXSheetRole {
            if let cancel = cancelButton(in: child) {
                Log.info("window has a sheet, pressing its cancel button")
                return AX.press(cancel)
            }
        }
        if let closeButton = AX.element(window, kAXCloseButtonAttribute), AX.bool(closeButton, kAXEnabledAttribute) != false {
            return AX.press(closeButton)
        }
        if let cancel = cancelButton(in: window) {
            Log.info("window has no close button, pressing its cancel button")
            return AX.press(cancel)
        }
        return false
    }

    static func cancelButton(in element: AXUIElement) -> AXUIElement? {
        if let button = AX.element(element, kAXCancelButtonAttribute) { return button }
        // Breadth-first search for a button that looks like Cancel (bounded to stay cheap).
        var queue = AX.elements(element, kAXChildrenAttribute)
        var visited = 0
        while !queue.isEmpty && visited < 400 {
            let item = queue.removeFirst()
            visited += 1
            if AX.string(item, kAXRoleAttribute) == kAXButtonRole {
                let values = AX.values(item, [kAXIdentifierAttribute, kAXTitleAttribute])
                let identifier = values[0] as? String ?? ""
                let title = (values[1] as? String ?? "").trimmingCharacters(in: .whitespaces).lowercased()
                if identifier == "CancelButton" || identifier == "_NS:cancel" || cancelTitles.contains(title) {
                    return item
                }
                continue
            }
            queue.append(contentsOf: AX.elements(item, kAXChildrenAttribute))
        }
        return nil
    }

    /// Closes every window of the app that is on the current Space (not minimized).
    static func closeAll(pid: pid_t) -> Int {
        let app = AX.application(pid)
        var attempted = Set<CGWindowID>()
        var closed = 0
        for pass in 0..<4 {
            let windows = AX.elements(app, kAXWindowsAttribute).filter { AX.bool($0, kAXMinimizedAttribute) != true }
            var progressed = false
            for window in windows {
                guard let id = AX.windowID(window), !attempted.contains(id) else { continue }
                attempted.insert(id)
                if close(window) {
                    closed += 1
                    progressed = true
                }
            }
            // Closing a tab reveals the next tab as a new window, so go around again.
            if !progressed || pass == 3 { break }
            usleep(150_000)
        }
        return closed
    }

    // MARK: - Minimize

    static func minimize(_ window: AXUIElement) -> Bool {
        if let button = AX.element(window, kAXMinimizeButtonAttribute), AX.bool(button, kAXEnabledAttribute) == false {
            return false
        }
        return AX.set(window, kAXMinimizedAttribute, kCFBooleanTrue)
    }
}
