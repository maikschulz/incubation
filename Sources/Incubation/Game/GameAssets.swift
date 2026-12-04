import Foundation
import IncubationKit

/// The bitmaps, libraries and fonts the screens draw, loaded once.
@MainActor
final class GameAssets {
    let data: GameData
    private var images: [String: IndexedImage] = [:]
    private var libraries: [String: (library: SpriteLibrary, palette: Palette)] = [:]
    private var fonts: [Int: SpriteLibrary] = [:]
    private(set) var textModules: [String: TextModule] = [:]
    private(set) var scripts: [String: GUIScript] = [:]

    init(data: GameData) { self.data = data }

    func image(_ path: String) -> IndexedImage? {
        if let cached = images[path] { return cached }
        guard let image = try? data.loadImage(path) else { return nil }
        images[path] = image
        return image
    }

    func library(_ name: String) -> (library: SpriteLibrary, palette: Palette)? {
        if let cached = libraries[name] { return cached }
        guard let library = try? data.loadSpriteLibrary("Libs/\(name).LIB") else { return nil }
        let palette = (try? data.palette(forLibrary: "Libs/\(name).LIB")) ?? .falseColor
        libraries[name] = (library, palette)
        return (library, palette)
    }

    func font(_ number: Int) -> SpriteLibrary? {
        if let cached = fonts[number] { return cached }
        guard let library = try? data.loadSpriteLibrary("Libs/font_\(number).LIB") else { return nil }
        fonts[number] = library
        return library
    }

    func textModule(_ letter: String) -> TextModule {
        if let cached = textModules[letter] { return cached }
        let module = (try? data.loadTextModule(letter)) ?? TextModule(text: "")
        textModules[letter] = module
        return module
    }

    func script(_ letter: String) -> GUIScript {
        if let cached = scripts[letter] { return cached }
        let script = (try? data.loadGUIScript(letter)) ?? GUIScript(text: "")
        scripts[letter] = script
        return script
    }
}
