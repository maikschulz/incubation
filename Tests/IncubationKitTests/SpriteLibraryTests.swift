import Foundation
import Testing
@testable import IncubationKit

/// Builds a library file in the original layout from (width, height, anchor, pixels) tuples.
private func makeLibrary(
    _ sprites: [(w: Int, h: Int, anchor: (Int32, Int32), pixels: [UInt8])], magic: UInt32 = 0xFF, type: UInt32 = 2
) -> Data {
    var data = Data()
    func u32(_ value: UInt32) { for shift in stride(from: 0, to: 32, by: 8) { data.append(UInt8((value >> UInt32(shift)) & 0xFF)) } }

    let pixelBase = 20 + 36 * sprites.count
    let payload = sprites.reduce(0) { $0 + $1.pixels.count }
    u32(magic); u32(UInt32(sprites.count)); u32(UInt32(pixelBase + payload)); u32(20); u32(UInt32(pixelBase))
    var offset = 0
    for (index, sprite) in sprites.enumerated() {
        u32(type); u32(UInt32(sprite.w)); u32(UInt32(sprite.h)); u32(0xDEAD_BEEF)  // reserved word may hold garbage
        u32(UInt32(offset)); u32(UInt32(index)); u32(UInt32(sprite.pixels.count))
        u32(UInt32(bitPattern: sprite.anchor.0)); u32(UInt32(bitPattern: sprite.anchor.1))
        offset += sprite.pixels.count
    }
    for sprite in sprites { data.append(contentsOf: sprite.pixels) }
    return data
}

private let twoSprites: [(w: Int, h: Int, anchor: (Int32, Int32), pixels: [UInt8])] = [
    (2, 2, (1, 1), [1, 2, 3, 4]),
    (3, 1, (0, -7), [5, 0, 6]),
]

@Suite struct SpriteLibraryTests {
    @Test func readsSpritesAnchorsAndPixels() throws {
        let library = try SpriteLibrary(data: makeLibrary(twoSprites))

        #expect(library.sprites.count == 2)
        #expect(library.sprites[0] == Sprite(width: 2, height: 2, anchorX: 1, anchorY: 1, pixels: [1, 2, 3, 4]))
        #expect(library.sprites[1] == Sprite(width: 3, height: 1, anchorX: 0, anchorY: -7, pixels: [5, 0, 6]))
    }

    @Test func toleratesTrailingBytesAfterThePayload() throws {
        var data = makeLibrary(twoSprites)
        data.append(contentsOf: [0, 0])  // several shipped files carry 1–3 extra bytes
        #expect(try SpriteLibrary(data: data).sprites.count == 2)
    }

    @Test func acceptsAnEmptyLibrary() throws {
        #expect(try SpriteLibrary(data: makeLibrary([])).sprites.isEmpty)
    }

    @Test func rejectsWrongMagic() {
        #expect(throws: SpriteLibraryError.badMagic(0x50)) { try SpriteLibrary(data: makeLibrary(twoSprites, magic: 0x50)) }
    }

