import AppKit

struct FrozenScreen {
    let info: ScreenInfo
    let image: CGImage
}

struct AreaSelection {
    let image: CGImage
    let scale: CGFloat
    let globalRect: CGRect
}

private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Covers every display with a frozen picture of itself and lets the user pick a region.
final class OverlayController {
    private var frames: [FrozenScreen]
    private let windowList: [WindowInfo]
    private let hint: String
    private var panels: [NSPanel] = []
    private var completion: ((AreaSelection?) -> Void)?

    init(frames: [FrozenScreen], windows: [WindowInfo], hint: String,
         completion: @escaping (AreaSelection?) -> Void) {
        self.frames = frames
        self.windowList = windows
        self.hint = hint
        self.completion = completion
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        let mouse = NSEvent.mouseLocation
        for frozen in frames {
            let screenFrame = frozen.info.screen.frame
            let panel = OverlayPanel(contentRect: screenFrame, styleMask: [.borderless], backing: .buffered, defer: false)
            panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.animationBehavior = .none
            // Stay usable if a capture starts while an alert or open dialog is waiting.
            panel.worksWhenModal = true

            let bounds = NSRect(origin: .zero, size: screenFrame.size)
            let container = NSView(frame: bounds)
            let picture = NSView(frame: bounds)
            let layer = CALayer()
            layer.contents = frozen.image
            layer.contentsGravity = .resize
            picture.layer = layer
            picture.wantsLayer = true

            let local = windowList.map { $0.bounds.offsetBy(dx: -frozen.info.bounds.minX, dy: -frozen.info.bounds.minY) }
            let selection = SelectionView(frame: bounds, frozen: frozen, windows: local, controller: self)
            selection.hint = hint
            selection.wantsLayer = true
            container.addSubview(picture)
            container.addSubview(selection)
            panel.contentView = container
            panel.setFrame(screenFrame, display: true)
            panel.orderFrontRegardless()
            panels.append(panel)

            if NSMouseInRect(mouse, screenFrame, false) {
                panel.makeKey()
                selection.cursor = CGPoint(x: mouse.x - screenFrame.minX, y: screenFrame.maxY - mouse.y)
            }
            panel.makeFirstResponder(selection)
        }
        NSCursor.crosshair.set()
    }

    func finish(_ selection: AreaSelection?) {
        guard let done = completion else { return }
        completion = nil
        let closing = panels
        panels = []
        closing.forEach { $0.orderOut(nil) }
        NSCursor.arrow.set()
        // Defer so the view that called us can finish handling its event.
        DispatchQueue.main.async {
            // Dropping the views releases the frozen screen pictures (tens of MB on a large display).
            closing.forEach { $0.contentView = nil; $0.close() }
            self.frames = []
            done(selection)
        }
    }
}

private final class SelectionView: NSView {
    private let frozen: FrozenScreen
    private let windows: [CGRect]
    private weak var controller: OverlayController?
    private var start: CGPoint?
    private var current: CGPoint?
    private var spaceDown = false
    var cursor: CGPoint?
    var hint = ""

    init(frame: NSRect, frozen: FrozenScreen, windows: [CGRect], controller: OverlayController) {
        self.frozen = frozen
        self.windows = windows
        self.controller = controller
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var pixelScale: CGFloat { CGFloat(frozen.image.width) / bounds.width }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    private func location(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: min(max(p.x, 0), bounds.width), y: min(max(p.y, 0), bounds.height))
    }

    private var selectionRect: CGRect? {
        guard let a = start, let b = current else { return nil }
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    private var hoveredWindow: CGRect? {
        guard start == nil, let c = cursor else { return nil }
        return windows.first { $0.contains(c) }?.intersection(bounds)
    }

    override func mouseMoved(with event: NSEvent) {
        if window?.isKeyWindow == false {
            window?.makeKey()
            window?.makeFirstResponder(self)
        }
        cursor = location(event)
        NSCursor.crosshair.set()
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        if start == nil { cursor = nil; needsDisplay = true }
    }

    override func mouseDown(with event: NSEvent) {
        let p = location(event)
        start = p
        current = p
        cursor = p
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        var p = location(event)
        if spaceDown, let a = start, let b = current {
            start = CGPoint(x: a.x + p.x - b.x, y: a.y + p.y - b.y)
        } else if event.modifierFlags.contains(.shift), let a = start {
            let side = max(abs(p.x - a.x), abs(p.y - a.y))
            p = CGPoint(x: a.x + (p.x < a.x ? -side : side), y: a.y + (p.y < a.y ? -side : side))
        }
        current = p
        cursor = p
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let rect = selectionRect else { return }
        if rect.width < 4 && rect.height < 4 {
            // A plain click takes the window under the pointer, or the whole screen.
            start = nil
            current = nil
            confirm(hoveredWindow ?? bounds)
        } else {
            confirm(rect)
        }
    }

    override func rightMouseDown(with event: NSEvent) { controller?.finish(nil) }

    private func confirm(_ rect: CGRect) {
        let s = pixelScale
        let imageBounds = CGRect(x: 0, y: 0, width: frozen.image.width, height: frozen.image.height)
        let pixels = CGRect(x: rect.minX * s, y: rect.minY * s, width: rect.width * s, height: rect.height * s)
            .integral.intersection(imageBounds)
        guard pixels.width >= 1, pixels.height >= 1, let cropped = frozen.image.cropping(to: pixels) else {
            controller?.finish(nil)
            return
        }
        // Copy the pixels so the full-screen picture can be freed as soon as the overlay closes.
        let image = detachedCopy(cropped)
        let global = rect.offsetBy(dx: frozen.info.bounds.minX, dy: frozen.info.bounds.minY)
        controller?.finish(AreaSelection(image: image, scale: s, globalRect: global))
    }

    private func color(at p: CGPoint) -> RGB? {
        let x = min(max(Int(p.x * pixelScale), 0), frozen.image.width - 1)
        let y = min(max(Int(p.y * pixelScale), 0), frozen.image.height - 1)
        guard let pixel = frozen.image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return nil }
        return PixelBuffer(pixel)?.rgb(0, 0)
    }

