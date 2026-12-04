import Foundation
import simd

/// The 3dfx splash animation that the Glide driver plays when the game starts: the `ANIM` resource of `3DfxSpl*.dll`, drawn the way the DLL draws it (read from its disassembly and checked, frame by frame,
/// against the DLL itself running in an emulator: every polygon, edge, colour and texture coordinate of all 90 frames agrees; `tools/reverse/splash_emulator.py`, `splash_port.py`).
///
/// **The file** (little-endian): the line `3Dfx Splash Version 1.2`, then `u32` frames (90), frames a second (30) and texture count (2); per texture 20 bytes (`smallLod`, `largeLod`, aspect, format 10 = RGB565, a
/// pointer that means nothing) and `u32 size` and the picture, the largest level first (256 x 256 for `largeLod` 0, 128 x 128 for 1; the rest of the chain is not used); a `u32` count of materials, each a `u32 1` and 28 bytes
/// (`f32` r, g, b of the colour, three 0.9, `i32` texture); a `u32` mesh count, then per mesh `i32` index (-1 ends the list), `u32` flags, `u32` triangle count and the triangles (three `u32` vertex indices),
/// `u32` vertex count and the vertices (position and normal, six `f32`) and `u32` count of texture coordinates with their two `f32` (not used: the textures are environment maps); at last the command stream, to the end.
///
/// **The stream** is bytes of commands, a frame ends with `2` (the 90th with `5` after it): `11` start; `4` + `f32` field of view in radians + a 4 x 4 matrix (the camera; the picture is 640 x 480, the lens
/// `tan(fov / 2)`); `7` and `14` + seven `f32` (the lights: only the colour of the first is read, and it is black); `8` + a byte, `9` + a `u32` (an alpha, always opaque), `6` + `u32` (the material for what follows) and
/// `3` + `u32` mesh + `u32` mode + a 4 x 4 matrix (draw that mesh); `12`, `13` are empty.
///
/// **A mesh is drawn** like this. A vertex is moved by the mesh's matrix and the camera (row-vector convention, `[12...14]` the translation), the eye depth is `-z`; the normal by the same without the translation, normalised with
/// the Quake reciprocal square root (`0x5f3759df`, one Newton step). The screen position is `eye.xy / depth * (320 / tan(fov / 2)) + (320, 240)`, rounded to 1/16 of a pixel (Glide's snap), `oow = 1 / depth`. The only light
/// is a fixed direction `(1, 1, -1) / sqrt 3` in eye space: the colour is `255 * (max(N.L, 0) + s) + 16`, at most 255, where `s` is the eighth power of `R.V` (R = 2(N.L)N - L reflected, V = the third column of the camera,
/// `(m8, m9, -m10)` normalised), 0 if negative; the shade is grey, `r = g = b`. The picture (an environment map) is looked up where the vertex's normal, from the vertex, meets a sphere of radius 400 round the
/// eye: `t = (sqrt(b^2 - 4ac) - b) / 2a` with `a = N.N`, `b = 2 N.P`, `c = P.P - 160000`, `Q = P + t N`, and `s = (Q.x / 400 + 1) * 0.5 * 409.6`, `t` the same from `Q.y` (both 0 when there is no hit), in units of a
/// 256-wide picture, wrapping. A triangle whose screen area `(y2 - y1)(x0 - x1) - (x2 - x1)(y0 - y1)` is not negative is dropped (back face); nothing in this animation needs clipping. The others are filled
/// (texture times shade) and their three edges go into a queue **unless the same edge is there already**, in either direction (x, y and oow within 0.1): then the two cancel when both ends' shades differ by at most 16
/// (a smooth seam) and the older one stays when they differ more (a crease). The queue is drawn, as anti-aliased lines, when the mesh `mode` changes and at the end of the frame.
///
/// **A frame** is cleared to black, the meshes follow in stream order; in the first 32 frames a black quad is drawn over the picture just before the last group of lines, with the alpha `1` for frames 0...23 and
/// `1 - (n - 24) / 8` for 24...31 (it is nearest to the eye, so it also hides that last group of lines). The animation then draws frame 89 twice more and fades out in 60 steps of 1/30 s: a black quad of alpha
/// `1.7 (n - 1) / 255` over the picture, two buffers taking it in turn.
public struct SplashAnimation: Sendable {
    public struct Texture: Sendable {
        public let width: Int
        public let height: Int
        /// RGB565 pixels, top row first as stored.
        public let pixels: [UInt16]
    }

