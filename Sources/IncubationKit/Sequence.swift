import Foundation
import simd

/// A cut-scene, `Video/<name>/`: a list of shots, each a character model (`Model_<n>_<k>.cho`, here a whole stage
/// of actors, props and a camera) with its keyframe animation (`Animation_<n>_<k>.cha`). All shots share the
/// folder's own `Objects` (meshes) and `Textures` (pictures); the camera is the model's `Cam1` node looking
/// at `camera_target`.
public struct CutScene: Sendable {
    public struct Shot: Sendable {
        public let index: Int
        /// The number in the files' names (`Model_4_3.cho`, `Animation_4_3.cha`): a folder may skip or start at a number, so it is not always `index`.
        public var fileNumber = 0
        public let model: CharacterModel
        public let animation: CharacterAnimation
        /// Length in animation frames (the last key of any track).
        public var duration: Float { animation.duration }
        /// The lens (`CutScene.lensDistance` units) the player holds when the shot starts: the sequence player keeps one lens for the whole sequence, so a shot without a `Focus` event at its first frame inherits the previous shot's last one; nil before any (the player's own start value).
        public var lensBefore: Float?

        /// The lens set by the last `Focus` command of the events at or before `frame`.
        public func lens(at frame: Float) -> Float? {
            var latest: Float = -.infinity
            var result: Float?
            for event in animation.events where event.frame <= frame && event.frame > latest {
                guard let value = CutScene.commands(in: event.name).last(where: { $0.name == "Focus" })?.values.first else { continue }
                result = CutScene.lensDistance(focus: Float(value))
                latest = event.frame
            }
            return result
        }
    }

    public let name: String
    public let shots: [Shot]
    public let objects: ObjectLibrary
    public let textures: TextureLibrary

    /// Animation frames per second: the sequence player's frame step (`0x47f6a0`, called from `0x465b70`) advances the scene by the milliseconds since the last call x 0.03 (`0x4b157c`).
    public static let framesPerSecond: Float = 30

    public var totalFrames: Float { shots.reduce(0) { $0 + $1.duration } }

    /// The lens after the last shot (the next part of the sequence starts with it); nil when no `Focus` event has run.
    public var lensAfter: Float? { shots.last.flatMap { $0.lens(at: .infinity) ?? $0.lensBefore } }

    /// The player's lens before any `Focus` event (`0x4652c0` sets the focal distance to picture width x 10 / 13 pixels), in `lensDistance` units (pixels at a height of 480): 492 for 640 x 480.
    public static func startLens(aspect: Float) -> Float { aspect * 480 * 10 / 13 }
}

/// What a shot's camera sees at one frame.
public struct ShotCamera: Sendable, Equatable {
    /// Renderer space (x right, y up, z forward).
    public var eye: SIMD3<Float>
    public var target: SIMD3<Float>
    /// Vertical field of view in radians.
    public var fieldOfView: Float
    /// Which way is up for the camera (the camera node's own z axis): a shot can start on its side and turn upright.
    public var up: SIMD3<Float> = SIMD3(0, 1, 0)
}

extension CutScene {
    /// The folders the sequence player plays, one after the other, for a sequence id (`0x456fc0(id)`; the loader `0x465cc0` picks the part by a counter that grows each time a part ends and stops when it has no more):
    /// 0 the opening (`Seq_1`, `Seq_3`, `Seq_4`, `Seq_5`), 1 the closing (`Extro`), 2 `Dialog_02`, 3 `Dialog_03`, 7 `Dialog_07` then `Dialog_09`, 14 `Dialog_14`, 15 `Dialog_15` then `Dialog_16`. Every other id plays nothing.
    public static func folders(forSequence id: Int) -> [String] {
        switch id {
        case 0: return ["Seq_1", "Seq_3", "Seq_4", "Seq_5"]
        case 1: return ["Extro"]
        case 2: return ["Dialog_02"]
        case 3: return ["Dialog_03"]
        case 7: return ["Dialog_07", "Dialog_09"]
        case 14: return ["Dialog_14"]
        case 15: return ["Dialog_15", "Dialog_16"]
        default: return []
        }
    }

    /// Whether a folder's pictures fill the screen (640 x 480) or sit in the framed window (`plate_7.bmp`, 518 x 306 at 65, 57). *Read* in `0x456fc0` (the start of a sequence): it clears the full-screen flag `[0x510dc0]` and sets
    /// it only on the two paths that take no id: the opening (`[0x510c58]` is 1 and `[0x510d48]` set: id 0) and the closing (`[0x510c58]` 0xff: id 1). **Every sequence a place starts by its id (2, 3, 7, 14, 15: the dialogues) is
    /// framed**, in either campaign (an earlier note said full screen in campaign 1; the user's screenshot of "Visit Urelis' Office" in campaign 1 shows the frame).
    public static func isFullScreen(folder: String) -> Bool { folder.hasPrefix("Seq_") || folder == "Extro" }

