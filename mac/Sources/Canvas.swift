import AppKit

protocol CanvasDelegate: AnyObject {
    /// What the user can do next.
    func canvasStatus(_ text: String)
    /// Position and colour under the pointer.
    func canvasInfo(_ text: String)
    func canvasZoomChanged(_ percent: Int)
    func canvasToolChanged(_ tool: Tool)
    func canvasSizeChanged()
    func canvasCopyAll()
    func canvasEscape()
}

/// The interactive view that shows the screenshot and its annotations.
final class CanvasView: NSView, NSTextViewDelegate {
    private enum Drag {
        case none
        case creating(Annotation)
        case moving(Annotation, last: CGPoint, changed: Bool)
        case resizing(Annotation, handle: Int, changed: Bool)
        case region(CGPoint)
    }

    let doc: ShotDocument
    weak var canvasDelegate: CanvasDelegate?
    private(set) var zoom: CGFloat = 1
    var strokeColor: NSColor = .systemRed
    var strokePoints: CGFloat = 4
    var fillShapes = false

    var tool: Tool = .arrow {
        didSet {
            commitText()
            if tool != oldValue {
                selected = nil
                region = nil
            }
            needsDisplay = true
            canvasDelegate?.canvasToolChanged(tool)
            showHint()
        }
    }

    private var selected: Annotation?
    private var region: CGRect?
    private var dragState = Drag.none
    private var cursorPoint = CGPoint.zero
    private var textEditor: NSTextView?
    private var editing: Annotation?
    private var editingIsNew = false
    private var originalText = ""
    private var compareColor: RGB?
    /// The object whose colour is being adjusted continuously, so that it makes one undo step.
    private weak var recoloured: Annotation?
    private var recolouredAt: TimeInterval = 0
    private var restyledText = false

