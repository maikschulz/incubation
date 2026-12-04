import Foundation
import Testing
@testable import IncubationKit

// MARK: - A tiny VISN encoder, enough to build streams whose decoded pixels are known exactly

private struct BitWriter {
    private(set) var bits: [Bool] = []

    mutating func write(_ value: Int, bits count: Int) {
        for i in stride(from: count - 1, through: 0, by: -1) { bits.append((value >> i) & 1 == 1) }
    }

    /// Little-endian 16-bit words, each filled most significant bit first.
    var bytes: [UInt8] {
        var padded = bits
        while padded.count % 16 != 0 { padded.append(false) }
        var result: [UInt8] = []
        for word in stride(from: 0, to: padded.count, by: 16) {
            var value = 0
            for i in 0..<16 { value = value << 1 | (padded[word + i] ? 1 : 0) }
            result.append(UInt8(value & 0xFF))
            result.append(UInt8(value >> 8))
        }
        return result
    }
}

/// Canonical code words for a list of code lengths: (length, code) per symbol.
private func canonicalCodes(_ lengths: [Int]) -> [(length: Int, code: Int)] {
    var next = [Int](repeating: 0, count: 17)
    var counts = [Int](repeating: 0, count: 17)
    for l in lengths where l > 0 { counts[l] += 1 }
    var code = 0
    for l in 1...15 { code = (code + counts[l - 1]) << 1; next[l] = code }
    return lengths.map { l in
        guard l > 0 else { return (0, 0) }
        defer { next[l] += 1 }
        return (l, next[l])
    }
}

/// A table definition that gives symbols 0...127 an 8-bit code and symbol 128 a 1-bit code (a complete code).
private func writeTableDefinition(_ writer: inout BitWriter) {
    let codes = canonicalCodes(VISNDecoder.tableCodeLengths)
    func symbol(_ s: Int) { writer.write(codes[s].code, bits: codes[s].length) }
    writer.write(129, bits: 12)
    symbol(8)                                // first length 8 (delta 8 from 0)
    for _ in 0..<127 { symbol(0) }           // 127 more of the same
    symbol(9)                                // symbol 128: length 1 (delta (1 - 8) mod 16 = 9)
}

/// The code words of the tables written by `writeTableDefinition`.
private let testCodes: [(length: Int, code: Int)] = canonicalCodes([Int](repeating: 8, count: 128) + [1])

private struct TestBlock {
    var dc: Int            // the stored 12-bit value; the sample is (dc - 2048) >> 3
    var coefficients: [Int] = []   // AC symbols (0...116 plain, value = symbol - 58)

    func write(into writer: inout BitWriter) {
        writer.write(coefficients.count, bits: 6)
        writer.write(dc, bits: 12)
        for symbol in coefficients { writer.write(testCodes[symbol].code, bits: testCodes[symbol].length) }
    }
}

/// A picture of `blocks` (in raster order, each as a Cb, Cr and Y block).
private func makeVISN(width: Int, height: Int, quality: Int = 93, mode: Int = 2, blocks: [(cb: TestBlock, cr: TestBlock, y: TestBlock)]) -> Data {
    var writer = BitWriter()
    writeTableDefinition(&writer)
    writeTableDefinition(&writer)
    for block in blocks { block.cb.write(into: &writer); block.cr.write(into: &writer); block.y.write(into: &writer) }
    var bytes: [UInt8] = Array("VISN".utf8)
    bytes += [UInt8(width & 0xFF), UInt8(width >> 8), UInt8(height & 0xFF), UInt8(height >> 8), UInt8(quality), UInt8(mode)]
    return Data(bytes + writer.bytes)
}

/// The stored DC value that decodes to a flat sample `v` (0...255): the sample is (dc - 2048) >> 3.
private func dc(forSample v: Int) -> Int { 2048 + v * 8 }

private func flat(cb: Int, cr: Int, y: Int) -> (cb: TestBlock, cr: TestBlock, y: TestBlock) {
    (TestBlock(dc: dc(forSample: cb)), TestBlock(dc: dc(forSample: cr)), TestBlock(dc: dc(forSample: y)))
}

