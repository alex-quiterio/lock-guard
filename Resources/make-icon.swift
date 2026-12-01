// Draws the app icon into an .iconset folder. Run: swift Resources/make-icon.swift <out.iconset>
// A Jolly Roger on a deep-sea teal tile: a black flag with a skull over two crossed keys.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

let ivory = rgb(0xF4EBD9)
let flagBlack = rgb(0x111316)
let gold = rgb(0xF2B53A)
let wood = rgb(0x8A5A2B)

func withShadow(_ s: CGFloat, _ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = s * 0.02
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.01)
    shadow.set()
    draw()
    NSGraphicsContext.restoreGraphicsState()
}

// A key along the x axis, centred on the origin: a ring bow on the left, two teeth on the right.
func key(_ u: CGFloat) -> NSBezierPath {
    let path = NSBezierPath(roundedRect: NSRect(x: -0.18 * u, y: -0.018 * u, width: 0.44 * u, height: 0.036 * u),
                            xRadius: 0.018 * u, yRadius: 0.018 * u)
    let ring = NSBezierPath(ovalIn: NSRect(x: -0.32 * u, y: -0.075 * u, width: 0.15 * u, height: 0.15 * u))
    ring.append(NSBezierPath(ovalIn: NSRect(x: -0.28 * u, y: -0.035 * u, width: 0.07 * u, height: 0.07 * u)).reversed)
    path.append(ring)
    path.append(NSBezierPath(rect: NSRect(x: 0.15 * u, y: -0.08 * u, width: 0.035 * u, height: 0.07 * u)))
    path.append(NSBezierPath(rect: NSRect(x: 0.21 * u, y: -0.07 * u, width: 0.035 * u, height: 0.06 * u)))
    return path
}

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)

    // macOS icon grid: the rounded square fills ~80% of the canvas, with a soft shadow below.
    let inset = s * 0.1
    let tile = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let shape = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)
    withShadow(s) { NSColor.black.setFill(); shape.fill() }
    NSGradient(colors: [rgb(0x08201F), rgb(0x0E4744), rgb(0x23A08C)])!.draw(in: shape, angle: 70)

    let u = tile.width
    let cx = tile.midX, cy = tile.midY
    func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: cx + x * u, y: cy + y * u) }

    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    // Moonlight behind the flag.
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.18), NSColor.white.withAlphaComponent(0)])!
        .draw(in: NSBezierPath(ovalIn: tile.insetBy(dx: u * 0.08, dy: u * 0.08)), relativeCenterPosition: NSPoint(x: 0, y: 0.2))

    // The pole, with a gold finial.
    withShadow(s) {
        wood.setFill()
        NSBezierPath(roundedRect: NSRect(x: cx - 0.33 * u, y: cy - 0.36 * u, width: 0.035 * u, height: 0.72 * u),
                     xRadius: 0.017 * u, yRadius: 0.017 * u).fill()
        gold.setFill()
        NSBezierPath(ovalIn: NSRect(x: cx - 0.34 * u, y: cy + 0.34 * u, width: 0.055 * u, height: 0.055 * u)).fill()
    }

    // The flag, waving.
    let flag = NSBezierPath()
    flag.move(to: pt(-0.295, 0.32))
    flag.curve(to: pt(0.36, 0.3), controlPoint1: pt(-0.08, 0.4), controlPoint2: pt(0.14, 0.22))
    flag.curve(to: pt(0.34, -0.2), controlPoint1: pt(0.32, 0.12), controlPoint2: pt(0.38, -0.05))
    flag.curve(to: pt(-0.295, -0.18), controlPoint1: pt(0.12, -0.28), controlPoint2: pt(-0.08, -0.1))
    flag.close()
    withShadow(s) { flagBlack.setFill(); flag.fill() }

    // Crossed keys behind the skull.
    let fx = cx + 0.03 * u, fy = cy + 0.06 * u
    ivory.setFill()
    for angle in [32.0, -32.0] {
        let k = key(u * 0.85)
        var transform = AffineTransform(rotationByDegrees: angle)
        transform.append(AffineTransform(translationByX: fx, byY: fy - 0.07 * u))
        k.transform(using: transform)
        k.fill()
    }

    // The skull, with a flag-black outline that separates it from the keys.
    flagBlack.setFill()
    NSBezierPath(ovalIn: NSRect(x: fx - 0.13 * u, y: fy - 0.05 * u, width: 0.26 * u, height: 0.25 * u)).fill()
    ivory.setFill()
    NSBezierPath(ovalIn: NSRect(x: fx - 0.11 * u, y: fy - 0.03 * u, width: 0.22 * u, height: 0.21 * u)).fill()
    NSBezierPath(roundedRect: NSRect(x: fx - 0.07 * u, y: fy - 0.09 * u, width: 0.14 * u, height: 0.09 * u),
                 xRadius: 0.025 * u, yRadius: 0.025 * u).fill()
    flagBlack.setFill()
    NSBezierPath(ovalIn: NSRect(x: fx - 0.07 * u, y: fy + 0.04 * u, width: 0.055 * u, height: 0.06 * u)).fill()
    NSBezierPath(ovalIn: NSRect(x: fx + 0.015 * u, y: fy + 0.04 * u, width: 0.055 * u, height: 0.06 * u)).fill()
    let nose = NSBezierPath()
    nose.move(to: NSPoint(x: fx, y: fy + 0.025 * u))
    nose.line(to: NSPoint(x: fx - 0.015 * u, y: fy - 0.005 * u))
    nose.line(to: NSPoint(x: fx + 0.015 * u, y: fy - 0.005 * u))
    nose.close()
    nose.fill()
    for dx in [-0.035, 0.0, 0.035] {
        NSBezierPath(rect: NSRect(x: fx + dx * u - 0.005 * u, y: fy - 0.085 * u, width: 0.01 * u, height: 0.035 * u)).fill()
    }
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
