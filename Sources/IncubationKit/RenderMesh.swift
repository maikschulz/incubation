import Foundation
import simd

/// One GPU vertex: position (y up), a unit normal, a flat colour, and for textured polygons a texture
/// coordinate (0...1 across the picture) and the picture's index in its world's texture list (-1: none).
///
/// The layout is shared with the Metal shader: 64 bytes, `float3` members on 16-byte boundaries.
public struct MeshVertex: Sendable, Equatable {
    public var position: SIMD3<Float>
    public var normal: SIMD3<Float>
    public var color: SIMD3<Float>
    public var uv: SIMD2<Float> = .zero
    public var texture: Int32 = -1
    /// 1: the picture is sampled clamped to its edges (the sky box, whose faces must not bleed into each other), 2: the same, black see-through (effect sheets), 3: repeated but not lit (a planet), 4: repeated and lit with black see-through (a character's picture, an atlas drawn on black), 5: repeated and lit, back faces not drawn (a cut-scene's set piece), 0: repeated and lit, both sides.
    public var clampsEdges: Int32 = 0

    public init(position: SIMD3<Float>, normal: SIMD3<Float>, color: SIMD3<Float>, uv: SIMD2<Float> = .zero, texture: Int32 = -1) {
        self.position = position
        self.normal = normal
        self.color = color
        self.uv = uv
        self.texture = texture
    }
}

/// Triangles ready to upload: every polygon becomes a fan of triangles with its own flat colour and normal.
public struct RenderMesh: Sendable, Equatable {
    public var vertices: [MeshVertex] = []
    public var indices: [UInt32] = []
    /// The stretches of `indices` that belong to models the engine's ray passes through (`Prototype.blocksSight`).
    public var unseen: [Range<Int>] = []

    public init() {}

    public var boundsMin: SIMD3<Float> {
        vertices.reduce(SIMD3<Float>(repeating: .infinity)) { simd_min($0, $1.position) }
    }

    public var boundsMax: SIMD3<Float> {
        vertices.reduce(SIMD3<Float>(repeating: -.infinity)) { simd_max($0, $1.position) }
    }

    /// Appends `prototype` placed at `offset` (a scene position: x right, y down, z forward). Object
    /// vertices use another system, x right, **y forward, z up** (worked out from the level scenes, whose
    /// floor tiles are thin along z and whose walls end exactly at the map edge along y), so the renderer
    /// gets `(x + dx, z - dy, y + dz)`; polygons are flat-shaded with the grey (or colour) stored in their colour word.
    public mutating func append(_ prototype: Prototype, at offset: SIMD3<Int> = .zero, skippingAbove ceiling: Float? = nil) {
        append(prototype, skippingAbove: ceiling) { v in
            // Object space is x right, y forward, z up; the scene offset is x right, y down, z forward.
            SIMD3(Float(Int(v.x) + offset.x), Float(Int(v.z) - offset.y), Float(Int(v.y) + offset.z))
        }
    }

