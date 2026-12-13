import AppKit

/// Draws a document. The context must have a top-left origin and be the current flipped NSGraphicsContext.
enum Renderer {
    static func draw(_ doc: ShotDocument, in ctx: CGContext, skipping: Annotation? = nil) {
        let full = CGRect(origin: .zero, size: doc.size)
        drawCGImage(doc.image, in: full, ctx)
        let visible = doc.annotations.filter { $0 !== skipping }

        for a in visible where a.kind == .blur || a.kind == .pixelate || a.kind == .erase {
            drawEffect(a, doc, ctx)
        }

        let lights = visible.filter { $0.kind == .spotlight }
        if !lights.isEmpty {
            ctx.saveGState()
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            ctx.setFillColor(NSColor.black.withAlphaComponent(doc.spotlightDim).cgColor)
            ctx.fill(full)
            ctx.setBlendMode(.clear)
            for light in lights { ctx.fill(light.rect) }
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }

        for a in visible {
            ctx.saveGState()
            draw(a, doc, ctx)
            ctx.restoreGState()
        }
    }

    static func render(_ doc: ShotDocument) -> CGImage? {
        guard let ctx = makeBitmapContext(width: doc.image.width, height: doc.image.height, like: doc.image) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(doc.image.height))
        ctx.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        draw(doc, in: ctx)
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    private static func drawEffect(_ a: Annotation, _ doc: ShotDocument, _ ctx: CGContext) {
        let area = a.rect.integral.intersection(CGRect(origin: .zero, size: doc.size))
        guard area.width >= 2, area.height >= 2 else { return }
        if a.kind == .erase {
            // Fill with the average colour found just around the area.
            guard let pixels = doc.pixels else { return }
            let outer = area.insetBy(dx: -2, dy: -2)
            let strips = [CGRect(x: outer.minX, y: outer.minY, width: outer.width, height: 2),
                          CGRect(x: outer.minX, y: outer.maxY - 2, width: outer.width, height: 2),
                          CGRect(x: outer.minX, y: area.minY, width: 2, height: area.height),
                          CGRect(x: outer.maxX - 2, y: area.minY, width: 2, height: area.height)]
            let samples = strips.map { pixels.average($0) }
            let r = samples.map { Int($0.r) }.sorted()
            let g = samples.map { Int($0.g) }.sorted()
            let b = samples.map { Int($0.b) }.sorted()
            let fill = RGB(r: UInt8((r[1] + r[2]) / 2), g: UInt8((g[1] + g[2]) / 2), b: UInt8((b[1] + b[2]) / 2))
            ctx.setFillColor(fill.nsColor.cgColor)
            ctx.fill(area)
        } else {
            let pixelate = a.kind == .pixelate
            let strength = pixelate ? max(10, a.width * 3) : max(8, a.width * 2.5)
            if let image = doc.filtered(area, pixelate: pixelate, strength: strength) {
                drawCGImage(image, in: area, ctx)
            }
        }
    }

