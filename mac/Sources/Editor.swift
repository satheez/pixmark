import AppKit
import UniformTypeIdentifiers

/// Keeps a picture smaller than the window centred in the scroll view.
private final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let document = documentView else { return rect }
        if document.frame.width < rect.width { rect.origin.x = (document.frame.width - rect.width) / 2 }
        if document.frame.height < rect.height { rect.origin.y = (document.frame.height - rect.height) / 2 }
        return rect
    }
}

final class EditorWindowController: NSObject, NSWindowDelegate, CanvasDelegate {
    private static var editors: [EditorWindowController] = []

    private let doc: ShotDocument
    private let canvas: CanvasView
    private let window: NSWindow
    private let hintLabel = NSTextField(labelWithString: "")
    private let infoLabel = NSTextField(labelWithString: "")
    private var zoomButton: ActionButton?
    private var swatchButtons: [ActionButton] = []
    private var selectedSwatch: Int?
    /// The revision of the picture that was last copied, saved or dragged out.
    private var exportedRevision = 0
    private let colorWell = NSColorWell(frame: NSRect(x: 0, y: 0, width: 44, height: 24))
    private var toolPicker = NSSegmentedControl()
    private var savedURL: URL?
    /// True for a capture that is also in Recent Captures, so closing it unedited loses nothing.
    private var replaceable = false