    /// Appends `prototype` with every vertex (object space, x right, y forward, z up) mapped to renderer
    /// space (x right, y up, z forward) by `map`; characters use this to place a part with its bone's transform.
    public mutating func append(_ prototype: Prototype, skippingAbove ceiling: Float? = nil, mapping map: (SIMD3<Int32>) -> SIMD3<Float>) {
        // The polygons that stay, with their points and the normal of their plane (Newell's method: robust for any planar polygon, however it is wound).
        var kept: [(polygon: Polygon, points: [SIMD3<Float>], normal: SIMD3<Float>)] = []
        for polygon in prototype.polygons {
            let points = polygon.vertexIndices.map { map(prototype.vertices[$0]) }
            if let ceiling, points.reduce(0, { $0 + $1.y }) / Float(points.count) > ceiling, !Self.isColumnFace(points) { continue }
            var normal = SIMD3<Float>(repeating: 0)
            for i in 0..<points.count {
                let a = points[i], b = points[(i + 1) % points.count]
                normal += SIMD3((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y))
            }
            let length = simd_length(normal)
            kept.append((polygon, points, length > 0 ? normal / length : SIMD3(0, 1, 0)))
        }
        // The engine lights the corners, not the faces: its shading routines are Gouraud ones (`Eng3d.dll`: `transform_gouraud_vectors` takes a vector for every corner, rotates it and shades it by the
        // dot product with one global light vector, plus a little ambient light; the object files here carry only the planes' normals, so a corner's vector is taken as the mean of the planes that meet there).
        // Planes more than about 75 degrees apart are an edge (a crate, a wall) and stay sharp; the gentler turns of a body, a planet or a pipe are smoothed.
        struct Corner: Hashable { let x: Int32, y: Int32, z: Int32 }
        var around: [Corner: [Int]] = [:]
        for (index, entry) in kept.enumerated() {
            for vertex in entry.polygon.vertexIndices { let v = prototype.vertices[vertex]; around[Corner(x: v.x, y: v.y, z: v.z), default: []].append(index) }
        }
        // **A textured polygon is not tinted by its colour word.** Read in `ENG3DFX.DLL`: every textured kind (8 `MT_text`, 16 `MT_text_persp`, 20 `MT_text_mask`, 24, 28, 32 `MT_text_alpha_minus`, 36) stores the word and draws through `0x40c7ab`, which never reads it (colour combine: the texture alone).
        // The user's screenshots first showed it for kind 16: the docks of `Enter the Power Station` (all 24 polygons 0x0800, R = 1 of 31) are lit like the platforms (0x7BEF), and the
        // building facades of `Way to the Power Station` (L064/L066EE00, 0x18A1, 0x10C2, 0x20C2) show their windows, where the multiplying tint drew them as flat brown; the real tube lid is not the dark red its 0x3800 would give. About one
        // textured polygon in ten carries such a word. Flat polygons (kind 0) still show it.
        let untinted = SIMD3<Float>(repeating: 0.5)
        var added = Set<[Int]>()
        let firstIndex = indices.count
        defer { if !prototype.blocksSight, indices.count > firstIndex { unseen.append(firstIndex..<indices.count) } }
        for entry in kept {
            let polygon = entry.polygon, points = entry.points
            // Type 12 is the engine's see-through flat polygon (`MT_poly_transp`, class 1 of the flush): its colour is added to what lies behind (`ENG3DFX.DLL` `0x4028e8`: `grAlphaBlendFunction(ONE, ONE, ONE, ZERO)`,
            // no depth write). The engine draws only the side that faces the eye, so of two polygons back to back one is kept here: both would add the colour twice.
            let seeThrough = polygon.kind == 12 && polygon.material < 0 && polygon.color != 0
            if seeThrough, !added.insert(polygon.vertexIndices.sorted()).inserted { continue }
            let color = polygon.color == 0 || polygon.kind == 16 || (polygon.material != 0 && Self.textureOnlyKinds.contains(polygon.kind)) ? untinted : Self.color(fromRGB565: polygon.kind == 28 ? 0x7BEF : polygon.color)   // a glowing polygon shows its picture as it is
            let first = UInt32(vertices.count)
            // Textured polygons (colour word 0) name their picture in `material` and store texture
            // coordinates as 15-bit fixed point: 32768 is the full width or height of the 256 x 256 picture.
            let texture = polygon.material
            for (corner, point) in points.enumerated() {
                let uv = SIMD2(Float(polygon.textureCoordinates[corner].u), Float(polygon.textureCoordinates[corner].v)) / Self.textureUnit
                let v = prototype.vertices[polygon.vertexIndices[corner]]
                var smooth = SIMD3<Float>(repeating: 0)
                for other in around[Corner(x: v.x, y: v.y, z: v.z)] ?? [] where simd_dot(kept[other].normal, entry.normal) > Self.creaseCosine { smooth += kept[other].normal }
                let length = simd_length(smooth)
                vertices.append(MeshVertex(position: point, normal: length > 0 ? smooth / length : entry.normal, color: color, uv: uv, texture: texture))
                // The polygon record's type word 28 marks the glowing ones (the `licht` sheet's light strips, beams and flames on black, every polygon of `L049`, the beam cones): drawn unlit and added to what lies behind (mode 6, the engine's `alpha_plus`: Glide `grAlphaBlendFunction(ONE, ONE, ONE, ZERO)`, `ENG3DFX.DLL` `0x402901`).
                if polygon.kind == 28 || seeThrough { vertices[vertices.count - 1].clampsEdges = 6 }
                // Type 20 is the engine's masked draw (black texels are skipped, `ENG3DFX.DLL`'s masked list `0x40c7ab`).
                if polygon.kind == 20 { vertices[vertices.count - 1].clampsEdges = 7 }
                // Type 32 is the engine's `alpha_minus` (class 3 of the flush, `ENG3DFX.DLL` `0x40ba3c`): the picture inverted and multiplied into what lies behind, last of all and without writing depth (mode 8).
                if polygon.kind == 32, texture != 0 { vertices[vertices.count - 1].clampsEdges = 8 }
            }
            for i in 1..<(points.count - 1) { indices += [first, first + UInt32(i), first + UInt32(i + 1)] }
        }
    }

