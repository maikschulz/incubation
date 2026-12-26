// The app icon's artwork (the project's own, nothing from the game): a dark rounded square with an incubation pod, a glowing green egg inside two thin rings.
// Shared by the app (a bare binary has no bundle icon) and `tools/package/make-icon`, which writes the iconset `scripts/package` turns into the bundle's icon.
import AppKit

enum AppIcon {
    /// The icon as a PNG of `size` x `size` pixels.
    static func png(size: Int) -> Data? { draw(size: size) }

    private static func draw(size: Int) -> Data? {
        let s = CGFloat(size)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let cg = context.cgContext
        let space = CGColorSpaceCreateDeviceRGB()
        // The icon grid: the shape fills 824 of 1024, centred.
        let inset = s * 100 / 1024, body = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
        let shape = CGPath(roundedRect: body, cornerWidth: body.width * 0.225, cornerHeight: body.width * 0.225, transform: nil)
        cg.saveGState()
        cg.addPath(shape); cg.clip()
        let background = CGGradient(colorsSpace: space, colors: [CGColor(red: 0.10, green: 0.13, blue: 0.12, alpha: 1), CGColor(red: 0.02, green: 0.03, blue: 0.03, alpha: 1)] as CFArray, locations: [0, 1])!
        cg.drawLinearGradient(background, start: CGPoint(x: s / 2, y: body.maxY), end: CGPoint(x: s / 2, y: body.minY), options: [])
        let centre = CGPoint(x: s / 2, y: s / 2)
        // Rings.
        cg.setLineWidth(s * 0.012)
        for (radius, alpha) in [(0.36, 0.55), (0.30, 0.30)] as [(CGFloat, CGFloat)] {
            cg.setStrokeColor(CGColor(red: 0.35, green: 0.85, blue: 0.45, alpha: alpha))
            cg.strokeEllipse(in: CGRect(x: centre.x - s * radius, y: centre.y - s * radius, width: 2 * s * radius, height: 2 * s * radius))
        }
        // Glow behind the egg.
        let glow = CGGradient(colorsSpace: space, colors: [CGColor(red: 0.3, green: 0.9, blue: 0.4, alpha: 0.55), CGColor(red: 0.3, green: 0.9, blue: 0.4, alpha: 0)] as CFArray, locations: [0, 1])!
        cg.drawRadialGradient(glow, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: s * 0.34, options: [])
        // The egg: taller than wide, narrower at the top.
        let egg = CGMutablePath()
        let w = s * 0.17, top = centre.y + s * 0.22, bottom = centre.y - s * 0.20
        egg.move(to: CGPoint(x: centre.x, y: top))
        egg.addCurve(to: CGPoint(x: centre.x + w, y: centre.y - s * 0.04), control1: CGPoint(x: centre.x + w * 0.75, y: top), control2: CGPoint(x: centre.x + w, y: centre.y + s * 0.12))
        egg.addCurve(to: CGPoint(x: centre.x, y: bottom), control1: CGPoint(x: centre.x + w, y: bottom + s * 0.10), control2: CGPoint(x: centre.x + w * 0.55, y: bottom))
        egg.addCurve(to: CGPoint(x: centre.x - w, y: centre.y - s * 0.04), control1: CGPoint(x: centre.x - w * 0.55, y: bottom), control2: CGPoint(x: centre.x - w, y: bottom + s * 0.10))
        egg.addCurve(to: CGPoint(x: centre.x, y: top), control1: CGPoint(x: centre.x - w, y: centre.y + s * 0.12), control2: CGPoint(x: centre.x - w * 0.75, y: top))
        egg.closeSubpath()
        cg.saveGState()
        cg.addPath(egg); cg.clip()
        let fill = CGGradient(colorsSpace: space, colors: [CGColor(red: 0.62, green: 1, blue: 0.62, alpha: 1), CGColor(red: 0.10, green: 0.55, blue: 0.25, alpha: 1)] as CFArray, locations: [0, 1])!
        cg.drawLinearGradient(fill, start: CGPoint(x: centre.x - w * 0.5, y: top), end: CGPoint(x: centre.x + w * 0.6, y: bottom), options: [])
        cg.restoreGState()
        cg.restoreGState()
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
