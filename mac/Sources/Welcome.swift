import AppKit

/// Restarts the app, which macOS needs before a new screen permission takes effect.
enum Relauncher {
    static func relaunch() {
        if EditorWindowController.hasUnsavedWork {
            Toast.show("Save or close your edited pictures first", duration: 3)
            return
        }
        // The new copy has to be able to claim the shortcuts.
        HotKeyCenter.shared.unregisterAll()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { app, _ in
            DispatchQueue.main.async {
                if app != nil {
                    NSApp.terminate(nil)
                } else {
                    (NSApp.delegate as? AppDelegate)?.registerHotKeys()
                    Toast.show("Could not reopen. Quit and open the app again.", duration: 4)
                }
            }
        }
    }
}

/// First-run guide: permission, shortcuts and start at login.
final class WelcomeWindow: NSObject, NSWindowDelegate {
    static let shared = WelcomeWindow()
    private var window: NSWindow?
    private var permissionLabel = NSTextField(labelWithString: "")
    private var keyLabels: [CaptureAction: NSTextField] = [:]
    private var loginSwitch: ActionSwitch?
    private var timer: Timer?

    func show() {
        if window == nil { build() }
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        AppWindows.didOpen()
        if let w = window { AppWindows.bringForward(w) }
    }

    private func build() {
        let icon = NSImageView(frame: .zero)
        icon.image = NSApp.applicationIconImage
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true

        let title = NSTextField(labelWithString: "Welcome to \(AppInfo.name)")
        title.font = .boldSystemFont(ofSize: 22)
        let subtitle = Form.caption("Capture, mark up and share what is on your screen. Everything stays on your Mac.",
                                    width: 420)
        let titles = NSStackView(views: [title, subtitle])
        titles.orientation = .vertical
        titles.alignment = .leading
        let header = NSStackView(views: [icon, titles])
        header.spacing = 14

        permissionLabel = NSTextField(labelWithString: "● Not allowed yet")
        permissionLabel.font = .systemFont(ofSize: 11)
        let allow = ActionButton.push("Allow…") { _ in
            CGRequestScreenCaptureAccess()
            CaptureManager.openPermissionSettings()
        }
        let reopen = ActionButton.push("Quit & Reopen") { _ in Relauncher.relaunch() }

        let featured: [CaptureAction] = [.area, .fullscreen, .scrolling, .ocr]
        let shortcuts: [NSView] = featured.map { (action: CaptureAction) -> NSView in
            let keys = NSTextField(labelWithString: Prefs.shortcut(for: action)?.display ?? "Menu bar")
            keys.font = .monospacedSystemFont(ofSize: 13, weight: .medium)
            keys.textColor = .secondaryLabelColor
            keyLabels[action] = keys
            return Form.row(action.title, controls: [keys])
        }

        let login = ActionSwitch.make(LoginItem.isOn) { LoginItem.set($0) }
        loginSwitch = login

        let settings = ActionButton.push("Settings…") { _ in SettingsWindow.shared.show() }
        let done = ActionButton.push("Done") { [weak self] _ in self?.window?.performClose(nil) }
        done.keyEquivalent = "\r"
        let footer = NSStackView()
        footer.addView(settings, in: .leading)
        footer.addView(done, in: .trailing)

        let stack = Form.pane([
            header,
            Form.section("1. Allow Screen Recording", [
                Form.row("Screen Recording", live: permissionLabel, controls: [allow]),
                Form.row("Turned it on?", detail: "macOS applies the change after the app restarts.",
                         controls: [reopen])
            ]),
            Form.section("2. Take a capture", shortcuts,
                         note: "Everything else is in the menu bar, under the viewfinder icon."),
            Form.section("3. Keep it ready", [Form.row("Start at login", controls: [login])]),
            footer
        ])

        let size = NSSize(width: Form.width, height: stack.fittingSize.height + 40)
        let content = NSView(frame: NSRect(origin: .zero, size: size))
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20)
        ])
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = AppInfo.name
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        w.delegate = self
        w.contentView = content
        w.center()
        window = w
    }

    private func refresh() {
        let allowed = CGPreflightScreenCaptureAccess()
        permissionLabel.stringValue = allowed ? "● Allowed" : "● Not allowed yet"
        permissionLabel.textColor = allowed ? .systemGreen : .systemOrange
        for (action, label) in keyLabels {
            label.stringValue = Prefs.shortcut(for: action)?.display ?? "Menu bar"
        }
        loginSwitch?.state = LoginItem.isOn ? .on : .off
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        if let w = window { AppWindows.willClose(w) }
        // Rebuilt on demand, so a closed guide costs no memory.
        DispatchQueue.main.async {
            self.window = nil
            self.keyLabels = [:]
            self.loginSwitch = nil
        }
    }
}
