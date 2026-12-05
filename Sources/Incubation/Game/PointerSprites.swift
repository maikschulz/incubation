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
        // Whole pixels of the display for every pixel of the sprite, so the edges stay sharp.
        let factor = max(1, Int((scale * backing).rounded()))
        let width = max(sprite.width * factor, 1), height = max(sprite.height * factor, 1)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<sprite.height {
            for x in 0..<sprite.width {
                let value = sprite.pixels[y * sprite.width + x]
                guard value != 0 else { continue }
                let color = palette.colors[Int(value)]
                // The dark rim and shadow of the sprite (every channel under 70: the darkest greys of its palette) are left out: on the game's dark screens they vanish, on a light desktop they would show as a black outline.
                if max(color.r, color.g, color.b) < 70 { continue }
                for dy in 0..<factor {
                    for dx in 0..<factor {
                        let at = ((y * factor + dy) * width + x * factor + dx) * 4
                        pixels[at] = color.r; pixels[at + 1] = color.g; pixels[at + 2] = color.b; pixels[at + 3] = 255
                    }
                }
            }
        }
        let image = NSImage(size: NSSize(width: CGFloat(width) / backing, height: CGFloat(height) / backing))
        if let representation = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32), let data = representation.bitmapData {
            for i in 0..<pixels.count { data[i] = pixels[i] }
            representation.size = image.size
            image.addRepresentation(representation)
        }
        let hotSpot = NSPoint(x: CGFloat(sprite.anchorX) * CGFloat(factor) / backing, y: CGFloat(sprite.anchorY) * CGFloat(factor) / backing)
        let cursor = NSCursor(image: image, hotSpot: hotSpot)
        cache[index] = cursor
        return cursor
    }
}
