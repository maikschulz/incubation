import Foundation

public enum SpriteLibraryError: Error, Equatable, CustomStringConvertible {
    case truncated
    case badMagic(UInt32)
    case badHeader(String)
    case badEntry(index: Int, reason: String)

    public var description: String {
        switch self {
        case .truncated: "sprite library is truncated"
        case .badMagic(let magic): "not a sprite library (magic \(magic))"
        case .badHeader(let reason): "bad sprite library header: \(reason)"
        case .badEntry(let index, let reason): "bad sprite library entry \(index): \(reason)"
        }
    }
}

/// One sprite: raw palette indices, row-major, top row first. Index 0 is transparent.
public struct Sprite: Sendable, Equatable {
    public let width: Int
    public let height: Int
    /// The point inside the sprite that sits on its draw position. Its meaning depends on the
    /// library: the hotspot for mouse cursors, the baseline for font glyphs, the centre for small
    /// markers, and for the GUI libraries a design-time position near (320, 259). A few libraries
    /// leave `anchorY` as uninitialised memory, so the values are kept raw and uninterpreted.
    public let anchorX: Int32
    public let anchorY: Int32
    public let pixels: [UInt8]

    public init(width: Int, height: Int, anchorX: Int32, anchorY: Int32, pixels: [UInt8]) {
        precondition(width >= 0 && height >= 0 && pixels.count == width * height)
        self.width = width
        self.height = height
        self.anchorX = anchorX
        self.anchorY = anchorY
        self.pixels = pixels
    }
}

/// A `.LIB` file: a bundle of uncompressed 8-bit sprites used for the GUI, fonts, cursors and
/// item pictures. Layout, all values little-endian `UInt32`:
///
///     header (20 bytes)   magic 0xFF, entry count, end of payload, 20, offset of pixel data
///     directory           one 36-byte entry per sprite:
///                           type (always 2), width, height, reserved (ignored; sometimes garbage),
///                           pixel offset, index, pixel byte count (= width * height),
///                           anchor x, anchor y
///     pixel data          the sprites back to back, offsets relative to the start of this block
///
/// A library carries no palette of its own; see `GameData.palette(forLibrary:)`.
public struct SpriteLibrary: Sendable, Equatable {
    static let headerSize = 20
    static let entrySize = 36
    static let magic: UInt32 = 0xFF
    static let rawSpriteType: UInt32 = 2

    public let sprites: [Sprite]

    public init(sprites: [Sprite]) {
        self.sprites = sprites
    }

    public init(data: Data) throws {
        let bytes = [UInt8](data)

        func word(_ offset: Int) throws -> UInt32 {
            guard offset >= 0, offset + 4 <= bytes.count else { throw SpriteLibraryError.truncated }
            return UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8
                | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
        }

        let magic = try word(0)
        guard magic == Self.magic else { throw SpriteLibraryError.badMagic(magic) }
        let count = Int(try word(4))
        guard try word(12) == UInt32(Self.headerSize) else { throw SpriteLibraryError.badHeader("header size is not 20") }
        let pixelBase = Int(try word(16))
        guard count <= bytes.count / Self.entrySize else { throw SpriteLibraryError.truncated }
        guard pixelBase == Self.headerSize + count * Self.entrySize else {
            throw SpriteLibraryError.badHeader("pixel data offset \(pixelBase) does not follow \(count) directory entries")
        }

        var sprites: [Sprite] = []
        sprites.reserveCapacity(count)
        for index in 0..<count {
            let entry = Self.headerSize + index * Self.entrySize
            let type = try word(entry)
            guard type == Self.rawSpriteType else {
                throw SpriteLibraryError.badEntry(index: index, reason: "unknown sprite type \(type)")
            }
            let width = Int(try word(entry + 4))
            let height = Int(try word(entry + 8))
            let offset = Int(try word(entry + 16))
            let size = Int(try word(entry + 24))
            let (area, overflow) = width.multipliedReportingOverflow(by: height)
            guard !overflow, area == size else {
                throw SpriteLibraryError.badEntry(index: index, reason: "\(width)x\(height) sprite claims \(size) bytes")
            }
            let start = pixelBase + offset
            guard start + size <= bytes.count else { throw SpriteLibraryError.truncated }

            sprites.append(Sprite(
                width: width, height: height,
                anchorX: Int32(bitPattern: try word(entry + 28)),
                anchorY: Int32(bitPattern: try word(entry + 32)),
                pixels: Array(bytes[start..<start + size])))
        }
        self.sprites = sprites
    }

    /// Lays every sprite out in a grid on one image, for browsing a library at a glance.
    /// Palette entry 0 is replaced by a dark background so transparent areas read as empty.
    public func contactSheet(palette: Palette, targetWidth: Int = 640, padding: Int = 4) -> IndexedImage {
        var sheetPalette = palette
        sheetPalette.colors[0] = RGBA8(r: 36, g: 36, b: 40)
        guard let widest = sprites.map(\.width).max(), let tallest = sprites.map(\.height).max(),
              widest > 0 || tallest > 0
        else { return IndexedImage(width: 1, height: 1, pixels: [0], palette: sheetPalette) }

        let cellWidth = widest + padding
        let cellHeight = tallest + padding
        let columns = max(1, min(sprites.count, targetWidth / cellWidth))
        let rows = (sprites.count + columns - 1) / columns
        let width = columns * cellWidth + padding
        let height = rows * cellHeight + padding

        var pixels = [UInt8](repeating: 0, count: width * height)
        for (n, sprite) in sprites.enumerated() {
            let originX = padding + (n % columns) * cellWidth
            let originY = padding + (n / columns) * cellHeight
            for row in 0..<sprite.height {
                let destination = (originY + row) * width + originX
                pixels.replaceSubrange(destination..<destination + sprite.width,
                                       with: sprite.pixels[row * sprite.width..<(row + 1) * sprite.width])
            }
        }
        return IndexedImage(width: width, height: height, pixels: pixels, palette: sheetPalette)
    }
}

extension Palette {
    /// A debugging palette for data whose real palette is unknown: every index gets a visibly
    /// different hue (golden-angle spacing), so shapes in sprites that use a few low indices still show.
    public static let falseColor: Palette = {
        var colors = [RGBA8(r: 0, g: 0, b: 0)]
        for index in 1..<Palette.size {
            let hue = (Double(index) * 0.618_033_988_75).truncatingRemainder(dividingBy: 1)
            let (r, g, b) = hsvToRGB(hue: hue, saturation: 0.75, value: 0.95)
            colors.append(RGBA8(r: r, g: g, b: b))
        }
        return Palette(colors: colors)
    }()

    private static func hsvToRGB(hue: Double, saturation: Double, value: Double) -> (UInt8, UInt8, UInt8) {
        let sector = Int(hue * 6) % 6
        let fraction = hue * 6 - Double(Int(hue * 6))
        let p = value * (1 - saturation)
        let q = value * (1 - saturation * fraction)
        let t = value * (1 - saturation * (1 - fraction))
        let (r, g, b): (Double, Double, Double) = switch sector {
        case 0: (value, t, p)
        case 1: (q, value, p)
        case 2: (p, value, t)
        case 3: (p, q, value)
        case 4: (t, p, value)
        default: (value, p, q)
        }
        return (UInt8((r * 255).rounded()), UInt8((g * 255).rounded()), UInt8((b * 255).rounded()))
    }
}
