import Foundation
import IncubationKit

/// Something the viewer and `--snapshot` can show: a bitmap, or a sprite library laid out as a contact sheet.
struct Viewable {
    let image: IndexedImage
    /// Extra context for the window title, e.g. "224 sprites".
    let detail: String?

    static func isLibrary(_ path: String) -> Bool {
        path.lowercased().hasSuffix(".lib")
    }

    static func isLevelMap(_ path: String) -> Bool {
        path.lowercased().hasSuffix(".lev")
    }

    static func load(_ path: String, from data: GameData) throws -> Viewable {
        if isLevelMap(path) {
            let map = try data.loadLevelMap(path)
            let computer = map.units.filter { $0.owner == .computer }.count
            let detail = "\(map.width)×\(map.height), \(map.units.count) units (\(computer) computer), \(map.worldSet) \(map.levelName)"
            return Viewable(image: map.debugImage(), detail: detail)
        }
        guard isLibrary(path) else { return Viewable(image: try data.loadImage(path), detail: nil) }

        let library = try data.loadSpriteLibrary(path)
        let palette = try data.palette(forLibrary: path)
        let sheet = library.contactSheet(palette: palette ?? .falseColor)
        let note = palette == nil ? "false colour, no palette of its own" : nil
        return Viewable(image: sheet, detail: ["\(library.sprites.count) sprites", note].compactMap { $0 }.joined(separator: ", "))
    }
}
