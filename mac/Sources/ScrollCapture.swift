import AppKit

/// Joins successive captures of one region into a tall image while the user scrolls.
final class ScrollStitcher {
    enum Step { case unchanged, matched, lost }

    private static let buckets = 64
    private let width: Int
    private let frameHeight: Int
    private var canvas: [UInt8]
    private var previous: [UInt8]
    /// Row of the canvas where the most recent matched frame starts.
    private var position = 0

    var canvasHeight: Int { canvas.count / (width * 4) }

    init(first: PixelBuffer) {
        width = first.width
        frameHeight = first.height
        canvas = first.data
        previous = ScrollStitcher.signature(first)
    }

    func add(_ frame: PixelBuffer) -> Step {
        guard frame.width == width, frame.height == frameHeight else { return .lost }
        let current = ScrollStitcher.signature(frame)
        let n = ScrollStitcher.buckets
        let h = frameHeight

        func sameRow(_ y: Int) -> Bool {
            var sum = 0
            for c in 0..<n { sum += abs(Int(previous[y * n + c]) - Int(current[y * n + c])) }
            return sum < n
        }
        // Rows that did not move at the top and bottom (sticky headers and footers).
        var top = 0
        while top < h && sameRow(top) { top += 1 }
        if top == h { return .unchanged }
        var bottom = 0
        while bottom < h - top && sameRow(h - 1 - bottom) { bottom += 1 }
        let span = h - top - bottom
        if span < 40 { return .unchanged }

        // Ignore columns that never change, such as a fixed sidebar.
        var columns: [Int] = []
        for c in 0..<n {
            for y in top..<(h - bottom) where abs(Int(previous[y * n + c]) - Int(current[y * n + c])) > 6 {
                columns.append(c)
                break
            }
        }
        if columns.isEmpty { return .unchanged }

        var bestScore = 6.0
        var bestShift = 0
        let minimumOverlap = max(24, span / 5)
        previous.withUnsafeBufferPointer { a -> Void in
            current.withUnsafeBufferPointer { b -> Void in
                var distance = 1
                while distance <= span - minimumOverlap {
                    let overlap = span - distance
                    let samples = Double(overlap * columns.count)
                    // Positive shift: content moved up (scrolling down).
                    for direction in [1, -1] {
                        let limit = bestScore * samples
                        var sum = 0
                        var row = top
                        while row < top + overlap {
                            let ay = direction > 0 ? row + distance : row
                            let by = direction > 0 ? row : row + distance
                            for c in columns { sum += abs(Int(a[ay * n + c]) - Int(b[by * n + c])) }
                            if Double(sum) >= limit { break }
                            row += 1
                        }
                        let score = Double(sum) / samples
                        if score < bestScore - 0.01 {
                            bestScore = score
                            bestShift = direction * distance
                        }
                    }
                    distance += 1
                }
            }
        }
        if bestShift == 0 { return .lost }

        previous = current
        let rowBytes = width * 4
        let newPosition = position + bestShift
        if newPosition < 0 {
            let extra = -newPosition
            let head = frame.data[0..<((top + extra) * rowBytes)]
            canvas.replaceSubrange(0..<(top * rowBytes), with: head)
            position = 0
        } else {
            position = newPosition
            let extra = newPosition + h - canvasHeight
            if extra > 0 {
                canvas.removeLast(min(canvas.count, bottom * rowBytes))
                canvas.append(contentsOf: frame.data[((h - bottom - extra) * rowBytes)...])
            }
        }
        return .matched
    }

    func makeImage() -> CGImage? { PixelBuffer.image(from: canvas, width: width, height: canvasHeight) }

    /// One brightness value per row for each of 64 column groups.
    private static func signature(_ frame: PixelBuffer) -> [UInt8] {
        let n = buckets
        // Leave out the right edge, where scroll bars appear.
        let usable = max(1, frame.width * 97 / 100)
        var out = [UInt8](repeating: 0, count: frame.height * n)
        frame.data.withUnsafeBufferPointer { p -> Void in
            for y in 0..<frame.height {
                for bucket in 0..<n {
                    var x = bucket * usable / n
                    let end = max(x + 1, (bucket + 1) * usable / n)
                    var sum = 0
                    var count = 0
                    while x < end {
                        let i = (y * frame.width + x) * 4
                        sum += Int(p[i]) * 3 + Int(p[i + 1]) * 6 + Int(p[i + 2])
                        count += 10
                        x += 2
                    }
                    out[y * n + bucket] = UInt8(sum / count)
                }
            }
        }
        return out
    }
}

