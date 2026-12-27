import CoreGraphics
import Foundation
import IncubationKit

/// The game's 640 x 480 screen as pixels (BGRA, opaque), composed in software: bitmaps, sprites from the libraries, text in the game's
/// fonts. The 3D battlefield is rendered separately and copied into its window.
final class Canvas {
    static let width = 640, height = 480
    private(set) var pixels = [UInt8](repeating: 0, count: width * height * 4)

    /// Puts back a copy of the pixels taken earlier (a window drawn over the screen that was there, as the executable's load and save windows do).
    func restore(_ saved: [UInt8]) { if saved.count == pixels.count { pixels = saved } }

    func clear(_ color: RGBA8 = RGBA8(r: 0, g: 0, b: 0)) {
        for i in 0..<(Self.width * Self.height) { set(index: i, color) }
    }

    private func set(index: Int, _ c: RGBA8) {
        pixels[index * 4] = c.b; pixels[index * 4 + 1] = c.g; pixels[index * 4 + 2] = c.r; pixels[index * 4 + 3] = 255
    }

    func setPixel(x: Int, y: Int, _ color: RGBA8) {
        guard (0..<Self.width).contains(x), (0..<Self.height).contains(y) else { return }
        set(index: y * Self.width + x, color)
    }

    func fill(x: Int, y: Int, width w: Int, height h: Int, _ color: RGBA8) {
        for yy in max(y, 0)..<min(y + h, Self.height) { for xx in max(x, 0)..<min(x + w, Self.width) { set(index: yy * Self.width + xx, color) } }
    }

    /// Halves the brightness of the pixels in a rectangle (`0x463f00` ANDs each 16-bit pixel with 0xf7de and shifts it right once: every channel loses its lowest bit and half its value).
    func dim(x: Int, y: Int, width w: Int, height h: Int) {
        for yy in max(y, 0)..<max(min(y + h, Self.height), 0) {
            for xx in max(x, 0)..<min(x + w, Self.width) {
                let i = (yy * Self.width + xx) * 4
                pixels[i] >>= 1; pixels[i + 1] >>= 1; pixels[i + 2] >>= 1
            }
        }
    }

    /// Keeps one colour channel of the pixels already there and clears the others, as the executable's window pane does (`0x43f2b0` ANDs each 16-bit pixel with 0xf800 or 0x001f): the channel loses its low three bits.
    func keep(channel: Channel, x: Int, y: Int, width w: Int, height h: Int) {
        for yy in max(y, 0)..<max(min(y + h, Self.height), 0) {
            for xx in max(x, 0)..<min(x + w, Self.width) {
                let i = (yy * Self.width + xx) * 4
                let blue = pixels[i] & 0xf8, red = pixels[i + 2] & 0xf8
                pixels[i] = channel == .blue ? blue : 0
                pixels[i + 1] = channel == .green ? pixels[i + 1] & 0xfc : 0
                pixels[i + 2] = channel == .red ? red : 0
            }
        }
    }
    enum Channel { case red, green, blue }

    /// A one pixel rectangle outline from (x, y) to (x + w, y + h) inclusive (`0x43f4c0`).
    func outline(x: Int, y: Int, width w: Int, height h: Int, _ color: RGBA8) {
        fill(x: x, y: y, width: w + 1, height: 1, color)
        fill(x: x, y: y + h, width: w + 1, height: 1, color)
        fill(x: x, y: y, width: 1, height: h + 1, color)
        fill(x: x + w, y: y, width: 1, height: h + 1, color)
    }

    /// Draws an indexed bitmap (index `transparent`, when given, is left out) with its top left corner at (x, y).
    func draw(_ image: IndexedImage, x: Int = 0, y: Int = 0, transparent: UInt8? = nil) {
        for row in 0..<image.height {
            let yy = y + row
            guard (0..<Self.height).contains(yy) else { continue }
            for column in 0..<image.width {
                let xx = x + column
                guard (0..<Self.width).contains(xx) else { continue }
                let index = image.pixels[row * image.width + column]
                if index == transparent { continue }
                set(index: yy * Self.width + xx, image.palette.colors[Int(index)])
            }
        }
    }

