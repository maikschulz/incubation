import CoreGraphics
import Foundation
import IncubationKit

/// The game's 640 x 480 screen as pixels (BGRA, opaque), composed in software: bitmaps, sprites from the libraries, text in the game's
/// fonts. The 3D battlefield is rendered separately and copied into its window.
///
/// Everything is addressed in the screen's 640 x 480. With "Full resolution" the pixels are a larger picture (`scale`): each of the screen's pixels is then a block of them, and a 3D picture is rendered at the size of its window in
/// that picture (`pictureSize`), so it has all of the picture's detail. The `skipping` closures are asked about single pixels of the picture.
final class Canvas {
    static let width = 640, height = 480
    private(set) var scale = CanvasScale()
    private(set) var pixels = [UInt8](repeating: 0, count: width * height * 4)
    /// The size of `pixels`: 640 x 480 times the scale.
    var pixelWidth: Int { scale.width }
    var pixelHeight: Int { scale.height }

    /// A copy of the pixels, to be put back later (perhaps after the scale has changed).
    struct Snapshot {
        let pixels: [UInt8]
        let width, height: Int
    }
    var snapshot: Snapshot { Snapshot(pixels: pixels, width: pixelWidth, height: pixelHeight) }

    /// Changes the size of the picture, keeping what is on it. Returns whether it changed.
    @discardableResult
    func setScale(_ new: CanvasScale) -> Bool {
        guard new != scale else { return false }
        let old = snapshot
        scale = new
        pixels = [UInt8](repeating: 0, count: pixelWidth * pixelHeight * 4)
        restore(old)
        return true
    }

    /// The size a picture has to be rendered at to fill a rectangle of the screen pixel for pixel.
    func pictureSize(x: Int, y: Int, width: Int, height: Int) -> (width: Int, height: Int) {
        let rect = scale.rect(x: x, y: y, width: width, height: height)
        return (rect.width, rect.height)
    }

    /// Puts back a copy of the pixels taken earlier (a window drawn over the screen that was there, as the executable's load and save windows do).
    func restore(_ saved: Snapshot) { copy(saved.pixels, width: saved.width, height: saved.height, into: (0, 0, pixelWidth, pixelHeight)) }

    func clear(_ color: RGBA8 = RGBA8(r: 0, g: 0, b: 0)) { fill(x: 0, y: 0, width: Self.width, height: Self.height, color) }

    private func set(index: Int, _ c: RGBA8) {
        pixels[index * 4] = c.b; pixels[index * 4 + 1] = c.g; pixels[index * 4 + 2] = c.r; pixels[index * 4 + 3] = 255
    }

    /// One pixel of the screen, which must be on it: its block of the picture, but for the pixels `skipping` names.
    private func paint(x: Int, y: Int, _ color: RGBA8, skipping: ((Int, Int) -> Bool)? = nil) {
        guard scale.factor != 1 else {
            if let skipping, skipping(x, y) { return }
            set(index: y * Self.width + x, color)
            return
        }
        let stride = pixelWidth
        for py in scale.edge(y)..<scale.edge(y + 1) {
            for px in scale.edge(x)..<scale.edge(x + 1) {
                if let skipping, skipping(px, py) { continue }
                set(index: py * stride + px, color)
            }
        }
    }

    /// The pixels of the picture that a rectangle of the screen covers, as far as it is on the screen.
    private func covered(x: Int, y: Int, width w: Int, height h: Int) -> (x: Range<Int>, y: Range<Int>) {
        let left = min(max(x, 0), Self.width), top = min(max(y, 0), Self.height)
        let right = max(min(x + w, Self.width), left), bottom = max(min(y + h, Self.height), top)
        return (scale.edge(left)..<scale.edge(right), scale.edge(top)..<scale.edge(bottom))
    }

    func setPixel(x: Int, y: Int, _ color: RGBA8) {
        guard (0..<Self.width).contains(x), (0..<Self.height).contains(y) else { return }
        paint(x: x, y: y, color)
    }

    func fill(x: Int, y: Int, width w: Int, height h: Int, _ color: RGBA8) {
        let area = covered(x: x, y: y, width: w, height: h), stride = pixelWidth
        for yy in area.y { for xx in area.x { set(index: yy * stride + xx, color) } }
    }

    /// Halves the brightness of the pixels in a rectangle (`0x463f00` ANDs each 16-bit pixel with 0xf7de and shifts it right once: every channel loses its lowest bit and half its value).
    func dim(x: Int, y: Int, width w: Int, height h: Int) {
        let area = covered(x: x, y: y, width: w, height: h), stride = pixelWidth
        for yy in area.y {
            for xx in area.x {
                let i = (yy * stride + xx) * 4
                pixels[i] >>= 1; pixels[i + 1] >>= 1; pixels[i + 2] >>= 1
            }
        }
    }

