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
    /// The world's pictures as one array texture (slice = index in `texture.dir`), if any were loaded.
    let textures: MTLTexture?
    /// Whether the faces seen from behind are left out. The level's own scenery is drawn so (the engine draws one-sided polygons): a camera behind or inside a wall otherwise sees its back as a flat grey sheet over half the picture.
    var culls = false
    /// Where the triangles of the added (type 28) polygons begin in the index buffer: they come last, and are drawn after everything else without writing depth (the engine's `flush_transparent`, `ENG3DFX` ordinal 46, draws its transparent list after the opaque ones).
    var additiveStart: Int?
    /// Where the triangles of the subtracted (type 32, mode 8) polygons begin: after the added ones, drawn last (the engine's class 3 pass: the picture inverted, multiplied into the frame buffer, no depth written).
    var subtractiveStart: Int?
}

/// An orbit camera around a target, in the renderer's left-handed, y-up world (z is forward at yaw 0).
struct OrbitCamera {
    var yaw: Float = 0.6
    var pitch: Float = 0.7
    var distance: Float = 1000
    var target = SIMD3<Float>(repeating: 0)
    var fieldOfView: Float = 0.8
    /// A camera placed by hand (a cut-scene's), overriding the orbit: where it stands and what it looks at.
    var fixed: (eye: SIMD3<Float>, target: SIMD3<Float>)?
    /// The up direction of a fixed camera (a cut-scene camera can be rolled).
    var fixedUp: SIMD3<Float>?
    /// Clipping distances for a fixed camera, fitted to the scene it sees (see `fitClipping`).
    var clip: (near: Float, far: Float)?

    /// A cut-scene shot's camera.
    init(shot: ShotCamera) {
        fixed = (shot.eye, shot.target)
        fixedUp = shot.up
        fieldOfView = shot.fieldOfView
        target = shot.target
        distance = max(simd_length(shot.target - shot.eye), 1)
    }

    init() {}

    /// Puts the far plane just beyond the scene's far side and the near plane a ten-thousandth of that away.
    mutating func fitClipping(center: SIMD3<Float>, radius: Float) {
        let far = simd_length(center - eye) + radius * 1.05
        clip = (max(far / 20000, 0.5), far)
    }

    /// Frames a mesh: target its centre and back off until its bounding sphere fits.
    static func framing(_ mesh: GPUMesh) -> OrbitCamera {
        var camera = OrbitCamera()
        camera.target = mesh.center
        camera.distance = mesh.radius / sin(camera.fieldOfView / 2) * 1.05
        return camera
    }

    /// Frames the grid of a battlefield, however far its scene reaches beyond it (a stray triangle of sky would otherwise
    /// shrink the map to a speck).
    static func framing(gridWidth: Int, gridHeight: Int) -> OrbitCamera {
        var camera = OrbitCamera()
        let size = Battlefield.cellSize
        camera.target = SIMD3(Float(gridWidth - 1) * size / 2, 0, Float(gridHeight - 1) * size / 2)
        let radius = (Float(gridWidth * gridWidth + gridHeight * gridHeight)).squareRoot() * size / 2
        camera.distance = radius / sin(camera.fieldOfView / 2) * 1.05
        return camera
    }

    var eye: SIMD3<Float> {
        if let fixed { return fixed.eye }
        return target + distance * SIMD3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
    }

    func viewProjection(aspect: Float, sceneRadius: Float) -> float4x4 {
        // A placed camera looks at its own point (the orbit's `target` is only where the orbit would aim): the box-opening view, the flight and the cinematic cameras all place the eye and the point looked at.
        let forward = simd_normalize((fixed?.target ?? target) - eye)
        let reference = fixed != nil ? (fixedUp ?? SIMD3(0, 1, 0)) : SIMD3<Float>(0, 1, 0)
        let right = simd_normalize(simd_cross(abs(simd_dot(reference, forward)) > 0.999 ? SIMD3(0, 0, 1) : reference, forward))
        let up = simd_cross(forward, right)
        let position = eye
        let view = float4x4(columns: (
            SIMD4(right.x, up.x, forward.x, 0), SIMD4(right.y, up.y, forward.y, 0), SIMD4(right.z, up.z, forward.z, 0),
            SIMD4(-simd_dot(right, position), -simd_dot(up, position), -simd_dot(forward, position), 1)))

        // The engine's front clip is 256 (`Eng3d.dll` `[0x414fe8]`) and its back clip the largest integer (`0x7fffffff`, set by the exe, `0x402f6b`); a near plane of 1% of the scene's radius cut away everything near the eye
        // as soon as a huge backdrop (`L096EE00`, 2.3 million wide) was in the scene, so the camera saw black.
        let near = clip?.near ?? min(max(distance - sceneRadius * 1.5, sceneRadius * 0.01), 256)
        let far = ProcessInfo.processInfo.environment["INCUBATION_FAR"].flatMap { Float($0) } ?? clip?.far ?? distance + sceneRadius * 1.5
        let f = 1 / tan(fieldOfView / 2)
        let projection = float4x4(columns: (
            SIMD4(f / aspect, 0, 0, 0), SIMD4(0, f, 0, 0),
            SIMD4(0, 0, far / (far - near), 1), SIMD4(0, 0, -near * far / (far - near), 0)))
        return projection * view
    }