    /// Draws a sprite of a library: index 0 is transparent, and the sprite's anchor is the point (x, y) it is drawn at.
    /// `keyedOnCorner`: the library blit of the executable (`0x447760`) skips every pixel equal to the sprite's own first pixel instead of index 0 (the pictures of the upgrade menu's items have their background as index 1 or 15).
    func draw(_ sprite: Sprite, palette: Palette, x: Int, y: Int, anchored: Bool = false, columns: Int? = nil, keyedOnCorner: Bool = false, skipping: ((Int, Int) -> Bool)? = nil) {
        let key: UInt8 = keyedOnCorner ? (sprite.pixels.first ?? 0) : 0
        let left = x - (anchored ? Int(sprite.anchorX) : 0), top = y - (anchored ? Int(sprite.anchorY) : 0)
        for row in 0..<sprite.height {
            let yy = top + row
            guard (0..<Self.height).contains(yy) else { continue }
            for column in 0..<min(sprite.width, columns ?? sprite.width) {
                let xx = left + column
                guard (0..<Self.width).contains(xx) else { continue }
                let index = sprite.pixels[row * sprite.width + column]
                if index == key { continue }
                if let skipping, skipping(xx, yy) { continue }
                set(index: yy * Self.width + xx, palette.colors[Int(index)])
            }
        }
    }

    /// A sprite shrunk (or grown) by `scale` about the point (x, y), sampling the nearest pixel.
    func draw(_ sprite: Sprite, palette: Palette, centerX x: Int, centerY y: Int, scale: Double) {
        let width = Int((Double(sprite.width) * scale).rounded()), height = Int((Double(sprite.height) * scale).rounded())
        for row in 0..<height {
            let yy = y - height / 2 + row
            guard (0..<Self.height).contains(yy) else { continue }
            for column in 0..<width {
                let xx = x - width / 2 + column
                guard (0..<Self.width).contains(xx) else { continue }
                let index = sprite.pixels[min(sprite.height - 1, Int(Double(row) / scale)) * sprite.width + min(sprite.width - 1, Int(Double(column) / scale))]
                if index != 0 { set(index: yy * Self.width + xx, palette.colors[Int(index)]) }
            }
        }
    }

    /// Draws 2-colour glyph sprites (pixel 1 in `main`, pixel 2 in `edge`).
    func draw(glyph: Sprite, x: Int, y: Int, main: RGBA8, edge: RGBA8, clipBottom: Int = Canvas.height) {
        for row in 0..<glyph.height {
            let yy = y + row
            guard (0..<min(clipBottom, Self.height)).contains(yy) else { continue }
            for column in 0..<glyph.width {
                let xx = x + column
                guard (0..<Self.width).contains(xx) else { continue }
                switch glyph.pixels[row * glyph.width + column] {
                case 1: set(index: yy * Self.width + xx, main)
                case 2: set(index: yy * Self.width + xx, edge)
                default: break
                }
            }
        }
    }

    /// Adds a square picture (RGBA, `size` pixels across, a `cell` of `cellSize` pixels at (cellX, cellY) of it) to the screen, scaled to `pixels` across and centred on (x, y), keeping
    /// everything inside the clip rectangle (and not where `skipping` says a nearer thing covers it). Black adds nothing, so the pictures of fires and flashes need no mask.
    func addCell(of rgba: [UInt8], sheetWidth: Int, cellX: Int, cellY: Int, cellSize: Int, centreX: Int, centreY: Int, pixels across: Int, clip: (x: Int, y: Int, width: Int, height: Int), skipping: ((Int, Int) -> Bool)? = nil) {
        guard across > 0 else { return }
        let left = centreX - across / 2, top = centreY - across / 2
        for dy in 0..<across {
            let yy = top + dy
            guard yy >= clip.y, yy < clip.y + clip.height else { continue }
            let sy = cellY + dy * cellSize / across
            for dx in 0..<across {
                let xx = left + dx
                guard xx >= clip.x, xx < clip.x + clip.width else { continue }
                if let skipping, skipping(xx, yy) { continue }
                let sx = cellX + dx * cellSize / across
                let source = (sy * sheetWidth + sx) * 4
                let target = (yy * Self.width + xx) * 4
                pixels[target] = UInt8(min(255, Int(pixels[target]) + Int(rgba[source + 2])))
                pixels[target + 1] = UInt8(min(255, Int(pixels[target + 1]) + Int(rgba[source + 1])))
                pixels[target + 2] = UInt8(min(255, Int(pixels[target + 2]) + Int(rgba[source])))
            }
        }
    }

    /// Copies BGRA pixels (a rendered 3D view) with their top left corner at (x, y).
    func draw(bgra: [UInt8], width w: Int, height h: Int, x: Int, y: Int) {
        for row in 0..<h {
            let yy = y + row
            guard (0..<Self.height).contains(yy) else { continue }
            for column in 0..<w {
                let xx = x + column
                guard (0..<Self.width).contains(xx) else { continue }
                let source = (row * w + column) * 4, target = (yy * Self.width + xx) * 4
                pixels[target] = bgra[source]; pixels[target + 1] = bgra[source + 1]; pixels[target + 2] = bgra[source + 2]; pixels[target + 3] = 255
            }
        }
    }

    func cgImage() -> CGImage? {
        let data = Data(pixels) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: Self.width, height: Self.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: Self.width * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
