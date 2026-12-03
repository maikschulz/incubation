import Foundation

public enum BMPError: Error, Equatable, CustomStringConvertible {
    case notBMP
    case truncated
    case unsupported(String)

    public var description: String {
        switch self {
        case .notBMP: "not a BMP file"
        case .truncated: "BMP data is truncated"
        case .unsupported(let reason): "unsupported BMP: \(reason)"
        }
    }
}

/// Reads the Windows BMP files the game ships (`.bmp`, and `.pal`, which are BMPs used only for
/// their palette). Every original file is 8 bits per pixel, uncompressed, with a 40-byte header;
/// anything else is rejected rather than guessed at.
public enum BMPDecoder {
    private static let maxDimension = 16_384

    public static func decode(_ data: Data) throws -> IndexedImage {
        let bytes = [UInt8](data)
        let reader = Reader(bytes)

        guard bytes.count >= 2, bytes[0] == 0x42, bytes[1] == 0x4D else { throw BMPError.notBMP }

        let pixelOffset = Int(try reader.u32(at: 10))
        let headerSize = Int(try reader.u32(at: 14))
        guard headerSize >= 40 else { throw BMPError.unsupported("DIB header of \(headerSize) bytes") }

        let width = Int(try reader.i32(at: 18))
        let signedHeight = Int(try reader.i32(at: 22))
        let planes = try reader.u16(at: 26)
        let bitsPerPixel = try reader.u16(at: 28)
        let compression = try reader.u32(at: 30)
        let colorsUsed = Int(try reader.u32(at: 46))

        guard planes == 1 else { throw BMPError.unsupported("\(planes) planes") }
        guard bitsPerPixel == 8 else { throw BMPError.unsupported("\(bitsPerPixel) bits per pixel") }
        guard compression == 0 else { throw BMPError.unsupported("compression type \(compression)") }

        let topDown = signedHeight < 0
        let height = abs(signedHeight)
        guard width > 0, height > 0, width <= maxDimension, height <= maxDimension else {
            throw BMPError.unsupported("dimensions \(width)x\(signedHeight)")
        }

        let paletteCount = colorsUsed == 0 ? Palette.size : colorsUsed
        guard paletteCount <= Palette.size else { throw BMPError.unsupported("\(paletteCount) palette entries") }

        // Palette entries are stored as blue, green, red, reserved.
        let paletteStart = 14 + headerSize
        var colors: [RGBA8] = []
        colors.reserveCapacity(paletteCount)
        for entry in 0..<paletteCount {
            let offset = paletteStart + entry * 4
            guard offset + 4 <= bytes.count else { throw BMPError.truncated }
            colors.append(RGBA8(r: bytes[offset + 2], g: bytes[offset + 1], b: bytes[offset]))
        }

        // Rows are padded to a multiple of four bytes.
        let stride = (width + 3) & ~3
        guard pixelOffset >= paletteStart, pixelOffset + (height - 1) * stride + width <= bytes.count else {
            throw BMPError.truncated
        }

        var pixels = [UInt8](repeating: 0, count: width * height)
        for row in 0..<height {
            let sourceRow = topDown ? row : height - 1 - row
            let start = pixelOffset + sourceRow * stride
            pixels.replaceSubrange(row * width..<(row + 1) * width, with: bytes[start..<start + width])
        }

        return IndexedImage(width: width, height: height, pixels: pixels, palette: Palette(colors: colors))
    }

    /// Little-endian, bounds-checked reads.
    private struct Reader {
        let bytes: [UInt8]

        init(_ bytes: [UInt8]) { self.bytes = bytes }

        func u16(at offset: Int) throws -> UInt16 {
            guard offset + 2 <= bytes.count else { throw BMPError.truncated }
            return UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
        }

        func u32(at offset: Int) throws -> UInt32 {
            guard offset + 4 <= bytes.count else { throw BMPError.truncated }
            return UInt32(bytes[offset])
                | UInt32(bytes[offset + 1]) << 8
                | UInt32(bytes[offset + 2]) << 16
                | UInt32(bytes[offset + 3]) << 24
        }

        func i32(at offset: Int) throws -> Int32 {
            Int32(bitPattern: try u32(at: offset))
        }
    }
}