    init(doc: ShotDocument) {
        self.doc = doc
        super.init(frame: NSRect(origin: .zero, size: doc.size))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func showHint() { canvasDelegate?.canvasStatus(tool.hint) }

    // MARK: Zoom

    private func updateSize() {
        setFrameSize(NSSize(width: doc.size.width * zoom, height: doc.size.height * zoom))
        needsDisplay = true
    }

    func setZoom(_ value: CGFloat, anchor: CGPoint? = nil) {
        commitText()
        let new = min(16, max(0.02, value))
        guard let scroll = enclosingScrollView else {
            zoom = new
            updateSize()
            reportZoom()
            return
        }
        let clip = scroll.contentView
        let visible = clip.bounds
        let point = anchor ?? CGPoint(x: visible.midX, y: visible.midY)
        let imagePoint = CGPoint(x: point.x / zoom, y: point.y / zoom)
        let offset = CGPoint(x: point.x - visible.minX, y: point.y - visible.minY)
        zoom = new
        updateSize()
        let origin = CGPoint(x: imagePoint.x * new - offset.x, y: imagePoint.y * new - offset.y)
        let target = clip.constrainBoundsRect(NSRect(origin: origin, size: visible.size))
        clip.scroll(to: target.origin)
        scroll.reflectScrolledClipView(clip)
        reportZoom()
    }

    private func reportZoom() {
        canvasDelegate?.canvasZoomChanged(Int((zoom * doc.scale * 100).rounded()))
    }

    func zoomToFit() {
        guard let clip = enclosingScrollView?.contentView else { return }
        let fit = min(clip.frame.width / doc.size.width, clip.frame.height / doc.size.height)
        setZoom(min(fit, 1 / doc.scale))
    }

    func zoomActual() { setZoom(1 / doc.scale) }

    override func magnify(with event: NSEvent) {
        setZoom(zoom * (1 + event.magnification), anchor: convert(event.locationInWindow, from: nil))
    }

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            setZoom(zoom * (1 + event.scrollingDeltaY * 0.01), anchor: convert(event.locationInWindow, from: nil))
        } else {
            super.scrollWheel(with: event)
        }
    }

    /// Call after the base picture changed size or content.
    func reload() {
        selected = nil
        region = nil
        updateSize()
        canvasDelegate?.canvasSizeChanged()
        showHint()
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.scaleBy(x: zoom, y: zoom)
        ctx.interpolationQuality = zoom * doc.scale >= 3 ? .none : .high
        Renderer.draw(doc, in: ctx, skipping: editing)

        let unit = 1 / zoom
        if let r = region {
            if tool == .crop {
                // Dim everything that will be cut away.
                ctx.saveGState()
                ctx.addRect(CGRect(origin: .zero, size: doc.size))
                ctx.addRect(r)
                ctx.setFillColor(NSColor.black.withAlphaComponent(0.5).cgColor)
                ctx.fillPath(using: .evenOdd)
                ctx.restoreGState()
            }
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.stroke(r, width: unit * 1.5)
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setLineDash(phase: 0, lengths: [unit * 5, unit * 5])
            ctx.stroke(r, width: unit * 1.5)
            ctx.setLineDash(phase: 0, lengths: [])
            let roomBelow = r.maxY + unit * 24 <= doc.size.height
            drawLabel("\(Int(r.width)) × \(Int(r.height))",
                      at: CGPoint(x: r.minX, y: roomBelow ? r.maxY + unit * 4 : r.maxY - unit * 24), size: unit * 11)
        }
        if let a = selected, editing == nil {
            ctx.setStrokeColor(NSColor.systemBlue.cgColor)
            if a.handles.isEmpty {
                ctx.setLineDash(phase: 0, lengths: [unit * 4, unit * 3])
                ctx.stroke(a.bounds.insetBy(dx: -unit * 3, dy: -unit * 3), width: unit)
                ctx.setLineDash(phase: 0, lengths: [])
            }
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.setLineWidth(unit * 1.5)
            for h in a.handles {
                let dot = CGRect(x: h.x - unit * 5, y: h.y - unit * 5, width: unit * 10, height: unit * 10)
                ctx.fillEllipse(in: dot)
                ctx.strokeEllipse(in: dot)
            }
        }
        ctx.restoreGState()
    }

    // MARK: Mouse

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    private func imagePoint(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x / zoom, y: p.y / zoom)
    }

    private func clamped(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(max(p.x, 0), doc.size.width), y: min(max(p.y, 0), doc.size.height))
    }

    private func colorUnderCursor() -> RGB? {
        doc.pixels?.rgb(Int(cursorPoint.x), Int(cursorPoint.y))
    }

    override func mouseMoved(with event: NSEvent) {
        cursorPoint = imagePoint(event)
        guard CGRect(origin: .zero, size: doc.size).contains(cursorPoint), let rgb = colorUnderCursor() else { return }
        var status = "\(Int(cursorPoint.x)), \(Int(cursorPoint.y))   \(rgb.formatted)"
        if let other = compareColor {
            let ratio = rgb.contrast(with: other)
            let grade = ratio >= 7 ? "AAA" : ratio >= 4.5 ? "AA" : ratio >= 3 ? "AA large text only" : "fail"
            status += String(format: "   Contrast with %@: %.2f:1 (%@)", other.hex, ratio, grade)
        }
        canvasDelegate?.canvasInfo(status)
    }

    override func mouseDown(with event: NSEvent) {
        let wasEditing = textEditor != nil
        commitText()
        window?.makeFirstResponder(self)
        let p = imagePoint(event)
        cursorPoint = p
        let tolerance = 7 / zoom
        dragState = .none
        recoloured = nil

        if tool == .picker {
            guard let rgb = colorUnderCursor() else { return }
            if event.modifierFlags.contains(.shift) {
                compareColor = rgb
                canvasDelegate?.canvasStatus("Comparing with \(rgb.hex): point at another colour to see the contrast")
            } else {
                Export.copy(text: rgb.formatted)
                Toast.show("Copied \(rgb.formatted)")
            }
            return
        }
        if tool == .crop {
            selected = nil
            region = nil
            dragState = .region(clamped(p))
            needsDisplay = true
            return
        }
        if let a = selected, let index = a.handles.firstIndex(where: { hypot($0.x - p.x, $0.y - p.y) <= tolerance * 1.3 }) {
            dragState = .resizing(a, handle: index, changed: false)
            return
        }
        if tool == .select {
            if let a = doc.annotations.last(where: { $0.hit(p, tolerance: tolerance) }) {
                selected = a
                region = nil
                if event.clickCount == 2 && a.kind == .text {
                    beginEditing(a, isNew: false)
                } else {
                    startMoving(a, from: p, duplicate: event.modifierFlags.contains(.option))
                }
            } else {
                selected = nil
                region = nil
                dragState = .region(clamped(p))
            }
            needsDisplay = true
            return
        }
        if tool == .text {
            if let a = doc.annotations.last(where: { $0.kind == .text && $0.hit(p, tolerance: tolerance) }) {
                selected = a
                beginEditing(a, isNew: false)
            } else if !wasEditing {
                doc.checkpoint()
                let a = makeAnnotation(.text, at: p)
                a.start = CGPoint(x: p.x - a.textPadding, y: p.y - a.fontSize * 0.6)
                doc.annotations.append(a)
                selected = a
                beginEditing(a, isNew: true)
            }
            needsDisplay = true
            return
        }
        if tool != .draw, tool != .highlight, let a = selected, a.hit(p, tolerance: tolerance) {
            startMoving(a, from: p, duplicate: event.modifierFlags.contains(.option))
            return
        }
        guard let kind = tool.kind else { return }
        doc.checkpoint()
        let a = makeAnnotation(kind, at: p)
        if kind == .counter { a.number = doc.nextNumber }
        if kind == .draw { a.points = [p] }
        if kind == .highlight { a.color = NSColor.systemYellow }
        doc.annotations.append(a)
        selected = a
        region = nil
        dragState = .creating(a)
        needsDisplay = true
    }

    private func makeAnnotation(_ kind: Annotation.Kind, at p: CGPoint) -> Annotation {
        let a = Annotation(kind: kind, start: p, end: p)
        a.color = strokeColor
        a.width = strokePoints * doc.scale
        a.filled = fillShapes
        return a
    }

    private func startMoving(_ a: Annotation, from p: CGPoint, duplicate: Bool) {
        if duplicate {
            doc.checkpoint()
            let copy = a.clone()
            if copy.kind == .counter { copy.number = doc.nextNumber }
            doc.annotations.append(copy)
            selected = copy
            dragState = .moving(copy, last: p, changed: true)
        } else {
            dragState = .moving(a, last: p, changed: false)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        var p = imagePoint(event)
        cursorPoint = p
        let shift = event.modifierFlags.contains(.shift)
        switch dragState {
        case .none:
            return
        case .creating(let a):
            switch a.kind {
            case .draw:
                a.points.append(p)
            case .counter:
                a.start = p
                a.end = p
            default:
                if shift { p = constrain(p, from: a.start, kind: a.kind) }
                if a.kind == .ruler && !event.modifierFlags.contains(.option) {
                    // Rulers snap to horizontal or vertical unless Option is held.
                    if abs(p.x - a.start.x) > abs(p.y - a.start.y) { p.y = a.start.y } else { p.x = a.start.x }
                }
                a.end = p
            }
        case .moving(let a, let last, let changed):
            if !changed { doc.checkpoint() }
            // The checkpoint copies the annotations, so the live object is still the one being moved.
            a.move(by: CGPoint(x: p.x - last.x, y: p.y - last.y))
            dragState = .moving(a, last: p, changed: true)
        case .resizing(let a, let index, let changed):
            if !changed { doc.checkpoint() }
            var handle = index
            switch a.kind {
            case .line, .ruler, .arrow:
                if shift && handle < 2 { p = constrain(p, from: handle == 0 ? a.end : a.start, kind: a.kind) }
                if handle == 0 { a.start = p } else if handle == 1 { a.end = p } else { a.control = p }
            default:
                if handle == 4 {
                    a.control = p
                } else {
                    // Keep the opposite corner fixed and drag this one.
                    if !changed {
                        let corners = a.handles
                        a.start = corners[(handle + 2) % 4]
                        a.end = corners[handle]
                        handle = -1
                    }
                    a.end = shift ? constrain(p, from: a.start, kind: a.kind) : p
                    handle = -1
                }
            }
            dragState = .resizing(a, handle: handle, changed: true)
        case .region(let origin):
            var q = clamped(p)
            if shift { q = clamped(constrain(q, from: origin, kind: .rect)) }
            region = CGRect(x: min(origin.x, q.x), y: min(origin.y, q.y),
                            width: abs(origin.x - q.x), height: abs(origin.y - q.y)).integral
        }
        autoscroll(with: event)
        needsDisplay = true
    }

    /// Shift: squares for boxes, 45 degree steps for lines.
    private func constrain(_ p: CGPoint, from a: CGPoint, kind: Annotation.Kind) -> CGPoint {
        let dx = p.x - a.x, dy = p.y - a.y
        if kind == .line || kind == .arrow || kind == .ruler {
            let angle = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
            let length = hypot(dx, dy)
            return CGPoint(x: a.x + cos(angle) * length, y: a.y + sin(angle) * length)
        }
        let side = max(abs(dx), abs(dy))
        return CGPoint(x: a.x + (dx < 0 ? -side : side), y: a.y + (dy < 0 ? -side : side))
    }

    override func mouseUp(with event: NSEvent) {
        if case .creating(let a) = dragState {
            let small = max(a.rect.width, a.rect.height) < 4 / zoom
            if a.kind != .counter && a.kind != .draw && small {
                doc.annotations.removeAll { $0 === a }
                doc.dropCheckpoint()
                selected = doc.annotations.last { $0.hit(imagePoint(event), tolerance: 7 / zoom) }
            } else if a.kind == .magnify {
                // Place the enlarged copy next to the source, on whichever side has room.
                let r = a.rect
                var x = r.maxX + r.width * 1.25
                if x + r.width > doc.size.width { x = r.minX - r.width * 1.25 }
                if x - r.width < 0 { x = r.midX }
                let y = min(max(r.midY, r.height), max(r.height, doc.size.height - r.height))
                a.control = CGPoint(x: x, y: y)
            } else if a.kind == .draw {
                selected = nil
            }
        }
        dragState = .none
        if tool == .crop, region != nil {
            canvasDelegate?.canvasStatus("Press Return to crop, Esc to cancel")
        } else if tool == .select, let r = region, r.width > 2, r.height > 2 {
            canvasDelegate?.canvasStatus("Return crop · ⌘C copy · C average colour · B blur · X pixelate · E erase")
        } else {
            if tool == .select { region = nil }
            // The colour picker keeps its comparison message.
            if tool != .picker { showHint() }
        }
        needsDisplay = true
    }

    // MARK: Text editing

    private func beginEditing(_ a: Annotation, isNew: Bool) {
        if !isNew { doc.checkpoint() }
        editing = a
        restyledText = false
        editingIsNew = isNew
        originalText = a.text
        dragState = .none

        let lineHeight = a.fontSize * zoom * 1.3
        let frame = NSRect(x: (a.start.x + a.textPadding) * zoom, y: (a.start.y + a.textPadding) * zoom,
                           width: 20, height: lineHeight)
        let view = NSTextView(frame: frame)
        view.isRichText = false
        view.allowsUndo = true
        view.font = NSFont.boldSystemFont(ofSize: a.fontSize * zoom)
        view.textColor = a.color
        view.insertionPointColor = a.color
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.size = NSSize(width: 100_000, height: 100_000)
        view.isHorizontallyResizable = true
        view.isVerticallyResizable = true
        view.minSize = NSSize(width: 20, height: lineHeight)
        view.maxSize = NSSize(width: 100_000, height: 100_000)
        view.string = a.text
        view.delegate = self
        addSubview(view)
        view.sizeToFit()
        textEditor = view
        window?.makeFirstResponder(view)
        needsDisplay = true
    }

    func commitText() {
        guard let view = textEditor, let a = editing else { return }
        textEditor = nil
        editing = nil
        a.text = view.string
        view.delegate = nil
        view.removeFromSuperview()
        if a.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            doc.annotations.removeAll { $0 === a }
            if selected === a { selected = nil }
            if editingIsNew { doc.dropCheckpoint() }
        } else if !editingIsNew && !restyledText && a.text == originalText {
            doc.dropCheckpoint()
        }
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    func textDidChange(_ notification: Notification) { textEditor?.sizeToFit() }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                textView.insertNewlineIgnoringFieldEditor(nil)
            } else {
                commitText()
            }
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            commitText()
            return true
        }
        return false
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            super.keyDown(with: event)
            return
        }
        let shift = event.modifierFlags.contains(.shift)
        switch event.keyCode {
        case 53:
            if selected != nil || region != nil {
                selected = nil
                region = nil
                needsDisplay = true
                showHint()
            } else {
                canvasDelegate?.canvasEscape()
            }
        case 36, 76:
            if let r = region {
                doc.crop(to: r)
                reload()
            }
        case 51, 117:
            deleteSelection()
        case 48:
            if let rgb = colorUnderCursor() {
                Export.copy(text: rgb.formatted)
                Toast.show("Copied \(rgb.formatted)")
            }
        case 123, 124, 125, 126:
            let horizontal = event.keyCode == 123 || event.keyCode == 124
            if tool == .ruler {
                measure(horizontal: horizontal)
            } else if let a = selected {
                let step: CGFloat = shift ? 10 : 1
                var d = CGPoint.zero
                if event.keyCode == 123 { d.x = -step }
                if event.keyCode == 124 { d.x = step }
                if event.keyCode == 125 { d.y = step }
                if event.keyCode == 126 { d.y = -step }
                // Holding the key down is one undo step.
                if event.isARepeat { doc.touch() } else { doc.checkpoint() }
                a.move(by: d)
                needsDisplay = true
            } else {
                super.keyDown(with: event)
            }
        default:
            handleCharacter(event.charactersIgnoringModifiers?.lowercased() ?? "", event)
        }
    }

    private func handleCharacter(_ c: String, _ event: NSEvent) {
        if let r = region {
            if c == "c", let rgb = doc.pixels?.average(r) {
                Export.copy(text: rgb.formatted)
                Toast.show("Average colour \(rgb.formatted) copied")
                return
            }
            let effects: [String: Annotation.Kind] = ["b": .blur, "x": .pixelate, "e": .erase, "s": .spotlight]
            if let kind = effects[c] {
                doc.checkpoint()
                let a = makeAnnotation(kind, at: r.origin)
                a.end = CGPoint(x: r.maxX, y: r.maxY)
                doc.annotations.append(a)
                region = nil
                needsDisplay = true
                showHint()
                return
            }
        }
        if let digit = Int(c), digit >= 1, digit <= 9 {
            if let a = selected, a.kind == .picture {
                doc.checkpoint()
                a.opacity = CGFloat(digit) / 9
            } else {
                doc.spotlightDim = CGFloat(digit) / 10
                if doc.annotations.contains(where: { $0.kind == .spotlight }) { doc.touch() }
            }
            needsDisplay = true
            return
        }
        if let match = Tool.allCases.first(where: { $0.key == c }) {
            tool = match
        } else {
            super.keyDown(with: event)
        }
    }

    /// Measures the same-colour gap around the pointer and leaves a ruler there.
    private func measure(horizontal: Bool) {
        guard let pixels = doc.pixels, CGRect(origin: .zero, size: doc.size).contains(cursorPoint) else { return }
        let x = Int(cursorPoint.x), y = Int(cursorPoint.y)
        let low = pixels.edge(fromX: x, y: y, dx: horizontal ? -1 : 0, dy: horizontal ? 0 : -1)
        let high = pixels.edge(fromX: x, y: y, dx: horizontal ? 1 : 0, dy: horizontal ? 0 : 1)
        let a = makeAnnotation(.ruler, at: .zero)
        if horizontal {
            a.start = CGPoint(x: CGFloat(low.0), y: CGFloat(y) + 0.5)
            a.end = CGPoint(x: CGFloat(high.0 + 1), y: CGFloat(y) + 0.5)
        } else {
            a.start = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(low.1))
            a.end = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(high.1 + 1))
        }
        doc.checkpoint()
        doc.annotations.append(a)
        needsDisplay = true
    }

    private func deleteSelection() {
        guard let a = selected else { return }
        doc.checkpoint()
        doc.annotations.removeAll { $0 === a }
        selected = nil
        needsDisplay = true
    }

    /// Applies the toolbar style to the selected object.
    func applyStyle(color: NSColor? = nil, points: CGFloat? = nil, filled: Bool? = nil, continuous: Bool = false) {
        if let c = color { strokeColor = c }
        if let w = points { strokePoints = w }
        if let f = filled { fillShapes = f }
        if let view = textEditor, let c = color {
            view.textColor = c
            view.insertionPointColor = c
        }
        guard let a = selected else { return }
        var differs = false
        if let c = color, c != a.color { differs = true }
        if let w = points, w * doc.scale != a.width { differs = true }
        if let f = filled, f != a.filled { differs = true }
        guard differs else { return }
        if editing != nil {
            restyledText = true
        } else {
            let now = ProcessInfo.processInfo.systemUptime
            if continuous && recoloured === a && now - recolouredAt < 1 {
                doc.touch()
            } else {
                doc.checkpoint()
            }
            recoloured = continuous ? a : nil
            recolouredAt = now
        }
        if let c = color { a.color = c }
        if let w = points { a.width = w * doc.scale }
        if let f = filled { a.filled = f }
        if let w = points, let view = textEditor {
            view.font = NSFont.boldSystemFont(ofSize: (8 + w * doc.scale * 4) * zoom)
            view.sizeToFit()
        }
        needsDisplay = true
    }

    // MARK: Menu actions

    @objc func copy(_ sender: Any?) {
        commitText()
        if let r = region, let full = Renderer.render(doc), let part = full.cropping(to: r) {
            Export.copy(part, scale: doc.scale)
            Toast.show("Selection copied")
        } else {
            canvasDelegate?.canvasCopyAll()
        }
    }

    @objc func paste(_ sender: Any?) {
        guard let shot = Export.fromPasteboard() else {
            Toast.show("No image on the clipboard")
            return
        }
        var size = CGSize(width: shot.image.width, height: shot.image.height)
        let fit = min(1, doc.size.width * 0.8 / size.width, doc.size.height * 0.8 / size.height)
        size = CGSize(width: size.width * fit, height: size.height * fit)
        let origin = CGPoint(x: (doc.size.width - size.width) / 2, y: (doc.size.height - size.height) / 2)
        tool = .select
        doc.checkpoint()
        let a = Annotation(kind: .picture, start: origin,
                           end: CGPoint(x: origin.x + size.width, y: origin.y + size.height))
        a.picture = shot.image
        doc.annotations.append(a)
        selected = a
        needsDisplay = true
    }

    @objc func performUndo(_ sender: Any?) {
        if let view = textEditor { view.undoManager?.undo(); return }
        let before = doc.size
        doc.undo()
        afterHistoryChange(before)
    }

    @objc func performRedo(_ sender: Any?) {
        if let view = textEditor { view.undoManager?.redo(); return }
        let before = doc.size
        doc.redo()
        afterHistoryChange(before)
    }

    private func afterHistoryChange(_ before: CGSize) {
        selected = nil
        region = nil
        if doc.size != before {
            reload()
        } else {
            needsDisplay = true
            showHint()
        }
    }

    @objc func duplicateSelection(_ sender: Any?) {
        guard let a = selected else { return }
        doc.checkpoint()
        let copy = a.clone()
        copy.move(by: CGPoint(x: 12 * doc.scale, y: 12 * doc.scale))
        if copy.kind == .counter { copy.number = doc.nextNumber }
        doc.annotations.append(copy)
        selected = copy
        needsDisplay = true
    }
}
