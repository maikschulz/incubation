import Foundation

public enum VISNError: Error, Equatable, CustomStringConvertible {
    case notVISN
    case unsupportedMode(Int)
    case badDimensions(width: Int, height: Int)
    case badQuality(Int)
    case badTable(String)
    case badCode
    case truncated

    public var description: String {
        switch self {
        case .notVISN: "not a VISN picture"
        case .unsupportedMode(let mode): "unsupported VISN mode \(mode)"
        case .badDimensions(let width, let height): "implausible VISN size \(width)x\(height)"
        case .badQuality(let quality): "bad VISN quality \(quality)"
        case .badTable(let reason): "bad VISN Huffman table: \(reason)"
        case .badCode: "invalid Huffman code in VISN data"
        case .truncated: "VISN data is truncated"
        }
    }
}

/// A decoded picture: 16-bit RGB565 pixels (red in the top five bits), row-major.
public struct DecodedTexture: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt16]

    public init(width: Int, height: Int, pixels: [UInt16]) {
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    /// 8-bit RGBA bytes with full opacity, expanding each channel to the full 0...255 range.
    public func rgba8() -> [UInt8] {
        var bytes = [UInt8]()
        bytes.reserveCapacity(pixels.count * 4)
        for pixel in pixels {
            let r = Int(pixel >> 11) & 0x1F, g = Int(pixel >> 5) & 0x3F, b = Int(pixel) & 0x1F
            bytes.append(UInt8((r * 255 + 15) / 31))
            bytes.append(UInt8((g * 255 + 31) / 63))
            bytes.append(UInt8((b * 255 + 15) / 31))
            bytes.append(255)
        }
        return bytes
    }
}

/// Decoder for the engine's `VISN` pictures (the textures in `texture.lib`): a JPEG-like codec with a
/// private bit layout, worked out from the disassembly of `Eng3d.dll`'s `_E3D_decode_picture` and checked
/// against the DLL's own output, pixel for pixel, on all 306 distinct textures in the game.
///
///     bytes 0...3   "VISN"
///     4, 6          u16 width and height in pixels (multiples of 16; always 256 x 256 in the game)
///     8             quality, 1...100 (always 93)
///     9             mode: 2 = 4:4:4 in 8 x 8 blocks, the only one the game uses
///     10...         a bit stream: little-endian 16-bit words, each read most significant bit first
///
/// The stream holds two Huffman table definitions, then for every 8 x 8 block of the picture, in
/// raster order, a Cb block, a Cr block and a Y block. A table definition is a 12-bit symbol count,
/// then code lengths as deltas (modulo 16) coded with a fixed 17-symbol Huffman code; symbol 16 is a run
/// of zero lengths with a 5-bit count. The first table is used for the chroma blocks and the second for
/// luma. A block is: 6 bits n (number of AC coefficients), 12 bits DC (minus 2048), then n AC symbols in
/// zigzag order. Symbols 0...116 stand for the value `symbol - 58` (zero included, no run lengths);
/// symbols 117...128 are followed by `symbol - 116` raw bits holding a signed value. Values are
/// dequantised with the standard JPEG tables scaled by the quality, times the AAN IDCT scale factors,
/// shifted right by 14, and transformed with the integer AAN IDCT (jidctfst). Samples come out biased by
/// 128, and colour conversion is the usual YCbCr with 1.402, -0.34414, -0.71414 and 1.772, rounded and
/// clamped, packed to RGB565.
public enum VISNDecoder {
    static let zigzagRank: [Int] = [
        0, 1, 5, 6, 14, 15, 27, 28, 2, 4, 7, 13, 16, 26, 29, 42, 3, 8, 12, 17, 25, 30, 41, 43, 9, 11, 18, 24, 31, 40, 44, 53,
        10, 19, 23, 32, 39, 45, 52, 54, 20, 22, 33, 38, 46, 51, 55, 60, 21, 34, 37, 47, 50, 56, 59, 61, 35, 36, 48, 49, 57, 58, 62, 63,
    ]
    static let baseLuma: [Int] = [
        16, 11, 10, 16, 24, 40, 51, 61, 12, 12, 14, 19, 26, 58, 60, 55, 14, 13, 16, 24, 40, 57, 69, 56, 14, 17, 22, 29, 51, 87, 80, 62,
        18, 22, 37, 56, 68, 109, 103, 77, 24, 35, 55, 64, 81, 104, 113, 92, 49, 64, 78, 87, 103, 121, 120, 101, 72, 92, 95, 98, 112, 100, 103, 99,
    ]
    static let baseChroma: [Int] = [
        17, 18, 24, 47, 99, 99, 99, 99, 18, 21, 26, 66, 99, 99, 99, 99, 24, 26, 56, 99, 99, 99, 99, 99, 47, 66, 99, 99, 99, 99, 99, 99,
    ] + [Int](repeating: 99, count: 32)
    /// The AAN scale factors, times 2^14.
    static let aanScale: [Int] = [
        16384, 22725, 21407, 19266, 16384, 12873, 8867, 4520, 22725, 31521, 29692, 26722, 22725, 17855, 12299, 6270,
        21407, 29692, 27969, 25172, 21407, 16819, 11585, 5906, 19266, 26722, 25172, 22654, 19266, 15137, 10426, 5315,
        16384, 22725, 21407, 19266, 16384, 12873, 8867, 4520, 12873, 17855, 16819, 15137, 12873, 10114, 6967, 3552,
        8867, 12299, 11585, 10426, 8867, 6967, 4799, 2446, 4520, 6270, 5906, 5315, 4520, 3552, 2446, 124,
    ]
    /// Code lengths of the fixed Huffman code that table definitions are written in (17 symbols).
    static let tableCodeLengths: [Int] = [2, 2, 3, 4, 8, 8, 9, 9, 8, 8, 8, 8, 8, 5, 4, 3, 4]