    public struct Material: Sendable {
        /// The colour the DLL gives the lines in a frame without textures; unused here.
        public let color: SIMD3<Float>
        public let texture: Int
    }

    /// A projected vertex as the DLL hands it to Glide.
    public struct Vertex: Sendable, Equatable {
        public var x: Float
        public var y: Float
        /// 1 / eye depth; Glide's W buffer compares it (larger is nearer).
        public var oow: Float
        /// The lit grey, 0...255 (red, green and blue alike).
        public var shade: Float
        /// Picture coordinates in units of a 256-wide picture.
        public var s: Float
        public var t: Float
    }

    public enum Primitive: Sendable {
        case polygon(material: Int, vertices: [Vertex])
        case line(material: Int, from: Vertex, to: Vertex)
        /// The black quad over the picture; `alpha` 0...1.
        case fade(alpha: Float)
    }

    public static let width = 640
    public static let height = 480

    public let frameCount: Int
    public let framesPerSecond: Int
    public let textures: [Texture]
    public let materials: [Material]
    private let meshes: [Int: Mesh]
    private let frames: [[Command]]

    struct Mesh: Sendable {
        var triangles: [SIMD3<Int>]
        var positions: [SIMD3<Float>]
        var normals: [SIMD3<Float>]
    }

    enum Command: Sendable {
        case camera(fieldOfView: Float, matrix: [Float])
        case material(Int)
        case draw(mesh: Int, mode: UInt32, matrix: [Float])
    }

