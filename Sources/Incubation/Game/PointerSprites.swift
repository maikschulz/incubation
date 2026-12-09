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
        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let source = small.withUnsafeMutableBytes({ buffer in
                  CGContext(data: buffer.baseAddress, width: sprite.width, height: sprite.height, bitsPerComponent: 8, bytesPerRow: sprite.width * 4, space: space, bitmapInfo: info)?.makeImage() }),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info) else { return NSCursor.arrow }
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let scaled = context.makeImage() else { return NSCursor.arrow }
        let image = NSImage(cgImage: scaled, size: NSSize(width: CGFloat(width) / backing, height: CGFloat(height) / backing))
        let hotSpot = NSPoint(x: CGFloat(sprite.anchorX) * exact / backing, y: CGFloat(sprite.anchorY) * exact / backing)
        let cursor = NSCursor(image: image, hotSpot: hotSpot)
        cache[index] = cursor
        return cursor
    }
}