    /// The commands an animation event's text holds (the sequence player's handler `0x480300`): the text is cut into words at spaces, commas, tabs and line feeds (`strtok` with `" ,\t\n"`; a carriage return stays on its word),
    /// a word that begins with `Soundstart`, `Soundstop`, `Switch` or `Focus` takes the next word as its number and `Fade` the next two (the numbers are read with `atoi`: leading digits only, so `43..0` is 43). One event can hold
    /// several commands (`Switch 4` and `Focus 50.0` on two lines), done in order.
    public static func commands(in text: String) -> [(name: String, values: [Int])] {
        let delimiters = Set(" ,\t\n".unicodeScalars)
        let words = text.unicodeScalars.split(whereSeparator: { delimiters.contains($0) }).map { String(String.UnicodeScalarView($0)) }
        func number(_ word: String) -> Int {
            var digits = "", started = false
            for character in word {
                if !started, character == " " || character == "\r" || character == "\u{0B}" || character == "\u{0C}" { continue }
                if !started, character == "-" || character == "+" { digits.append(character); started = true; continue }
                started = true
                if character.isASCII, character.isNumber { digits.append(character) } else { break }
            }
            return Int(digits) ?? 0
        }
        var result: [(name: String, values: [Int])] = []
        var index = 0
        while index < words.count {
            let word = words[index]
            if let name = ["Soundstart", "Soundstop", "Switch", "Focus"].first(where: { word.hasPrefix($0) }) {
                result.append((name, index + 1 < words.count ? [number(words[index + 1])] : [0]))
                index += 2
            } else if word.hasPrefix("Fade") {
                result.append(("Fade", [index + 1 < words.count ? number(words[index + 1]) : 0, index + 2 < words.count ? number(words[index + 2]) : 0]))
                index += 3
            } else {
                index += 1
            }
        }
        return result
    }

    /// The focal distance in pixels on a 480-pixel-high picture for an event "Focus N" (the sequence player's event handler `0x480300`: a table for 24, 28, 35, 50, 85, 135 and 200, **765 for every other N**, which includes 43;
    /// the player scales it by the picture's height / 480, so the vertical field of view is `2·atan(240 / distance)` in a window of any height).
    public static func lensDistance(focus: Float) -> Float {
        switch Int(focus) {
        case 24: return 400
        case 28: return 500
        case 35: return 613
        case 50: return 877
        case 85: return 1477
        case 135: return 2350
        case 200: return 3500
        default: return 765
        }
    }
}

extension CutScene.Shot {
    /// The camera at `frame`: the eye is the `Cam1` node and it looks along that node's local y axis (checked against
    /// the `camera_target` node some shots carry, which lies on that axis). Only the heading is used, the picture
    /// stays upright. Positions go through the same skeleton-to-renderer mapping as the figures (16 vertex
    /// units to a skeleton unit).
    ///
    /// The lens comes from the animation's "Focus N" event (the last one at or before the frame), through the executable's own table (`CutScene.lensDistance`); before any, the shot's inherited lens or the player's start value.
    public func camera(at frame: Float, aspect: Float = 640.0 / 480.0) -> ShotCamera? {
        // "Switch N" events choose which camera node (Cam1, Cam2...) is the picture, from that frame on; Cam1 before any.
        var camera = 1
        var switched: Float = -.infinity
        for event in animation.events where event.frame <= frame && event.frame >= switched {
            if let number = CutScene.commands(in: event.name).last(where: { $0.name == "Switch" })?.values.first { camera = number; switched = event.frame }
        }
        guard let eyeIndex = model.nodeIndex(named: "Cam\(camera)") ?? model.nodeIndex(named: "Cam1") else { return nil }
        let node = model.globalTransforms(animation: animation, frame: frame)[eyeIndex]
        let toRenderer = CharacterModel.engineToRenderer * CharacterModel.skeletonToEngine
        let origin = toRenderer * SIMD4(node.columns.3.x * 16, node.columns.3.y * 16, node.columns.3.z * 16, 1)
        let heading = toRenderer * SIMD4(node.columns.1.x, node.columns.1.y, node.columns.1.z, 0)
        let eye = SIMD3(origin.x, origin.y, origin.z)
        let lens = self.lens(at: frame) ?? lensBefore ?? CutScene.startLens(aspect: aspect)
        let upward = toRenderer * SIMD4(node.columns.2.x, node.columns.2.y, node.columns.2.z, 0)
        let up = simd_length(SIMD3(upward.x, upward.y, upward.z)) > 0 ? simd_normalize(SIMD3(upward.x, upward.y, upward.z)) : SIMD3<Float>(0, 1, 0)
        return ShotCamera(eye: eye, target: eye + simd_normalize(SIMD3(heading.x, heading.y, heading.z)) * 1000, fieldOfView: 2 * atan(240 / lens), up: up)
    }