    public init?(data: Data) {
        let bytes = [UInt8](data)
        var p = "3Dfx Splash Version 1.2\n".utf8.count
        guard bytes.count > p + 12 else { return nil }
        func u32(_ o: Int) -> Int { Int(bytes[o]) | Int(bytes[o + 1]) << 8 | Int(bytes[o + 2]) << 16 | Int(bytes[o + 3]) << 24 }
        func f32(_ o: Int) -> Float { Float(bitPattern: UInt32(truncatingIfNeeded: u32(o))) }
        frameCount = u32(p); framesPerSecond = u32(p + 4)
        let textureCount = u32(p + 8); p += 12
        guard frameCount > 0, frameCount < 10_000, textureCount < 16 else { return nil }
        var textures: [Texture] = []
        for _ in 0..<textureCount {
            guard p + 24 <= bytes.count else { return nil }
            let largeLod = u32(p + 4)
            let size = u32(p + 20)
            p += 24
            let width = 256 >> min(largeLod, 8)
            guard p + size <= bytes.count, size >= width * width * 2 else { return nil }
            let pixels = (0..<(width * width)).map { UInt16(bytes[p + 2 * $0]) | UInt16(bytes[p + 2 * $0 + 1]) << 8 }
            textures.append(Texture(width: width, height: width, pixels: pixels))
            p += size
        }
        self.textures = textures
        guard p + 4 <= bytes.count else { return nil }
        let materialCount = u32(p); p += 4
        var materials: [Material] = []
        for _ in 0..<materialCount {
            guard p + 32 <= bytes.count, u32(p) == 1 else { return nil }
            materials.append(Material(color: SIMD3(f32(p + 4), f32(p + 8), f32(p + 12)), texture: Int(Int32(truncatingIfNeeded: u32(p + 28)))))
            p += 32
        }
        self.materials = materials
        guard p + 4 <= bytes.count else { return nil }
        p += 4   // the mesh count
        var meshes: [Int: Mesh] = [:]
        while true {
            guard p + 4 <= bytes.count else { return nil }
            let index = Int(Int32(truncatingIfNeeded: u32(p))); p += 4
            if index == -1 { break }
            guard p + 8 <= bytes.count else { return nil }
            let triangleCount = u32(p + 4); p += 8
            guard triangleCount < 100_000, p + 12 * triangleCount + 4 <= bytes.count else { return nil }
            let triangles = (0..<triangleCount).map { SIMD3(u32(p + 12 * $0), u32(p + 12 * $0 + 4), u32(p + 12 * $0 + 8)) }
            p += 12 * triangleCount
            let vertexCount = u32(p); p += 4
            guard vertexCount < 100_000, p + 24 * vertexCount + 4 <= bytes.count else { return nil }
            var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
            for i in 0..<vertexCount {
                positions.append(SIMD3(f32(p + 24 * i), f32(p + 24 * i + 4), f32(p + 24 * i + 8)))
                normals.append(SIMD3(f32(p + 24 * i + 12), f32(p + 24 * i + 16), f32(p + 24 * i + 20)))
            }
            p += 24 * vertexCount
            let coordinateCount = u32(p); p += 4 + 8 * coordinateCount
            guard triangles.allSatisfy({ $0.max() < vertexCount }) else { return nil }
            meshes[index] = Mesh(triangles: triangles, positions: positions, normals: normals)
        }
        self.meshes = meshes

        // The command stream, split into frames.
        let payload: [UInt8: Int] = [3: 0x48, 4: 0x44, 6: 4, 7: 0x1c, 8: 1, 9: 4, 10: 0x44, 14: 0x1c]
        var frames: [[Command]] = [[]]
        func matrix(_ o: Int) -> [Float] { (0..<16).map { f32(o + 4 * $0) } }
        while p < bytes.count {
            let op = bytes[p]; p += 1
            if op == 5 { break }
            if op == 2 { frames.append([]); continue }
            let length = payload[op] ?? 0
            guard p + length <= bytes.count else { return nil }
            switch op {
            case 4: frames[frames.count - 1].append(.camera(fieldOfView: f32(p), matrix: matrix(p + 4)))
            case 6: frames[frames.count - 1].append(.material(u32(p)))
            case 3: frames[frames.count - 1].append(.draw(mesh: u32(p), mode: UInt32(truncatingIfNeeded: u32(p + 4)), matrix: matrix(p + 8)))
            default: break
            }
            p += length
        }
        guard frames.count - 1 >= frameCount else { return nil }
        self.frames = Array(frames.prefix(frameCount))
    }

    // MARK: - one stream frame

    private static func reciprocalSquareRoot(_ x: Float) -> Float {
        let y = Float(bitPattern: 0x5f3759df &- (x.bitPattern >> 1))
        return y * (1.5 - 0.5 * x * y * y)
    }

    /// Row-major `m . t`, the DLL's matrix multiplication.
    private static func multiply(_ m: [Float], _ t: [Float]) -> [Float] {
        var r = [Float](repeating: 0, count: 16)
        for row in 0..<4 { for column in 0..<4 { r[4 * row + column] = (0..<4).reduce(Float(0)) { $0 + m[4 * row + $1] * t[4 * $1 + column] } } }
        return r
    }

    private static let snapMagic: Float = 786432

