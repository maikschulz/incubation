import AppKit
import IncubationKit

/// The game's own pointer: the hand of `mouse.LIB` (`0x45f030`: picture 0 is the normal one, 1 is what the press of a button shows, 10 the magnifier, which the battle draws itself), made into system cursors at the size the picture is shown at, so
/// that it is the pointer on the title screen, in every menu and in the battle alike. The sprite's anchor is its hot spot (the fingertip).
@MainActor
final class PointerSprites {
    private let library: SpriteLibrary
    private let palette: Palette
    private var cache: [Int: NSCursor] = [:]
    private var cachedScale: CGFloat = 0

    init?(assets: GameAssets) {
        guard let (library, palette) = assets.library("mouse"), library.sprites.count > 1 else { return nil }
        self.library = library
        self.palette = palette
    }

    /// The cursor for picture `index`, the picture shown `scale` times its size (the view's scaling of the 640 x 480 screen) on a display of `backing` pixels to a point.
    func cursor(_ index: Int, scale: CGFloat, backing: CGFloat) -> NSCursor {
        if scale != cachedScale { cache = [:]; cachedScale = scale }
        if let cursor = cache[index] { return cursor }
        let sprite = library.sprites[min(index, library.sprites.count - 1)]
        // Every pixel of the sprite but the transparent index is kept, the dark rim and the shading between the thumb and the hand too (leaving them out cut the thumb off the hand), and the picture is scaled smoothly to the
        // display's pixels (the real game's pointer looks smooth, not like blocks of pixels): the sprite is drawn into a bitmap of the final size with high-quality interpolation of its premultiplied colours.
        let exact = scale * backing
        let width = max(Int((CGFloat(sprite.width) * exact).rounded()), 1), height = max(Int((CGFloat(sprite.height) * exact).rounded()), 1)
        var small = [UInt8](repeating: 0, count: sprite.width * sprite.height * 4)
        for i in 0..<sprite.width * sprite.height {
            let value = sprite.pixels[i]
            guard value != 0 else { continue }
            let color = palette.colors[Int(value)]
            small[i * 4] = color.r; small[i * 4 + 1] = color.g; small[i * 4 + 2] = color.b; small[i * 4 + 3] = 255
        }
        // The real game draws the pointer into its frame, and the frame is scaled with a bilinear filter, so its edge ramps over one picture pixel: the same is done here by hand, bilinearly in premultiplied colours with transparent
        // pixels all round (Core Graphics' own "high" interpolation sharpens the staircase of the picture's edge instead).
        var scaledBytes = [UInt8](repeating: 0, count: width * height * 4)
        func texel(_ x: Int, _ y: Int) -> (Float, Float, Float, Float) {
            guard x >= 0, y >= 0, x < sprite.width, y < sprite.height else { return (0, 0, 0, 0) }
            let i = (y * sprite.width + x) * 4
            return (Float(small[i]), Float(small[i + 1]), Float(small[i + 2]), Float(small[i + 3]))
        }
        for y in 0..<height {
            let sy = (Float(y) + 0.5) / Float(exact) - 0.5
            let y0 = Int(sy.rounded(.down)), fy = sy - Float(y0)
            for x in 0..<width {
                let sx = (Float(x) + 0.5) / Float(exact) - 0.5
                let x0 = Int(sx.rounded(.down)), fx = sx - Float(x0)
                var sum: (Float, Float, Float, Float) = (0, 0, 0, 0)
                for (dx, dy, weight) in [(0, 0, (1 - fx) * (1 - fy)), (1, 0, fx * (1 - fy)), (0, 1, (1 - fx) * fy), (1, 1, fx * fy)] {
                    let t = texel(x0 + dx, y0 + dy)
                    // premultiplied: the colour counts as much as the picture pixel's coverage (255 or 0)
                    sum.0 += t.0 * t.3 / 255 * weight; sum.1 += t.1 * t.3 / 255 * weight; sum.2 += t.2 * t.3 / 255 * weight; sum.3 += t.3 * weight
                }
                let o = (y * width + x) * 4
                scaledBytes[o] = UInt8(min(255, sum.0.rounded())); scaledBytes[o + 1] = UInt8(min(255, sum.1.rounded())); scaledBytes[o + 2] = UInt8(min(255, sum.2.rounded())); scaledBytes[o + 3] = UInt8(min(255, sum.3.rounded()))
            }
        }
        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let scaled = scaledBytes.withUnsafeMutableBytes({ buffer in
            CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info)?.makeImage() }) else { return NSCursor.arrow }
        let image = NSImage(cgImage: scaled, size: NSSize(width: CGFloat(width) / backing, height: CGFloat(height) / backing))
        let hotSpot = NSPoint(x: CGFloat(sprite.anchorX) * exact / backing, y: CGFloat(sprite.anchorY) * exact / backing)
        let cursor = NSCursor(image: image, hotSpot: hotSpot)
        cache[index] = cursor
        return cursor
    }
}
