import AppKit
import UniformTypeIdentifiers
import Vision

enum Export {
    /// JPEG has no transparency, so see-through areas such as window corners become white.
    private static func onWhite(_ image: CGImage) -> CGImage {
        guard let ctx = makeBitmapContext(width: image.width, height: image.height, like: image) else { return image }
        let area = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(area)
        ctx.draw(image, in: area)
        return ctx.makeImage() ?? image
    }

    static func data(_ image: CGImage, scale: CGFloat, jpeg: Bool = false) -> Data? {
        let rep = NSBitmapImageRep(cgImage: jpeg ? onWhite(image) : image)
        // The point size records the Retina density in the file.
        rep.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        if jpeg { return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9]) }
        return rep.representation(using: .png, properties: [:])
    }

    static func copy(_ image: CGImage, scale: CGFloat) {
        guard let png = data(image, scale: scale) else { return }
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        if let tiff = NSBitmapImageRep(data: png)?.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item])
    }

    static func copy(text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func fileName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let date = formatter.string(from: Date())
        formatter.dateFormat = "HH.mm.ss"
        let time = formatter.string(from: Date())
        var name = Prefs.nameTemplate
            .replacingOccurrences(of: "{date}", with: date)
            .replacingOccurrences(of: "{time}", with: time)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // A leading dot would hide the file.
        while name.hasPrefix(".") { name.removeFirst() }
        return name.isEmpty ? "Shot \(date) at \(time)" : String(name.prefix(180))
    }

    /// A path that does not overwrite an existing file.
    static func freeURL(in folder: URL, name: String, ext: String = "png") -> URL {
        var url = folder.appendingPathComponent(name + "." + ext)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(name) \(n).\(ext)")
            n += 1
        }
        return url
    }

    @discardableResult
    static func saveToFolder(_ image: CGImage, scale: CGFloat) -> URL? {
        let folder = Prefs.saveFolder
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard let encoded = data(image, scale: scale, jpeg: Prefs.saveAsJPEG) else { return nil }
            let url = freeURL(in: folder, name: fileName(), ext: Prefs.imageExtension)
            try encoded.write(to: url)
            return url
        } catch {
            Toast.show("Could not save: \(error.localizedDescription)", duration: 4)
            return nil
        }
    }

    static func openSaveFolder() {
        let folder = Prefs.saveFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    private static func shot(from data: Data) -> Shot? {
        guard let rep = NSBitmapImageRep(data: data), let image = rep.cgImage else { return nil }
        let scale = rep.size.width > 0 ? (CGFloat(image.width) / rep.size.width).rounded() : 1
        return Shot(image: image, scale: min(max(scale, 1), 3))
    }

    static func load(_ url: URL) -> Shot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return shot(from: data)
    }

    static func fromPasteboard() -> Shot? {
        let board = NSPasteboard.general
        if let data = board.data(forType: .png) ?? board.data(forType: .tiff) { return shot(from: data) }
        if let urls = board.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], let url = urls.first {
            return load(url)
        }
        return nil
    }
}

enum History {
    private static let limit = 20

    private static var folder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent(AppInfo.name + "/History")
    }

    private static func stampFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss.SSS"
        return formatter
    }

    /// "Today at 3:45 PM" for a stored capture.
    static func title(for url: URL) -> String {
        let stem = url.deletingPathExtension().lastPathComponent
        guard let date = stampFormatter().date(from: stem) else { return stem }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }

    /// A small preview for the menu.
    static func thumbnail(_ url: URL) -> NSImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 128]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let fit = min(48 / width, 32 / height)
        return NSImage(cgImage: image, size: NSSize(width: width * fit, height: height * fit))
    }

    static func reveal() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    static func recent() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    static func add(_ shot: Shot) {
        guard Prefs.keepHistory else { return }
        let name = stampFormatter().string(from: Date())
        let directory = folder
        DispatchQueue.global(qos: .utility).async {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            guard let png = Export.data(shot.image, scale: shot.scale) else { return }
            try? png.write(to: directory.appendingPathComponent(name + ".png"))
            for old in History.recent().dropFirst(History.limit) { try? FileManager.default.removeItem(at: old) }
        }
    }

    static func clear() {
        for url in recent() { try? FileManager.default.removeItem(at: url) }
    }

    /// Asks first, because deleted captures cannot be brought back.
    static func confirmClear() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Delete all recent captures?"
        alert.informativeText = "Files you saved to your own folder are not affected. This cannot be undone."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Delete").hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        clear()
        Toast.show("Recent captures deleted")
    }
}