    static let naturalOfRank: [Int] = {
        var result = [Int](repeating: 0, count: 64)
        for (natural, rank) in zigzagRank.enumerated() { result[rank] = natural }
        return result
    }()

    /// Chroma terms of the colour conversion, indexed by the sample value 0...256.
    private static let colourTerms: (crToR: [Int], cbToG: [Int], crToG: [Int], cbToB: [Int]) = {
        func table(_ factor: Double) -> [Int] { (0...256).map { Int((factor * Double($0 - 128)).rounded(.toNearestOrEven)) } }
        return (table(1.402), table(-0.34414), table(-0.71414), table(1.772))
    }()

    public static func decode(_ data: Data) throws -> DecodedTexture {
        let bytes = [UInt8](data)
        guard bytes.count >= 10, bytes[0] == 0x56, bytes[1] == 0x49, bytes[2] == 0x53, bytes[3] == 0x4E else { throw VISNError.notVISN }
        let width = Int(bytes[4]) | Int(bytes[5]) << 8
        let height = Int(bytes[6]) | Int(bytes[7]) << 8
        let quality = Int(bytes[8])
        let mode = Int(bytes[9])
        guard mode == 2 else { throw VISNError.unsupportedMode(mode) }
        guard width >= 16, height >= 16, width <= 4096, height <= 4096, width % 16 == 0, height % 16 == 0 else {
            throw VISNError.badDimensions(width: width, height: height)
        }
        guard (1...100).contains(quality) else { throw VISNError.badQuality(quality) }

        var reader = BitReader(bytes: bytes, start: 10)
        let tableCode = try Huffman(lengths: tableCodeLengths)
        let chromaCode = try readTable(&reader, using: tableCode)
        let lumaCode = try readTable(&reader, using: tableCode)
        let lumaQuant = quantiser(base: baseLuma, quality: quality)
        let chromaQuant = quantiser(base: baseChroma, quality: quality)
        let terms = colourTerms

        var pixels = [UInt16](repeating: 0, count: width * height)
        for blockY in 0..<(height / 8) {
            for blockX in 0..<(width / 8) {
                let cb = try decodeBlock(&reader, code: chromaCode, quant: chromaQuant)
                let cr = try decodeBlock(&reader, code: chromaCode, quant: chromaQuant)
                let luma = try decodeBlock(&reader, code: lumaCode, quant: lumaQuant)
                for i in 0..<64 {
                    let cbv = min(max(cb[i], 0), 256), crv = min(max(cr[i], 0), 256), y = min(max(luma[i], 0), 256)
                    let r = clampByte(y + terms.crToR[crv]) * 31 / 255
                    let g = clampByte(y + terms.cbToG[cbv] + terms.crToG[crv]) * 63 / 255
                    let b = clampByte(y + terms.cbToB[cbv]) * 31 / 255
                    pixels[(blockY * 8 + i / 8) * width + blockX * 8 + i % 8] = UInt16(r << 11 | g << 5 | b)
                }
                if reader.overrun { throw VISNError.truncated }
            }
        }
        return DecodedTexture(width: width, height: height, pixels: pixels)
    }