    /// How far in front of the eye (along the view direction) a world point lies.
    func viewDepth(of point: SIMD3<Float>) -> Float {
        simd_dot(point - eye, simd_normalize((fixed?.target ?? target) - eye))
    }

    /// Where a world point lands in a viewport of `width` x `height` pixels (nil behind the camera).
    func screenPoint(of point: SIMD3<Float>, width: Int, height: Int, sceneRadius: Float) -> SIMD2<Float>? {
        let clip = viewProjection(aspect: Float(width) / Float(height), sceneRadius: sceneRadius) * SIMD4(point.x, point.y, point.z, 1)
        guard clip.w > 0 else { return nil }
        return SIMD2((clip.x / clip.w * 0.5 + 0.5) * Float(width), (1 - (clip.y / clip.w * 0.5 + 0.5)) * Float(height))
    }

    /// Where a world point lands in a viewport and how many pixels a length of `size` world units covers there (nil behind the camera).
    func screenPoint(of point: SIMD3<Float>, size: Float, width: Int, height: Int, sceneRadius: Float) -> (point: SIMD2<Float>, pixels: Float)? {
        let clip = viewProjection(aspect: Float(width) / Float(height), sceneRadius: sceneRadius) * SIMD4(point.x, point.y, point.z, 1)
        guard clip.w > 0 else { return nil }
        let f = 1 / tan(fieldOfView / 2)
        return (SIMD2((clip.x / clip.w * 0.5 + 0.5) * Float(width), (1 - (clip.y / clip.w * 0.5 + 0.5)) * Float(height)), size * f * Float(height) / 2 / clip.w)
    }

    /// The world-space point where the ray through a normalised screen position (-1...1, y up) meets the
    /// horizontal plane at `height`, nil when it points away from it.
    func groundPoint(ndc: SIMD2<Float>, aspect: Float, sceneRadius: Float, height: Float = 0) -> SIMD3<Float>? {
        let (origin, direction) = ray(ndc: ndc, aspect: aspect, sceneRadius: sceneRadius)
        guard abs(direction.y) > 1e-6 else { return nil }
        let t = (height - origin.y) / direction.y
        return t > 0 ? origin + direction * t : nil
    }

    /// The ray through a normalised screen position (-1...1, y up): where it starts (the near plane) and which way it goes
    /// (towards the far plane, not normalised).
    func ray(ndc: SIMD2<Float>, aspect: Float, sceneRadius: Float) -> (origin: SIMD3<Float>, direction: SIMD3<Float>) {
        let inverse = viewProjection(aspect: aspect, sceneRadius: sceneRadius).inverse
        func unproject(_ z: Float) -> SIMD3<Float> {
            let p = inverse * SIMD4(ndc.x, ndc.y, z, 1)
            return SIMD3(p.x, p.y, p.z) / p.w
        }
        let near = unproject(0), far = unproject(1)
        return (near, far - near)
    }

    mutating func orbit(dx: Float, dy: Float) {
        yaw += dx * 0.01
        pitch = min(max(pitch + dy * 0.01, -1.5), 1.5)
    }

    mutating func zoom(by factor: Float) {
        distance = max(distance * factor, 10)
    }
}

/// The depth buffer of a rendered picture, for what the engine draws after the solid polygons with the depth test on (the sprite blobs).
struct SceneDepth {
    let values: [Float]
    let width: Int
    let viewProjection: float4x4
    let eye: SIMD3<Float>
    let forward: SIMD3<Float>

    /// The buffer's value at `viewDepth` in front of the eye.
    func value(atViewDepth viewDepth: Float) -> Float {
        let point = eye + forward * viewDepth
        let clip = viewProjection * SIMD4(point.x, point.y, point.z, 1)
        return viewDepth > 0 && clip.w > 0 ? clip.z / clip.w : 0
    }

    /// Whether what was drawn at pixel (x, y) is nearer than the buffer value `value`.
    func hides(_ value: Float, x: Int, y: Int) -> Bool {
        let index = y * width + x
        return x >= 0 && y >= 0 && x < width && index < values.count && values[index] < value
    }
}

/// Draws flat-shaded triangle meshes with a depth buffer.
@MainActor
final class SceneRenderer {
    static let depthFormat = MTLPixelFormat.depth32Float
    /// Samples a pixel's edges are smoothed with: the polygons' edges were jagged in every 3D view (the battle's figures most, being small and moving).
    static let samples = 4
    private var multisampled: (color: MTLTexture, depth: MTLTexture)?

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    /// The pass of the type-32 polygons: `grAlphaBlendFunction(ZERO, PREFOG_COLOR, ONE, ZERO)` with the colour combine inverted (`ENG3DFX.DLL` `0x402970`): what is behind is multiplied by the inverted picture, so a light texel darkens it.
    private let subtractPipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let additiveDepthState: MTLDepthStencilState
    private let sampler: MTLSamplerState
    private let clampedSampler: MTLSamplerState
    /// Bound when a mesh has no textures, so the shader always has something to sample.
    private let emptyTextures: MTLTexture

