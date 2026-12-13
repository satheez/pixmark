import AppKit

// MARK: - Drawing helpers

/// Draws a CGImage upright inside a context whose origin is at the top-left.
func drawCGImage(_ image: CGImage, in rect: CGRect, _ ctx: CGContext) {
    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.maxY)
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
    ctx.restoreGState()
}

/// White text on a dark rounded box. Requires a flipped graphics context.
func drawLabel(_ text: String, at point: CGPoint, size: CGFloat, centered: Bool = false) {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium),
        .foregroundColor: NSColor.white
    ]
    let string = text as NSString
    let textSize = string.size(withAttributes: attributes)
    let pad = size * 0.4
    var origin = point
    if centered {
        origin.x -= textSize.width / 2 + pad
        origin.y -= textSize.height / 2 + pad
    }
    let box = NSRect(x: origin.x, y: origin.y, width: textSize.width + pad * 2, height: textSize.height + pad * 2)
    NSColor.black.withAlphaComponent(0.75).setFill()
    NSBezierPath(roundedRect: box, xRadius: pad, yRadius: pad).fill()
    string.draw(at: NSPoint(x: box.minX + pad, y: box.minY + pad), withAttributes: attributes)
}

func makeBitmapContext(width: Int, height: Int, like image: CGImage?) -> CGContext? {
    let fallback = CGColorSpace(name: CGColorSpace.sRGB)!
    var preferred = fallback
    if let space = image?.colorSpace, space.model == .rgb { preferred = space }
    for space in [preferred, fallback] {
        if let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                               space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            return ctx
        }
    }
    return nil
}

/// A copy that owns its own pixels. `CGImage.cropping(to:)` shares the memory of the original,
/// so a small crop would otherwise keep a whole frozen screen alive for as long as the crop lives.
func detachedCopy(_ image: CGImage) -> CGImage {
    guard let ctx = makeBitmapContext(width: image.width, height: image.height, like: image) else { return image }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return ctx.makeImage() ?? image
}

/// Rough size of a picture in memory.
func byteSize(_ image: CGImage) -> Int { image.bytesPerRow * image.height }

func symbolImage(_ names: [String], _ label: String) -> NSImage {
    for name in names {
        if let image = NSImage(systemSymbolName: name, accessibilityDescription: label) { return image }
    }
    return NSImage(named: NSImage.actionTemplateName) ?? NSImage(size: NSSize(width: 16, height: 16))
}

// MARK: - Colour and pixels

struct RGB: Equatable {
    let r: UInt8, g: UInt8, b: UInt8

    var hex: String { String(format: "#%02X%02X%02X", Int(r), Int(g), Int(b)) }

