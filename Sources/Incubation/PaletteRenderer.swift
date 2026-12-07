import simd
import CoreGraphics
import Foundation
import ImageIO
import IncubationKit
import Metal
import UniformTypeIdentifiers

/// An image uploaded to the GPU: palette indices in one texture, the palette in another.
/// Keeping them apart means a palette change (fades, cycling) never touches the pixels.
struct GPUImage {
    let indices: MTLTexture
    let palette: MTLTexture
    let width: Int
    let height: Int
}

/// Draws paletted images with Metal, scaled to fit the target with the aspect ratio kept and
/// nearest-neighbour sampling, so the original pixels stay crisp.
@MainActor
final class PaletteRenderer {
    enum Failure: Error, CustomStringConvertible {
        case noDevice
        case setup(String)

        var description: String {
            switch self {
            case .noDevice: "no Metal device available"
            case .setup(let reason): "Metal setup failed: \(reason)"
            }
        }
    }

    static let pixelFormat = MTLPixelFormat.bgra8Unorm
    static let letterboxColor = MTLClearColor(red: 0.06, green: 0.06, blue: 0.07, alpha: 1)

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw Failure.noDevice }
        guard let queue = device.makeCommandQueue() else { throw Failure.setup("no command queue") }
        // Compiled at launch from source: the offline `metal` compiler ships with Xcode, which a
        // Swift-package build does not require.
        let library = try device.makeLibrary(source: Self.shaderSource, options: nil)

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "vertex_main")
        descriptor.fragmentFunction = library.makeFunction(name: "fragment_main")
        descriptor.colorAttachments[0].pixelFormat = Self.pixelFormat

        self.device = device
        self.queue = queue
        self.pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    }

    func upload(_ image: IndexedImage) throws -> GPUImage {
        let indexDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Uint, width: image.width, height: image.height, mipmapped: false)
        indexDescriptor.usage = .shaderRead
        let paletteDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: Palette.size, height: 1, mipmapped: false)
        paletteDescriptor.usage = .shaderRead

        guard let indices = device.makeTexture(descriptor: indexDescriptor),
              let palette = device.makeTexture(descriptor: paletteDescriptor)
        else { throw Failure.setup("could not allocate textures") }

        image.pixels.withUnsafeBytes { bytes in
            indices.replace(region: MTLRegionMake2D(0, 0, image.width, image.height),
                            mipmapLevel: 0, withBytes: bytes.baseAddress!, bytesPerRow: image.width)
        }
        let colors = image.palette.colors.flatMap { [$0.r, $0.g, $0.b, $0.a] }
        colors.withUnsafeBytes { bytes in
            palette.replace(region: MTLRegionMake2D(0, 0, Palette.size, 1),
                            mipmapLevel: 0, withBytes: bytes.baseAddress!, bytesPerRow: Palette.size * 4)
        }
        return GPUImage(indices: indices, palette: palette, width: image.width, height: image.height)
    }

    /// Draws `image` into `target` and presents `drawable` if given. Returns the command buffer so
    /// off-screen callers can wait on it.
    @discardableResult
    func draw(_ image: GPUImage, into target: MTLTexture, presenting drawable: MTLDrawable? = nil) -> MTLCommandBuffer? {
        guard let commandBuffer = queue.makeCommandBuffer() else { return nil }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = Self.letterboxColor
        pass.colorAttachments[0].storeAction = .store

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }

        let fit = min(Double(target.width) / Double(image.width), Double(target.height) / Double(image.height))
        var scale = SIMD2<Float>(Float(Double(image.width) * fit / Double(target.width)),
                                 Float(Double(image.height) * fit / Double(target.height)))
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&scale, length: MemoryLayout<SIMD2<Float>>.size, index: 0)
        encoder.setFragmentTexture(image.indices, index: 0)
        encoder.setFragmentTexture(image.palette, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()

        if let drawable { commandBuffer.present(drawable) }
        commandBuffer.commit()
        return commandBuffer
    }

    /// Renders `image` at `width` x `height` off-screen and returns it as BGRA bytes.
    func renderToBytes(_ image: GPUImage, width: Int, height: Int) throws -> [UInt8] {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        guard let target = device.makeTexture(descriptor: descriptor),
              let commandBuffer = draw(image, into: target)
        else { throw Failure.setup("off-screen render failed") }

        commandBuffer.waitUntilCompleted()
        if let error = commandBuffer.error { throw Failure.setup("\(error)") }

        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes {
            target.getBytes($0.baseAddress!, bytesPerRow: width * 4,
                            from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        return bytes
    }

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    // A triangle strip of four vertices covering the image rectangle. `scale` is the rectangle's
    // half-extent in normalised device coordinates, which centres it and letterboxes the rest.
    vertex VertexOut vertex_main(uint vertexID [[vertex_id]], constant float2& scale [[buffer(0)]]) {
        float2 corner = float2((vertexID & 1) ? 1.0 : -1.0, (vertexID & 2) ? 1.0 : -1.0);
        VertexOut out;
        out.position = float4(corner * scale, 0.0, 1.0);
        out.uv = float2((corner.x + 1.0) * 0.5, (1.0 - corner.y) * 0.5);
        return out;
    }

    fragment float4 fragment_main(VertexOut in [[stage_in]],
                                  texture2d<uint, access::read> indices [[texture(0)]],
                                  texture2d<float, access::read> palette [[texture(1)]]) {
        uint2 size = uint2(indices.get_width(), indices.get_height());
        uint2 pixel = min(uint2(in.uv * float2(size)), size - 1);
        uint index = indices.read(pixel).r;
        return float4(palette.read(uint2(index, 0)).rgb, 1.0);
    }
    """
}

enum Snapshot {
    /// Renders one bitmap from the game data to a PNG at its native size.
    @MainActor
    static func write(imageAt path: String, to output: String, data: GameData) throws {
        if path.lowercased().hasSuffix(".3dw") { return try writeScene(at: path, to: output, data: data) }
        if path.lowercased().contains("/objects/") { return try writeObject(at: path, to: output, data: data) }
        if path.lowercased().contains("/textures") { return try writeTextures(at: path, to: output, data: data) }
        let image = try Viewable.load(path, from: data).image
        let renderer = try PaletteRenderer()
        let bytes = try renderer.renderToBytes(try renderer.upload(image), width: image.width, height: image.height)
        try writePNG(bgra: bytes, width: image.width, height: image.height, to: URL(fileURLWithPath: output))
        print("\(path) (\(image.width)x\(image.height)) -> \(output)")
    }

    /// Renders one object of a world's library: `WorldSet/World_D00/Objects/L010ED00.3DI`.
    @MainActor
    static func writeObject(at path: String, to output: String, data: GameData) throws {
        guard let world = SceneLoader.worldSet(ofScenePath: path) else { throw GameDataError.fileNotFound(path) }
        let name = String(path.split(separator: "/").last ?? "")
        let prototype = try data.loadObjectLibrary(worldSet: world).prototype(named: name)
        var mesh = RenderMesh()
        mesh.append(prototype)
        try render(mesh, textures: SceneLoader.textures(worldSet: world, from: data, using: mesh), to: output, label: "\(name): \(prototype.vertices.count) vertices, \(prototype.polygons.count) polygons")
    }

    /// One texture (`WorldSet/World_D00/Textures/al040000`) or, for the folder itself
    /// (`WorldSet/World_D00/Textures`), a contact sheet of all of the world's textures at half size.
    static func writeTextures(at path: String, to output: String, data: GameData) throws {
        guard let world = SceneLoader.worldSet(ofScenePath: path) else { throw GameDataError.fileNotFound(path) }
        let library = try data.loadTextureLibrary(worldSet: world)
        let last = String(path.split(separator: "/").last ?? "")
        func bgra(_ texture: DecodedTexture) -> [UInt8] {
            var bytes = texture.rgba8()
            for i in stride(from: 0, to: bytes.count, by: 4) { bytes.swapAt(i, i + 2) }   // RGBA -> BGRA
            return bytes
        }
        if last.lowercased() != "textures" {
            let texture = try library.texture(named: last)
            try writePNG(bgra: bgra(texture), width: texture.width, height: texture.height, to: URL(fileURLWithPath: output))
            print("\(last): \(texture.width)x\(texture.height) -> \(output)")
            return
        }
        let columns = 8, cell = 128
        let rows = (library.entries.count + columns - 1) / columns
        var sheet = [UInt8](repeating: 24, count: columns * cell * rows * cell * 4)
        for (n, entry) in library.entries.enumerated() {
            guard let texture = try? library.texture(named: entry.name) else { continue }
            let pixels = bgra(texture)
            for y in 0..<cell {
                for x in 0..<cell {
                    let source = ((y * 2) * texture.width + x * 2) * 4
                    let target = ((n / columns * cell + y) * columns * cell + n % columns * cell + x) * 4
                    for c in 0..<4 { sheet[target + c] = pixels[source + c] }
                }
            }
        }
        try writePNG(bgra: sheet, width: columns * cell, height: rows * cell, to: URL(fileURLWithPath: output))
        print("World_\(world): \(library.entries.count) textures -> \(output)")
    }

    @MainActor
    private static func render(_ mesh: RenderMesh, textures: [DecodedTexture], to output: String, label: String, grid: (width: Int, height: Int)? = nil) throws {
        let renderer = try PaletteRenderer()
        let scene = try SceneRenderer(device: renderer.device, colorFormat: PaletteRenderer.pixelFormat)
        let gpuMesh = try scene.upload(mesh, textures: textures)
        var camera = grid.map { OrbitCamera.framing(gridWidth: $0.width, gridHeight: $0.height) } ?? OrbitCamera.framing(gpuMesh)
        // INCUBATION_VIEW="yaw,pitch" (radians) overrides the default three-quarter view, for inspection.
        // Optionally ",zoom,cellX,cellY" to look closer at a cell.
        if let view = ProcessInfo.processInfo.environment["INCUBATION_VIEW"]?.split(separator: ",").compactMap({ Float($0) }), view.count == 2 || view.count == 5 {
            camera.yaw = view[0]
            camera.pitch = view[1]
            if view.count == 5 {
                camera.distance /= view[2]
                camera.target = SIMD3(view[3] * Battlefield.cellSize, 0, view[4] * Battlefield.cellSize)
            }
        }
        let bytes = try scene.renderToBytes(gpuMesh, camera: camera, width: 1280, height: 800)
        try writePNG(bgra: bytes, width: 1280, height: 800, to: URL(fileURLWithPath: output))
        print("\(label) -> \(output)")
    }

    @MainActor
    static func writeBattlefield(map path: String, to output: String, data: GameData) throws {
        let built = try SceneLoader.battlefield(path, from: data)
        let stats = built.statistics
        var mesh = built.mesh
        if ProcessInfo.processInfo.environment["INCUBATION_STANDINS"] != nil {
            for (name, count) in stats.missingNames.sorted(by: { $0.key < $1.key }) { print("missing \(built.map.id) \(name) x\(count)") }
            for (name, count) in stats.tooLargeNames.sorted(by: { $0.key < $1.key }) { print("toolarge \(built.map.id) \(name) x\(count)") }
        }
        if let row = ProcessInfo.processInfo.environment["INCUBATION_ROW"].flatMap({ Int($0) }) {
            let objects = try? data.loadObjectLibrary(worldSet: built.map.worldSet)
            for x in 0..<built.map.width {
                let cell = built.map.cell(x: x, y: row)
                let name = Battlefield.resolveObjectName(number: cell.objectNumber, worldSet: built.map.worldSet, catalogue: try? data.loadCatalogue(worldSet: built.map.worldSet), objects: objects)
                let prototype = name.flatMap { try? objects?.prototype(named: $0) }
                print("(\(x),\(row)) word \(String(cell.objectWord, radix: 16)) class \(cell.terrainClass) object \(cell.objectNumber) \(name ?? "-") bounds \(prototype.map { "\($0.boundsMin) .. \($0.boundsMax)" } ?? "-")")
            }
        }
        if ProcessInfo.processInfo.environment["INCUBATION_MARK"] != nil {
            // Debug: a thin plate over every cell whose terrain class blocks (red) or is not open floor (blue).
            let size = Battlefield.cellSize
            for (index, cell) in built.map.cells.enumerated() where cell.terrainClass != 0 {
                let c = SIMD2(Float(index % built.map.width) * size, Float(index / built.map.width) * size), r = size * 0.5
                let color: SIMD3<Float> = cell.terrainClass == 2 ? SIMD3(1, 0, 0) : cell.terrainClass == 1 ? SIMD3(0, 1, 0) : SIMD3(0, 0.3, 1)
                let t: Float = 120   // frame width
                for (a, b) in [(SIMD2(-r, -r), SIMD2(r, -r + t)), (SIMD2(-r, r - t), SIMD2(r, r)), (SIMD2(-r, -r), SIMD2(-r + t, r)), (SIMD2(r - t, -r), SIMD2(r, r))] {
                    mesh.appendQuad(SIMD3(c.x + a.x, 3000, c.y + a.y), SIMD3(c.x + a.x, 3000, c.y + b.y), SIMD3(c.x + b.x, 3000, c.y + b.y), SIMD3(c.x + b.x, 3000, c.y + a.y), color: color)
                }
            }
        }
        try render(mesh, textures: built.textures, to: output, label: "\(built.map.id) \(built.map.width)x\(built.map.height): scenery \(stats.sceneryPlaced) placed/\(stats.sceneryTooLarge) too large/\(stats.sceneryMissing) missing/\(stats.sceneryAsHeights) as heights, units \(stats.unitsWithModels) models/\(stats.unitsAsPillars) pillars, ground \(stats.groundFromScene ? "scene" : "cells")",
                   grid: (built.map.width, built.map.height))
    }

    /// A posed character from its model and animation files, textured from world set A00 (or
    /// `INCUBATION_WORLD`), viewed from the front and above.
    @MainActor
    static func writeCharacter(model name: String, animation animationName: String?, frame: Float, to output: String, data: GameData) throws {
        let world = ProcessInfo.processInfo.environment["INCUBATION_WORLD"] ?? "A00"
        let model = try data.loadCharacterModel(name)
        let animation = try animationName.map { try data.loadCharacterAnimation($0) }
        let objects = try data.loadObjectLibrary(worldSet: world)
        let only = ProcessInfo.processInfo.environment["INCUBATION_ONLY"].map { Set($0.split(separator: ",").map(String.init)) }
        let mesh = model.mesh(objects: objects, animation: animation, frame: frame, showsBanner: true, only: only)
        guard !mesh.vertices.isEmpty else { throw PaletteRenderer.Failure.setup("\(name) has no drawable parts in World_\(world)") }
        let bounds = (mesh.boundsMin, mesh.boundsMax)
        if ProcessInfo.processInfo.environment["INCUBATION_PARTS"] != nil {
            for part in model.parts where !part.mesh.isEmpty {
                let single = model.mesh(objects: objects, animation: animation, frame: frame, showsBanner: true, only: [part.name])
                print("  \(part.name) (\(part.mesh)): \(single.vertices.count) vertices, \(single.boundsMin) ... \(single.boundsMax)")
            }
        }
        try render(mesh, textures: SceneLoader.textures(worldSet: world, from: data, using: mesh), to: output,
                   label: "\(name) \(animationName ?? "bind pose") @\(frame): \(model.parts.count) parts, \(mesh.vertices.count) vertices, bounds \(bounds.0) ... \(bounds.1)")
    }

    /// A scripted game session, drawn: the default squad is deployed and the mission started, the first
    /// soldier takes one step, and the position is rendered from above. Also
    /// verifies picking by projecting every cell's centre to the screen and back.
    @MainActor
    static func writePlay(map path: String, to output: String, data: GameData) throws {
        let renderer = try PaletteRenderer()
        let scene = try SceneRenderer(device: renderer.device, colorFormat: PaletteRenderer.pixelFormat)
        let session = try PlaySession(mapPath: path, data: data, renderer: scene)
        let width = 1280, height = 800
        var camera = OrbitCamera.framing(gridWidth: session.state.width, gridHeight: session.state.height)
        camera.yaw = 0
        camera.pitch = 1.0
        let aspect = Float(width) / Float(height)

        // Clicking a cell's centre must pick that cell.
        var wrong = 0
        let state = session.state
        for y in 0..<state.height {
            for x in 0..<state.width {
                // The centre of the cell's floor, a little above it so that the ray meets this floor first.
                let world = SIMD4<Float>(Float(x) * Battlefield.cellSize, session.floorHeight(at: GridPoint(x, y)) + 5, Float(y) * Battlefield.cellSize, 1)
                let clip = camera.viewProjection(aspect: aspect, sceneRadius: session.field.radius) * world
                let ndc = SIMD2(clip.x / clip.w, clip.y / clip.w)
                if session.pickCell(camera: camera, ndc: ndc, aspect: aspect) != GridPoint(x, y) { wrong += 1 }
            }
        }
        print("picking: \(state.width * state.height - wrong) of \(state.width * state.height) cells round-trip")

        // Deploy (each click places the selected soldier and selects the next), start, select, show the field.
        for spot in state.deploymentCells { session.click(cell: spot) }
        session.confirm()
        guard let soldier = session.state.squad.first, let start = soldier.position else { throw PaletteRenderer.Failure.setup("no soldier") }
        session.click(cell: start)
        // Walk as far as possible and show the figure part-way (the animation runs on a made-up clock).
        if let far = session.state.reachableCells(for: soldier.id).max(by: { ($0.value, $0.key.x, $0.key.y) < ($1.value, $1.key.x, $1.key.y) })?.key {
            session.click(cell: far)
            var clock = 100.0
            _ = session.advance(now: clock)
            for _ in 0..<12 { clock += 1.0 / 30; _ = session.advance(now: clock) }
            let walking = output.replacingOccurrences(of: ".png", with: "-walk.png")
            var close = camera   // from the side, close to the walker
            close.target = SIMD3(Float(far.x + start.x) / 2 * Battlefield.cellSize, 1500, Float(far.y + start.y) / 2 * Battlefield.cellSize)
            close.distance = 9000
            close.pitch = 1.15
            close.yaw = 0.3
            try writePNG(bgra: try scene.renderToBytes(session.meshes, camera: close, width: width, height: height), width: width, height: height, to: URL(fileURLWithPath: walking))
            var frames = 0
            while session.advance(now: clock), frames < 3000 { clock += 1.0 / 30; frames += 1 }
            print("walked to (\(far.x), \(far.y)) in \(frames) frames; mid-walk picture in \(walking)")
        }
        print(session.headline)
        // Fire at the first alien in range, if any.
        if let target = session.state.units.first(where: { !$0.isHuman && $0.isAlive && session.state.attackPreview(attacker: soldier.id, target: $0.id) != nil }),
           let cell = target.position {
            session.click(cell: cell)
            print("fired at \(target.name) at (\(cell.x), \(cell.y)): \(session.debugEventLog.last ?? "")")
        } else {
            print("no alien in range of \(soldier.name)")
        }
        for round in 1...3 {
            session.confirm()
            print("after turn \(round): \(session.debugEventLog.suffix(3).joined(separator: "; "))")
        }
        print(session.headline)
        let bytes = try scene.renderToBytes(session.meshes, camera: camera, width: width, height: height)
        try writePNG(bgra: bytes, width: width, height: height, to: URL(fileURLWithPath: output))
        // An entry point the explosion pack destroyed, seen close from the side (`<out>-fire.png`).
        if let entry = session.state.cellPoints.indices.first(where: { Int(session.state.cellPoints[$0]) == GameState.entryPoint }) {
            let cell = GridPoint(entry % session.state.width, entry / session.state.width)
            session.setCellPoints(cell, to: GameState.destroyedEntryPoint)
            var close = camera
            close.target = SIMD3(Float(cell.x) * Battlefield.cellSize, session.floorHeight(at: cell) + 1200, Float(cell.y) * Battlefield.cellSize)
            close.distance = 9000
            close.pitch = 0.6
            close.yaw = 0.4
            let fire = output.replacingOccurrences(of: ".png", with: "-fire.png")
            try writePNG(bgra: try scene.renderToBytes(session.meshes, camera: close, width: width, height: height), width: width, height: height, to: URL(fileURLWithPath: fire))
            print("entry point at (\(cell.x), \(cell.y)) burning: \(fire)")
        }
        print("\(path) -> \(output)")
    }

    /// Renders a 3D scene from a fixed three-quarter view.
    @MainActor
    static func writeScene(at path: String, to output: String, data: GameData) throws {
        let loaded = try SceneLoader.load(path, from: data)
        try render(loaded.mesh, textures: loaded.textures, to: output, label: "\(path): \(loaded.objects) objects, \(loaded.polygons) polygons, \(loaded.skipped.count) skipped")
    }

    static func writePNG(bgra: [UInt8], width: Int, height: Int, to url: URL) throws {
        let bitmapInfo = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(bgra) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: colorSpace, bitmapInfo: bitmapInfo,
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw PaletteRenderer.Failure.setup("could not create PNG") }

        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw PaletteRenderer.Failure.setup("could not write \(url.path)") }
    }
}