    /// What stream frame `index` (0..<frameCount) draws, in the order of the DLL's Glide calls, including the black quad of the first 32 frames.
    public func primitives(frame index: Int) -> [Primitive] {
        guard frames.indices.contains(index) else { return [] }
        var output: [Primitive] = []
        var queue: [(a: Vertex, b: Vertex, material: Int)] = []
        var material = 0
        var mode: UInt32?
        var camera = [Float](repeating: 0, count: 16)
        var scale: Float = 772.548
        var view = SIMD3<Float>(0, 0, 1)
        let light = SIMD3<Float>(1, 1, -1) * Float(1 / 3.0.squareRoot())

        func flush() {
            for edge in queue { output.append(.line(material: edge.material, from: edge.a, to: edge.b)) }
            queue.removeAll(keepingCapacity: true)
        }
        func close(_ p: Vertex, _ q: Vertex) -> Bool { abs(p.x - q.x) <= 0.1 && abs(p.y - q.y) <= 0.1 && abs(p.oow - q.oow) <= 0.1 }
        func enqueue(_ a: Vertex, _ b: Vertex) {
            for (i, old) in queue.enumerated() {
                let same = close(old.a, a) && close(old.b, b), reversed = close(old.a, b) && close(old.b, a)
                guard same || reversed else { continue }
                if (abs(old.a.shade - a.shade) <= 16 && abs(old.b.shade - b.shade) <= 16) || (abs(old.a.shade - b.shade) <= 16 && abs(old.b.shade - a.shade) <= 16) { queue.remove(at: i) }
                return
            }
            if queue.count < 0x1000 { queue.append((a, b, material)) }
        }

        for command in frames[index] {
            switch command {
            case .camera(let fov, let matrix):
                camera = matrix
                let degrees = fov * 57.29582595825195
                scale = 320 / tan(degrees * 0.008726639673113823)
                let m8 = matrix[8], m9 = matrix[9], m10 = matrix[10]
                let inverse = 1 / (m8 * m8 + m9 * m9 + m10 * m10).squareRoot()
                view = SIMD3(m8 * inverse, m9 * inverse, -m10 * inverse)
            case .material(let m):
                material = m
            case .draw(let meshIndex, let drawMode, let matrix):
                if mode != drawMode { flush(); mode = drawMode }
                guard let mesh = meshes[meshIndex] else { continue }
                let m = Self.multiply(matrix, camera)
                // The whole mesh's vertices once; a triangle takes three of them.
                let vertices: [Vertex] = zip(mesh.positions, mesh.normals).map { position, normal in
                    let (x, y, z) = (position.x, position.y, position.z)
                    let ex = x * m[0] + y * m[4] + z * m[8] + m[12]
                    let ey = x * m[1] + y * m[5] + z * m[9] + m[13]
                    let ez = -(x * m[2] + y * m[6] + z * m[10] + m[14])
                    let tx = normal.x * m[0] + normal.y * m[4] + normal.z * m[8]
                    let ty = normal.x * m[1] + normal.y * m[5] + normal.z * m[9]
                    let tz = -(normal.x * m[2] + normal.y * m[6] + normal.z * m[10])
                    let inverse = Self.reciprocalSquareRoot(tx * tx + ty * ty + tz * tz)
                    let n = SIMD3(tx * inverse, ty * inverse, tz * inverse)
                    let oow = 1 / ez
                    let sx = ((ex * oow * scale + 320) + Self.snapMagic) - Self.snapMagic
                    let sy = ((ey * oow * scale + 240) + Self.snapMagic) - Self.snapMagic
                    // The environment picture: where the normal from the vertex meets the sphere of radius 400.
                    let p = SIMD3(ex, ey, ez)
                    let a = simd_dot(n, n), b = 2 * simd_dot(n, p), c = simd_dot(p, p) - 160000
                    let discriminant = b * b - 4 * a * c
                    var s: Float = 0, t: Float = 0
                    if discriminant > 0 {
                        let hit = (discriminant.squareRoot() - b) / (2 * a)
                        s = ((ex + hit * n.x) / 400 + 1) * 0.5 * 409.6
                        t = ((ey + hit * n.y) / 400 + 1) * 0.5 * 409.6
                    }
                    let diffuse = simd_dot(n, light)
                    let reflected = 2 * diffuse * n - light
                    let specularBase = simd_dot(reflected, view) * Self.reciprocalSquareRoot(simd_dot(reflected, reflected))
                    var specular: Float = 0
                    if specularBase > 0 { let s2 = specularBase * specularBase, s4 = s2 * s2; specular = s4 * s4 }
                    let shade = min(255, 255 * (max(diffuse, 0) + specular) + 16)
                    return Vertex(x: sx, y: sy, oow: oow, shade: shade, s: s, t: t)
                }
                for triangle in mesh.triangles {
                    let v = [vertices[triangle.x], vertices[triangle.y], vertices[triangle.z]]
                    let area = (v[2].y - v[1].y) * (v[0].x - v[1].x) - (v[2].x - v[1].x) * (v[0].y - v[1].y)
                    guard area < 0 else { continue }
                    output.append(.polygon(material: material, vertices: v))
                    for i in 0..<3 { enqueue(v[i], v[(i + 1) % 3]) }
                }
            }
        }
        if index < 32 { output.append(.fade(alpha: index < 24 ? 1 : 1 - Float(index - 24) * 0.125)) }
        flush()
        return output
    }

