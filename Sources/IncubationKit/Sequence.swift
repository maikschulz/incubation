import Foundation
import simd

/// A cut-scene, `Video/<name>/`: a list of shots, each a character model (`Model_<n>_<k>.cho`, here a whole stage
/// of actors, props and a camera) with its keyframe animation (`Animation_<n>_<k>.cha`). All shots share the
/// folder's own `Objects` (meshes) and `Textures` (pictures); the camera is the model's `Cam1` node looking
/// at `camera_target`.
public struct CutScene: Sendable {
    public struct Shot: Sendable {
        public let index: Int
        public let model: CharacterModel
        public let animation: CharacterAnimation
        /// Length in animation frames (the last key of any track).
        public var duration: Float { animation.duration }
    }

    public let name: String
    public let shots: [Shot]
    public let objects: ObjectLibrary
    public let textures: TextureLibrary

    /// Animation frames per second. The executable pairs every cut-scene with a CD track (`9,30` for `Seq_1`, ... `0x4cb770`-`0x4cbfb8`) and the tracks run 3 to 7 seconds longer than the animations only at 30
    /// frames a second (at 25 they would be 8 to 18 seconds shorter), so 30 it is (*inferred, no constant was found*).
    public static let framesPerSecond: Float = 30

    public var totalFrames: Float { shots.reduce(0) { $0 + $1.duration } }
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

extension CutScene.Shot {
    /// The camera at `frame`: the eye is the `Cam1` node and it looks along that node's local y axis (checked against
    /// the `camera_target` node some shots carry, which lies on that axis). Only the heading is used, the picture
    /// stays upright. Positions go through the same skeleton-to-renderer mapping as the figures (16 vertex
    /// units to a skeleton unit).
    ///
    /// The lens comes from the animation's "Focus N" event (the last one at or before the frame): N is a focal
    /// length in millimetres on a 35 mm frame, so the vertical field of view is 2·atan(12 / N) for the 36×24 gate.
    public func camera(at frame: Float) -> ShotCamera? {
        // "Switch N" events choose which camera node (Cam1, Cam2...) is the picture, from that frame on; Cam1 before any.
        var camera = 1
        var switched: Float = -.infinity
        for event in animation.events where event.name.contains("Switch") && event.frame <= frame && event.frame >= switched {
            if let line = event.name.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("Switch") }),
               let number = Int(line.dropFirst("Switch".count).trimmingCharacters(in: .whitespaces)) { camera = number; switched = event.frame }
        }
        guard let eyeIndex = model.nodeIndex(named: "Cam\(camera)") ?? model.nodeIndex(named: "Cam1") else { return nil }
        let node = model.globalTransforms(animation: animation, frame: frame)[eyeIndex]
        let toRenderer = CharacterModel.engineToRenderer * CharacterModel.skeletonToEngine
        let origin = toRenderer * SIMD4(node.columns.3.x * 16, node.columns.3.y * 16, node.columns.3.z * 16, 1)
        let heading = toRenderer * SIMD4(node.columns.1.x, node.columns.1.y, node.columns.1.z, 0)
        let eye = SIMD3(origin.x, origin.y, origin.z)
        var focus: Float = 35
        var latest: Float = -.infinity
        for event in animation.events where event.name.hasPrefix("Focus") && event.frame <= frame && event.frame > latest {
            if let value = Float(event.name.dropFirst("Focus".count).trimmingCharacters(in: .whitespaces)), value > 0 {
                focus = value
                latest = event.frame
            }
        }
        let upward = toRenderer * SIMD4(node.columns.2.x, node.columns.2.y, node.columns.2.z, 0)
        let up = simd_length(SIMD3(upward.x, upward.y, upward.z)) > 0 ? simd_normalize(SIMD3(upward.x, upward.y, upward.z)) : SIMD3<Float>(0, 1, 0)
        return ShotCamera(eye: eye, target: eye + simd_normalize(SIMD3(heading.x, heading.y, heading.z)) * 1000, fieldOfView: 2 * atan(12 / focus), up: up)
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
    public func loadCutScene(_ name: String) throws -> CutScene {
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
        func add(model modelPath: String, animation animationPath: String) throws {
            let model = try CharacterModel(data: data(for: modelPath))
            let animation = try CharacterAnimation(data: data(for: animationPath))
            shots.append(CutScene.Shot(index: shots.count, model: model, animation: animation))
        }
        if models.count == 1, animations.count > 1, let only = models.values.first {
            for key in animations.keys.sorted() { try add(model: only, animation: animations[key]!) }
        } else {
            for key in models.keys.sorted() {
                guard let animationPath = animations[key] else { continue }
                try add(model: models[key]!, animation: animationPath)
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
        return CutScene(name: name, shots: shots, objects: objects, textures: textures)
    }

    /// The spelling a folder has on disk (`Objects` or `OBJECTS`): the data folder may sit on a case-sensitive volume.
    private func folderName(under parent: String, matching name: String) -> String {
        let url = root.appendingPathComponent(parent)
        let found = (try? FileManager.default.contentsOfDirectory(atPath: url.path))?.first { $0.lowercased() == name }
        return found ?? name
    }
}