    init(device: MTLDevice, colorFormat: MTLPixelFormat) throws {
        guard let queue = device.makeCommandQueue() else { throw PaletteRenderer.Failure.setup("no command queue") }
        let library = try device.makeLibrary(source: Self.shaderSource, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "scene_vertex")
        descriptor.fragmentFunction = library.makeFunction(name: "scene_fragment")
        descriptor.colorAttachments[0].pixelFormat = colorFormat
        descriptor.depthAttachmentPixelFormat = Self.depthFormat
        descriptor.rasterSampleCount = Self.samples
        // Blending is on for the pictures whose black is see-through (the hidden alien's marker, `clampsEdges` 2): their fragments carry an alpha; every other one is opaque.
        descriptor.colorAttachments[0].isBlendingEnabled = true
        descriptor.colorAttachments[0].rgbBlendOperation = .add
        descriptor.colorAttachments[0].alphaBlendOperation = .add
        // The fragments are premultiplied (colour times alpha): an opaque one replaces what is behind it, a see-through one is mixed in, and an additive one (mode 6, alpha 0: `alpha_plus`, the engine's
        // `grAlphaBlendFunction(ONE, ONE, ONE, ZERO)` for the polygons of type 28) is added to it. The picture's own alpha is left as cleared.
        descriptor.colorAttachments[0].sourceRGBBlendFactor = .one
        descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = .zero
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = .one

        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .less
        depth.isDepthWriteEnabled = true
        guard let depthState = device.makeDepthStencilState(descriptor: depth) else {
            throw PaletteRenderer.Failure.setup("no depth state")
        }
        // Added polygons are tested against what is drawn but leave no depth behind: they would otherwise hide each other and the floor under them in patches where their depths nearly agree (coplanar glow quads).
        let additive = MTLDepthStencilDescriptor()
        additive.depthCompareFunction = .less
        additive.isDepthWriteEnabled = false
        guard let additiveDepthState = device.makeDepthStencilState(descriptor: additive) else {
            throw PaletteRenderer.Failure.setup("no depth state")
        }
        self.additiveDepthState = additiveDepthState
        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.mipFilter = .linear
        samplerDescriptor.maxAnisotropy = 4
        samplerDescriptor.sAddressMode = .repeat
        samplerDescriptor.tAddressMode = .repeat
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor),
              let empty = Self.makeTextureArray(device: device, queue: queue, slices: [])
        else { throw PaletteRenderer.Failure.setup("no sampler") }
        self.sampler = sampler
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        guard let clamped = device.makeSamplerState(descriptor: samplerDescriptor) else { throw PaletteRenderer.Failure.setup("no clamped sampler") }
        clampedSampler = clamped
        self.emptyTextures = empty
        self.device = device
        self.queue = queue
        self.pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        descriptor.colorAttachments[0].sourceRGBBlendFactor = .zero
        descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceColor
        self.subtractPipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        self.depthState = depthState
    }

    /// Builds a mip-mapped RGBA array texture from decoded pictures (all must be the size of the first).
    /// With no pictures it is a one-slice placeholder.
    nonisolated static func makeTextureArray(device: MTLDevice, queue: MTLCommandQueue, slices: [DecodedTexture]) -> MTLTexture? {
        let size = slices.first.map { ($0.width, $0.height) } ?? (1, 1)
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DArray
        descriptor.pixelFormat = .rgba8Unorm
        descriptor.width = size.0
        descriptor.height = size.1
        descriptor.arrayLength = max(slices.count, 1)
        descriptor.mipmapLevelCount = Int(log2(Double(max(size.0, size.1)))) + 1
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        let region = MTLRegionMake2D(0, 0, size.0, size.1)
        if slices.isEmpty {
            texture.replace(region: region, mipmapLevel: 0, slice: 0, withBytes: [UInt8](repeating: 128, count: 4), bytesPerRow: 4, bytesPerImage: 4)
        }
        for (index, slice) in slices.enumerated() where (slice.width, slice.height) == size {
            let bytes = slice.rgba8()
            texture.replace(region: region, mipmapLevel: 0, slice: index, withBytes: bytes, bytesPerRow: size.0 * 4, bytesPerImage: bytes.count)
        }
        if descriptor.mipmapLevelCount > 1, let commandBuffer = queue.makeCommandBuffer(), let blit = commandBuffer.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            commandBuffer.commit()
            commandBuffer.waitUntilCompleted()
        }
        return texture
    }

    func makeTextures(_ pictures: [DecodedTexture]) -> MTLTexture? {
        Self.makeTextureArray(device: device, queue: queue, slices: pictures)
    }

    /// Uploads a mesh that uses the textures of one already uploaded (the frames of an animation).
    func upload(_ mesh: RenderMesh, sharing textures: MTLTexture?) throws -> GPUMesh {
        let uploaded = try upload(mesh)
        return GPUMesh(vertices: uploaded.vertices, indices: uploaded.indices, indexCount: uploaded.indexCount,
                       center: uploaded.center, radius: uploaded.radius, textures: textures, additiveStart: uploaded.additiveStart, subtractiveStart: uploaded.subtractiveStart)
    }

    func upload(_ mesh: RenderMesh, textures: [DecodedTexture] = []) throws -> GPUMesh {
        guard !mesh.vertices.isEmpty,
              let vertices = device.makeBuffer(bytes: mesh.vertices, length: MemoryLayout<MeshVertex>.stride * mesh.vertices.count),
              case let ordered = Self.additiveLast(mesh),
              let indices = device.makeBuffer(bytes: ordered.indices, length: MemoryLayout<UInt32>.stride * ordered.indices.count)
        else { throw PaletteRenderer.Failure.setup("nothing to draw") }

        let low = mesh.boundsMin, high = mesh.boundsMax
        return GPUMesh(vertices: vertices, indices: indices, indexCount: mesh.indices.count,
                       center: (low + high) / 2, radius: max(simd_length(high - low) / 2, 1),
                       textures: textures.isEmpty ? nil : Self.makeTextureArray(device: device, queue: queue, slices: textures), additiveStart: ordered.added, subtractiveStart: ordered.subtracted)
    }

    /// The triangles with the added polygons (mode 6) and then the subtracted ones (mode 8) moved to the end; `added` and `subtracted` are where they begin, nil when there are none.
    private static func additiveLast(_ mesh: RenderMesh) -> (indices: [UInt32], added: Int?, subtracted: Int?) {
        var solid: [UInt32] = [], added: [UInt32] = [], subtracted: [UInt32] = []
        for triangle in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
            let corners = mesh.indices[triangle..<triangle + 3]
            switch mesh.vertices[Int(corners[corners.startIndex])].clampsEdges {
            case 6, 9: added += corners
            case 8: subtracted += corners
            default: solid += corners
            }
        }
        if added.isEmpty && subtracted.isEmpty { return (mesh.indices, nil, nil) }
        return (solid + added + subtracted, added.isEmpty ? nil : solid.count, subtracted.isEmpty ? nil : solid.count + added.count)
    }

    func makeDepthTexture(width: Int, height: Int) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.depthFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .private
        return device.makeTexture(descriptor: descriptor)
    }

    /// The multisampled colour and depth pictures the scene is drawn in before it is resolved into the target (kept while the size stays).
    private func multisampledTargets(like target: MTLTexture) -> (color: MTLTexture, depth: MTLTexture)? {
        if let held = multisampled, held.color.width == target.width, held.color.height == target.height, held.color.pixelFormat == target.pixelFormat { return held }
        func make(_ format: MTLPixelFormat) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor()
            descriptor.textureType = .type2DMultisample
            descriptor.pixelFormat = format
            descriptor.width = target.width
            descriptor.height = target.height
            descriptor.sampleCount = Self.samples
            descriptor.usage = .renderTarget
            descriptor.storageMode = .private
            return device.makeTexture(descriptor: descriptor)
        }
        guard let color = make(target.pixelFormat), let depth = make(Self.depthFormat) else { return nil }
        multisampled = (color, depth)
        return multisampled
    }

    @discardableResult
    func draw(_ mesh: GPUMesh, camera: OrbitCamera, into color: MTLTexture, depth: MTLTexture, presenting drawable: MTLDrawable? = nil) -> MTLCommandBuffer? {
        draw([mesh], camera: camera, into: color, depth: depth, presenting: drawable)
    }

    /// What lies behind the scene: black. The engine's buffer clears (`ENG3DFX.DLL` `0x402000`, `0x402668` through `_E3DCARD_reset_screen`) use the colour 0, and its fog is black (`0x462030`); the earlier dark blue was an invention.
    static let background = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

    /// Draws several meshes in one pass; the first sets the clipping range (it is the scene, the rest sit in it).
    @discardableResult
    func draw(_ meshes: [GPUMesh], camera: OrbitCamera, into color: MTLTexture, depth: MTLTexture, presenting drawable: MTLDrawable? = nil, firstDrawn: Int = 0, clear: MTLClearColor = SceneRenderer.background, keepingDepth: Bool = false) -> MTLCommandBuffer? {
        guard let mesh = meshes.first, let commandBuffer = queue.makeCommandBuffer() else { return nil }
        guard let smooth = multisampledTargets(like: color) else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = smooth.color
        pass.colorAttachments[0].resolveTexture = color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = smooth.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        if keepingDepth {
            pass.depthAttachment.resolveTexture = depth
            pass.depthAttachment.storeAction = .multisampleResolve
        }

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        var viewProjection = camera.viewProjection(aspect: Float(color.width) / Float(color.height), sceneRadius: mesh.radius)
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depthState)
        // Polygons are wound clockwise seen from the front; a vertex in mode 4, 5 or 9 (a figure or a cut-scene's set piece) is only drawn from there, see the fragment function.
        encoder.setCullMode(.none)
        encoder.setFrontFacing(.clockwise)
        encoder.setVertexBytes(&viewProjection, length: MemoryLayout<float4x4>.size, index: 1)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.setFragmentSamplerState(clampedSampler, index: 1)
        // `firstDrawn` skips the leading meshes: they only give the clipping range (the figures' mask is rendered without the scene).
        // The solid triangles of every mesh first, then the added ones (no depth written).
        for step in 0..<3 {
            encoder.setRenderPipelineState(step == 2 ? subtractPipeline : pipeline)
            encoder.setDepthStencilState(step == 0 ? depthState : additiveDepthState)
            for part in meshes.dropFirst(firstDrawn) {
                let addedStart = part.additiveStart ?? part.subtractiveStart ?? part.indexCount
                let subtractedStart = part.subtractiveStart ?? part.indexCount
                let (first, end) = step == 0 ? (0, addedStart) : step == 1 ? (part.additiveStart ?? part.indexCount, subtractedStart) : (subtractedStart, part.indexCount)
                let count = end - first
                guard count > 0 else { continue }
                encoder.setCullMode(part.culls ? .back : .none)
                encoder.setVertexBuffer(part.vertices, offset: 0, index: 0)
                encoder.setFragmentTexture(part.textures ?? emptyTextures, index: 0)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: count, indexType: .uint32, indexBuffer: part.indices, indexBufferOffset: first * MemoryLayout<UInt32>.stride)
            }
        }
        encoder.endEncoding()

        if let drawable { commandBuffer.present(drawable) }
        commandBuffer.commit()
        return commandBuffer
    }

    /// Renders off-screen and returns BGRA bytes, for `--snapshot`.
    func renderToBytes(_ mesh: GPUMesh, camera: OrbitCamera, width: Int, height: Int) throws -> [UInt8] {
        try renderToBytes([mesh], camera: camera, width: width, height: height)
    }

    func renderToBytes(_ meshes: [GPUMesh], camera: OrbitCamera, width: Int, height: Int, firstDrawn: Int = 0, clear: MTLClearColor = SceneRenderer.background) throws -> [UInt8] {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: PaletteRenderer.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        guard let target = device.makeTexture(descriptor: descriptor), let depth = makeDepthTexture(width: width, height: height),
              let commandBuffer = draw(meshes, camera: camera, into: target, depth: depth, firstDrawn: firstDrawn, clear: clear)
        else { throw PaletteRenderer.Failure.setup("off-screen render failed") }

        commandBuffer.waitUntilCompleted()
        if let error = commandBuffer.error { throw PaletteRenderer.Failure.setup("\(error)") }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes {
            target.getBytes($0.baseAddress!, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        return bytes
    }

    /// `renderToBytes` with the picture's depth buffer.
    func renderWithDepth(_ meshes: [GPUMesh], camera: OrbitCamera, width: Int, height: Int) throws -> (bytes: [UInt8], depth: SceneDepth) {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: PaletteRenderer.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let length = width * height * MemoryLayout<Float>.stride
        guard let mesh = meshes.first, let target = device.makeTexture(descriptor: descriptor), let depth = makeDepthTexture(width: width, height: height),
              let buffer = device.makeBuffer(length: length, options: .storageModeShared),
              draw(meshes, camera: camera, into: target, depth: depth, keepingDepth: true) != nil,
              let commandBuffer = queue.makeCommandBuffer(), let blit = commandBuffer.makeBlitCommandEncoder()
        else { throw PaletteRenderer.Failure.setup("off-screen render failed") }
        blit.copy(from: depth, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: width, height: height, depth: 1),
                  to: buffer, destinationOffset: 0, destinationBytesPerRow: width * MemoryLayout<Float>.stride, destinationBytesPerImage: length)
        blit.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        if let error = commandBuffer.error { throw PaletteRenderer.Failure.setup("\(error)") }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes {
            target.getBytes($0.baseAddress!, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        let values = Array(UnsafeBufferPointer(start: buffer.contents().assumingMemoryBound(to: Float.self), count: width * height))
        let eye = camera.eye
        return (bytes, SceneDepth(values: values, width: width, viewProjection: camera.viewProjection(aspect: Float(width) / Float(height), sceneRadius: mesh.radius),
                                  eye: eye, forward: simd_normalize((camera.fixed?.target ?? camera.target) - eye)))
    }

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct MeshVertex {
        float3 position;
        float3 normal;
        float3 color;
        float2 uv;
        int texture;
        int clampEdges;
    };

    struct VertexOut {
        float4 position [[position]];
        float3 color;
        // Centroid: a pixel an edge only partly covers samples the picture inside the polygon, as the Glide driver (no multisampling) does; at the pixel's centre the coordinate runs past the edge and wraps to the picture's far side, which drew a one-pixel line where two polygons meet.
        float2 uv [[centroid_perspective]];
        int texture [[flat]];
        int clampEdges [[flat]];
    };

    vertex VertexOut scene_vertex(uint vertexID [[vertex_id]],
                                  const device MeshVertex* vertices [[buffer(0)]],
                                  constant float4x4& viewProjection [[buffer(1)]]) {
        MeshVertex v = vertices[vertexID];
        VertexOut out;
        out.position = viewProjection * float4(v.position, 1.0);
        out.color = v.color;
        out.uv = v.uv;
        out.texture = v.texture;
        out.clampEdges = v.clampEdges;
        return out;
    }

    // A texture sample or the flat colour, with no light: the Glide driver combines the texture alone, or a flat polygon's constant colour (`ENG3DFX.DLL` `0x4028a8`...`0x4029b1`, `0x40c82e`); only Gouraud polygons,
    // which no file of the game has, read a light.
    fragment float4 scene_fragment(VertexOut in [[stage_in]],
                                   texture2d_array<float> pictures [[texture(0)]],
                                   sampler pictureSampler [[sampler(0)]],
                                   sampler clampedSampler [[sampler(1)]],
                                   bool frontFacing [[front_facing]]) {
        if ((in.clampEdges == 4 || in.clampEdges == 5 || in.clampEdges == 9) && !frontFacing) { discard_fragment(); }
        float3 base = in.color;
        float alpha = 1.0;
        if (in.texture >= 0 && uint(in.texture) < pictures.get_array_size()) {
            // The Glide driver allocates every texture with clamp addressing and bilinear filtering (`guTexAllocateMemory`, `ENG3DFX.DLL` `0x402508`): nothing repeats, an edge pixel never blends the picture's far side.
            float3 picture = pictures.sample(clampedSampler, in.uv, uint(in.texture)).rgb;
            // The colour word tints the picture; mid grey (and the stand-in for colour 0) leaves it as is.
            base = saturate(picture * saturate(in.color * 2.0));
            // Mode 7 (the masked polygons, type 20: `_E3D_c_draw_texture_polygon_masked`): a texel that is black is not drawn, the rest is opaque (the lattices, grates and fences).
            if (in.clampEdges == 7 && max(picture.r, max(picture.g, picture.b)) < 0.004) { discard_fragment(); }
            // Mode 4 (a figure's cut-out polygons, see `CharacterModel.mesh`): a black texel is not drawn. The texel itself is tested, not the filtered sample, so a gap stays a gap however narrow.
            if (in.clampEdges == 4) {
                float2 size = float2(pictures.get_width(), pictures.get_height());
                float3 texel = pictures.read(uint2(clamp(in.uv * size, float2(0.0), size - 1.0)), uint(in.texture)).rgb;
                if (max(texel.r, max(texel.g, texel.b)) < 0.002) { discard_fragment(); }
            }
            if (in.clampEdges == 2) {
                float lum = max(picture.r, max(picture.g, picture.b));
                // The engine draws the marker unshaded (mode 3) and writes every texel but the black key as it is, opaque: a dim green pixel keeps its colour instead of being mixed with the floor.
                if (lum < 0.04) { discard_fragment(); }
                alpha = saturate((lum - 0.04) * 25.0);
                // The marker's ring polygons carry the light colour word 0xC638 (about 0.77: twice that is 1.55), its spike mid grey (1.0): the word brightens the picture as it does a lit polygon's.
                base = saturate(picture * saturate(in.color * 2.0));
            }
        }
        // Mode 6 (`alpha_plus`, `grAlphaBlendFunction(ONE, ONE, ONE, ZERO)`): alpha 0 makes the premultiplied blend add the colour to what lies behind (it would replace it with alpha 1).
        if (in.clampEdges == 6 || in.clampEdges == 9) { alpha = 0.0; }
        // Mode 8 (`alpha_minus`, type 32): the picture itself goes out; the blend multiplies what is behind by one minus it (`ENG3DFX.DLL` `0x402970`: the colour combine inverted, source factor ZERO, destination PREFOG_COLOR).
        if (in.clampEdges == 8 && in.texture >= 0 && uint(in.texture) < pictures.get_array_size()) { return float4(saturate(pictures.sample(clampedSampler, in.uv, uint(in.texture)).rgb), 1.0); }
        return float4(base, alpha);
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
        let textures: [DecodedTexture]
    }

    /// Decoded pictures stay for the life of the process: stepping through scenes of one world reuses them.
    private final class TextureCache: @unchecked Sendable {
        private let lock = NSLock()
        private var libraries: [String: TextureLibrary] = [:]
        private var pictures: [String: DecodedTexture] = [:]

        func picture(worldSet: String, index: Int, data: GameData) -> DecodedTexture? {
            let key = "\(worldSet)/\(index)"
            lock.lock(); defer { lock.unlock() }
            if let hit = pictures[key] { return hit }
            guard let library = libraries[worldSet] ?? (try? data.loadTextureLibrary(worldSet: worldSet)),
                  library.entries.indices.contains(index) else { return nil }
            libraries[worldSet] = library
            guard let decoded = try? library.texture(at: index) else { return nil }
            pictures[key] = decoded
            return decoded
        }

        func count(worldSet: String, data: GameData) -> Int {
            lock.lock(); defer { lock.unlock() }
            if let library = libraries[worldSet] ?? (try? data.loadTextureLibrary(worldSet: worldSet)) {
                libraries[worldSet] = library
                return library.entries.count
            }
            return 0
        }
    }
    private static let textureCache = TextureCache()

    /// The pictures of a world in `texture.dir` order, so a polygon's material is an index into the list,
    /// with only the ones `mesh` uses decoded; the rest (and any that fail to decode) are mid grey, which
    /// keeps the indices aligned without paying to decode a whole world for every scene.
    static func textures(worldSet: String, from data: GameData, using mesh: RenderMesh) -> [DecodedTexture] {
        let count = textureCache.count(worldSet: worldSet, data: data)
        guard count > 0 else { return [] }
        let grey = DecodedTexture(width: 256, height: 256, pixels: [UInt16](repeating: 0x8410, count: 256 * 256))
        let used = Set(mesh.vertices.map(\.texture).filter { $0 >= 0 }.map(Int.init))
        return (0..<count).map { index in
            used.contains(index) ? (textureCache.picture(worldSet: worldSet, index: index, data: data) ?? grey) : grey
        }
    }

    /// "WorldSet/World_D00/Worlds/LEVEL04C.3DW" -> "D00"
    static func worldSet(ofScenePath path: String) -> String? {
        path.split(separator: "/").first { $0.lowercased().hasPrefix("world_") }.map { String($0.dropFirst("world_".count)) }
    }

    /// Every world set that ships objects, e.g. "A00".
    static func allWorldSets(from data: GameData) -> [String] {
        ((try? data.files(under: "WorldSet", extensions: ["din"])) ?? [])
            .filter { $0.lowercased().hasSuffix("/objects/prototyp.din") }
            .compactMap { worldSet(ofScenePath: $0) }
    }

    static func load(_ scenePath: String, from data: GameData, skippingAbove ceiling: Float? = nil) throws -> Result {
        let scene = try data.loadScene(scenePath)
        guard let folderWorld = worldSet(ofScenePath: scenePath) else { throw GameDataError.fileNotFound(scenePath) }

        // A scene normally uses its own world's objects, but some are shipped in a world whose library
        // lacks them (World_A00's LEVEL03A and LEVEL03B belong to world C): use the world that has most.
        var world = folderWorld
        var library = try data.loadObjectLibrary(worldSet: world)
        var found = scene.instances.filter { library.contains($0.prototype) }.count
        if found < scene.instances.count {
            for candidate in allWorldSets(from: data) where candidate != folderWorld {
                guard let other = try? data.loadObjectLibrary(worldSet: candidate) else { continue }
                let count = scene.instances.filter { other.contains($0.prototype) }.count
                if count > found { world = candidate; library = other; found = count }
            }
        }

        var mesh = RenderMesh()
        var objects = 0, polygons = 0
        var skipped: [String] = []
        let only = ProcessInfo.processInfo.environment["INCUBATION_SCENEONLY"].map { $0.split(separator: ",").map(String.init) }
        for instance in scene.instances {
            if let only, !only.contains(where: { instance.prototype.hasSuffix($0) }) { continue }
            guard let prototype = try? library.prototype(named: instance.prototype), !prototype.polygons.isEmpty else {
                skipped.append(instance.prototype)
                if ProcessInfo.processInfo.environment["INCUBATION_SCENEINFO"] != nil, let flat = try? library.prototype(named: instance.prototype) {
                    print("skipped", instance.prototype, "at", instance.position, "vertices", flat.vertices.map { "(\($0.x),\($0.y),\($0.z))" })
                }
                continue
            }
            let scale = ProcessInfo.processInfo.environment["INCUBATION_SCENE_SCALE"].flatMap { Int($0) } ?? Scene3DW.positionScale
            if ProcessInfo.processInfo.environment["INCUBATION_SCENEINFO"] == "all" { print("instance", instance.prototype, "at", instance.position &* scale, "min", prototype.boundsMin, "max", prototype.boundsMax, "polys", prototype.polygons.count, "materials", Set(prototype.polygons.map(\.material)).sorted(), "kinds", Set(prototype.polygons.map(\.kind)).sorted(), "colours", Set(prototype.polygons.map(\.color)).sorted()) }
            mesh.append(prototype, at: instance.position &* scale, skippingAbove: ceiling)
            objects += 1
            polygons += prototype.polygons.count
        }
        if ProcessInfo.processInfo.environment["INCUBATION_SCENEINFO"] != nil { print("scene", scenePath, "world", world, "instances", scene.instances.count, "drawn", objects, "skipped", skipped.count, Dictionary(grouping: skipped, by: { $0 }).mapValues(\.count)) }
        return Result(mesh: mesh, objects: objects, polygons: polygons, skipped: skipped, textures: textures(worldSet: world, from: data, using: mesh))
    }
}

extension SceneLoader {
    /// Scene polygons whose centre is higher than this (12 m) are left out of the battlefield view.
    /// **No cut.** The engine draws every scene object that is in the view frustum and every polygon whose plane faces the eye (`Eng3d.dll` `0x404bd0`, `0x4051fc`); it has no roof, ceiling or camera-height cut. Ours (9,600, then a band up to
    /// the camera's reach) was a stand-in for a near plane that was too far (see `viewProjection`) and hid the real walls of `_C_100` and `_C_105`'s overviews. `INCUBATION_CEILING=<z>` brings a cut back for experiments.
    static let battlefieldCeiling: Float = ProcessInfo.processInfo.environment["INCUBATION_CEILING"].flatMap { Float($0) } ?? .infinity

    /// The schematic 3D battlefield of a mission map (`Missions/_C_117.lev`).
    static func battlefield(_ mapPath: String, from data: GameData, staticOnly: Bool = false, keepingSky: Bool = false, forceScene: Bool = false, movable: Set<GridPoint> = []) throws -> (mesh: RenderMesh, statistics: Battlefield.Statistics, map: LevelMap, textures: [DecodedTexture], groundHeights: [Float?]?, sceneVertices: Range<Int>) {
        let map = try data.loadLevelMap(mapPath)
        let rules = try data.loadRules()
        let objects = try? data.loadObjectLibrary(worldSet: map.worldSet)
        let catalogue = try? data.loadCatalogue(worldSet: map.worldSet)
        // The real level scene is the ground, with its roof and tall walls left out so the view from above
        // is clear. INCUBATION_SCHEMATIC=1 draws the coloured per-cell blocks instead.
        let schematic = ProcessInfo.processInfo.environment["INCUBATION_SCHEMATIC"] == "1"
        var scene = schematic ? nil : try? load(map.scenePath, from: data, skippingAbove: keepingSky ? nil : battlefieldCeiling)
        // The level scene of worlds E and F is no ground, but it is not nothing: its objects (a distant city, pipes, machinery, 100 to 800 cells away) are what the real game shows behind the props (the user's screenshot has a grey smear
        // in the black beside the courtyard of `_C_102`). `distantScene` keeps them to be drawn as a backdrop.
        var distantScene: RenderMesh?
        if let loaded = scene, ProcessInfo.processInfo.environment["INCUBATION_SCENEINFO"] != nil, !loaded.mesh.vertices.isEmpty {
            let span = SIMD2(Float(map.width), Float(map.height)) * Battlefield.cellSize
            let low = SIMD2(loaded.mesh.boundsMin.x, loaded.mesh.boundsMin.z), high = SIMD2(loaded.mesh.boundsMax.x, loaded.mesh.boundsMax.z)
            print("sceneinfo \(map.id) \(map.worldSet) reach \((high - low) / span) low \(low / span) high \(high / span)")
        }
        // The supply places' cut-scenes (`forceScene`) show what the level's scene holds, however little of the map it covers (`upgrade_210`'s ground is a corner of its map): the engine just loads the scene.
        if let loaded = scene, ProcessInfo.processInfo.environment["INCUBATION_FORCE_SCENE"] == nil,
           loaded.mesh.vertices.isEmpty || !forceScene && !Battlefield.sceneCovers(map, low: SIMD2(loaded.mesh.boundsMin.x, loaded.mesh.boundsMin.z), high: SIMD2(loaded.mesh.boundsMax.x, loaded.mesh.boundsMax.z)) {
            if !loaded.mesh.vertices.isEmpty, ProcessInfo.processInfo.environment["INCUBATION_NOBACKDROP"] == nil { distantScene = loaded.mesh }
            scene = nil   // not this map's ground (the props are, in worlds E and F): draw the cells or the props instead
        }
        // The map's prop table is the scenery (and, in worlds E and F, the whole ground); no models come from the cells (`0x404d30` builds them from the props alone, see `Battlefield.propScenery`).
        let fromProps = !schematic && !map.props.isEmpty && objects != nil && ProcessInfo.processInfo.environment["INCUBATION_NOPROPS"] == nil
        let heightCoded = Battlefield.usesHeightCodes(catalogue)
        let propGround: RenderMesh? = fromProps && scene == nil && heightCoded ? objects.map { Battlefield.propScenery(map: map, objects: $0, ceiling: battlefieldCeiling, excluding: movable) } : nil
        // With the scene as ground, things stand on the scene's floor, not on the schematic block of their cell's class.
        let groundSource = scene?.mesh ?? propGround
        var heights: [Float?] = groundSource.map { Battlefield.groundHeights(of: $0, map: map, minimumArea: Float(ProcessInfo.processInfo.environment["INCUBATION_MINAREA"] ?? "") ?? Battlefield.floorMinimumArea, below: Battlefield.floorCeiling).map { $0 ?? 0 } }
            ?? Battlefield.cellTops(map: map, catalogue: catalogue).map { Optional($0) }
        // The props' own height is absolute (`LevelMap.Prop.z`; the executable adds no floor to it), so a prop that stands over a shaft the scene has no floor in (the docks of `_C_105`: `L002EB00` at (20, 17) and (20, 20), whose top is
        // flush with the deck and 360,000 above the shaft's bottom) is the floor there: where a prop's surface is more than 20,000 above the scene's, the cell's floor is the prop's. Everything else keeps the scene's floor.
        var scenery: RenderMesh?
        if fromProps, scene != nil || propGround != nil, let objects, propGround == nil {
            let props = Battlefield.propScenery(map: map, objects: objects, ground: { _ in 0 }, ceiling: battlefieldCeiling, excluding: movable)
            let propFloors = Battlefield.groundHeights(of: props, map: map, minimumArea: Battlefield.floorMinimumArea / 4, below: Battlefield.floorCeiling)   // a dock's top is eight triangles of 6.4 million each
            for index in heights.indices { if let top = propFloors[index], (heights[index] ?? 0) < top - 20000 { heights[index] = top } }
            scenery = props
        }
        if ProcessInfo.processInfo.environment["INCUBATION_HEIGHTS"] != nil, let heights = heights as [Float?]? {
            for y in stride(from: map.height - 1, through: 0, by: -1) { print((0..<map.width).map { String(format: "%4.0f", (heights[y * map.width + $0] ?? -1) / 100) }.joined(separator: " ")) }
        }
        var built = Battlefield.mesh(map: map, rules: rules, objects: objects, catalogue: catalogue, groundBlocks: scene == nil && propGround == nil, includeUnits: !staticOnly,
                                     groundHeights: heights)
        if fromProps, let objects {
            built.mesh.append(propGround ?? scenery ?? Battlefield.propScenery(map: map, objects: objects, ground: { _ in 0 }, ceiling: battlefieldCeiling, excluding: movable))
        }
        // The vertices of the level's `.3DW` scene, last in the mesh: what `MoveWorld` slides (the engine's scene objects, apart from the map's props).
        let sceneStart = built.mesh.vertices.count
        if let scene { built.mesh.append(scene.mesh) }
        else if fromProps, let distantScene { built.mesh.append(distantScene) }
        let sceneVertices = sceneStart..<built.mesh.vertices.count
        built.statistics.groundFromScene = scene != nil || propGround != nil
        if ProcessInfo.processInfo.environment["INCUBATION_MESHINFO"] != nil { print("mesh", built.mesh.vertices.count, "min", built.mesh.boundsMin, "max", built.mesh.boundsMax) }
        return (built.mesh, built.statistics, map, textures(worldSet: map.worldSet, from: data, using: built.mesh), heights, sceneVertices)
    }
}