    // MARK: - the whole show

    /// Frames the animation shows before it fades out: the 90 of the stream and frame 89 twice more.
    public var shownFrames: Int { frameCount + 2 }
    /// Steps of the fade-out, each 1/30 s.
    public static let fadeSteps = 60
    /// Seconds from the first picture to black.
    public var duration: Double { Double(shownFrames + Self.fadeSteps) / Double(framesPerSecond) }

    /// The alpha of the black quad in fade-out step `n`.
    public static func fadeOutAlpha(step n: Int) -> Float { n <= 0 ? 0 : 1.7 * Float(n - 1) / 255 }
}

/// A software Glide: draws a splash frame's primitives into a 640 x 480 picture the way the Voodoo would (W buffer, bilinear textures wrapping, texture times shade, 1 pixel wide anti-aliased lines).
public final class SplashRasterizer {
    public static let width = SplashAnimation.width
    public static let height = SplashAnimation.height
    /// Red, green and blue, 0...255, row by row from the top.
    public private(set) var pixels: [SIMD3<Float>]
    private var depth: [Float]
    private let animation: SplashAnimation

    public init(animation: SplashAnimation) {
        self.animation = animation
        pixels = [SIMD3<Float>](repeating: .zero, count: Self.width * Self.height)
        depth = [Float](repeating: 0, count: Self.width * Self.height)
    }

    public func clear() {
        for i in pixels.indices { pixels[i] = .zero; depth[i] = 0 }
    }

    /// Draws one stream frame on black.
    public func draw(frame index: Int) {
        clear()
        for primitive in animation.primitives(frame: index) {
            switch primitive {
            case .polygon(let material, let vertices): fill(vertices, texture: texture(of: material))
            case .line(let material, let from, let to): line(from, to, texture: texture(of: material))
            case .fade(let alpha): fade(alpha: alpha, depthValue: 1)
            }
        }
    }

    /// Darkens the whole picture by `alpha` (what the quad does); `depthValue` is what it writes into the depth buffer (nil: the picture is just faded).
    public func fade(alpha: Float, depthValue: Float?) {
        for i in pixels.indices {
            if let depthValue {
                guard depthValue >= depth[i] else { continue }
                depth[i] = depthValue
            }
            pixels[i] *= 1 - alpha
        }
    }

    private func texture(of material: Int) -> SplashAnimation.Texture? {
        guard animation.materials.indices.contains(material) else { return nil }
        let index = animation.materials[material].texture
        return animation.textures.indices.contains(index) ? animation.textures[index] : nil
    }

    /// Bilinear, wrapping; `s`, `t` in units of a 256-wide picture.
    private func sample(_ texture: SplashAnimation.Texture?, s: Float, t: Float) -> SIMD3<Float> {
        guard let texture else { return SIMD3(repeating: 255) }
        let u = s / 256 * Float(texture.width) - 0.5, v = t / 256 * Float(texture.height) - 0.5
        let (u0, v0) = (Int(u.rounded(.down)), Int(v.rounded(.down)))
        let (fu, fv) = (u - Float(u0), v - Float(v0))
        func texel(_ x: Int, _ y: Int) -> SIMD3<Float> {
            let p = texture.pixels[(((y % texture.height) + texture.height) % texture.height) * texture.width + (((x % texture.width) + texture.width) % texture.width)]
            return SIMD3(Float((p >> 11) & 31) * 255 / 31, Float((p >> 5) & 63) * 255 / 63, Float(p & 31) * 255 / 31)
        }
        let top = texel(u0, v0) * (1 - fu) + texel(u0 + 1, v0) * fu
        let bottom = texel(u0, v0 + 1) * (1 - fu) + texel(u0 + 1, v0 + 1) * fu
        return top * (1 - fv) + bottom * fv
    }

