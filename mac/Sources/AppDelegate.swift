import AppKit
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let statusMenu = NSMenu()
    private var recentMenu: NSMenu?
    private var thumbnails: [URL: NSImage] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.registerDefaults()
        NSApp.mainMenu = buildMainMenu()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = symbolImage(["camera.viewfinder", "camera"], AppInfo.name)
        statusItem.button?.toolTip = AppInfo.name
        statusMenu.delegate = self
        statusItem.menu = statusMenu

        registerHotKeys()

        let firstLaunch = !UserDefaults.standard.bool(forKey: "didWelcome")
        UserDefaults.standard.set(true, forKey: "didWelcome")
        if firstLaunch || !CGPreflightScreenCaptureAccess() { WelcomeWindow.shared.show() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard EditorWindowController.hasUnsavedWork else { return .terminateNow }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Quit without keeping your edits?"
        alert.informativeText = "Some pictures have changes that you have not copied or saved."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit Anyway").hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            if CGPreflightScreenCaptureAccess() { SettingsWindow.shared.show() } else { WelcomeWindow.shared.show() }
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        Prefs.registerDefaults()
        for url in urls where url.isFileURL { openImage(at: url) }
    }

    func registerHotKeys() {
        HotKeyCenter.shared.unregisterAll()
        var failed: [String] = []
        for (index, action) in CaptureAction.allCases.enumerated() {
            guard let shortcut = Prefs.shortcut(for: action) else { continue }
            let ok = HotKeyCenter.shared.register(id: UInt32(index + 1), shortcut: shortcut) {
                CaptureManager.shared.perform(action)
            }
            if !ok { failed.append("\(action.title) (\(shortcut.display))") }
        }
        if !failed.isEmpty { Toast.show("Shortcut unavailable: " + failed.joined(separator: ", "), duration: 4) }
    }

    // MARK: Status menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === recentMenu {
            fillRecent(menu)
            return
        }
        guard menu === statusMenu else { return }
        menu.removeAllItems()

        if !CGPreflightScreenCaptureAccess() {
            add(menu, "Allow Screen Recording…", #selector(showWelcome(_:)), symbol: "exclamationmark.triangle")
            menu.addItem(.separator())
        }
        for action in CaptureAction.allCases {
            // Scrolling and text capture get their own group.
            if action == .scrolling { menu.addItem(.separator()) }
            let item = NSMenuItem(title: action.title, action: #selector(captureFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action.rawValue
            item.image = symbolImage([action.symbol], action.title)
            if let shortcut = Prefs.shortcut(for: action), shortcut.keyName.count == 1 {
                item.keyEquivalent = shortcut.keyName.lowercased()
                item.keyEquivalentModifierMask = shortcut.cocoaModifiers
            }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        add(menu, "Open Image…", #selector(openFile(_:)), symbol: "photo")
        add(menu, "Open Image from Clipboard", #selector(loadClipboard(_:)), symbol: "doc.on.clipboard")

        let recentItem = NSMenuItem(title: "Recent Captures", action: nil, keyEquivalent: "")
        recentItem.image = symbolImage(["clock"], "Recent Captures")
        let recent = NSMenu(title: "Recent Captures")
        recent.delegate = self
        recentMenu = recent
        recentItem.submenu = recent
        menu.addItem(recentItem)
        add(menu, "Open Save Folder", #selector(openSaveFolder(_:)), symbol: "folder")

        menu.addItem(.separator())
        add(menu, "Settings…", #selector(showSettings(_:)), symbol: "gearshape")
        add(menu, "About \(AppInfo.name)", #selector(showAbout(_:)), symbol: "info.circle")
        menu.addItem(NSMenuItem(title: "Quit \(AppInfo.name)",
                                action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
    }

    /// Filled only when the submenu opens, so the main menu stays quick.
    private func fillRecent(_ menu: NSMenu) {
        menu.removeAllItems()
        let urls = History.recent()
        thumbnails = thumbnails.filter { urls.contains($0.key) }
        for url in urls {
            let item = NSMenuItem(title: History.title(for: url), action: #selector(openRecent(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
            if thumbnails[url] == nil { thumbnails[url] = History.thumbnail(url) }
            item.image = thumbnails[url]
            menu.addItem(item)
        }
        if urls.isEmpty {
            let text = Prefs.keepHistory ? "Nothing yet" : "Turned off in Settings"
            menu.addItem(NSMenuItem(title: text, action: nil, keyEquivalent: ""))
        } else {
            menu.addItem(.separator())
            add(menu, "Show in Finder", #selector(revealHistory(_:)))
            add(menu, "Clear History…", #selector(clearHistory(_:)))
        }
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, symbol: String? = nil) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        if let name = symbol { item.image = symbolImage([name], title) }
        menu.addItem(item)
    }

    @objc private func captureFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let action = CaptureAction(rawValue: raw) else { return }
        // Give the menu time to disappear before the screen is grabbed.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { CaptureManager.shared.perform(action) }
    }

    @objc func openFile(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic, .gif]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { openImage(at: url) }
    }

    private func openImage(at url: URL) {
        if let shot = Export.load(url) {
            EditorWindowController.open(shot)
        } else {
            Toast.show("Could not open \(url.lastPathComponent)")
        }
    }

    @objc func loadClipboard(_ sender: Any?) {
        if let shot = Export.fromPasteboard() {
            EditorWindowController.open(shot)
        } else {
            Toast.show("No image on the clipboard")
        }
    }

    @objc private func openRecent(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { openImage(at: url) }
    }

    @objc private func revealHistory(_ sender: Any?) { History.reveal() }

    @objc private func clearHistory(_ sender: Any?) { History.confirmClear() }

    @objc private func openSaveFolder(_ sender: Any?) { Export.openSaveFolder() }

    @objc func showSettings(_ sender: Any?) { SettingsWindow.shared.show() }

    @objc private func showAbout(_ sender: Any?) { SettingsWindow.shared.show(.about) }

    @objc private func showWelcome(_ sender: Any?) { WelcomeWindow.shared.show() }

    // MARK: Main menu (provides keyboard shortcuts while a window is open)

    private func buildMainMenu() -> NSMenu {
        let main = NSMenu()

        func submenu(_ title: String) -> NSMenu {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            item.submenu = menu
            main.addItem(item)
            return menu
        }
        @discardableResult
        func entry(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String,
                   _ mods: NSEvent.ModifierFlags = [.command], target: AnyObject? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = mods
            item.target = target
            menu.addItem(item)
            return item
        }

        let appMenu = submenu(AppInfo.name)
        entry(appMenu, "About \(AppInfo.name)", #selector(showAbout(_:)), "", target: self)
        entry(appMenu, "Settings…", #selector(showSettings(_:)), ",", target: self)
        appMenu.addItem(.separator())
        entry(appMenu, "Quit \(AppInfo.name)", #selector(NSApplication.terminate(_:)), "q")

        let file = submenu("File")
        entry(file, "Open Image…", #selector(openFile(_:)), "o", [.command, .shift], target: self)
        entry(file, "Open Image from Clipboard", #selector(loadClipboard(_:)), "v", [.command, .shift], target: self)
        file.addItem(.separator())
        entry(file, "Save", #selector(EditorWindowController.smSave(_:)), "s")
        entry(file, "Save As…", #selector(EditorWindowController.smSaveAs(_:)), "s", [.command, .shift])
        entry(file, "Close", #selector(NSWindow.performClose(_:)), "w")

        let edit = submenu("Edit")
        entry(edit, "Undo", #selector(CanvasView.performUndo(_:)), "z")
        entry(edit, "Redo", #selector(CanvasView.performRedo(_:)), "z", [.command, .shift])
        edit.addItem(.separator())
        entry(edit, "Cut", #selector(NSText.cut(_:)), "x")
        entry(edit, "Copy", #selector(NSText.copy(_:)), "c")
        entry(edit, "Paste", #selector(NSText.paste(_:)), "v")
        entry(edit, "Select All", #selector(NSText.selectAll(_:)), "a")
        entry(edit, "Duplicate", #selector(CanvasView.duplicateSelection(_:)), "d")

        let view = submenu("View")
        entry(view, "Zoom In", #selector(EditorWindowController.smZoomIn(_:)), "=")
        entry(view, "Zoom Out", #selector(EditorWindowController.smZoomOut(_:)), "-")
        entry(view, "Actual Size", #selector(EditorWindowController.smZoomActual(_:)), "0")
        entry(view, "Zoom to Fit", #selector(EditorWindowController.smZoomFit(_:)), "1")

        let windows = submenu("Window")
        entry(windows, "Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
        entry(windows, "Zoom", #selector(NSWindow.performZoom(_:)), "")
        NSApp.windowsMenu = windows

        return main
    }
}
