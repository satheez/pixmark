import AppKit
import CoreImage

enum Tool: Int, CaseIterable {
    case select, arrow, line, rect, ellipse, text, counter, draw, highlight, spotlight
    case blur, pixelate, erase, magnify, ruler, picker, crop

    var key: String {
        let keys = ["v", "a", "l", "r", "o", "t", "n", "d", "h", "s", "b", "x", "e", "m", "u", "i", "c"]
        return keys[rawValue]
    }

    var title: String {
        let titles = ["Select", "Arrow", "Line", "Rectangle", "Oval", "Text", "Step counter", "Freehand",
                      "Highlighter", "Spotlight", "Blur", "Pixelate", "Erase", "Magnifier", "Ruler",
                      "Colour picker", "Crop"]
        return titles[rawValue]
    }

    var symbols: [String] {
        switch self {
        case .select: return ["cursorarrow"]
        case .arrow: return ["arrow.up.right"]
        case .line: return ["line.diagonal"]
        case .rect: return ["rectangle"]
        case .ellipse: return ["circle"]
        case .text: return ["textformat"]
        case .counter: return ["1.circle"]
        case .draw: return ["scribble", "pencil"]
        case .highlight: return ["highlighter", "paintbrush.pointed"]
        case .spotlight: return ["flashlight.on.fill", "sun.max"]
        case .blur: return ["drop"]
        case .pixelate: return ["squareshape.split.3x3", "square.grid.3x3"]
        case .erase: return ["eraser", "rectangle.slash"]
        case .magnify: return ["plus.magnifyingglass"]
        case .ruler: return ["ruler"]
        case .picker: return ["eyedropper"]
        case .crop: return ["crop"]
        }
    }

    /// One line of help shown under the picture while the tool is selected.
    var hint: String {
        let hints: [String] = [
            "Click an object to move it, or drag an area and press Return to crop. B blurs, X pixelates, E erases the area.",
            "Drag to draw an arrow. Drag its middle dot to bend it. Shift snaps to 45°.",
            "Drag to draw a line. Shift snaps to 45°.",
            "Drag to draw a rectangle. Shift makes a square.",
            "Drag to draw an oval. Shift makes a circle.",
            "Click to type. Return finishes, Shift-Return starts a new line.",
            "Click to place the next numbered step.",
            "Drag to draw freehand.",
            "Drag over what you want to highlight.",
            "Drag around what should stay bright. Keys 1–9 set the dimming.",
            "Drag over an area to blur it. For passwords, use Erase.",
            "Drag over an area to pixelate it. For passwords, use Erase.",
            "Drag over something to remove it completely.",
            "Drag around a detail, then drag the enlarged copy where you want it.",
            "Drag to measure (Option for any angle). Arrow keys measure the gap under the pointer.",
            "Click to copy a colour. Shift-click to compare contrast.",
            "Drag the part to keep, then press Return."
        ]
        return hints[rawValue]
    }

    var kind: Annotation.Kind? {
        switch self {
        case .arrow: return .arrow
        case .line: return .line
        case .rect: return .rect
        case .ellipse: return .ellipse
        case .text: return .text
        case .counter: return .counter
        case .draw: return .draw
        case .highlight: return .highlight
        case .spotlight: return .spotlight
        case .blur: return .blur
        case .pixelate: return .pixelate
        case .erase: return .erase
        case .magnify: return .magnify
        case .ruler: return .ruler
        case .select, .picker, .crop: return nil
        }
    }
}

/// One editable object. All geometry is in image pixels, origin at the top-left.
final class Annotation {
    enum Kind {
        case arrow, line, rect, ellipse, text, counter, draw, highlight, spotlight
        case blur, pixelate, erase, magnify, ruler, picture
    }

    var kind: Kind
    var start: CGPoint
    var end: CGPoint
    /// Arrow: a point the curve passes through. Magnifier: centre of the enlarged copy.
    var control: CGPoint?
    var points: [CGPoint] = []
    var color: NSColor = .systemRed
    var width: CGFloat = 4
    var filled = false
    var text = ""
    var number = 1
    var picture: CGImage?
    var opacity: CGFloat = 1

    init(kind: Kind, start: CGPoint, end: CGPoint) {
        self.kind = kind
        self.start = start
        self.end = end
    }

    func clone() -> Annotation {
        let a = Annotation(kind: kind, start: start, end: end)
        a.control = control
        a.points = points
        a.color = color
        a.width = width
        a.filled = filled
        a.text = text
        a.number = number
        a.picture = picture
        a.opacity = opacity
        return a
    }

