import Foundation
import IncubationKit
import Metal
import simd

/// A mesh uploaded to the GPU, with the bounds the camera needs to frame it.
struct GPUMesh {
    let vertices: MTLBuffer
    let indices: MTLBuffer
    let indexCount: Int
    let center: SIMD3<Float>
    let radius: Float
}

/// An orbit camera around a target, in the renderer's left-handed, y-up world (z is forward at yaw 0).
struct OrbitCamera {
    var yaw: Float = 0.6
    var pitch: Float = 0.7
    var distance: Float = 1000
    var target = SIMD3<Float>(repeating: 0)
    let fieldOfView: Float = 0.8

    /// Frames a mesh: target its centre and back off until its bounding sphere fits.
    static func framing(_ mesh: GPUMesh) -> OrbitCamera {
        var camera = OrbitCamera()
        camera.target = mesh.center
        camera.distance = mesh.radius / sin(camera.fieldOfView / 2) * 1.05
        return camera
    }

    var eye: SIMD3<Float> {
        target + distance * SIMD3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
    }

    func viewProjection(aspect: Float, sceneRadius: Float) -> float4x4 {
        let forward = simd_normalize(target - eye)
        let right = simd_normalize(simd_cross(SIMD3(0, 1, 0), forward))
        let up = simd_cross(forward, right)
        let position = eye
        let view = float4x4(columns: (
            SIMD4(right.x, up.x, forward.x, 0), SIMD4(right.y, up.y, forward.y, 0), SIMD4(right.z, up.z, forward.z, 0),
            SIMD4(-simd_dot(right, position), -simd_dot(up, position), -simd_dot(forward, position), 1)))

        let near = max(distance - sceneRadius * 1.5, sceneRadius * 0.01)
        let far = distance + sceneRadius * 1.5
        let f = 1 / tan(fieldOfView / 2)
        let projection = float4x4(columns: (
            SIMD4(f / aspect, 0, 0, 0), SIMD4(0, f, 0, 0),
            SIMD4(0, 0, far / (far - near), 1), SIMD4(0, 0, -near * far / (far - near), 0)))
        return projection * view
    }

    mutating func orbit(dx: Float, dy: Float) {
        yaw += dx * 0.01
        pitch = min(max(pitch + dy * 0.01, -1.5), 1.5)
    }

    mutating func zoom(by factor: Float) {
        distance = max(distance * factor, 10)
    }
}

/// Draws flat-shaded triangle meshes with a depth buffer.
@MainActor
final class SceneRenderer {
    static let depthFormat = MTLPixelFormat.depth32Float

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState

    init(device: MTLDevice, colorFormat: MTLPixelFormat) throws {
        guard let queue = device.makeCommandQueue() else { throw PaletteRenderer.Failure.setup("no command queue") }
        let library = try device.makeLibrary(source: Self.shaderSource, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "scene_vertex")
        descriptor.fragmentFunction = library.makeFunction(name: "scene_fragment")
        descriptor.colorAttachments[0].pixelFormat = colorFormat
        descriptor.depthAttachmentPixelFormat = Self.depthFormat

        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .less
        depth.isDepthWriteEnabled = true
        guard let depthState = device.makeDepthStencilState(descriptor: depth) else {
            throw PaletteRenderer.Failure.setup("no depth state")
        }
        self.device = device
        self.queue = queue
        self.pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        self.depthState = depthState
    }

    func upload(_ mesh: RenderMesh) throws -> GPUMesh {
        guard !mesh.vertices.isEmpty,
              let vertices = device.makeBuffer(bytes: mesh.vertices, length: MemoryLayout<MeshVertex>.stride * mesh.vertices.count),
              let indices = device.makeBuffer(bytes: mesh.indices, length: MemoryLayout<UInt32>.stride * mesh.indices.count)
        else { throw PaletteRenderer.Failure.setup("nothing to draw") }

        let low = mesh.boundsMin, high = mesh.boundsMax
        return GPUMesh(vertices: vertices, indices: indices, indexCount: mesh.indices.count,
                       center: (low + high) / 2, radius: max(simd_length(high - low) / 2, 1))
    }