    private static let swatches: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen,
                                              .systemBlue, .systemPurple, .black, .white]
    private static let swatchNames: [String] = ["Red", "Orange", "Yellow", "Green", "Blue", "Purple",
                                                "Black", "White"]

    /// True if any window holds edits that have not been copied or saved.
    static var hasUnsavedWork: Bool {
        editors.forEach { $0.canvas.commitText() }
        return editors.contains { $0.isUnsaved }
    }

    private var isUnsaved: Bool { doc.hasChanges && doc.revision != exportedRevision }

    static func open(_ shot: Shot, replaceable: Bool = false) {
        let editor = EditorWindowController(shot: shot)
        editor.replaceable = replaceable
        editors.append(editor)
        editor.show()
    }

    /// Closes the windows of earlier captures that were never edited, so a new capture does not pile up on them.
    static func closeReplaceable() {
        let old = editors.filter { $0.replaceable && !$0.doc.isModified && $0.window.attachedSheet == nil }
        for editor in old {
            AppWindows.forget(editor.window)
            editor.window.close()
        }
        editors.removeAll { editor in old.contains { $0 === editor } }
    }

    private init(shot: Shot) {
        doc = ShotDocument(shot: shot)
        canvas = CanvasView(doc: doc)
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let width = min(max(CGFloat(shot.image.width) / shot.scale + 40, 960), visible.width * 0.94)
        let height = min(max(CGFloat(shot.image.height) / shot.scale + 130, 480), visible.height * 0.94)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        // Open on the desktop the user is looking at, including over a full-screen app.
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.contentMinSize = NSSize(width: 920, height: 420)
        window.delegate = self
        if let raw = UserDefaults.standard.object(forKey: "lastTool") as? Int, let last = Tool(rawValue: raw) {
            canvas.tool = last
        }
        canvas.canvasDelegate = self
        canvas.strokePoints = Prefs.strokeWidth
        let savedColor = UserDefaults.standard.integer(forKey: "swatch")
        let swatch = EditorWindowController.swatches.indices.contains(savedColor) ? savedColor : 0
        selectedSwatch = swatch
        canvas.strokeColor = EditorWindowController.swatches[swatch]
        buildContent()
        updateTitle()
    }

    private func show() {
        AppWindows.didOpen()
        window.center()
        AppWindows.bringForward(window)
        window.contentView?.layoutSubtreeIfNeeded()
        canvas.zoomToFit()
        window.makeFirstResponder(canvas)
        canvas.showHint()
    }

    private func buildContent() {
        let content = NSView(frame: window.contentLayoutRect)

        toolPicker = NSSegmentedControl(images: Tool.allCases.map { symbolImage($0.symbols, $0.title) },
                                        trackingMode: .selectOne, target: self, action: #selector(toolPicked))
        for tool in Tool.allCases {
            toolPicker.setToolTip("\(tool.title) (\(tool.key.uppercased()))", forSegment: tool.rawValue)
        }
        toolPicker.selectedSegment = canvas.tool.rawValue

        colorWell.color = canvas.strokeColor
        colorWell.target = self
        colorWell.action = #selector(colorChanged)
        colorWell.widthAnchor.constraint(equalToConstant: 44).isActive = true
        colorWell.heightAnchor.constraint(equalToConstant: 24).isActive = true

        var style: [NSView] = [colorWell]
        swatchButtons = []
        for (index, color) in EditorWindowController.swatches.enumerated() {
            let name = EditorWindowController.swatchNames[index]
            let button = ActionButton.icon(["circle.fill"], name) { [weak self] _ in
                UserDefaults.standard.set(index, forKey: "swatch")
                self?.selectedSwatch = index
                self?.refreshSwatches()
                self?.colorWell.color = color
                self?.canvas.applyStyle(color: color)
            }
            button.isBordered = false
            swatchButtons.append(button)
            style.append(button)
        }
        refreshSwatches()

        let slider = NSSlider(value: Double(Prefs.strokeWidth), minValue: 1, maxValue: 16,
                              target: self, action: #selector(widthChanged(_:)))
        slider.isContinuous = false
        slider.toolTip = "Thickness, text size and blur strength"
        slider.widthAnchor.constraint(equalToConstant: 90).isActive = true
        let weight = NSImageView(frame: .zero)
        weight.image = symbolImage(["lineweight"], "Thickness")
        let fill = ActionButton.checkbox("Fill") { [weak self] box in
            self?.canvas.applyStyle(filled: box.state == .on)
        }
        fill.toolTip = "Solid shapes, and a background behind text"
        style.append(contentsOf: [divider(), weight, slider, fill, divider()] as [NSView])

        let history: [NSView] = [
            ActionButton.icon(["arrow.uturn.backward"], "Undo (⌘Z)") { [weak self] _ in self?.canvas.performUndo(nil) },
            ActionButton.icon(["arrow.uturn.forward"], "Redo (⇧⌘Z)") { [weak self] _ in self?.canvas.performRedo(nil) },
            divider()
        ]
        let picture: [NSView] = [
            ActionButton.icon(["rotate.right"], "Rotate") { [weak self] _ in self?.rotate() },
            ActionButton.icon(["arrow.up.left.and.arrow.down.right"], "Resize") { [weak self] _ in self?.resize() },
            ActionButton.icon(["photo.on.rectangle"], "Add a backdrop") { [weak self] _ in self?.addBackdrop() },
            divider()
        ]
        let handle = DragHandle(frame: NSRect(x: 0, y: 0, width: 24, height: 24))
        handle.image = symbolImage(["hand.draw", "hand.point.up.left"], "Drag image")
        handle.toolTip = "Drag this into another app"
        handle.provider = { [weak self] in self?.temporaryFile() }
        handle.dropped = { [weak self] in
            guard let self = self else { return }
            self.exportedRevision = self.doc.revision
        }
        handle.widthAnchor.constraint(equalToConstant: 24).isActive = true
        handle.heightAnchor.constraint(equalToConstant: 24).isActive = true
        let share: [NSView] = [
            ActionButton.icon(["text.viewfinder"], "Copy text or QR code") { [weak self] _ in
                if let image = self?.rendered() { Recognizer.copyContents(of: image) }
            },
            ActionButton.icon(["pin"], "Pin on top of other windows") { [weak self] _ in
                guard let self = self, let image = self.rendered() else { return }
                PinView.pin(image, scale: self.doc.scale)
                Toast.show("Pinned. Scroll to resize, double-click to close.", duration: 3)
            },
            handle
        ]

        let secondRow = NSStackView(views: style + history + picture + share)
        secondRow.spacing = 5

        let copy = ActionButton.push("Copy") { [weak self] _ in self?.canvasCopyAll() }
        copy.image = symbolImage(["doc.on.doc"], "Copy")
        copy.imagePosition = .imageLeading
        copy.bezelColor = .controlAccentColor
        copy.toolTip = "Copy the picture (⌘C)"
        copy.refusesFirstResponder = true
        let save = ActionButton.push("Save") { [weak self] _ in self?.smSave(nil) }
        save.image = symbolImage(["square.and.arrow.down"], "Save")
        save.imagePosition = .imageLeading
        save.toolTip = "Save to your folder (⌘S)"
        save.refusesFirstResponder = true
        let firstRow = NSStackView()
        firstRow.addView(toolPicker, in: .leading)
        firstRow.addView(save, in: .trailing)
        firstRow.addView(copy, in: .trailing)

        let scroll = NSScrollView()
        let clip = CenteringClipView()
        clip.drawsBackground = true
        clip.backgroundColor = .underPageBackgroundColor
        scroll.contentView = clip
        scroll.documentView = canvas
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true

        for label in [hintLabel, infoLabel] {
            label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingTail
        }
        hintLabel.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(240), for: .horizontal)
        infoLabel.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(480), for: .horizontal)

        let zoomOut = ActionButton.icon(["minus"], "Zoom out (⌘−)") { [weak self] _ in self?.smZoomOut(nil) }
        let percent = ActionButton.push("100%") { [weak self] _ in self?.smZoomActual(nil) }
        percent.toolTip = "Actual size (⌘0)"
        percent.refusesFirstResponder = true
        percent.widthAnchor.constraint(equalToConstant: 70).isActive = true
        zoomButton = percent
        let zoomIn = ActionButton.icon(["plus"], "Zoom in (⌘=)") { [weak self] _ in self?.smZoomIn(nil) }
        let fit = ActionButton.push("Fit") { [weak self] _ in self?.smZoomFit(nil) }
        fit.toolTip = "Fit the window (⌘1)"
        fit.refusesFirstResponder = true
        for button in [zoomOut, percent, zoomIn, fit] { button.controlSize = .small }
        let bottomRow = NSStackView()
        bottomRow.spacing = 4
        bottomRow.addView(hintLabel, in: .leading)
        for view in [infoLabel, zoomOut, percent, zoomIn, fit] as [NSView] {
            bottomRow.addView(view, in: .trailing)
        }
        bottomRow.setCustomSpacing(12, after: infoLabel)

        for view in [firstRow, secondRow, scroll, bottomRow] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            firstRow.topAnchor.constraint(equalTo: content.topAnchor, constant: 8),
            firstRow.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
            firstRow.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            secondRow.topAnchor.constraint(equalTo: firstRow.bottomAnchor, constant: 8),
            secondRow.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
            scroll.topAnchor.constraint(equalTo: secondRow.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomRow.topAnchor, constant: -4),
            bottomRow.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
            bottomRow.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            bottomRow.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -5)
        ])
        window.contentView = content
    }

    private func divider() -> NSView {
        let line = NSBox()
        line.boxType = .separator
        line.widthAnchor.constraint(equalToConstant: 1).isActive = true
        line.heightAnchor.constraint(equalToConstant: 20).isActive = true
        return line
    }

    private static func swatchImage(_ color: NSColor, selected: Bool) -> NSImage {
        return NSImage(size: NSSize(width: 20, height: 20), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 4, dy: 4))
            color.setFill()
            circle.fill()
            NSColor.gray.setStroke()
            circle.stroke()
            if selected {
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5))
                ring.lineWidth = 2
                NSColor.controlAccentColor.setStroke()
                ring.stroke()
            }
            return true
        }
    }

    private func refreshSwatches() {
        for (index, button) in swatchButtons.enumerated() {
            button.image = EditorWindowController.swatchImage(EditorWindowController.swatches[index],
                                                              selected: index == selectedSwatch)
        }
    }

    private func updateTitle() {
        window.title = "\(AppInfo.name): \(doc.image.width) × \(doc.image.height)"
    }

    private func rendered() -> CGImage? {
        canvas.commitText()
        return Renderer.render(doc)
    }

    @objc private func toolPicked() {
        if let tool = Tool(rawValue: toolPicker.selectedSegment) { canvas.tool = tool }
        window.makeFirstResponder(canvas)
    }

    @objc private func colorChanged() {
        selectedSwatch = nil
        refreshSwatches()
        canvas.applyStyle(color: colorWell.color, continuous: true)
    }

    @objc private func widthChanged(_ sender: NSSlider) {
        Prefs.set(sender.doubleValue, "strokeWidth")
        canvas.applyStyle(points: CGFloat(sender.doubleValue))
    }

    // MARK: Saving

    @objc func smSave(_ sender: Any?) { save() }

    @discardableResult
    private func save() -> Bool {
        guard let image = rendered() else { return false }
        if let url = savedURL { return write(image, to: url) }
        guard let url = Export.saveToFolder(image, scale: doc.scale) else { return false }
        savedURL = url
        exportedRevision = doc.revision
        Toast.show("Saved \(url.lastPathComponent)")
        return true
    }

    @objc func smSaveAs(_ sender: Any?) {
        guard let image = rendered() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = Prefs.saveAsJPEG ? [.jpeg, .png] : [.png, .jpeg]
        panel.nameFieldStringValue = Export.fileName() + "." + Prefs.imageExtension
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self = self, response == .OK, let url = panel.url else { return }
            if self.write(image, to: url) { self.savedURL = url }
        }
    }

    @discardableResult
    private func write(_ image: CGImage, to url: URL) -> Bool {
        let jpeg = ["jpg", "jpeg"].contains(url.pathExtension.lowercased())
        do {
            guard let data = Export.data(image, scale: doc.scale, jpeg: jpeg) else { return false }
            try data.write(to: url)
            exportedRevision = doc.revision
            Toast.show("Saved \(url.lastPathComponent)")
            return true
        } catch {
            Toast.show("Could not save: \(error.localizedDescription)", duration: 4)
            return false
        }
    }

    private func temporaryFile() -> URL? {
        let jpeg = Prefs.saveAsJPEG
        guard let image = rendered(), let data = Export.data(image, scale: doc.scale, jpeg: jpeg) else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("\(AppInfo.name)-drag")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = Export.freeURL(in: folder, name: Export.fileName(), ext: Prefs.imageExtension)
        do { try data.write(to: url) } catch { return nil }
        return url
    }

    // MARK: Zoom

    @objc func smZoomIn(_ sender: Any?) { canvas.setZoom(canvas.zoom * 1.25) }
    @objc func smZoomOut(_ sender: Any?) { canvas.setZoom(canvas.zoom / 1.25) }
    @objc func smZoomActual(_ sender: Any?) { canvas.zoomActual() }
    @objc func smZoomFit(_ sender: Any?) { canvas.zoomToFit() }

    // MARK: Whole-picture changes

    private func rotate() {
        guard let image = rendered(),
              let ctx = makeBitmapContext(width: image.height, height: image.width, like: image) else { return }
        ctx.translateBy(x: 0, y: CGFloat(image.width))
        ctx.rotate(by: -.pi / 2)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        replacePicture(ctx.makeImage())
    }

    private func resize() {
        let field = NSTextField(string: "50")
        field.frame = NSRect(x: 0, y: 0, width: 200, height: 24)
        let alert = NSAlert()
        alert.messageText = "Resize image"
        alert.informativeText = "New size as a percentage (5 to 400)."
        alert.accessoryView = field
        alert.addButton(withTitle: "Resize")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let entered = field.stringValue.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
        guard let percent = Double(entered), percent >= 5, percent <= 400 else {
            Toast.show("Enter a size from 5 to 400 percent", duration: 3)
            return
        }
        guard let image = rendered() else { return }
        let width = max(1, Int(Double(image.width) * percent / 100))
        let height = max(1, Int(Double(image.height) * percent / 100))
        guard let ctx = makeBitmapContext(width: width, height: height, like: image) else { return }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        replacePicture(ctx.makeImage())
    }

    private func addBackdrop() {
        let gradients: [(String, NSColor, NSColor)] = [
            ("Ocean", .systemTeal, .systemIndigo),
            ("Sunset", .systemOrange, .systemPink),
            ("Forest", .systemGreen, .systemTeal),
            ("Grape", .systemPurple, .systemBlue),
            ("Graphite", .darkGray, .black),
            ("Paper", .white, NSColor(white: 0.88, alpha: 1))
        ]
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.addItems(withTitles: gradients.map { $0.0 })
        let padding = NSSlider(value: 64, minValue: 0, maxValue: 200, target: nil, action: nil)
        let radius = NSSlider(value: 12, minValue: 0, maxValue: 40, target: nil, action: nil)
        for slider in [padding, radius] { slider.widthAnchor.constraint(equalToConstant: 180).isActive = true }
        let shadow = NSButton(checkboxWithTitle: "Shadow", target: nil, action: nil)
        shadow.state = .on
        let stack = NSStackView(views: [
            popup,
            NSStackView(views: [NSTextField(labelWithString: "Padding"), padding]),
            NSStackView(views: [NSTextField(labelWithString: "Corners"), radius]),
            shadow
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.frame = NSRect(x: 0, y: 0, width: 260, height: 130)
        let alert = NSAlert()
        alert.messageText = "Backdrop"
        alert.accessoryView = stack
        alert.addButton(withTitle: "Apply")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn, let image = rendered() else { return }

        let chosen = gradients[max(0, popup.indexOfSelectedItem)]
        let pad = Int(CGFloat(padding.doubleValue) * doc.scale)
        let width = image.width + pad * 2, height = image.height + pad * 2
        guard let ctx = makeBitmapContext(width: width, height: height, like: image),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let gradient = CGGradient(colorsSpace: space,
                                        colors: [chosen.1.cgColor, chosen.2.cgColor] as CFArray,
                                        locations: [0, 1]) else { return }
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: height), end: CGPoint(x: width, y: 0), options: [])
        let frame = CGRect(x: pad, y: pad, width: image.width, height: image.height)
        let corner = min(CGFloat(radius.doubleValue) * doc.scale, frame.width / 2, frame.height / 2)
        ctx.saveGState()
        if shadow.state == .on {
            ctx.setShadow(offset: CGSize(width: 0, height: -8 * doc.scale), blur: 28 * doc.scale,
                          color: NSColor.black.withAlphaComponent(0.45).cgColor)
        }
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.addPath(CGPath(roundedRect: frame, cornerWidth: corner, cornerHeight: corner, transform: nil))
        ctx.clip()
        ctx.draw(image, in: frame)
        ctx.endTransparencyLayer()
        ctx.restoreGState()
        replacePicture(ctx.makeImage())
    }

    private func replacePicture(_ image: CGImage?) {
        guard let new = image else { return }
        doc.flatten(into: new)
        canvas.reload()
    }

    // MARK: CanvasDelegate

    func canvasStatus(_ text: String) {
        hintLabel.stringValue = text
        hintLabel.toolTip = text
    }

    func canvasInfo(_ text: String) { infoLabel.stringValue = text }

    func canvasZoomChanged(_ percent: Int) { zoomButton?.title = "\(percent)%" }

    func canvasToolChanged(_ tool: Tool) {
        toolPicker.selectedSegment = tool.rawValue
        // Remember drawing tools only, so a new capture is ready to mark up.
        if tool != .select && tool != .crop && tool != .picker {
            UserDefaults.standard.set(tool.rawValue, forKey: "lastTool")
        }
    }

    func canvasSizeChanged() {
        updateTitle()
        canvas.zoomToFit()
    }

    func canvasCopyAll() {
        guard let image = rendered() else { return }
        Export.copy(image, scale: doc.scale)
        exportedRevision = doc.revision
        Toast.show("Copied to clipboard")
    }

    func canvasEscape() {
        if Prefs.escCopies { canvasCopyAll() }
        window.performClose(nil)
    }

    // MARK: NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        canvas.commitText()
        guard isUnsaved else { return true }
        let alert = NSAlert()
        alert.messageText = "Keep your edits?"
        alert.informativeText = "This picture has changes that you have not copied or saved."
        alert.addButton(withTitle: "Copy & Close")
        alert.addButton(withTitle: "Save & Close")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Discard").hasDestructiveAction = true
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self = self else { return }
            switch response {
            case .alertFirstButtonReturn:
                self.canvasCopyAll()
            case .alertSecondButtonReturn:
                if !self.save() { return }
            case .alertThirdButtonReturn:
                return
            default:
                break
            }
            // Closes without asking again, once the sheet is gone.
            DispatchQueue.main.async { self.window.close() }
        }
        return false
    }

    /// Gives back the memory of rebuildable caches (pixel copy, blur results) while another app is in front.
    func windowDidResignKey(_ notification: Notification) {
        doc.releaseCaches()
    }

    func windowWillClose(_ notification: Notification) {
        colorWell.deactivate()
        AppWindows.willClose(window)
        DispatchQueue.main.async {
            EditorWindowController.editors.removeAll { $0 === self }
        }
    }
}