    /// Keeps one colour channel of the pixels already there and clears the others, as the executable's window pane does (`0x43f2b0` ANDs each 16-bit pixel with 0xf800 or 0x001f): the channel loses its low three bits.
    func keep(channel: Channel, x: Int, y: Int, width w: Int, height h: Int) {
        let area = covered(x: x, y: y, width: w, height: h), stride = pixelWidth
        for yy in area.y {
            for xx in area.x {
                let i = (yy * stride + xx) * 4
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
                paint(x: xx, y: yy, image.palette.colors[Int(index)])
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
                paint(x: xx, y: yy, palette.colors[Int(index)], skipping: skipping)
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
                if index != 0 { paint(x: xx, y: yy, palette.colors[Int(index)]) }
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
                case 1: paint(x: xx, y: yy, main)
                case 2: paint(x: xx, y: yy, edge)
                default: break
                }
            }
        }
    }

    /// Adds a square picture (RGBA, a `cell` of `cellSize` pixels at (cellX, cellY) of a sheet) to the screen, scaled to `pixels` across and centred on (x, y), keeping
    /// everything inside the clip rectangle (and not where `skipping` says a nearer thing covers it). Black adds nothing, so the pictures of fires and flashes need no mask.
    /// Sampled **bilinearly**, clamped at the sheet's edges, as the Glide driver samples every texture (`guTexAllocateMemory`, `ENG3DFX.DLL` `0x402508`). The picture's
    /// corners are the cell's first column and row and 31 texels on (`0x4040a0`), so the outermost pixels take a little of the neighbouring cell, as there.
    func addCell(of rgba: [UInt8], sheetWidth: Int, cellX: Int, cellY: Int, cellSize: Int, centreX: Int, centreY: Int, pixels across: Int, clip: (x: Int, y: Int, width: Int, height: Int), skipping: ((Int, Int) -> Bool)? = nil) {
        guard across > 0, sheetWidth > 0 else { return }
        let box = scale.rect(x: centreX - across / 2, y: centreY - across / 2, width: across, height: across)
        let inside = covered(x: clip.x, y: clip.y, width: clip.width, height: clip.height)
        let sheetHeight = rgba.count / 4 / sheetWidth, stride = pixelWidth
        // The two texels around a destination pixel's centre and the weight of the second, in 256ths.
        func texels(_ offset: Int, of length: Int, origin: Int, limit: Int) -> (Int, Int, Int) {
            let at = origin * 256 + (offset * 2 + 1) * (cellSize - 1) * 128 / length - 128
            let first = at >> 8
            return (min(max(first, 0), limit - 1), min(max(first + 1, 0), limit - 1), at & 255)
        }
        for dy in 0..<box.height {
            let yy = box.y + dy
            guard inside.y.contains(yy) else { continue }
            let (y0, y1, wy) = texels(dy, of: box.height, origin: cellY, limit: sheetHeight)
            for dx in 0..<box.width {
                let xx = box.x + dx
                guard inside.x.contains(xx) else { continue }
                if let skipping, skipping(xx, yy) { continue }
                let (x0, x1, wx) = texels(dx, of: box.width, origin: cellX, limit: sheetWidth)
                let corners = (((y0 * sheetWidth + x0) * 4, (256 - wx) * (256 - wy)), ((y0 * sheetWidth + x1) * 4, wx * (256 - wy)),
                               ((y1 * sheetWidth + x0) * 4, (256 - wx) * wy), ((y1 * sheetWidth + x1) * 4, wx * wy))
                func sample(_ channel: Int) -> Int {
                    (Int(rgba[corners.0.0 + channel]) * corners.0.1 + Int(rgba[corners.1.0 + channel]) * corners.1.1
                        + Int(rgba[corners.2.0 + channel]) * corners.2.1 + Int(rgba[corners.3.0 + channel]) * corners.3.1) >> 16
                }
                let target = (yy * stride + xx) * 4
                pixels[target] = UInt8(min(255, Int(pixels[target]) + sample(2)))
                pixels[target + 1] = UInt8(min(255, Int(pixels[target + 1]) + sample(1)))
                pixels[target + 2] = UInt8(min(255, Int(pixels[target + 2]) + sample(0)))
            }
        }
    }

    /// Copies BGRA pixels (a rendered 3D view) with their top left corner at (x, y) of the screen, filling `as` of it (by default one pixel of the screen for each of theirs). A picture rendered at `pictureSize` of that rectangle goes in pixel for pixel.
    func draw(bgra: [UInt8], width w: Int, height h: Int, x: Int, y: Int, as size: (width: Int, height: Int)? = nil) {
        copy(bgra, width: w, height: h, into: scale.rect(x: x, y: y, width: size?.width ?? w, height: size?.height ?? h))
    }

    /// `source` stretched (nearest pixel) over a rectangle of the picture, as far as that is on it.
    private func copy(_ source: [UInt8], width w: Int, height h: Int, into rect: (x: Int, y: Int, width: Int, height: Int)) {
        guard w > 0, h > 0, rect.width > 0, rect.height > 0, source.count >= w * h * 4 else { return }
        let stride = pixelWidth
        let columns = max(rect.x, 0)..<max(min(rect.x + rect.width, stride), max(rect.x, 0))
        let rows = max(rect.y, 0)..<max(min(rect.y + rect.height, pixelHeight), max(rect.y, 0))
        guard !columns.isEmpty else { return }
        let from = columns.map { ($0 - rect.x) * w / rect.width }
        source.withUnsafeBytes { input in
            pixels.withUnsafeMutableBytes { output in
                for yy in rows {
                    let line = (yy - rect.y) * h / rect.height * w
                    for (index, xx) in columns.enumerated() {
                        let pixel = input.loadUnaligned(fromByteOffset: (line + from[index]) * 4, as: UInt32.self)
                        output.storeBytes(of: UInt32(littleEndian: pixel) | 0xff00_0000, toByteOffset: (yy * stride + xx) * 4, as: UInt32.self)
                    }
                }
            }
        }
    }

    func cgImage() -> CGImage? {
        let data = Data(pixels) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pixelWidth * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