    /// The polygon kinds the engine draws as their picture alone (`ENG3DFX.DLL` `0x40c7ab`); the colour word of these is never used. A polygon with no picture (material 0) keeps its word.
    static let textureOnlyKinds: Set<Int> = [8, 20, 24, 32, 36]

    /// A face of a tall column (`_C_101`'s lattice pillars, 0...25,600 high): an upright face that stands on the floor and is narrow. Roofs and the wide walls of the halls above the ceiling stay out.
    static func isColumnFace(_ points: [SIMD3<Float>]) -> Bool {
        guard points.count >= 3, let low = points.map(\.y).min(), let high = points.map(\.y).max(), low < 1000, high - low > 4000 else { return false }
        let xs = points.map(\.x), zs = points.map(\.z)
        let width = ((xs.max()! - xs.min()!) * (xs.max()! - xs.min()!) + (zs.max()! - zs.min()!) * (zs.max()! - zs.min()!)).squareRoot()
        return width < 2400
    }

    /// Two planes whose normals are closer than this (cosine of 75 degrees) share their corners' light.
    public static let creaseCosine: Float = 0.25

    /// Texture coordinates are stored in 1/32768ths of the picture.
    public static let textureUnit: Float = 32768

    /// The grey a textured polygon is drawn in when no textures are available.
    public static let texturedPlaceholder = SIMD3<Float>(repeating: 0.5)

    /// Appends all of another mesh.
    public mutating func append(_ other: RenderMesh) {
        let base = UInt32(vertices.count), shift = indices.count
        unseen += other.unseen.map { ($0.lowerBound + shift)..<($0.upperBound + shift) }
        vertices += other.vertices
        indices += other.indices.map { $0 + base }
    }

    /// Appends one flat quad (y up). The corners go counter-clockwise seen from the side the normal points to.
    ///
    /// With `texture` (a picture index) and `uv` (one coordinate per corner, 0...1 across the picture) the quad is textured, and
    /// `color` then tints the picture (mid grey leaves it as it is).
    public mutating func appendQuad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, color: SIMD3<Float>,
                                    texture: Int32 = -1, uv: [SIMD2<Float>] = []) {
        let normal = simd_normalize(simd_cross(b - a, d - a))
        let first = UInt32(vertices.count)
        for (corner, point) in [a, b, c, d].enumerated() {
            vertices.append(MeshVertex(position: point, normal: normal, color: color, uv: uv.indices.contains(corner) ? uv[corner] : .zero, texture: texture))
        }
        indices += [first, first + 1, first + 2, first, first + 2, first + 3]
    }

    /// Appends the top and the four sides of an axis-aligned box (no bottom).
    public mutating func appendBox(min low: SIMD3<Float>, max high: SIMD3<Float>, color: SIMD3<Float>) {
        let (x0, y0, z0, x1, y1, z1) = (low.x, low.y, low.z, high.x, high.y, high.z)
        appendQuad(SIMD3(x0, y1, z0), SIMD3(x0, y1, z1), SIMD3(x1, y1, z1), SIMD3(x1, y1, z0), color: color)   // top
        appendQuad(SIMD3(x0, y0, z0), SIMD3(x1, y0, z0), SIMD3(x1, y1, z0), SIMD3(x0, y1, z0), color: color)   // -z
        appendQuad(SIMD3(x1, y0, z1), SIMD3(x0, y0, z1), SIMD3(x0, y1, z1), SIMD3(x1, y1, z1), color: color)   // +z
        appendQuad(SIMD3(x0, y0, z1), SIMD3(x0, y0, z0), SIMD3(x0, y1, z0), SIMD3(x0, y1, z1), color: color)   // -x
        appendQuad(SIMD3(x1, y0, z0), SIMD3(x1, y0, z1), SIMD3(x1, y1, z1), SIMD3(x1, y1, z0), color: color)   // +x
    }

    public static func color(fromRGB565 value: UInt16) -> SIMD3<Float> {
        SIMD3(Float((value >> 11) & 0x1F) / 31, Float((value >> 5) & 0x3F) / 63, Float(value & 0x1F) / 31)
    }
}
