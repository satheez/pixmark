import AppKit
import Carbon.HIToolbox

enum CaptureAction: String, CaseIterable {
    case area, fullscreen, window, repeatArea, delayed, scrolling, ocr

    var symbol: String {
        switch self {
        case .area: return "rectangle.dashed"
        case .fullscreen: return "display"
        case .window: return "macwindow"
        case .repeatArea: return "arrow.clockwise"
        case .delayed: return "timer"
        case .scrolling: return "arrow.up.and.down"
        case .ocr: return "text.viewfinder"
        }
    }

    var title: String {
        switch self {
        case .area: return "Capture Area"
        case .fullscreen: return "Capture Screen"
        case .window: return "Capture Active Window"
        case .repeatArea: return "Repeat Last Area"
        case .delayed: return "Capture Area After \(Prefs.delaySeconds) Seconds"
        case .scrolling: return "Scrolling Capture"
        case .ocr: return "Copy Text / QR from Area"
        }
    }

    var defaultShortcut: Shortcut? {
        let mods = UInt32(cmdKey | shiftKey)
        switch self {
        case .area: return Shortcut(keyCode: UInt32(kVK_ANSI_2), modifiers: mods)
        case .fullscreen: return Shortcut(keyCode: UInt32(kVK_ANSI_1), modifiers: mods)
        case .window: return Shortcut(keyCode: UInt32(kVK_ANSI_7), modifiers: mods)
        case .repeatArea: return Shortcut(keyCode: UInt32(kVK_ANSI_8), modifiers: mods)
        case .delayed: return nil
        case .scrolling: return Shortcut(keyCode: UInt32(kVK_ANSI_9), modifiers: mods)
        case .ocr: return Shortcut(keyCode: UInt32(kVK_ANSI_0), modifiers: mods)
        }
    }
}

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    static let keyNames: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E",
        kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J",
        kVK_ANSI_K: "K", kVK_ANSI_L: "L", kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O",
        kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X", kVK_ANSI_Y: "Y",
        kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3", kVK_ANSI_4: "4",
        kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_Space: "Space"
    ]

    var keyName: String { Shortcut.keyNames[Int(keyCode)] ?? "Key \(keyCode)" }

    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + keyName
    }

    /// Command shortcuts that nearly every app relies on.
    var isReserved: Bool {
        modifiers == UInt32(cmdKey)
            && ["A", "C", "F", "H", "M", "N", "O", "P", "Q", "S", "T", "V", "W", "X", "Z", "Space"].contains(keyName)
    }

    var cocoaModifiers: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        if modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        if modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        return flags
    }
}

enum Prefs {
    private static var d: UserDefaults { UserDefaults.standard }

    static func registerDefaults() {
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
        d.register(defaults: [
            "openEditor": true,
            "autoCopy": false,
            "autoSave": false,
            "escCopies": true,
            "captureCursor": false,
            "keepHistory": true,
            "keepLineBreaks": true,
            "saveFolder": pictures.appendingPathComponent(AppInfo.name).path,
            "delaySeconds": 3,
            "imageFormat": 0,
            "replaceOld": true,
            "nameTemplate": "Shot {date} at {time}",
            "colorFormat": 0,
            "scrollMaxHeight": 20000,
            "strokeWidth": 4.0
        ])
    }

    static func bool(_ key: String) -> Bool { d.bool(forKey: key) }
    static func set(_ value: Any, _ key: String) { d.set(value, forKey: key) }

    static var openEditor: Bool { bool("openEditor") }
    static var autoCopy: Bool { bool("autoCopy") }
    static var autoSave: Bool { bool("autoSave") }
    static var escCopies: Bool { bool("escCopies") }
    static var captureCursor: Bool { bool("captureCursor") }
    static var keepHistory: Bool { bool("keepHistory") }
    static var keepLineBreaks: Bool { bool("keepLineBreaks") }
    static var replaceOld: Bool { bool("replaceOld") }
    static var delaySeconds: Int { max(1, d.integer(forKey: "delaySeconds")) }
    static var saveAsJPEG: Bool { d.integer(forKey: "imageFormat") == 1 }
    static var imageExtension: String { saveAsJPEG ? "jpg" : "png" }
    static var saveFolder: URL { URL(fileURLWithPath: d.string(forKey: "saveFolder") ?? NSTemporaryDirectory()) }
    static var nameTemplate: String { d.string(forKey: "nameTemplate") ?? "Shot {date} at {time}" }
    static var colorFormat: Int { d.integer(forKey: "colorFormat") }
    static var scrollMaxHeight: Int { max(2000, d.integer(forKey: "scrollMaxHeight")) }
    static var strokeWidth: CGFloat { CGFloat(d.double(forKey: "strokeWidth")) }