    func makeDepthTexture(width: Int, height: Int) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.depthFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .private
        return device.makeTexture(descriptor: descriptor)
    }

    @discardableResult
    func draw(_ mesh: GPUMesh, camera: OrbitCamera, into color: MTLTexture, depth: MTLTexture, presenting drawable: MTLDrawable? = nil) -> MTLCommandBuffer? {
        guard let commandBuffer = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0.1, green: 0.12, blue: 0.16, alpha: 1)
        pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        var viewProjection = camera.viewProjection(aspect: Float(color.width) / Float(color.height), sceneRadius: mesh.radius)
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depthState)
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(mesh.vertices, offset: 0, index: 0)
        encoder.setVertexBytes(&viewProjection, length: MemoryLayout<float4x4>.size, index: 1)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.indexCount, indexType: .uint32, indexBuffer: mesh.indices, indexBufferOffset: 0)
        encoder.endEncoding()

        if let drawable { commandBuffer.present(drawable) }
        commandBuffer.commit()
        return commandBuffer
    }

    /// Renders off-screen and returns BGRA bytes, for `--snapshot`.
    func renderToBytes(_ mesh: GPUMesh, camera: OrbitCamera, width: Int, height: Int) throws -> [UInt8] {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: PaletteRenderer.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        guard let target = device.makeTexture(descriptor: descriptor), let depth = makeDepthTexture(width: width, height: height),
              let commandBuffer = draw(mesh, camera: camera, into: target, depth: depth)
        else { throw PaletteRenderer.Failure.setup("off-screen render failed") }

        commandBuffer.waitUntilCompleted()
        if let error = commandBuffer.error { throw PaletteRenderer.Failure.setup("\(error)") }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes {
            target.getBytes($0.baseAddress!, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        return bytes
    }

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct MeshVertex {
        float3 position;
        float3 normal;
        float3 color;
    };

    struct VertexOut {
        float4 position [[position]];
        float3 normal;
        float3 color;
    };

    vertex VertexOut scene_vertex(uint vertexID [[vertex_id]],
                                  const device MeshVertex* vertices [[buffer(0)]],
                                  constant float4x4& viewProjection [[buffer(1)]]) {
        MeshVertex v = vertices[vertexID];
        VertexOut out;
        out.position = viewProjection * float4(v.position, 1.0);
        out.normal = v.normal;
        out.color = v.color;
        return out;
    }

    // Flat colour with one directional light, lit from both sides because polygon winding is not known.
    fragment float4 scene_fragment(VertexOut in [[stage_in]]) {
        float3 light = normalize(float3(-0.4, 0.8, -0.5));
        float shade = 0.4 + 0.6 * abs(dot(normalize(in.normal), light));
        return float4(saturate(in.color * 1.7) * shade, 1.0);
    }
    """
}

/// Builds the render mesh of a `.3DW` scene from the object library of its world.
enum SceneLoader {
    struct Result {
        let mesh: RenderMesh
        let objects: Int
        let polygons: Int
        let skipped: [String]
    }

    /// "WorldSet/World_D00/Worlds/LEVEL04C.3DW" -> "D00"
    static func worldSet(ofScenePath path: String) -> String? {
        path.split(separator: "/").first { $0.lowercased().hasPrefix("world_") }.map { String($0.dropFirst("world_".count)) }
    }

    static func load(_ scenePath: String, from data: GameData) throws -> Result {
        let scene = try data.loadScene(scenePath)
        guard let world = worldSet(ofScenePath: scenePath) else { throw GameDataError.fileNotFound(scenePath) }
        let library = try data.loadObjectLibrary(worldSet: world)

        var mesh = RenderMesh()
        var objects = 0, polygons = 0
        var skipped: [String] = []
        for instance in scene.instances {
            guard let prototype = try? library.prototype(named: instance.prototype), !prototype.polygons.isEmpty else {
                skipped.append(instance.prototype)
                continue
            }
            mesh.append(prototype, at: instance.vertexSpaceOffset)
            objects += 1
            polygons += prototype.polygons.count
        }
        return Result(mesh: mesh, objects: objects, polygons: polygons, skipped: skipped)
    }
}

extension SceneLoader {
    /// The schematic 3D battlefield of a mission map (`Missions/_C_117.lev`).
    static func battlefield(_ mapPath: String, from data: GameData) throws -> (mesh: RenderMesh, statistics: Battlefield.Statistics, map: LevelMap) {
        let map = try data.loadLevelMap(mapPath)
        let rules = try data.loadRules()
        let objects = try? data.loadObjectLibrary(worldSet: map.worldSet)
        let catalogue = try? data.loadCatalogue(worldSet: map.worldSet)
        let built = Battlefield.mesh(map: map, rules: rules, objects: objects, catalogue: catalogue)
        return (built.mesh, built.statistics, map)
    }
}