/// On-device text and QR recognition using Apple's Vision framework.
enum Recognizer {
    static func copyContents(of image: CGImage) {
        let keepBreaks = Prefs.keepLineBreaks
        DispatchQueue.global(qos: .userInitiated).async {
            let codes = VNDetectBarcodesRequest()
            let text = VNRecognizeTextRequest()
            text.recognitionLevel = .accurate
            text.usesLanguageCorrection = true
            text.automaticallyDetectsLanguage = true
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            try? handler.perform([codes])
            try? handler.perform([text])
            let payloads = (codes.results ?? []).compactMap { $0.payloadStringValue }
            let lines = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            DispatchQueue.main.async {
                if !payloads.isEmpty {
                    Export.copy(text: payloads.joined(separator: "\n"))
                    Toast.show("Code copied: \(payloads[0].prefix(80))", duration: 3)
                } else if !lines.isEmpty {
                    let joined = lines.joined(separator: keepBreaks ? "\n" : " ")
                    Export.copy(text: joined)
                    Toast.show("Text copied: \(joined.prefix(60))", duration: 2.5)
                } else {
                    Toast.show("No text or code found")
                }
            }
        }
    }
}

/// A short message near the top of the screen.
enum Toast {
    private static var panel: NSPanel?

    static func show(_ message: String, duration: TimeInterval = 1.8) {
        dismiss()
        let label = NSTextField(labelWithString: message.replacingOccurrences(of: "\n", with: " "))
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .white
        label.lineBreakMode = .byTruncatingTail
        label.sizeToFit()
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.screens.first else { return }
        let width = min(label.frame.width + 36, screen.frame.width - 80)
        let frame = NSRect(x: screen.frame.midX - width / 2, y: screen.visibleFrame.maxY - 60, width: width, height: 40)
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.sharingType = .none
        let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.82).cgColor
        view.layer?.cornerRadius = 10
        label.frame = NSRect(x: 18, y: (40 - label.frame.height) / 2, width: width - 36, height: label.frame.height)
        view.addSubview(label)
        p.contentView = view
        p.orderFrontRegardless()
        panel = p
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            if Toast.panel === p { Toast.dismiss() }
        }
    }

    static func dismiss() {
        panel?.orderOut(nil)
        panel = nil
    }
}

private final class PinPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// A borderless always-on-top copy of an image. Drag to move, scroll to resize.
final class PinView: NSView {
    private static var pins: [NSPanel] = []
    private let image: CGImage
    private let scale: CGFloat

    private init(image: CGImage, scale: CGFloat, size: NSSize) {
        self.image = image
        self.scale = scale
        super.init(frame: NSRect(origin: .zero, size: size))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    static func pin(_ image: CGImage, scale: CGFloat) {
        var size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let visible = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let fit = min(1, visible.width * 0.7 / size.width, visible.height * 0.7 / size.height)
        size = NSSize(width: size.width * fit, height: size.height * fit)
        let frame = NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                           width: size.width, height: size.height)
        let panel = PinPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        let view = PinView(image: image, scale: scale, size: size)
        view.autoresizingMask = [.width, .height]
        panel.contentView = view
        pins.append(panel)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(view)
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: bounds)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { closePin() } else { window?.performDrag(with: event) }
    }

    override func scrollWheel(with event: NSEvent) {
        guard let w = window, event.scrollingDeltaY != 0 else { return }
        let factor: CGFloat = event.scrollingDeltaY > 0 ? 1.04 : 0.96
        let old = w.frame
        let width = min(max(old.width * factor, 60), 6000)
        let height = width * old.height / old.width
        w.setFrame(NSRect(x: old.midX - width / 2, y: old.midY - height / 2, width: width, height: height), display: true)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { closePin() } else { super.keyDown(with: event) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        for (title, action) in [("Copy", #selector(copyPin)), ("Edit", #selector(editPin)), ("Close", #selector(closePin))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        return menu
    }

    @objc private func copyPin() {
        Export.copy(image, scale: scale)
        Toast.show("Copied to clipboard")
    }

    @objc private func editPin() { EditorWindowController.open(Shot(image: image, scale: scale)) }

    @objc private func closePin() {
        guard let w = window else { return }
        w.orderOut(nil)
        PinView.pins.removeAll { $0 === w }
    }
}