    private static func draw(_ a: Annotation, _ doc: ShotDocument, _ ctx: CGContext) {
        let color = a.color.cgColor
        ctx.setStrokeColor(color)
        ctx.setFillColor(color)
        ctx.setLineWidth(a.width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        let shadow = NSColor.black.withAlphaComponent(0.3).cgColor

        switch a.kind {
        case .arrow:
            ctx.setShadow(offset: .zero, blur: a.width, color: shadow)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            drawArrow(a, ctx)
            ctx.endTransparencyLayer()
        case .line:
            ctx.setShadow(offset: .zero, blur: a.width, color: shadow)
            ctx.strokeLineSegments(between: [a.start, a.end])
        case .rect:
            let corner = min(a.width, a.rect.width / 2, a.rect.height / 2)
            let path = CGPath(roundedRect: a.rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
            ctx.setShadow(offset: .zero, blur: a.width, color: shadow)
            ctx.addPath(path)
            if a.filled { ctx.fillPath() } else { ctx.strokePath() }
        case .ellipse:
            ctx.setShadow(offset: .zero, blur: a.width, color: shadow)
            if a.filled { ctx.fillEllipse(in: a.rect) } else { ctx.strokeEllipse(in: a.rect) }
        case .draw:
            guard let first = a.points.first else { return }
            ctx.move(to: first)
            if a.points.count < 3 {
                ctx.addLine(to: a.points.last ?? first)
            } else {
                // Curve through the midpoints to smooth out jitter.
                for i in 1..<(a.points.count - 1) {
                    let p = a.points[i], q = a.points[i + 1]
                    ctx.addQuadCurve(to: CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2), control: p)
                }
                ctx.addLine(to: a.points[a.points.count - 1])
            }
            ctx.strokePath()
        case .highlight:
            ctx.setBlendMode(.multiply)
            ctx.setFillColor(a.color.withAlphaComponent(0.45).cgColor)
            ctx.fill(a.rect)
        case .text:
            let box = a.bounds
            if a.filled {
                let corner = min(a.textPadding, box.width / 2, box.height / 2)
                ctx.addPath(CGPath(roundedRect: box, cornerWidth: corner, cornerHeight: corner, transform: nil))
                ctx.fillPath()
            }
            var attributes = a.textAttributes
            if !a.filled {
                let glow = NSShadow()
                glow.shadowColor = contrastingColor(a.color).withAlphaComponent(0.7)
                glow.shadowBlurRadius = 3
                attributes[.shadow] = glow
            }
            (a.text as NSString).draw(at: CGPoint(x: a.start.x + a.textPadding, y: a.start.y + a.textPadding),
                                      withAttributes: attributes)
        case .counter:
            ctx.setShadow(offset: .zero, blur: a.width, color: shadow)
            ctx.fillEllipse(in: a.bounds)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: a.counterRadius * 1.1),
                .foregroundColor: contrastingColor(a.color)
            ]
            let label = "\(a.number)" as NSString
            let size = label.size(withAttributes: attributes)
            label.draw(at: CGPoint(x: a.start.x - size.width / 2, y: a.start.y - size.height / 2),
                       withAttributes: attributes)
        case .magnify:
            drawMagnifier(a, doc, ctx)
        case .ruler:
            drawRuler(a, doc, ctx)
        case .picture:
            if let picture = a.picture {
                ctx.setAlpha(a.opacity)
                drawCGImage(picture, in: a.rect, ctx)
            }
        case .spotlight, .blur, .pixelate, .erase:
            break
        }
    }

    private static func drawArrow(_ a: Annotation, _ ctx: CGContext) {
        let mid = CGPoint(x: (a.start.x + a.end.x) / 2, y: (a.start.y + a.end.y) / 2)
        let through = a.control ?? mid
        // Bezier control point that makes the curve pass through `through`.
        let bend = CGPoint(x: 2 * through.x - mid.x, y: 2 * through.y - mid.y)
        var dx = a.end.x - bend.x, dy = a.end.y - bend.y
        if hypot(dx, dy) < 0.5 { dx = a.end.x - a.start.x; dy = a.end.y - a.start.y }
        let length = hypot(dx, dy)
        guard length > 0.5 else { return }
        let ux = dx / length, uy = dy / length
        let total = hypot(a.end.x - a.start.x, a.end.y - a.start.y)
        let head = min(max(a.width * 4.5, 14), total * 0.6)
        let base = CGPoint(x: a.end.x - ux * head, y: a.end.y - uy * head)
        let half = head * 0.5

        ctx.move(to: a.start)
        ctx.addQuadCurve(to: base, control: CGPoint(x: bend.x - ux * head / 2, y: bend.y - uy * head / 2))
        ctx.strokePath()

        ctx.move(to: a.end)
        ctx.addLine(to: CGPoint(x: base.x - uy * half, y: base.y + ux * half))
        ctx.addLine(to: CGPoint(x: base.x + uy * half, y: base.y - ux * half))
        ctx.closePath()
        ctx.fillPath()
    }

    private static func drawMagnifier(_ a: Annotation, _ doc: ShotDocument, _ ctx: CGContext) {
        let source = a.rect.integral.intersection(CGRect(origin: .zero, size: doc.size))
        guard source.width >= 2, source.height >= 2, let crop = doc.image.cropping(to: source) else { return }
        let bubble = a.bubbleRect
        let line = max(2, a.width / 2)
        ctx.setLineWidth(line)
        ctx.stroke(a.rect, width: line)
        if !bubble.intersects(a.rect) {
            ctx.strokeLineSegments(between: [CGPoint(x: a.rect.midX, y: a.rect.midY),
                                             CGPoint(x: bubble.midX, y: bubble.midY)])
        }
        let corner = min(a.width * 3, bubble.width / 2, bubble.height / 2)
        let path = CGPath(roundedRect: bubble, cornerWidth: corner, cornerHeight: corner, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: a.width * 4, color: NSColor.black.withAlphaComponent(0.5).cgColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.interpolationQuality = .none
        drawCGImage(crop, in: bubble, ctx)
        ctx.restoreGState()
        ctx.addPath(path)
        ctx.strokePath()
    }

    private static func drawRuler(_ a: Annotation, _ doc: ShotDocument, _ ctx: CGContext) {
        let dx = a.end.x - a.start.x, dy = a.end.y - a.start.y
        let length = hypot(dx, dy)
        guard length >= 1 else { return }
        let line = max(1, doc.scale)
        let tick = 5 * doc.scale
        let nx = -dy / length * tick, ny = dx / length * tick
        ctx.setLineWidth(line)
        ctx.setLineCap(.butt)
        ctx.strokeLineSegments(between: [
            a.start, a.end,
            CGPoint(x: a.start.x - nx, y: a.start.y - ny), CGPoint(x: a.start.x + nx, y: a.start.y + ny),
            CGPoint(x: a.end.x - nx, y: a.end.y - ny), CGPoint(x: a.end.x + nx, y: a.end.y + ny)
        ])
        var label = "\(Int(length.rounded())) px"
        if doc.scale > 1 { label += " · \(Int((length / doc.scale).rounded())) pt" }
        drawLabel(label, at: CGPoint(x: (a.start.x + a.end.x) / 2, y: (a.start.y + a.end.y) / 2),
                  size: 11 * doc.scale, centered: true)
    }
}