    var rect: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
               width: abs(start.x - end.x), height: abs(start.y - end.y))
    }

    var fontSize: CGFloat { 8 + width * 4 }
    var textPadding: CGFloat { fontSize * 0.25 }
    var counterRadius: CGFloat { 6 + width * 2.5 }

    var textAttributes: [NSAttributedString.Key: Any] {
        [.font: NSFont.boldSystemFont(ofSize: fontSize),
         .foregroundColor: filled ? contrastingColor(color) : color]
    }

    var bubbleRect: CGRect {
        let c = control ?? CGPoint(x: rect.midX, y: rect.midY)
        return CGRect(x: c.x - rect.width, y: c.y - rect.height, width: rect.width * 2, height: rect.height * 2)
    }

    var bounds: CGRect {
        switch kind {
        case .text:
            let size = (text as NSString).size(withAttributes: textAttributes)
            return CGRect(x: start.x, y: start.y, width: size.width + textPadding * 2,
                          height: size.height + textPadding * 2)
        case .counter:
            let r = counterRadius
            return CGRect(x: start.x - r, y: start.y - r, width: r * 2, height: r * 2)
        case .draw:
            guard let first = points.first else { return rect }
            var box = CGRect(origin: first, size: .zero)
            for p in points { box = box.union(CGRect(origin: p, size: .zero)) }
            return box.insetBy(dx: -width, dy: -width)
        case .arrow:
            guard let c = control else { return rect }
            return rect.union(CGRect(origin: c, size: .zero))
        default:
            return rect
        }
    }

    /// Positions of the draggable handles.
    var handles: [CGPoint] {
        switch kind {
        case .line, .ruler:
            return [start, end]
        case .arrow:
            return [start, end, control ?? CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)]
        case .rect, .ellipse, .highlight, .spotlight, .blur, .pixelate, .erase, .picture, .magnify:
            let r = rect
            var list = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                        CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
            if kind == .magnify { list.append(CGPoint(x: bubbleRect.midX, y: bubbleRect.midY)) }
            return list
        case .text, .counter, .draw:
            return []
        }
    }

    func move(by d: CGPoint) {
        start = CGPoint(x: start.x + d.x, y: start.y + d.y)
        end = CGPoint(x: end.x + d.x, y: end.y + d.y)
        if let c = control { control = CGPoint(x: c.x + d.x, y: c.y + d.y) }
        points = points.map { CGPoint(x: $0.x + d.x, y: $0.y + d.y) }
    }

    func hit(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        let reach = tolerance + width / 2
        switch kind {
        case .line, .ruler:
            return distance(p, start, end) <= reach
        case .arrow:
            guard let c = control else { return distance(p, start, end) <= reach * 1.5 }
            return distance(p, start, c) <= reach * 2 || distance(p, c, end) <= reach * 2
        case .rect, .ellipse:
            let outer = rect.insetBy(dx: -reach, dy: -reach)
            if filled { return outer.contains(p) }
            let inner = rect.insetBy(dx: reach, dy: reach)
            return outer.contains(p) && !(inner.width > 0 && inner.height > 0 && inner.contains(p))
        case .draw:
            if points.count == 1 { return hypot(p.x - points[0].x, p.y - points[0].y) <= reach }
            return zip(points, points.dropFirst()).contains { distance(p, $0, $1) <= reach }
        case .magnify:
            return bubbleRect.contains(p) || rect.contains(p)
        default:
            return bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(p)
        }
    }

    private func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = dx * dx + dy * dy
        let t = length == 0 ? 0 : max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length))
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }
}

func contrastingColor(_ color: NSColor) -> NSColor {
    guard let c = color.usingColorSpace(.sRGB) else { return .white }
    let brightness = 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent
    return brightness > 0.65 ? .black : .white
}

final class ShotDocument {
    private struct State {
        let image: CGImage
        let annotations: [Annotation]
    }

    private(set) var image: CGImage
    let scale: CGFloat
    var annotations: [Annotation] = []
    var spotlightDim: CGFloat = 0.55
    private var undoStack: [State] = []
    private var redoStack: [State] = []
    /// The redo history that the latest checkpoint discarded, in case that checkpoint turns out to be unnecessary.
    private var discardedRedo: [State] = []
    /// Changes with every edit, so the editor can tell whether the picture has been exported since.
    private(set) var revision = 0
    private var cachedPixels: PixelBuffer?
    private var effects: [String: CGImage] = [:]
    private var ciContext: CIContext?
    /// The undo history may hold at most this many bytes of distinct pictures (crops, rotations, flattened edits).
    private static let historyBudget = 192 * 1024 * 1024

