import Foundation

extension GameData {
    public func loadSpriteLibrary(_ relativePath: String) throws -> SpriteLibrary {
        try SpriteLibrary(data: data(for: relativePath))
    }

    /// Every sprite library in the install (`Libs/*.LIB`, `Libs/Items/*.LIB`).
    public func spriteLibraryPaths() throws -> [String] {
        try files(under: "Libs", extensions: ["lib"])
    }

    /// The palette a library's sprites are drawn with, or nil when it has none of its own (the
    /// font libraries and `addons*`, whose colours come from whatever screen they are drawn on).
    ///
    /// Palettes are `Graphics/<name>.pal`, named after the library, with these exceptions:
    ///   * `Items/item_e<N>.LIB` share `items_e.pal`
    ///   * `Items/item_w<N>.LIB` share `items_w.pal`, except 13–16, which have `itm_w_<N>.pal`
    ///   * `uicons2.LIB` shares `UIcons.pal`
    public func palette(forLibrary relativePath: String) throws -> Palette? {
        guard let name = Self.paletteName(forLibrary: relativePath),
              let url = try? url(for: "Graphics/\(name)")
        else { return nil }
        return try BMPDecoder.decode(Data(contentsOf: url)).palette
    }

    static func paletteName(forLibrary relativePath: String) -> String? {
        let stem = URL(fileURLWithPath: relativePath).deletingPathExtension().lastPathComponent.lowercased()
        if stem.hasPrefix("item_e") { return "items_e.pal" }
        if stem.hasPrefix("item_w") {
            if let number = Int(stem.dropFirst("item_w".count)), (13...16).contains(number) {
                return "itm_w_\(number).pal"
            }
            return "items_w.pal"
        }
        if stem == "uicons2" { return "UIcons.pal" }
        return "\(stem).pal"
    }
}