    @Test func rejectsUnknownSpriteTypes() {
        #expect(throws: SpriteLibraryError.badEntry(index: 0, reason: "unknown sprite type 7")) {
            try SpriteLibrary(data: makeLibrary(twoSprites, type: 7))
        }
    }

    @Test func rejectsTruncatedPixelData() {
        let data = makeLibrary(twoSprites)
        #expect(throws: SpriteLibraryError.truncated) { try SpriteLibrary(data: data.dropLast(2)) }
    }

    @Test func rejectsEntriesWhoseSizeDisagreesWithTheirDimensions() {
        var data = makeLibrary(twoSprites)
        data[20 + 4] = 9  // first sprite becomes 9 wide, but still claims 4 bytes
        #expect(throws: SpriteLibraryError.self) { try SpriteLibrary(data: data) }
    }

    @Test func rejectsAHugeEntryCountWithoutAllocating() {
        var data = makeLibrary(twoSprites)
        data[4] = 0xFF; data[5] = 0xFF; data[6] = 0xFF; data[7] = 0x7F
        #expect(throws: SpriteLibraryError.truncated) { try SpriteLibrary(data: data) }
    }

    @Test func contactSheetPlacesSpritesInAGridOnATransparentBackground() throws {
        let palette = Palette(colors: (0..<8).map { RGBA8(r: UInt8($0), g: 0, b: 0) })
        let sheet = try SpriteLibrary(data: makeLibrary(twoSprites)).contactSheet(palette: palette, targetWidth: 640, padding: 1)

        // cell = widest 3 + 1 = 4 wide, tallest 2 + 1 = 3 high; both fit on one row.
        #expect(sheet.width == 2 * 4 + 1)
        #expect(sheet.height == 1 * 3 + 1)
        func pixel(_ x: Int, _ y: Int) -> UInt8 { sheet.pixels[y * sheet.width + x] }
        #expect([pixel(1, 1), pixel(2, 1), pixel(1, 2), pixel(2, 2)] == [1, 2, 3, 4])
        #expect([pixel(5, 1), pixel(6, 1), pixel(7, 1)] == [5, 0, 6])
        #expect(pixel(0, 0) == 0)
        #expect(sheet.palette.colors[0] != palette.colors[0], "entry 0 becomes the sheet background")
        #expect(sheet.palette.colors[3] == palette.colors[3])
    }

    @Test func contactSheetWrapsToTheTargetWidth() throws {
        let sprites = (0..<6).map { _ in (w: 4, h: 4, anchor: (Int32(0), Int32(0)), pixels: [UInt8](repeating: 1, count: 16)) }
        let sheet = try SpriteLibrary(data: makeLibrary(sprites)).contactSheet(palette: .falseColor, targetWidth: 20, padding: 0)

        #expect(sheet.width == 4 * 5)   // 20 / 4 = 5 columns
        #expect(sheet.height == 4 * 2)  // 6 sprites -> 2 rows
    }

    @Test func falseColorGivesNeighbouringIndicesDistinctColours() {
        let colors = Palette.falseColor.colors
        #expect(colors.count == 256)
        #expect(Set(colors[1...20].map { "\($0.r),\($0.g),\($0.b)" }).count == 20)
    }
}

@Suite struct LibraryPaletteNameTests {
    @Test func mapsLibrariesToTheirPalettes() {
        let expectations: [(path: String, palette: String)] = [
            ("Libs/buttons.LIB", "buttons.pal"),
            ("Libs/mouse.LIB", "mouse.pal"),
            ("Libs/uicons.LIB", "uicons.pal"),
            ("Libs/uicons2.LIB", "UIcons.pal"),
            ("Libs/addons.LIB", "buttons.pal"),
            ("Libs/addons2.LIB", "GUI/plate_2.bmp"),
            ("Libs/Items/item_e12.LIB", "items_e.pal"),
            ("Libs/Items/item_w2.LIB", "items_w.pal"),
            ("Libs/Items/item_w10.LIB", "items_w.pal"),
            ("Libs/Items/item_w13.LIB", "itm_w_13.pal"),
            ("Libs/Items/item_w16.LIB", "itm_w_16.pal"),
        ]
        for expectation in expectations {
            #expect(GameData.paletteName(forLibrary: expectation.path) == expectation.palette, "\(expectation.path)")
        }
    }
}

@Suite(.enabled(if: FileManager.default.fileExists(atPath: GameData.defaultRoot.path)))
struct OriginalLibraryTests {
    @Test func everyShippedLibraryParses() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let paths = try data.spriteLibraryPaths()

        #expect(paths.count == 58)
        for path in paths {
            let library = try data.loadSpriteLibrary(path)
            #expect(!library.sprites.isEmpty, "\(path)")
        }
    }

    @Test func libraryPalettesExistWhereExpected() throws {
        let data = try GameData(root: GameData.defaultRoot)
        let withoutPalette = try data.spriteLibraryPaths().filter { try data.palette(forLibrary: $0) == nil }

        // Fonts take their colours from the caller; every other library must resolve a palette.
        #expect(Set(withoutPalette.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent.lowercased() })
            == ["font_0", "font_1", "font_2", "font_3"])
    }
}
