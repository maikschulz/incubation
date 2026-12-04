import Foundation
import IncubationKit
import Metal

/// Plays a cut-scene: shot after shot, each posed from its animation, seen through the shot's own camera.
@MainActor
final class SequencePlayer {
    let scene: CutScene
    private let renderer: SceneRenderer
    private var textureArrays: [Int: MTLTexture?] = [:]

    init(scene: CutScene, renderer: SceneRenderer) {
        self.scene = scene
        self.renderer = renderer
    }

    /// Seconds the whole scene lasts.
    var duration: Double { Double(scene.totalFrames / CutScene.framesPerSecond) }

    /// The shot playing at `time` seconds and the animation frame inside it; nil past the end.
    func position(at time: Double) -> (shot: CutScene.Shot, frame: Float)? {
        var remaining = Float(time) * CutScene.framesPerSecond
        for shot in scene.shots {
            if remaining < shot.duration { return (shot, remaining) }
            remaining -= shot.duration
        }
        return nil
    }

    /// The picture at `time` as BGRA bytes, width × height.
    func render(at time: Double, width: Int, height: Int) -> [UInt8]? {
        guard let (shot, frame) = position(at: time) else { return nil }
        return render(shot: shot, frame: frame, width: width, height: height)
    }

    func render(shot: CutScene.Shot, frame: Float, width: Int, height: Int) -> [UInt8]? {
        // The renderer is shared with the battle and the menus, which draw both sides of every polygon.
        renderer.cullsBackFaces = true
        defer { renderer.cullsBackFaces = false }
        let mesh = shot.mesh(objects: scene.objects, frame: frame)
        if ProcessInfo.processInfo.environment["INCUBATION_SEQINFO"] != nil {
            let names = shot.model.nodes.map(\.name).joined(separator: ",")
            FileHandle.standardError.write(Data("shot \(shot.index + 1) (\(Int(shot.duration)) frames): \(shot.model.parts.count) parts (\(shot.model.parts.filter { !$0.mesh.isEmpty }.count) meshes), \(mesh.vertices.count) vertices, camera \(String(describing: shot.camera(at: frame)))\nnodes: \(names)\nmeshes: \(shot.model.parts.map(\.mesh).joined(separator: ","))\n".utf8))
        }
        guard !mesh.vertices.isEmpty, let camera = shot.camera(at: frame) else { return nil }
        let textures = textureArray(for: shot, mesh: mesh)
        guard let gpu = try? renderer.upload(mesh, sharing: textures) else { return nil }
        var view = OrbitCamera(shot: camera)
        view.fitClipping(center: gpu.center, radius: gpu.radius)
        return try? renderer.renderToBytes(gpu, camera: view, width: width, height: height)
    }

    /// The shot's pictures, decoded once: only the ones its polygons use, the rest mid grey so indices still line up.
    private func textureArray(for shot: CutScene.Shot, mesh: RenderMesh) -> MTLTexture? {
        if let cached = textureArrays[shot.index] { return cached }
        let used = Set(mesh.vertices.map(\.texture).filter { $0 >= 0 }.map(Int.init))
        let grey = DecodedTexture(width: 256, height: 256, pixels: [UInt16](repeating: 0x8410, count: 256 * 256))
        let pictures = (0..<scene.textures.entries.count).map { index in
            used.contains(index) ? ((try? scene.textures.texture(at: index)) ?? grey) : grey
        }
        let array = renderer.makeTextures(pictures)
        textureArrays[shot.index] = array
        return array
    }
}