    /// Glide's origin is the lower left corner; the pictures here are top-down.
    private func row(_ y: Int) -> Int { Self.height - 1 - y }

    private func fill(_ v: [SplashAnimation.Vertex], texture: SplashAnimation.Texture?) {
        guard v.count >= 3 else { return }
        for i in 1..<(v.count - 1) { triangle(v[0], v[i], v[i + 1], texture: texture) }
    }

    private func triangle(_ a: SplashAnimation.Vertex, _ b: SplashAnimation.Vertex, _ c: SplashAnimation.Vertex, texture: SplashAnimation.Texture?) {
        let minX = max(0, Int(min(a.x, b.x, c.x).rounded(.down))), maxX = min(Self.width - 1, Int(max(a.x, b.x, c.x).rounded(.up)))
        let minY = max(0, Int(min(a.y, b.y, c.y).rounded(.down))), maxY = min(Self.height - 1, Int(max(a.y, b.y, c.y).rounded(.up)))
        guard minX <= maxX, minY <= maxY else { return }
        let area = (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
        guard area != 0 else { return }
        // Attributes by screen position: oow and shade linear, the picture coordinates divided by w.
        let sa = a.s * a.oow, ta = a.t * a.oow, sb = b.s * b.oow, tb = b.t * b.oow, sc = c.s * c.oow, tc = c.t * c.oow
        for y in minY...maxY {
            for x in minX...maxX {
                let px = Float(x) + 0.5, py = Float(y) + 0.5
                let w0 = ((b.x - px) * (c.y - py) - (c.x - px) * (b.y - py)) / area
                let w1 = ((c.x - px) * (a.y - py) - (a.x - px) * (c.y - py)) / area
                let w2 = 1 - w0 - w1
                // The edges belong to the pixel centres on one side (a little slack keeps the seams shut).
                guard w0 >= -1e-4, w1 >= -1e-4, w2 >= -1e-4 else { continue }
                let oow = w0 * a.oow + w1 * b.oow + w2 * c.oow
                let index = row(y) * Self.width + x
                guard oow >= depth[index] * (1 - 1e-5) else { continue }
                let shade = (w0 * a.shade + w1 * b.shade + w2 * c.shade) / 255
                let s = (w0 * sa + w1 * sb + w2 * sc) / oow, t = (w0 * ta + w1 * tb + w2 * tc) / oow
                pixels[index] = simd_clamp(sample(texture, s: s, t: t) * shade, SIMD3(repeating: 0), SIMD3(repeating: 255))
                depth[index] = oow
            }
        }
    }

    /// A line one pixel wide, anti-aliased by coverage, depth tested but written only where it covers fully.
    private func line(_ a: SplashAnimation.Vertex, _ b: SplashAnimation.Vertex, texture: SplashAnimation.Texture?) {
        let dx = b.x - a.x, dy = b.y - a.y
        let steep = abs(dy) > abs(dx)
        let length = max(abs(dx), abs(dy))
        guard length > 0 else { return }
        let sa = a.s * a.oow, ta = a.t * a.oow, sb = b.s * b.oow, tb = b.t * b.oow
        // Walk the major axis one pixel at a time.
        let first = Int(((steep ? min(a.y, b.y) : min(a.x, b.x))).rounded(.down)), last = Int(((steep ? max(a.y, b.y) : max(a.x, b.x))).rounded(.down))
        for major in first...last {
            let centre = Float(major) + 0.5
            let along = steep ? (centre - a.y) / dy : (centre - a.x) / dx
            guard along >= -0.5 / length, along <= 1 + 0.5 / length else { continue }
            let f = min(max(along, 0), 1)
            let minor = steep ? a.x + dx * f : a.y + dy * f
            let oow = a.oow + (b.oow - a.oow) * f
            let shade = (a.shade + (b.shade - a.shade) * f) / 255
            let s = (sa + (sb - sa) * f) / oow, t = (ta + (tb - ta) * f) / oow
            let colour = simd_clamp(sample(texture, s: s, t: t) * shade, SIMD3(repeating: 0), SIMD3(repeating: 255))
            let base = Int((minor - 0.5).rounded(.down))
            for k in 0..<2 {
                let cell = base + k
                let coverage = max(0, 1 - abs(minor - (Float(cell) + 0.5)))
                guard coverage > 0 else { continue }
                let (x, y) = steep ? (cell, major) : (major, cell)
                guard x >= 0, x < Self.width, y >= 0, y < Self.height else { continue }
                let index = row(y) * Self.width + x
                guard oow >= depth[index] * (1 - 1e-4) else { continue }
                pixels[index] = pixels[index] * (1 - coverage) + colour * coverage
            }
        }
    }

    /// The picture as BGRA bytes.
    public func bgra() -> [UInt8] {
        var bytes = [UInt8](repeating: 255, count: pixels.count * 4)
        for (i, p) in pixels.enumerated() {
            bytes[4 * i] = UInt8(max(0, min(255, p.z.rounded()))); bytes[4 * i + 1] = UInt8(max(0, min(255, p.y.rounded()))); bytes[4 * i + 2] = UInt8(max(0, min(255, p.x.rounded())))
        }
        return bytes
    }
}

/// The splash over time: the 92 frames at 30 a second, then the fade-out in two alternating buffers. `pictures` renders each distinct picture once.
public final class SplashPlayer {
    public let animation: SplashAnimation
    private let rasterizer: SplashRasterizer
    private var shown = -1
    private var cached: [UInt8] = []
    /// Frame 89's picture and the two buffers of the fade-out.
    private var last: [SIMD3<Float>] = []
    private var buffers: [[SIMD3<Float>]] = []
    private var fadeStep = -1

