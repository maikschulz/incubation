import Foundation
import Testing
@testable import IncubationKit

/// Builds a minimal 8-bit BMP the way the original tools wrote them.
private func makeBMP(
    width: Int, height: Int, rows: [[UInt8]], palette: [(r: UInt8, g: UInt8, b: UInt8)],
    bitsPerPixel: UInt16 = 8, topDown: Bool = false
) -> Data {
    let rowSize = (width + 3) & ~3
    let paletteBytes = palette.count * 4
    let pixelOffset = 14 + 40 + paletteBytes
    var data = Data()
    func u16(_ v: UInt16) { data.append(contentsOf: [UInt8(v & 0xFF), UInt8(v >> 8)]) }
    func u32(_ v: UInt32) { for shift in stride(from: 0, to: 32, by: 8) { data.append(UInt8((v >> UInt32(shift)) & 0xFF)) } }

    data.append(contentsOf: [0x42, 0x4D])
    u32(UInt32(pixelOffset + rowSize * height)); u32(0); u32(UInt32(pixelOffset))
    u32(40); u32(UInt32(bitPattern: Int32(width))); u32(UInt32(bitPattern: Int32(topDown ? -height : height)))
    u16(1); u16(bitsPerPixel); u32(0); u32(0); u32(0); u32(0); u32(UInt32(palette.count)); u32(0)
    for color in palette { data.append(contentsOf: [color.b, color.g, color.r, 0]) }
    for row in rows {
        data.append(contentsOf: row)
        data.append(contentsOf: [UInt8](repeating: 0xEE, count: rowSize - width))
    }
    return data
}

private let testPalette: [(r: UInt8, g: UInt8, b: UInt8)] = [(0, 0, 0), (255, 0, 0), (0, 255, 0), (0, 0, 255)]

@Suite struct BMPDecoderTests {
    @Test func decodesBottomUpRowsIntoTopFirstOrder() throws {
        // Stored bottom row first, as in the original files. Width 3 forces one padding byte per row.
        let data = makeBMP(width: 3, height: 2, rows: [[3, 2, 1], [0, 1, 2]], palette: testPalette)
        let image = try BMPDecoder.decode(data)

        #expect(image.width == 3)
        #expect(image.height == 2)
        #expect(image.pixels == [0, 1, 2, 3, 2, 1])
    }

    @Test func keepsTopDownRowsAsStored() throws {
        let data = makeBMP(width: 2, height: 2, rows: [[0, 1], [2, 3]], palette: testPalette, topDown: true)
        #expect(try BMPDecoder.decode(data).pixels == [0, 1, 2, 3])
    }

    @Test func readsPaletteAsRGBAndPadsTo256() throws {
        let image = try BMPDecoder.decode(makeBMP(width: 1, height: 1, rows: [[1]], palette: testPalette))

        #expect(image.palette.colors.count == 256)
        #expect(image.palette.colors[1] == RGBA8(r: 255, g: 0, b: 0))
        #expect(image.palette.colors[3] == RGBA8(r: 0, g: 0, b: 255))
        #expect(image.palette.colors[200] == RGBA8(r: 0, g: 0, b: 0))
    }

    @Test func rejectsNonBMPData() {
        #expect(throws: BMPError.notBMP) { try BMPDecoder.decode(Data([0x50, 0x4E, 0x47])) }
        #expect(throws: BMPError.notBMP) { try BMPDecoder.decode(Data()) }
    }

    @Test func rejectsTruncatedPixelData() {
        var data = makeBMP(width: 4, height: 4, rows: [[0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0]], palette: testPalette)
        data.removeLast(6)
        #expect(throws: BMPError.truncated) { try BMPDecoder.decode(data) }
    }

    @Test func rejectsTruncatedHeader() {
        let data = makeBMP(width: 1, height: 1, rows: [[0]], palette: testPalette)
        #expect(throws: BMPError.truncated) { try BMPDecoder.decode(data.prefix(30)) }
    }

    @Test func rejectsNon8BitImages() {
        let data = makeBMP(width: 1, height: 1, rows: [[0]], palette: testPalette, bitsPerPixel: 24)
        #expect(throws: BMPError.unsupported("24 bits per pixel")) { try BMPDecoder.decode(data) }
    }
}
