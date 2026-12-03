/// One 8-bit-per-channel colour. Alpha is always opaque for palettes read from the original files.
public struct RGBA8: Sendable, Equatable {
    public var r: UInt8
    public var g: UInt8
    public var b: UInt8
    public var a: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8, a: UInt8 = 255) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }
}

/// A 256-entry colour table. The game is palette based, so images keep their indices and the
/// palette separately; the GPU resolves them at draw time (which also allows palette cycling).
public struct Palette: Sendable, Equatable {
    public static let size = 256

    public var colors: [RGBA8]

    /// Entries beyond `colors.count` are padded with opaque black so there are always 256.
    public init(colors: [RGBA8]) {
        precondition(colors.count <= Palette.size, "a palette holds at most 256 colours")
        var padded = colors
        padded.append(contentsOf: repeatElement(RGBA8(r: 0, g: 0, b: 0), count: Palette.size - colors.count))
        self.colors = padded
    }
}

/// A paletted bitmap. `pixels` holds one palette index per pixel, row-major, top row first.
public struct IndexedImage: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt8]
    public var palette: Palette

    public init(width: Int, height: Int, pixels: [UInt8], palette: Palette) {
        precondition(width > 0 && height > 0, "image dimensions must be positive")
        precondition(pixels.count == width * height, "pixel count must equal width * height")
        self.width = width
        self.height = height
        self.pixels = pixels
        self.palette = palette
    }
}