private func rgb565(_ r: Int, _ g: Int, _ b: Int) -> UInt16 { UInt16(r << 11 | g << 5 | b) }

@Suite struct VISNDecoderTests {
    @Test func bitReaderReadsLittleEndianWordsMostSignificantBitFirst() {
        var reader = BitReader(bytes: [0x34, 0x12, 0x78, 0x56], start: 0)
        #expect(reader.peek(16) == 0x1234)
        #expect(reader.read(4) == 0x1)
        #expect(reader.read(8) == 0x23)
        #expect(reader.read(8) == 0x45, "a read may span two words")
        #expect(reader.readSigned(4) == 6)
        #expect(!reader.overrun)
    }

    @Test func signedReadsUseTwosComplement() {
        var reader = BitReader(bytes: [0x00, 0xF8, 0, 0], start: 0)   // word 0xF800: bits 1111 1000 ...
        #expect(reader.readSigned(4) == -1)
        #expect(reader.readSigned(2) == -2)
    }

    @Test func readingPastTheEndGivesZerosAndFlagsAnOverrun() {
        var reader = BitReader(bytes: [0xFF, 0xFF], start: 0)
        _ = reader.read(16)
        #expect(!reader.overrun)
        _ = reader.read(32)
        #expect(reader.overrun)
        #expect(reader.read(8) == 0)
    }

    @Test func canonicalCodesAssignConsecutiveCodesByLengthThenSymbol() throws {
        // lengths 2,1,3,3 -> symbol 1 gets "0", symbol 0 "10", symbol 2 "110", symbol 3 "111"
        let huffman = try Huffman(lengths: [2, 1, 3, 3])
        var writer = BitWriter()
        for (code, length) in [(0b10, 2), (0b0, 1), (0b111, 3), (0b110, 3)] { writer.write(code, bits: length) }
        var reader = BitReader(bytes: writer.bytes, start: 0)
        #expect([try huffman.decode(&reader), try huffman.decode(&reader), try huffman.decode(&reader), try huffman.decode(&reader)] == [0, 1, 3, 2])
    }

    @Test func anOverSubscribedCodeIsRejected() {
        #expect(throws: VISNError.self) { try Huffman(lengths: [1, 1, 1]) }
        #expect(throws: VISNError.self) { try Huffman(lengths: [16]) }
    }

    @Test func quantiserFollowsTheJPEGQualityRuleTimesTheAANScale() {
        // Values taken from the original decoder's own tables at quality 93.
        let luma = VISNDecoder.quantiser(base: VISNDecoder.baseLuma, quality: 93)
        #expect(Array(luma[0..<6]) == [32768, 45450, 45450, 42814, 63042, 21407])
        // Below 50 the scale is 5000 / quality; clamped to 1...255 before the AAN factor.
        let coarse = VISNDecoder.quantiser(base: VISNDecoder.baseLuma, quality: 10)
        #expect(coarse[0] == 255 * 16384 || coarse[0] == min(max((16 * 500 + 50) / 100, 1), 255) * 16384)
        #expect(VISNDecoder.quantiser(base: VISNDecoder.baseChroma, quality: 93)[63] == 14 * 124, "base 99 at quality 93: (99 * 14 + 50) / 100 = 14")
    }

    @Test func theScanOrderIsTheStandardZigzag() {
        #expect(Array(VISNDecoder.naturalOfRank.prefix(10)) == [0, 1, 8, 16, 9, 2, 3, 10, 17, 24])
        #expect(Set(VISNDecoder.naturalOfRank).count == 64)
    }

    @Test func aDCOnlyBlockTransformsToAFlatBlock() {
        var block = [Int](repeating: 0, count: 64)
        block[0] = 1024
        #expect(VISNDecoder.inverseDCT(block) == [Int](repeating: 128, count: 64))
        block[0] = -80
        #expect(VISNDecoder.inverseDCT(block) == [Int](repeating: -10, count: 64))
    }