    var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }

    private var linear: (Double, Double, Double) {
        func f(_ v: UInt8) -> Double {
            let c = Double(v) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return (f(r), f(g), f(b))
    }

    var luminance: Double {
        let (lr, lg, lb) = linear
        return 0.2126 * lr + 0.7152 * lg + 0.0722 * lb
    }

    /// WCAG 2 contrast ratio, from 1 to 21.
    func contrast(with other: RGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    private var oklch: String {
        let (lr, lg, lb) = linear
        let l = cbrt(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb)
        let m = cbrt(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb)
        let s = cbrt(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb)
        let lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        let chroma = (a * a + bb * bb).squareRoot()
        var hue = atan2(bb, a) * 180 / Double.pi
        if hue < 0 { hue += 360 }
        if chroma < 0.0001 { hue = 0 }
        return String(format: "oklch(%.1f%% %.3f %.1f)", lightness * 100, chroma, hue)
    }

    var formatted: String {
        switch Prefs.colorFormat {
        case 1: return String(hex.dropFirst())
        case 2: return "rgb(\(r), \(g), \(b))"
        case 3: return oklch
        default: return hex
        }
    }
}

/// An sRGB, 8-bit RGBA copy of an image. Row 0 is the top row.
final class PixelBuffer {
    let width: Int
    let height: Int
    let data: [UInt8]

    init?(_ image: CGImage) {
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        width = w
        height = h
        data = bytes
    }

    func rgb(_ x: Int, _ y: Int) -> RGB {
        let cx = min(max(x, 0), width - 1), cy = min(max(y, 0), height - 1)
        let i = (cy * width + cx) * 4
        return RGB(r: data[i], g: data[i + 1], b: data[i + 2])
    }

    func average(_ rect: CGRect) -> RGB {
        let area = rect.integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard !area.isEmpty else { return rgb(Int(rect.minX), Int(rect.minY)) }
        var r = 0, g = 0, b = 0, n = 0
        for y in Int(area.minY)..<Int(area.maxY) {
            for x in Int(area.minX)..<Int(area.maxX) {
                let i = (y * width + x) * 4
                r += Int(data[i]); g += Int(data[i + 1]); b += Int(data[i + 2]); n += 1
            }
        }
        return RGB(r: UInt8(r / n), g: UInt8(g / n), b: UInt8(b / n))
    }

    /// Walks from a pixel in one direction while the colour stays close, returning the last matching pixel.
    func edge(fromX x: Int, y: Int, dx: Int, dy: Int) -> (Int, Int) {
        let base = rgb(x, y)
        var cx = x, cy = y
        while true {
            let nx = cx + dx, ny = cy + dy
            if nx < 0 || ny < 0 || nx >= width || ny >= height { break }
            let c = rgb(nx, ny)
            let difference = max(abs(Int(c.r) - Int(base.r)), abs(Int(c.g) - Int(base.g)), abs(Int(c.b) - Int(base.b)))
            if difference > 24 { break }
            cx = nx
            cy = ny
        }
        return (cx, cy)
    }

    static func image(from bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

// MARK: - Controls

final class ActionButton: NSButton {
    private var handler: ((ActionButton) -> Void)?

    private static func base(_ handler: @escaping (ActionButton) -> Void) -> ActionButton {
        let button = ActionButton(frame: .zero)
        button.handler = handler
        button.target = button
        button.action = #selector(fire)
        return button
    }

    static func push(_ title: String, _ handler: @escaping (ActionButton) -> Void) -> ActionButton {
        let button = base(handler)
        button.setButtonType(.momentaryPushIn)
        button.bezelStyle = .rounded
        button.title = title
        return button
    }

    static func checkbox(_ title: String, _ handler: @escaping (ActionButton) -> Void) -> ActionButton {
        let button = base(handler)
        button.setButtonType(.switch)
        button.title = title
        return button
    }

    static func icon(_ symbols: [String], _ tip: String, _ handler: @escaping (ActionButton) -> Void) -> ActionButton {
        let button = base(handler)
        button.setButtonType(.momentaryPushIn)
        button.bezelStyle = .texturedRounded
        button.title = ""
        button.image = symbolImage(symbols, tip)
        button.imagePosition = .imageOnly
        button.toolTip = tip
        button.refusesFirstResponder = true
        return button
    }

    @objc private func fire() { handler?(self) }
}

/// Lets the finished image be dragged into another app as a file.
final class DragHandle: NSImageView, NSDraggingSource {
    var provider: (() -> URL?)?
    /// Called when another app accepted the file.
    var dropped: (() -> Void)?

    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        guard let url = provider?() else { return }
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        item.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        if !operation.isEmpty { dropped?() }
    }
}

/// Looks after the editor and settings windows. The Dock icon shows only while one of them is open.
enum AppWindows {
    /// Windows taken off screen for the capture in progress, front to back.
    private static var hidden: [NSWindow] = []

    static func didOpen() {
        NSApp.setActivationPolicy(.regular)
    }

    /// Puts a window in front of everything else, even while the Dock icon is still appearing.
    static func bringForward(_ window: NSWindow) {
        window.makeKeyAndOrderFront(nil)
        // Shows the window even if macOS has not made this the active app yet.
        window.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        // macOS can drop the first request right after the Dock icon appears, so ask once more.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            guard window.isVisible else { return }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
    }

    /// Takes the app's own windows off screen so that they do not appear in a new capture.
    /// Returns true if there was anything to hide.
    static func hideForCapture() -> Bool {
        let showing = NSApp.windows.filter {
            $0.isVisible && $0.styleMask.contains(.titled) && !($0 is NSPanel) && $0.attachedSheet == nil
        }
        hidden = showing.sorted { $0.orderedIndex < $1.orderedIndex }
        hidden.forEach { $0.orderOut(nil) }
        return !hidden.isEmpty
    }

    static func restoreAfterCapture() {
        let windows = hidden
        hidden = []
        windows.reversed().forEach { $0.orderFront(nil) }
        if NSApp.isActive { windows.first?.makeKey() }
    }

    /// Stops a window that is being closed from being restored later.
    static func forget(_ window: NSWindow) {
        hidden.removeAll { $0 === window }
    }

    static func willClose(_ closing: NSWindow) {
        forget(closing)
        DispatchQueue.main.async {
            let remaining = NSApp.windows.contains {
                $0 !== closing && ($0.isVisible || $0.isMiniaturized)
                    && $0.styleMask.contains(.titled) && !($0 is NSPanel)
            }
            if !remaining && AppWindows.hidden.isEmpty { NSApp.setActivationPolicy(.accessory) }
        }
    }
}