    private static func clampByte(_ value: Int) -> Int { value < 0 ? 0 : (value > 255 ? 255 : value) }

    /// Dequantisation factor per scan position: the JPEG quantiser scaled by quality, times the AAN scale.
    static func quantiser(base: [Int], quality: Int) -> [Int] {
        let scale = quality <= 50 ? 5000 / quality : (100 - quality) * 2
        var result = [Int](repeating: 0, count: 64)
        for natural in 0..<64 {
            let value = min(max((base[natural] * scale + 50) / 100, 1), 255)
            result[zigzagRank[natural]] = value * aanScale[natural]
        }
        return result
    }

    private static func readTable(_ reader: inout BitReader, using tableCode: Huffman) throws -> Huffman {
        let count = reader.read(12)
        guard (1...256).contains(count) else { throw VISNError.badTable("symbol count \(count)") }
        var lengths: [Int] = []
        var previous = 0
        while lengths.count < count {
            let symbol = try tableCode.decode(&reader)
            if symbol < 16 {
                previous = (previous + symbol) & 15
                lengths.append(previous)
            } else {
                let run = reader.read(5)
                guard run > 0, lengths.count + run <= count else { throw VISNError.badTable("zero run of \(run)") }
                lengths.append(contentsOf: repeatElement(0, count: run))
            }
            if reader.overrun { throw VISNError.truncated }
        }
        return try Huffman(lengths: lengths)
    }

    /// One block: the dequantised coefficients run through the inverse DCT, 64 samples in row-major order.
    private static func decodeBlock(_ reader: inout BitReader, code: Huffman, quant: [Int]) throws -> [Int] {
        let acCount = reader.read(6)
        var coefficients = [Int](repeating: 0, count: 64)
        coefficients[0] = reader.read(12) - 0x800
        if acCount > 0 {
            for rank in 1...acCount {
                let symbol = try code.decode(&reader)
                var value: Int
                if symbol <= 0x74 {
                    value = symbol - 0x3A
                    if value != 0 { value = (value * quant[rank]) >> 14 }
                } else if symbol <= 0x80 {
                    value = (reader.readSigned(symbol - 0x74) * quant[rank]) >> 14
                } else {
                    throw VISNError.badCode
                }
                coefficients[naturalOfRank[rank]] = value
            }
        }
        return inverseDCT(coefficients)
    }