    init(shot: Shot) {
        image = shot.image
        scale = shot.scale
    }

    var size: CGSize { CGSize(width: image.width, height: image.height) }

    /// True once the user has changed anything, even if it was undone afterwards.
    var isModified: Bool { !undoStack.isEmpty || !redoStack.isEmpty }

    /// True while the picture differs from the one that was captured or opened.
    var hasChanges: Bool { !undoStack.isEmpty }

    var pixels: PixelBuffer? {
        if cachedPixels == nil { cachedPixels = PixelBuffer(image) }
        return cachedPixels
    }

    private func snapshot() -> State { State(image: image, annotations: annotations.map { $0.clone() }) }

    private func restore(_ state: State) {
        if state.image !== image { replaceImage(state.image) }
        annotations = state.annotations
    }

    private func replaceImage(_ new: CGImage) {
        image = new
        cachedPixels = nil
        effects = [:]
    }

    /// Call before changing anything that should be undoable.
    func checkpoint() {
        undoStack.append(snapshot())
        trimHistory()
        discardedRedo = redoStack
        redoStack = []
        revision += 1
    }

    /// Keeps the undo history short, and small in memory: pictures are shared between steps
    /// until a crop, rotation or flatten replaces them, so only those steps cost real memory.
    private func trimHistory() {
        while undoStack.count > 40 { undoStack.removeFirst() }
        while undoStack.count > 3 && historyBytes() > ShotDocument.historyBudget { undoStack.removeFirst() }
    }

    private func historyBytes() -> Int {
        var seen = Set<ObjectIdentifier>()
        var total = 0
        var pictures: [CGImage] = [image]
        for state in undoStack { pictures.append(state.image) }
        for state in redoStack { pictures.append(state.image) }
        for picture in pictures where seen.insert(ObjectIdentifier(picture)).inserted {
            total += byteSize(picture)
        }
        return total
    }

    /// Frees everything that can be rebuilt on demand. Called when the editor is not in front.
    func releaseCaches() {
        cachedPixels = nil
        effects = [:]
        ciContext = nil
    }

    /// Takes back the latest checkpoint when nothing was changed after all.
    func dropCheckpoint() {
        guard undoStack.popLast() != nil else { return }
        redoStack = discardedRedo
        discardedRedo = []
        revision -= 1
    }

    /// Records a change that has no undo step of its own.
    func touch() { revision += 1 }

    func undo() {
        guard let state = undoStack.popLast() else { return }
        redoStack.append(snapshot())
        restore(state)
        revision += 1
    }

    func redo() {
        guard let state = redoStack.popLast() else { return }
        undoStack.append(snapshot())
        restore(state)
        revision += 1
    }

    var nextNumber: Int { (annotations.filter { $0.kind == .counter }.map { $0.number }.max() ?? 0) + 1 }

    func crop(to rect: CGRect) {
        let area = rect.integral.intersection(CGRect(origin: .zero, size: size))
        guard area.width >= 2, area.height >= 2, let part = image.cropping(to: area) else { return }
        let cropped = detachedCopy(part)
        checkpoint()
        replaceImage(cropped)
        annotations.forEach { $0.move(by: CGPoint(x: -area.minX, y: -area.minY)) }
    }

    /// Replaces the picture with a new one that already contains the annotations.
    func flatten(into new: CGImage) {
        checkpoint()
        replaceImage(new)
        annotations = []
    }

    /// The blurred or pixelated version of one part of the base picture.
    func filtered(_ area: CGRect, pixelate: Bool, strength: CGFloat) -> CGImage? {
        let key = "\(pixelate) \(area) \(strength)"
        if let cached = effects[key] { return cached }
        guard let crop = image.cropping(to: area) else { return nil }
        let input = CIImage(cgImage: crop)
        let parameters: [String: Any] = pixelate
            ? [kCIInputScaleKey: strength, kCIInputCenterKey: CIVector(x: 0, y: 0)]
            : [kCIInputRadiusKey: strength]
        let output = input.clampedToExtent()
            .applyingFilter(pixelate ? "CIPixellate" : "CIGaussianBlur", parameters: parameters)
        let context = ciContext ?? CIContext()
        ciContext = context
        guard let result = context.createCGImage(output, from: input.extent) else { return nil }
        if effects.count > 12 { effects = [:] }
        effects[key] = result
        return result
    }
}
