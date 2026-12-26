// Draws the app icon: a classic NES-style controller.
// Usage:
//   swift scripts/make-icon.swift <out.png>  1024x1024 macOS icon
import AppKit

let topColor = NSColor(red: 0.56, green: 0.22, blue: 0.24, alpha: 1)
let bottomColor = NSColor(red: 0.32, green: 0.12, blue: 0.15, alpha: 1)

func drawController(in rect: NSRect) {
    let s = rect.width / 1024
    func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
        NSRect(x: rect.minX + x * s, y: rect.minY + y * s, width: w * s, height: h * s)
    }

    // Rectangular shell
    let shell = NSBezierPath(roundedRect: r(150, 342, 724, 340), xRadius: 34 * s, yRadius: 34 * s)
    NSGradient(colors: [NSColor(white: 0.90, alpha: 1), NSColor(white: 0.78, alpha: 1)])!.draw(in: shell, angle: -90)

    // Dark faceplate inset
    NSColor(white: 0.20, alpha: 1).setFill()
    NSBezierPath(roundedRect: r(184, 376, 656, 232), xRadius: 18 * s, yRadius: 18 * s).fill()

    // Subtle grey bands in the middle
    NSColor(white: 0.45, alpha: 1).setFill()
    NSBezierPath(roundedRect: r(410, 560, 174, 24), xRadius: 6 * s, yRadius: 6 * s).fill()
    NSBezierPath(roundedRect: r(410, 520, 174, 24), xRadius: 6 * s, yRadius: 6 * s).fill()

    // SELECT / START tray
    NSColor(white: 0.76, alpha: 1).setFill()
    NSBezierPath(roundedRect: r(410, 412, 174, 62), xRadius: 10 * s, yRadius: 10 * s).fill()
    NSColor(white: 0.22, alpha: 1).setFill()
    NSBezierPath(roundedRect: r(432, 434, 52, 18), xRadius: 9 * s, yRadius: 9 * s).fill()
    NSBezierPath(roundedRect: r(510, 434, 52, 18), xRadius: 9 * s, yRadius: 9 * s).fill()

    // D-pad on the left
    NSColor(white: 0.12, alpha: 1).setFill()
    let cx: CGFloat = 294, cy: CGFloat = 486, arm: CGFloat = 44, len: CGFloat = 142
    NSBezierPath(roundedRect: r(cx - len / 2, cy - arm / 2, len, arm), xRadius: 8 * s, yRadius: 8 * s).fill()
    NSBezierPath(roundedRect: r(cx - arm / 2, cy - len / 2, arm, len), xRadius: 8 * s, yRadius: 8 * s).fill()

    // Two round red buttons (B, A) in light bezels
    let rad: CGFloat = 34
    for x: CGFloat in [668, 760] {
        NSColor(white: 0.80, alpha: 1).setFill()
        NSBezierPath(roundedRect: r(x - 42, 418, 84, 84), xRadius: 14 * s, yRadius: 14 * s).fill()
        NSColor(red: 0.80, green: 0.18, blue: 0.18, alpha: 1).setFill()
        NSBezierPath(ovalIn: r(x - rad, 460 - rad, rad * 2, rad * 2)).fill()
    }
}

func render(width: Int, height: Int, to path: String, draw: @escaping (NSRect) -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    let rect = NSRect(x: 0, y: 0, width: width, height: height)
    let image = NSImage(size: rect.size, flipped: false) { r in draw(r); return true }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: rect)
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let args = CommandLine.arguments
guard args.count == 2 else {
    fputs("Usage: make-icon.swift <out.png>\n", stderr)
    exit(1)
}

render(width: 1024, height: 1024, to: args[1]) { _ in
    let shape = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = 24
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.set()
    NSColor.black.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [topColor, bottomColor])!.draw(in: shape, angle: -90)
    drawController(in: NSRect(x: 0, y: 0, width: 1024, height: 1024))
}