    /// The stage at `frame` as a render mesh: every part posed, the camera and helper nodes (which have no mesh) left out.
    public func mesh(objects: ObjectLibrary, frame: Float) -> RenderMesh {
        model.mesh(objects: objects, animation: animation, frame: frame, showsBanner: true)
    }
}

extension GameData {
    /// Loads a cut-scene folder such as "Seq_1", "Dialog_02" or "Extro". A shot is a `Model_*_<n>.cho` with the
    /// `Animation_*_<n>.cha` of the same number, in numeric order (a folder may count from 0). The executable names
    /// its files with `%d`, so where a number exists twice (`Model_D16_01` and `Model_D16_1`) the unpadded file is the
    /// one it opens, and a misspelt animation (`Animaton_3_6`) loses to the correctly spelt one. A folder with a
    /// single model (`Dialog_09`) shows it through each of its animations in turn.
    public func loadCutScene(_ name: String, lensBefore: Float? = nil) throws -> CutScene {
        let folder = "Video/\(name)"
        let files = try self.files(under: folder, extensions: ["cho", "cha"])
        func number(_ path: String) -> Int {
            let stem = String(path.split(separator: "/").last!.dropLast(4))
            return Int(stem.split(separator: "_").last ?? "") ?? 0
        }
        /// Files by number; on a clash the one named as the executable names it (right spelling, no leading zero).
        func table(_ paths: [String], spelling: String) -> [Int: String] {
            func rank(_ path: String) -> Int {
                let file = String(path.split(separator: "/").last!)
                let last = file.dropLast(4).split(separator: "_").last ?? ""
                return (file.hasPrefix(spelling) ? 0 : 1) + (last.count > 1 && last.hasPrefix("0") ? 2 : 0)
            }
            var result: [Int: String] = [:]
            for path in paths {
                let key = number(path)
                if let existing = result[key], rank(existing) <= rank(path) { continue }
                result[key] = path
            }
            return result
        }
        let models = table(files.filter { $0.lowercased().hasSuffix(".cho") }, spelling: "Model")
        let animations = table(files.filter { $0.lowercased().hasSuffix(".cha") }, spelling: "Animation")

        var shots: [CutScene.Shot] = []
        func add(model modelPath: String, animation animationPath: String, number: Int) throws {
            let model = try CharacterModel(data: data(for: modelPath))
            let animation = try CharacterAnimation(data: data(for: animationPath))
            var shot = CutScene.Shot(index: shots.count, model: model, animation: animation)
            shot.fileNumber = number
            shots.append(shot)
        }
        if models.count == 1, animations.count > 1, let only = models.values.first {
            for key in animations.keys.sorted() { try add(model: only, animation: animations[key]!, number: key) }
        } else {
            for key in models.keys.sorted() {
                guard let animationPath = animations[key] else { continue }
                try add(model: models[key]!, animation: animationPath, number: key)
            }
        }
        guard !shots.isEmpty else { throw CharacterError.unexpected("no shots in \(name)") }

        let objectFiles = try self.files(under: "\(folder)/\(folderName(under: folder, matching: "objects"))", extensions: ["din", "bin"])
        func pick(_ ext: String) throws -> Data {
            guard let path = objectFiles.first(where: { $0.lowercased().hasSuffix(".\(ext)") }) else { throw CharacterError.unexpected("no objects in \(name)") }
            return try data(for: path)
        }
        let objects = try ObjectLibrary(directory: pick("din"), payload: pick("bin"))

        let textureFolder = "\(folder)/\(folderName(under: folder, matching: "textures"))"
        let textureFiles = try self.files(under: textureFolder, extensions: ["dir", "lib"])
        guard let directory = textureFiles.first(where: { $0.lowercased().hasSuffix(".dir") }),
              let payload = textureFiles.first(where: { $0.lowercased().hasSuffix(".lib") })
        else { throw CharacterError.unexpected("no textures in \(name)") }
        let textures = try TextureLibrary(directory: String(decoding: data(for: directory), as: UTF8.self), payload: data(for: payload))
        var carried = lensBefore
        for index in shots.indices {
            shots[index].lensBefore = carried
            carried = shots[index].lens(at: .infinity) ?? carried
        }
        return CutScene(name: name, shots: shots, objects: objects, textures: textures)
    }

    /// The spelling a folder has on disk (`Objects` or `OBJECTS`): the data folder may sit on a case-sensitive volume.
    private func folderName(under parent: String, matching name: String) -> String {
        let url = root.appendingPathComponent(parent)
        let found = (try? FileManager.default.contentsOfDirectory(atPath: url.path))?.first { $0.lowercased() == name }
        return found ?? name
    }
}