    @Test func aSingleHorizontalFrequencyVariesAlongTheRowOnly() {
        var block = [Int](repeating: 0, count: 64)
        block[1] = 400    // first horizontal cosine
        let out = VISNDecoder.inverseDCT(block)
        #expect(out[0] > out[7], "decreasing across the row")
        #expect((0..<8).allSatisfy { row in (0..<8).allSatisfy { out[row * 8 + $0] == out[$0] } }, "identical rows")
    }

    @Test func midGreyDecodesToTheGreyUsedByTheGamesPolygons() throws {
        let data = makeVISN(width: 16, height: 16, blocks: Array(repeating: flat(cb: 128, cr: 128, y: 128), count: 4))
        let texture = try VISNDecoder.decode(data)
        #expect(texture.width == 16 && texture.height == 16)
        #expect(texture.pixels.allSatisfy { $0 == 0x7BEF }, "the grey 0x7BEF that many mesh polygons carry")
    }

    @Test func blackAndWhiteAndPrimaries() throws {
        let blocks = [flat(cb: 128, cr: 128, y: 0), flat(cb: 128, cr: 128, y: 255), flat(cb: 128, cr: 255, y: 128), flat(cb: 255, cr: 128, y: 128)]
        let texture = try VISNDecoder.decode(makeVISN(width: 16, height: 16, blocks: blocks))
        func pixel(_ blockX: Int, _ blockY: Int) -> UInt16 { texture.pixels[blockY * 8 * 16 + blockX * 8] }
        #expect(pixel(0, 0) == 0x0000)
        #expect(pixel(1, 0) == 0xFFFF)
        // Cr = 255: R = 128 + 1.402*127 clamps to 255, G = 128 - 0.71414*127 = 37, B stays 128
        #expect(pixel(0, 1) == rgb565(31, 37 * 63 / 255, 15))
        // Cb = 255: G = 128 - 0.34414*127 = 84, B = 128 + 1.772*127 clamps to 255, R stays 128
        #expect(pixel(1, 1) == rgb565(15, 84 * 63 / 255, 31))
    }

    @Test func blocksFillThePictureInRasterOrder() throws {
        let colours = [10, 70, 140, 250]
        let texture = try VISNDecoder.decode(makeVISN(width: 16, height: 16, blocks: colours.map { flat(cb: 128, cr: 128, y: $0) }))
        func grey(_ x: Int, _ y: Int) -> Int { Int(texture.pixels[y * 16 + x] >> 11) }
        #expect(grey(0, 0) < grey(8, 0) && grey(8, 0) < grey(0, 8) && grey(0, 8) < grey(8, 8))
        #expect(grey(7, 7) == grey(0, 0), "a block is flat")
    }

    @Test func acSymbolsAddFrequencyDetail() throws {
        // Symbol 58 + 40 = 98 is the value +40 at the first AC position (horizontal frequency 1).
        let detailed = TestBlock(dc: dc(forSample: 128), coefficients: [98])
        let flatBlock = TestBlock(dc: dc(forSample: 128))
        let data = makeVISN(width: 16, height: 16, blocks: Array(repeating: (cb: flatBlock, cr: flatBlock, y: detailed), count: 4))
        let texture = try VISNDecoder.decode(data)
        let row = Array(texture.pixels[0..<8])
        #expect(row.first != row.last, "the row varies")
        #expect(Array(texture.pixels[16..<24]) == row, "and every row of the block is the same")
    }

    @Test func rgba8ExpandsToFullRange() {
        let texture = DecodedTexture(width: 2, height: 1, pixels: [0xFFFF, 0x0000])
        #expect(texture.rgba8() == [255, 255, 255, 255, 0, 0, 0, 255])
        #expect(DecodedTexture(width: 1, height: 1, pixels: [rgb565(31, 0, 0)]).rgba8() == [255, 0, 0, 255])
    }