    static var lastArea: CGRect? {
        get {
            guard let s = d.string(forKey: "lastArea") else { return nil }
            let r = NSRectFromString(s)
            return r.width >= 1 && r.height >= 1 ? r : nil
        }
        set { if let r = newValue { d.set(NSStringFromRect(r), forKey: "lastArea") } }
    }

    // An empty value means the user removed the shortcut.
    static func shortcut(for action: CaptureAction) -> Shortcut? {
        if let data = d.data(forKey: "shortcut." + action.rawValue) {
            return try? JSONDecoder().decode(Shortcut.self, from: data)
        }
        return action.defaultShortcut
    }

    static func setShortcut(_ shortcut: Shortcut?, for action: CaptureAction) {
        let data = shortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data()
        d.set(data, forKey: "shortcut." + action.rawValue)
    }

    static func resetShortcuts() {
        CaptureAction.allCases.forEach { d.removeObject(forKey: "shortcut." + $0.rawValue) }
    }
}

extension Notification.Name {
    static let shortcutsChanged = Notification.Name("shortcutsChanged")
}

final class ShortcutButton: NSButton {
    private var captureAction = CaptureAction.area
    private var recording = false

    static func make(_ action: CaptureAction) -> ShortcutButton {
        let b = ShortcutButton(frame: .zero)
        b.captureAction = action
        b.setButtonType(.momentaryPushIn)
        b.bezelStyle = .rounded
        b.target = b
        b.action = #selector(startRecording)
        b.refresh()
        b.widthAnchor.constraint(equalToConstant: 130).isActive = true
        NotificationCenter.default.addObserver(b, selector: #selector(ShortcutButton.refresh), name: .shortcutsChanged, object: nil)
        return b
    }

    @objc private func refresh() {
        if !recording { title = Prefs.shortcut(for: captureAction)?.display ?? "None" }
    }

    override var acceptsFirstResponder: Bool { true }

    @objc private func startRecording() {
        // Take focus first: a button that was recording turns the shortcuts back on as it lets go.
        window?.makeFirstResponder(self)
        recording = true
        title = "Press keys…"
        HotKeyCenter.shared.unregisterAll()
    }

    private func stopRecording() {
        guard recording else { return }
        recording = false
        (NSApp.delegate as? AppDelegate)?.registerHotKeys()
        NotificationCenter.default.post(name: .shortcutsChanged, object: nil)
    }

    private func record(_ event: NSEvent) {
        let flags = event.modifierFlags
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        let code = Int(event.keyCode)
        if code == kVK_Escape && mods == 0 { stopRecording(); return }
        if code == kVK_Delete && mods == 0 {
            Prefs.setShortcut(nil, for: captureAction)
            stopRecording()
            return
        }
        let isFunctionKey = Shortcut.keyNames[code]?.hasPrefix("F") == true && (Shortcut.keyNames[code]?.count ?? 0) > 1
        let hasModifier = mods & UInt32(cmdKey | optionKey | controlKey) != 0
        guard Shortcut.keyNames[code] != nil, hasModifier || isFunctionKey else { NSSound.beep(); return }
        let shortcut = Shortcut(keyCode: UInt32(code), modifiers: mods)
        if shortcut.isReserved {
            NSSound.beep()
            Toast.show("\(shortcut.display) is used by most apps. Choose another.", duration: 3)
            return
        }
        // One shortcut can only do one thing, so take it away from any other action.
        for other in CaptureAction.allCases where other != captureAction && Prefs.shortcut(for: other) == shortcut {
            Prefs.setShortcut(nil, for: other)
            Toast.show("\(shortcut.display) moved from “\(other.title)”", duration: 3)
        }
        Prefs.setShortcut(shortcut, for: captureAction)
        stopRecording()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if recording { record(event); return true }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if recording { record(event) } else { super.keyDown(with: event) }
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }
}

final class SettingsWindow: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    enum Tab: Int { case general, capture, shortcuts, output, about }

    static let shared = SettingsWindow()
    private var window: NSWindow?
    private let tabs = NSTabViewController()
    private let folderLabel = NSTextField(labelWithString: "")
    private let namePreview = Form.caption("", width: 260)
    private let permissionLabel = NSTextField(labelWithString: "● Not allowed yet")
    private var loginSwitch: ActionSwitch?