final class ScrollCaptureSession: NSObject {
    private let rect: CGRect
    private let completion: (Shot?) -> Void
    private let queue = DispatchQueue(label: "scroll-capture")
    private var stitcher: ScrollStitcher?
    private var scale: CGFloat = 1
    private var finished = false
    private var panel: NSPanel?
    private var border: NSWindow?
    private let status = NSTextField(labelWithString: "Scroll slowly through the content")

    init(rect: CGRect, completion: @escaping (Shot?) -> Void) {
        self.rect = rect
        self.completion = completion
    }

    func start() {
        showWindows()
        // Let the selection overlay leave the screen before the first frame.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.tick() }
    }

    private func showWindows() {
        // Convert from top-left global coordinates to AppKit's bottom-left ones.
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        let area = NSRect(x: rect.minX, y: mainHeight - rect.maxY, width: rect.width, height: rect.height)

        let frame = area.insetBy(dx: -3, dy: -3)
        let outline = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        outline.isOpaque = false
        outline.backgroundColor = .clear
        outline.ignoresMouseEvents = true
        outline.level = .statusBar
        outline.isReleasedWhenClosed = false
        outline.sharingType = .none
        let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        view.layer?.borderColor = NSColor.systemRed.cgColor
        view.layer?.borderWidth = 2
        outline.contentView = view
        outline.orderFrontRegardless()
        border = outline

        let size = NSSize(width: 360, height: 78)
        let screen = NSScreen.screens.first { $0.frame.intersects(area) } ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        var origin = NSPoint(x: area.midX - size.width / 2, y: area.minY - size.height - 36)
        if origin.y < visible.minY { origin.y = area.maxY + 10 }
        if origin.y + size.height + 28 > visible.maxY {
            // No room above or below: use a side, or a corner as a last resort.
            origin.y = visible.minY + 10
            if area.maxX + size.width + 10 <= visible.maxX { origin.x = area.maxX + 10 }
            else if area.minX - size.width - 10 >= visible.minX { origin.x = area.minX - size.width - 10 }
            else { origin.x = visible.maxX - size.width - 10 }
        }
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)

        let p = NSPanel(contentRect: NSRect(origin: origin, size: size),
                        styleMask: [.titled, .utilityWindow, .nonactivatingPanel], backing: .buffered, defer: false)
        p.title = "Scrolling Capture"
        p.level = .statusBar
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.sharingType = .none

        let done = ActionButton.push("Done") { [weak self] _ in self?.finish(keep: true) }
        let cancel = ActionButton.push("Cancel") { [weak self] _ in self?.finish(keep: false) }
        let buttons = NSStackView(views: [cancel, done])
        let stack = NSStackView(views: [status, buttons])
        stack.orientation = .vertical
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        p.contentView = stack
        p.orderFrontRegardless()
        panel = p
    }

    private func tick() {
        guard !finished else { return }
        let region = rect
        let limit = Prefs.scrollMaxHeight
        queue.async {
            var message = ""
            var full = false
            if let image = ScreenGrabber.rect(region, cursor: false), let buffer = PixelBuffer(image) {
                if let stitcher = self.stitcher {
                    let step = stitcher.add(buffer)
                    message = step == .lost
                        ? "Lost track: scroll back a little, then go slower"
                        : "Captured \(stitcher.canvasHeight) px"
                    full = stitcher.canvasHeight >= limit
                } else {
                    self.stitcher = ScrollStitcher(first: buffer)
                    self.scale = max(1, CGFloat(image.width) / region.width)
                    message = "Scroll slowly through the content"
                }
            }
            let text = message
            let reachedLimit = full
            DispatchQueue.main.async {
                guard !self.finished else { return }
                if !text.isEmpty { self.status.stringValue = text }
                if reachedLimit { self.finish(keep: true); return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.tick() }
            }
        }
    }

    private func finish(keep: Bool) {
        guard !finished else { return }
        finished = true
        panel?.orderOut(nil)
        border?.orderOut(nil)
        queue.async {
            var shot: Shot?
            if keep, let image = self.stitcher?.makeImage() { shot = Shot(image: image, scale: self.scale) }
            let result = shot
            // The stitched canvas can be hundreds of MB; let go of it before the editor opens.
            self.stitcher = nil
            DispatchQueue.main.async { self.completion(result) }
        }
    }
}
