import AppKit

struct Shot {
    let image: CGImage
    /// Image pixels per screen point (2 on Retina displays).
    let scale: CGFloat
}

struct ScreenInfo {
    let screen: NSScreen
    let displayID: CGDirectDisplayID
    /// Global bounds in points, origin at the top-left of the main display.
    var bounds: CGRect { CGDisplayBounds(displayID) }

    init?(_ screen: NSScreen) {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        self.screen = screen
        self.displayID = CGDirectDisplayID(number.uint32Value)
    }
}

/// Thin wrapper around the screencapture tool that ships with macOS.
enum ScreenGrabber {
    static func rect(_ r: CGRect, cursor: Bool) -> CGImage? {
        let region = "-R\(Int(r.minX.rounded())),\(Int(r.minY.rounded())),\(Int(r.width.rounded())),\(Int(r.height.rounded()))"
        return run((cursor ? ["-C"] : []) + [region])
    }

    static func window(_ id: CGWindowID) -> CGImage? {
        run(["-o", "-l\(id)"])
    }

    private static func run(_ arguments: [String]) -> CGImage? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("capture-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-tpng"] + arguments + [url.path]
        do { try process.run() } catch { return nil }
        process.waitUntilExit()
        guard let data = try? Data(contentsOf: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

struct WindowInfo {
    let id: CGWindowID
    let bounds: CGRect
}

enum WindowList {
    /// Normal application windows, front to back.
    static func onScreen() -> [WindowInfo] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        let own = ProcessInfo.processInfo.processIdentifier
        return list.compactMap { info -> WindowInfo? in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? Int32, pid != own,
                  let number = info[kCGWindowNumber as String] as? UInt32,
                  let dictionary = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dictionary as CFDictionary),
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                  rect.width > 40, rect.height > 40 else { return nil }
            return WindowInfo(id: number, bounds: rect)
        }
    }
}

final class CaptureManager {
    static let shared = CaptureManager()
    private var busy = false
    private var overlay: OverlayController?
    private var scroller: ScrollCaptureSession?