    func show(_ tab: Tab? = nil) {
        if window == nil { build() }
        if let t = tab { tabs.selectedTabViewItemIndex = t.rawValue }
        refreshStatus()
        AppWindows.didOpen()
        if let w = window { AppWindows.bringForward(w) }
    }

    private func build() {
        let panes: [(String, String, NSStackView)] = [
            ("General", "gearshape", generalPane()),
            ("Capture", "camera.viewfinder", capturePane()),
            ("Shortcuts", "keyboard", shortcutsPane()),
            ("Output", "square.and.arrow.down", outputPane()),
            ("About", "info.circle", aboutPane())
        ]
        // Every tab is as tall as the tallest one, so the window never jumps.
        let height = (panes.map { $0.2.fittingSize.height }.max() ?? 440) + 40

        tabs.tabStyle = .toolbar
        for (title, symbol, stack) in panes {
            let view = NSView(frame: NSRect(x: 0, y: 0, width: Form.width, height: height))
            view.addSubview(stack)
            NSLayoutConstraint.activate([
                view.widthAnchor.constraint(equalToConstant: Form.width),
                view.heightAnchor.constraint(equalToConstant: height),
                stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 20),
                stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20)
            ])
            let controller = NSViewController()
            controller.view = view
            controller.title = title
            let item = NSTabViewItem(viewController: controller)
            item.label = title
            item.image = symbolImage([symbol], title)
            tabs.addTabViewItem(item)
        }

        let w = NSWindow(contentViewController: tabs)
        w.styleMask = [.titled, .closable]
        w.toolbarStyle = .preference
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        w.delegate = self
        w.center()
        window = w
    }

    private func toggle(_ title: String, _ key: String, detail: String? = nil) -> NSView {
        let control = ActionSwitch.make(Prefs.bool(key)) { Prefs.set($0, key) }
        return Form.row(title, detail: detail, controls: [control])
    }

    private func generalPane() -> NSStackView {
        let login = ActionSwitch.make(LoginItem.isOn) { [weak self] on in
            LoginItem.set(on)
            self?.refreshStatus()
        }
        loginSwitch = login
        return Form.pane([
            Form.section("Startup", [
                Form.row("Start at login", detail: "\(AppInfo.name) waits in the menu bar for your shortcuts.",
                         controls: [login])
            ]),
            Form.section("After a capture", [
                toggle("Open the editor", "openEditor", detail: "Mark up, crop and share straight away."),
                toggle("Copy to the clipboard", "autoCopy"),
                toggle("Save to a file", "autoSave", detail: "Uses the folder and format under Output.")
            ], note: "If all three are off, the picture is copied to the clipboard."),
            Form.section("Editor", [
                toggle("Esc copies the picture and closes", "escCopies"),
                toggle("Replace unedited windows", "replaceOld",
                       detail: "Closes earlier captures you have not changed. Works while recent captures are kept.")
            ])
        ])
    }

    private func capturePane() -> NSStackView {
        let delays = [3, 5, 10]
        let delay = ActionPopUp.make(delays.map { "\($0) seconds" },
                                     selected: delays.firstIndex(of: Prefs.delaySeconds) ?? 0) {
            Prefs.set(delays[$0], "delaySeconds")
        }
        let limits = [10000, 20000, 40000]
        let limit = ActionPopUp.make(["10,000 px", "20,000 px", "40,000 px"],
                                     selected: limits.firstIndex(of: Prefs.scrollMaxHeight) ?? 1) {
            Prefs.set(limits[$0], "scrollMaxHeight")
        }
        let colours = ActionPopUp.make(["#RRGGBB", "RRGGBB", "rgb()", "oklch()"], selected: Prefs.colorFormat) {
            Prefs.set($0, "colorFormat")
        }
        let reveal = ActionButton.push("Show in Finder") { _ in History.reveal() }
        let clear = ActionButton.push("Clear…") { _ in History.confirmClear() }
        return Form.pane([
            Form.section("Screen", [
                toggle("Include the mouse pointer", "captureCursor"),
                Form.row("Timed capture delay", controls: [delay]),
                Form.row("Longest scrolling capture", controls: [limit])
            ]),
            Form.section("Text and colour", [
                toggle("Keep line breaks in recognised text", "keepLineBreaks"),
                Form.row("Copy colours as", controls: [colours])
            ]),
            Form.section("Recent captures", [
                toggle("Keep recent captures", "keepHistory", detail: "The last 20, stored only on this Mac."),
                Form.row("Stored captures", controls: [reveal, clear])
            ])
        ])
    }

    private func shortcutsPane() -> NSStackView {
        let rows: [NSView] = CaptureAction.allCases.map { (action: CaptureAction) -> NSView in
            let name = action == .delayed ? "Timed area capture" : action.title
            return Form.row(name, controls: [ShortcutButton.make(action)])
        }
        let restore = ActionButton.push("Restore Defaults") { _ in
            Prefs.resetShortcuts()
            (NSApp.delegate as? AppDelegate)?.registerHotKeys()
            NotificationCenter.default.post(name: .shortcutsChanged, object: nil)
        }
        return Form.pane([
            Form.section("Shortcuts that work in every app", rows,
                         note: "Click a shortcut, then type the new keys. Delete removes it. Esc cancels."),
            Form.section("Defaults", [Form.row("Go back to the original shortcuts", controls: [restore])])
        ])
    }

    private func outputPane() -> NSStackView {
        folderLabel.font = .systemFont(ofSize: 11)
        folderLabel.textColor = .secondaryLabelColor
        folderLabel.lineBreakMode = .byTruncatingMiddle
        folderLabel.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(490), for: .horizontal)
        folderLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 280).isActive = true
        folderLabel.stringValue = (Prefs.saveFolder.path as NSString).abbreviatingWithTildeInPath

        let choose = ActionButton.push("Choose…") { [weak self] _ in self?.chooseFolder() }
        let open = ActionButton.push("Open") { _ in Export.openSaveFolder() }

        let template = NSTextField(string: Prefs.nameTemplate)
        template.delegate = self
        template.widthAnchor.constraint(equalToConstant: 220).isActive = true
        updatePreview()

        let format = ActionPopUp.make(["PNG (sharpest)", "JPEG (smaller)"], selected: Prefs.saveAsJPEG ? 1 : 0) { [weak self] in
            Prefs.set($0, "imageFormat")
            self?.updatePreview()
        }
        return Form.pane([
            Form.section("Saved files", [
                Form.row("Folder", live: folderLabel, controls: [choose, open]),
                Form.row("File name", live: namePreview, controls: [template]),
                Form.row("Format", controls: [format])
            ], note: "In the file name, {date} and {time} are replaced when saving.")
        ])
    }

    private func aboutPane() -> NSStackView {
        let icon = NSImageView(frame: .zero)
        icon.image = NSApp.applicationIconImage
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 56).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 56).isActive = true

        permissionLabel.font = .systemFont(ofSize: 11)
        let settings = ActionButton.push("Open Settings") { _ in CaptureManager.openPermissionSettings() }
        let reopen = ActionButton.push("Quit & Reopen") { _ in Relauncher.relaunch() }
        let guide = ActionButton.push("Show") { _ in WelcomeWindow.shared.show() }
        return Form.pane([
            Form.section("About", [
                Form.row("\(AppInfo.name) \(AppInfo.version)",
                         detail: "Works entirely on your Mac. No account, no network access, no tracking.",
                         controls: [icon])
            ]),
            Form.section("Permission", [
                Form.row("Screen Recording", live: permissionLabel, controls: [settings, reopen])
            ], note: "After changing the permission, quit and reopen \(AppInfo.name)."),
            Form.section("Help", [Form.row("Welcome guide", controls: [guide])])
        ])
    }

    private func refreshStatus() {
        let allowed = CGPreflightScreenCaptureAccess()
        permissionLabel.stringValue = allowed ? "● Allowed" : "● Not allowed yet"
        permissionLabel.textColor = allowed ? .systemGreen : .systemOrange
        loginSwitch?.state = LoginItem.isOn ? .on : .off
    }

    private func updatePreview() {
        namePreview.stringValue = "Example: \(Export.fileName()).\(Prefs.imageExtension)"
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            Prefs.set(url.path, "saveFolder")
            folderLabel.stringValue = (url.path as NSString).abbreviatingWithTildeInPath
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        if let field = notification.object as? NSTextField {
            Prefs.set(field.stringValue, "nameTemplate")
            updatePreview()
        }
    }

    func windowDidBecomeKey(_ notification: Notification) { refreshStatus() }

    // Leaving the window ends any shortcut recording, which turns the shortcuts back on.
    func windowDidResignKey(_ notification: Notification) {
        window?.makeFirstResponder(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window?.makeFirstResponder(nil)
        if let w = window { AppWindows.willClose(w) }
    }
}