    override func keyDown(with event: NSEvent) {
        let step = (event.modifierFlags.contains(.shift) ? 10 : 1) / pixelScale
        var delta = CGPoint.zero
        switch event.keyCode {
        case 53:
            controller?.finish(nil)
            return
        case 48:
            if let c = cursor, let rgb = color(at: c) {
                Export.copy(text: rgb.formatted)
                controller?.finish(nil)
                Toast.show("Copied \(rgb.formatted)")
            }
            return
        case 36, 76:
            if let r = selectionRect, r.width >= 1, r.height >= 1 { confirm(r) } else { confirm(bounds) }
            return
        case 49:
            spaceDown = true
            return
        case 123: delta.x = -step
        case 124: delta.x = step
        case 125: delta.y = step
        case 126: delta.y = -step
        default:
            return
        }
        if let c = cursor {
            let moved = CGPoint(x: min(max(c.x + delta.x, 0), bounds.width), y: min(max(c.y + delta.y, 0), bounds.height))
            cursor = moved
            if start != nil { current = moved }
            needsDisplay = true
        }
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 { spaceDown = false }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.28).cgColor)
        ctx.fill(bounds)
        if let r = selectionRect ?? hoveredWindow {
            ctx.clear(r)
            ctx.setStrokeColor(NSColor.systemTeal.cgColor)
            ctx.stroke(r, width: 1.5)
        }
        guard let c = cursor else { return }
        if start == nil {
            drawLabel(hint, at: CGPoint(x: bounds.midX, y: bounds.height - 110), size: 13, centered: true)
        }
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.7).cgColor)
        ctx.setLineWidth(0.5)
        ctx.strokeLineSegments(between: [CGPoint(x: 0, y: c.y), CGPoint(x: bounds.width, y: c.y),
                                         CGPoint(x: c.x, y: 0), CGPoint(x: c.x, y: bounds.height)])
        drawLoupe(ctx, at: c)
    }

    private func drawLoupe(_ ctx: CGContext, at c: CGPoint) {
        let cells = 15
        let size: CGFloat = 135
        var origin = CGPoint(x: c.x + 20, y: c.y + 20)
        if origin.x + size > bounds.width { origin.x = c.x - 20 - size }
        if origin.y + size + 44 > bounds.height { origin.y = c.y - 64 - size }
        let box = CGRect(origin: origin, size: CGSize(width: size, height: size))

        let px = Int(c.x * pixelScale), py = Int(c.y * pixelScale)
        let wanted = CGRect(x: px - cells / 2, y: py - cells / 2, width: cells, height: cells)
        let available = wanted.intersection(CGRect(x: 0, y: 0, width: frozen.image.width, height: frozen.image.height))
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fill(box)
        let cell = size / CGFloat(cells)
        if !available.isEmpty, let crop = frozen.image.cropping(to: available) {
            ctx.saveGState()
            ctx.interpolationQuality = .none
            drawCGImage(crop, in: CGRect(x: box.minX + (available.minX - wanted.minX) * cell,
                                         y: box.minY + (available.minY - wanted.minY) * cell,
                                         width: available.width * cell, height: available.height * cell), ctx)
            ctx.restoreGState()
        }
        ctx.setStrokeColor(NSColor.systemTeal.cgColor)
        ctx.stroke(CGRect(x: box.minX + CGFloat(cells / 2) * cell, y: box.minY + CGFloat(cells / 2) * cell,
                          width: cell, height: cell), width: 1)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.stroke(box, width: 1)

        var info = "\(px), \(py)"
        if let r = selectionRect { info = "\(Int(r.width * pixelScale)) × \(Int(r.height * pixelScale)) px" }
        if let rgb = color(at: c) { info += "\n\(rgb.hex)  (Tab copies)" }
        drawLabel(info, at: CGPoint(x: box.minX, y: box.maxY + 4), size: 11)
    }
}