    static func openPermissionSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func ensurePermission() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        CGRequestScreenCaptureAccess()
        WelcomeWindow.shared.show()
        Toast.show("Allow Screen Recording to start capturing", duration: 3)
        return false
    }

    func perform(_ action: CaptureAction) {
        guard !busy, ensurePermission() else { return }
        busy = true
        if AppWindows.hideForCapture() {
            // Give our own windows a moment to leave the screen before it is grabbed.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.start(action) }
        } else {
            start(action)
        }
    }

    private func start(_ action: CaptureAction) {
        switch action {
        case .area:
            captureArea()
        case .fullscreen:
            captureScreen()
        case .window:
            captureWindow()
        case .repeatArea:
            repeatArea()
        case .delayed:
            countdown(Prefs.delaySeconds)
        case .scrolling:
            captureScrolling()
        case .ocr:
            selectArea(hint: "Drag around the text or QR code to copy it  ·  Esc to cancel") { selection, previous in
                self.end()
                guard let s = selection else { return }
                previous?.activate(options: [])
                Recognizer.copyContents(of: s.image)
            }
        }
    }

    /// Ends the capture in progress, brings our windows back and handles the new picture, if there is one.
    private func end(with shot: Shot? = nil) {
        busy = false
        if shot != nil && Prefs.openEditor && Prefs.replaceOld { EditorWindowController.closeReplaceable() }
        AppWindows.restoreAfterCapture()
        if let shot = shot { deliver(shot) }
    }

    private func countdown(_ seconds: Int) {
        if seconds == 0 {
            Toast.dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.captureArea() }
            return
        }
        Toast.show("Capturing in \(seconds)…", duration: 2)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.countdown(seconds - 1) }
    }

    private func selectArea(hint: String,
                            _ completion: @escaping (AreaSelection?, NSRunningApplication?) -> Void) {
        Toast.dismiss()
        let previous = NSWorkspace.shared.frontmostApplication
        let screens = NSScreen.screens.compactMap { ScreenInfo($0) }
        let windows = WindowList.onScreen()
        let cursor = Prefs.captureCursor
        DispatchQueue.global(qos: .userInteractive).async {
            let images = screens.map { ScreenGrabber.rect($0.bounds, cursor: cursor) }
            DispatchQueue.main.async {
                var frames: [FrozenScreen] = []
                for (info, image) in zip(screens, images) {
                    if let image = image { frames.append(FrozenScreen(info: info, image: image)) }
                }
                if frames.isEmpty {
                    self.reportFailure()
                    completion(nil, previous)
                    return
                }
                let controller = OverlayController(frames: frames, windows: windows, hint: hint) { selection in
                    self.overlay = nil
                    if selection == nil { previous?.activate(options: []) }
                    completion(selection, previous)
                }
                self.overlay = controller
                controller.show()
            }
        }
    }

    private func captureArea() {
        let hint = "Drag to select  ·  Click a window  ·  Return for the whole screen  ·  Esc to cancel"
        selectArea(hint: hint) { selection, previous in
            guard let s = selection else { self.end(); return }
            Prefs.lastArea = s.globalRect
            self.end(with: Shot(image: s.image, scale: s.scale))
            // Without an editor to show, hand the keyboard back to the app the user was in.
            if !Prefs.openEditor { previous?.activate(options: []) }
        }
    }

    private func captureScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.screens.first
        guard let s = screen, let info = ScreenInfo(s) else { end(); return }
        grab(width: info.bounds.width) { ScreenGrabber.rect(info.bounds, cursor: Prefs.captureCursor) }
    }

    private func captureWindow() {
        guard let window = WindowList.onScreen().first else {
            end()
            Toast.show("No window to capture")
            return
        }
        grab(width: window.bounds.width) { ScreenGrabber.window(window.id) }
    }

    private func repeatArea() {
        guard let rect = Prefs.lastArea else {
            end()
            Toast.show("Capture an area first")
            return
        }
        let visible = NSScreen.screens.compactMap { ScreenInfo($0) }.contains { $0.bounds.intersects(rect) }
        guard visible else {
            end()
            Toast.show("That area is no longer on a screen. Capture a new one.", duration: 3)
            return
        }
        grab(width: rect.width) { ScreenGrabber.rect(rect, cursor: Prefs.captureCursor) }
    }

    private func grab(width: CGFloat, _ work: @escaping () -> CGImage?) {
        DispatchQueue.global(qos: .userInteractive).async {
            let image = work()
            DispatchQueue.main.async {
                guard let image = image else { self.reportFailure(); return }
                let scale = max(1, (CGFloat(image.width) / max(1, width)).rounded())
                self.end(with: Shot(image: image, scale: scale))
            }
        }
    }

    private func captureScrolling() {
        selectArea(hint: "Drag around the part that scrolls  ·  Esc to cancel") { selection, previous in
            guard let s = selection else { self.end(); return }
            let rect = s.globalRect.integral
            guard rect.width >= 80, rect.height >= 80 else {
                self.end()
                Toast.show("Select a larger area for scrolling capture")
                return
            }
            previous?.activate(options: [])
            let session = ScrollCaptureSession(rect: rect) { shot in
                self.scroller = nil
                self.end(with: shot)
            }
            self.scroller = session
            session.start()
        }
    }

    private func reportFailure() {
        end()
        Toast.show("Capture failed. Check the Screen Recording permission.", duration: 4)
    }

    func deliver(_ shot: Shot) {
        History.add(shot)
        var messages: [String] = []
        if Prefs.autoCopy || (!Prefs.openEditor && !Prefs.autoSave) {
            Export.copy(shot.image, scale: shot.scale)
            messages.append("Copied")
        }
        if Prefs.autoSave {
            if let url = Export.saveToFolder(shot.image, scale: shot.scale) {
                messages.append("Saved \(url.lastPathComponent)")
            } else {
                // Keep the picture reachable, and leave the error message on screen.
                Export.copy(shot.image, scale: shot.scale)
                messages = []
            }
        }
        if Prefs.openEditor {
            EditorWindowController.open(shot, replaceable: Prefs.keepHistory)
        } else if !messages.isEmpty {
            Toast.show(messages.joined(separator: " · "))
        }
    }
}