    @Test func rejectsWhatIsNotAValidPicture() {
        #expect(throws: VISNError.notVISN) { try VISNDecoder.decode(Data("JPEG....".utf8)) }
        let good = makeVISN(width: 16, height: 16, blocks: Array(repeating: flat(cb: 128, cr: 128, y: 128), count: 4))
        #expect(throws: VISNError.unsupportedMode(1)) { try VISNDecoder.decode(makeVISN(width: 16, height: 16, mode: 1, blocks: [])) }
        #expect(throws: VISNError.badDimensions(width: 15, height: 16)) { try VISNDecoder.decode(makeVISN(width: 15, height: 16, blocks: [])) }
        #expect(throws: VISNError.badQuality(0)) { try VISNDecoder.decode(makeVISN(width: 16, height: 16, quality: 0, blocks: [])) }
        #expect(throws: VISNError.truncated) { try VISNDecoder.decode(good.prefix(good.count - 8)) }
    }
}

@Suite struct TextureLibraryTests {
    private let directory = "3DI\n[DIRECTORY]\nalpha\t\t2 0 0 6 111\nbeta\t2 1 6 4 222\nENDDIR\n[END3DI]"

    @Test func readsTheDirectoryAndSlicesThePayload() throws {
        let library = try TextureLibrary(directory: directory, payload: Data([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]))
        #expect(library.names == ["alpha", "beta"])
        #expect(library.entries[1] == TextureLibrary.Entry(name: "beta", index: 1, offset: 6, size: 4))
        #expect(try library.data(named: "BETA") == Data([7, 8, 9, 10]), "lookup ignores case")
        #expect(throws: TextureLibraryError.notFound("gamma")) { try library.data(named: "gamma") }
    }

    @Test func decodesTexturesByNameAndIndex() throws {
        let picture = makeVISN(width: 16, height: 16, blocks: Array(repeating: flat(cb: 128, cr: 128, y: 128), count: 4))
        let library = try TextureLibrary(directory: "grey\t2 0 0 \(picture.count) 1\n", payload: picture)
        #expect(try library.texture(named: "grey").pixels.first == 0x7BEF)
        #expect(try library.texture(at: 0).width == 16)
        #expect(throws: TextureLibraryError.self) { try library.texture(at: 3) }
    }

    @Test func rejectsEntriesOutsideTheArchive() {
        #expect(throws: TextureLibraryError.self) { try TextureLibrary(directory: "x\t2 0 0 50 1", payload: Data(count: 10)) }
        #expect(throws: TextureLibraryError.self) { try TextureLibrary(directory: "nothing here", payload: Data(count: 10)) }
    }
}

private func fnv1a64(_ pixels: [UInt16]) -> UInt64 {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for pixel in pixels {
        for byte in [UInt8(pixel & 0xFF), UInt8(pixel >> 8)] { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
    }
    return hash
}

/// Runs against the real install when it is present. The golden checksums come from running the DLL's own
/// `_E3D_decode_picture` (in an emulator) on the same data, so they prove the decoder matches the game's.
@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalTextureTests {
    @Test func decodedTexturesMatchTheOriginalDecodersOutput() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let worldD = try data.loadTextureLibrary(worldSet: "D00")
        let golden: [(name: String, hash: UInt64)] = [
            ("al040000", 0x0977_c81a_f76e_e1ac), ("anim", 0x0a1e_f90b_74d7_d0aa), ("fx_1", 0x84ce_1d25_de24_75b5),
        ]
        for entry in golden {
            let texture = try worldD.texture(named: entry.name)
            #expect(texture.width == 256 && texture.height == 256)
            #expect(fnv1a64(texture.pixels) == entry.hash, "\(entry.name)")
        }
        #expect(worldD.entries.count == 37)
        #expect(try data.loadTextureLibrary(worldSet: "A00").entries.count == 61)
    }

    @Test func everyTextureInEveryWorldDecodes() throws {
        let data = try GameData(root: GameData.defaultRoot)
        var distinct = Set<Data>()
        for world in ["A", "B", "C", "D", "E", "F", "G", "H", "I"].map({ "\($0)00" }) {
            let library = try data.loadTextureLibrary(worldSet: world)
            for name in library.names {
                let blob = try library.data(named: name)
                guard distinct.insert(blob).inserted else { continue }
                let texture = try VISNDecoder.decode(blob)
                #expect(texture.width == 256 && texture.height == 256, "\(world)/\(name)")
            }
        }
        // 384 entries across the nine worlds, 133 distinct pictures (the rest are shared copies).
        #expect(distinct.count == 133)
    }
}