    public init(animation: SplashAnimation) {
        self.animation = animation
        rasterizer = SplashRasterizer(animation: animation)
    }

    public var duration: Double { animation.duration }

    /// The picture at `time` seconds from the start, BGRA 640 x 480; nil after the end.
    public func picture(at time: Double) -> [UInt8]? {
        let step = Int((time * Double(animation.framesPerSecond)).rounded(.down))
        guard step >= 0, step < animation.shownFrames + SplashAnimation.fadeSteps else { return nil }
        if step < animation.shownFrames {
            if shown != step {
                rasterizer.draw(frame: min(step, animation.frameCount - 1))
                cached = rasterizer.bgra()
                shown = step
                if step >= animation.frameCount - 1 { last = rasterizer.pixels }
            }
            return cached
        }
        if last.isEmpty { rasterizer.draw(frame: animation.frameCount - 1); last = rasterizer.pixels }
        let n = step - animation.shownFrames
        if fadeStep != n {
            if buffers.isEmpty { buffers = [last, last] }
            // Steps already taken are replayed in order, so jumping ahead gives the same picture.
            if fadeStep < 0 || n < fadeStep { buffers = [last, last]; fadeStep = -1 }
            for i in (fadeStep + 1)...n { for k in buffers[i % 2].indices { buffers[i % 2][k] *= 1 - SplashAnimation.fadeOutAlpha(step: i) } }
            fadeStep = n
            var bytes = [UInt8](repeating: 255, count: buffers[0].count * 4)
            for (i, p) in buffers[n % 2].enumerated() {
                bytes[4 * i] = UInt8(max(0, min(255, p.z.rounded()))); bytes[4 * i + 1] = UInt8(max(0, min(255, p.y.rounded()))); bytes[4 * i + 2] = UInt8(max(0, min(255, p.x.rounded())))
            }
            cached = bytes
            shown = -1
        }
        return cached
    }
}