    /// The integer AAN inverse DCT (as in the IJG `jidctfst`): a column pass, then a row pass ending in `>> 3`.
    static func inverseDCT(_ input: [Int]) -> [Int] {
        @inline(__always)
        func transform(_ v: (Int, Int, Int, Int, Int, Int, Int, Int)) -> (Int, Int, Int, Int, Int, Int, Int, Int) {
            let tmp10 = v.0 + v.4, tmp11 = v.0 - v.4
            let tmp13 = v.2 + v.6
            let tmp12 = (((v.2 - v.6) * 362) >> 8) - tmp13
            let tmp0 = tmp10 + tmp13, tmp3 = tmp10 - tmp13
            let tmp1 = tmp11 + tmp12, tmp2 = tmp11 - tmp12

            let z13 = v.5 + v.3, z10 = v.5 - v.3
            let z11 = v.1 + v.7, z12 = v.1 - v.7
            let tmp7 = z11 + z13
            let tmp11b = ((z11 - z13) * 362) >> 8
            let z5 = ((z10 + z12) * 473) >> 8
            let tmp10b = ((z12 * 277) >> 8) - z5
            let tmp12b = ((z10 * -669) >> 8) + z5
            let tmp6 = tmp12b - tmp7
            let tmp5 = tmp11b - tmp6
            let tmp4 = tmp10b + tmp5
            return (tmp0 + tmp7, tmp1 + tmp6, tmp2 + tmp5, tmp3 - tmp4, tmp3 + tmp4, tmp2 - tmp5, tmp1 - tmp6, tmp0 - tmp7)
        }

        var workspace = [Int](repeating: 0, count: 64)
        for column in 0..<8 {
            let o = transform((input[column], input[column + 8], input[column + 16], input[column + 24],
                               input[column + 32], input[column + 40], input[column + 48], input[column + 56]))
            workspace[column] = o.0; workspace[column + 8] = o.1; workspace[column + 16] = o.2; workspace[column + 24] = o.3
            workspace[column + 32] = o.4; workspace[column + 40] = o.5; workspace[column + 48] = o.6; workspace[column + 56] = o.7
        }
        var output = [Int](repeating: 0, count: 64)
        for row in 0..<8 {
            let b = row * 8
            let o = transform((workspace[b], workspace[b + 1], workspace[b + 2], workspace[b + 3],
                               workspace[b + 4], workspace[b + 5], workspace[b + 6], workspace[b + 7]))
            output[b] = o.0 >> 3; output[b + 1] = o.1 >> 3; output[b + 2] = o.2 >> 3; output[b + 3] = o.3 >> 3
            output[b + 4] = o.4 >> 3; output[b + 5] = o.5 >> 3; output[b + 6] = o.6 >> 3; output[b + 7] = o.7 >> 3
        }
        return output
    }
}

/// Bits taken from consecutive little-endian 16-bit words, most significant bit first. Reading past the
/// end yields zeros and sets `overrun`.
struct BitReader {
    private let bytes: [UInt8]
    private let start: Int
    private var position = 0
    private(set) var overrun = false

    init(bytes: [UInt8], start: Int) {
        self.bytes = bytes
        self.start = start
    }

    private func word(_ index: Int) -> UInt64 {
        let offset = start + index * 2
        return offset + 1 < bytes.count ? UInt64(bytes[offset]) | UInt64(bytes[offset + 1]) << 8 : 0
    }

    /// The next `count` (at most 32) bits without consuming them.
    func peek(_ count: Int) -> Int {
        let index = position >> 4, offset = position & 15
        let window = word(index) << 32 | word(index + 1) << 16 | word(index + 2)
        return Int((window >> UInt64(48 - offset - count)) & ((1 << UInt64(count)) - 1))
    }

    mutating func skip(_ count: Int) {
        position += count
        if start + (position + 7) / 8 > bytes.count { overrun = true }
    }

    mutating func read(_ count: Int) -> Int {
        let value = peek(count)
        skip(count)
        return value
    }

    mutating func readSigned(_ count: Int) -> Int {
        let value = read(count)
        return value >> (count - 1) != 0 ? value - (1 << count) : value
    }
}

/// A canonical Huffman code: codes of equal length are consecutive in symbol order and shorter codes
/// come first (the same assignment as DEFLATE and JPEG).
struct Huffman {
    private var firstCode = [Int](repeating: 0, count: 17)
    private var count = [Int](repeating: 0, count: 17)
    private var firstIndex = [Int](repeating: 0, count: 17)
    private var symbols: [Int] = []

    init(lengths: [Int]) throws {
        for length in lengths {
            guard (0...15).contains(length) else { throw VISNError.badTable("code length \(length)") }
            if length > 0 { count[length] += 1 }
        }
        var code = 0, index = 0
        for length in 1...15 {
            code = (code + count[length - 1]) << 1
            if length == 1 { code = 0 }
            firstCode[length] = code
            firstIndex[length] = index
            guard code + count[length] <= (1 << length) else { throw VISNError.badTable("over-subscribed code") }
            index += count[length]
        }
        symbols = (1...15).flatMap { length in lengths.enumerated().filter { $0.element == length }.map(\.offset) }
    }

    func decode(_ reader: inout BitReader) throws -> Int {
        let window = reader.peek(15)
        for length in 1...15 {
            let code = window >> (15 - length)
            let offset = code - firstCode[length]
            if count[length] > 0, offset >= 0, offset < count[length] {
                reader.skip(length)
                return symbols[firstIndex[length] + offset]
            }
        }
        throw VISNError.badCode
    }
}
