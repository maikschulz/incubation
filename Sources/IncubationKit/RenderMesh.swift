import Foundation
import simd

/// One GPU vertex: position (y up), a unit normal and a flat colour.
public struct MeshVertex: Sendable, Equatable {
    public var position: SIMD3<Float>
    public var normal: SIMD3<Float>
    public var color: SIMD3<Float>
}

/// Triangles ready to upload: every polygon becomes a fan of triangles with its own flat colour and normal.
public struct RenderMesh: Sendable, Equatable {
    public var vertices: [MeshVertex] = []
    public var indices: [UInt32] = []

    public init() {}

    public var boundsMin: SIMD3<Float> {
        vertices.reduce(SIMD3<Float>(repeating: .infinity)) { simd_min($0, $1.position) }
    }

    public var boundsMax: SIMD3<Float> {
        vertices.reduce(SIMD3<Float>(repeating: -.infinity)) { simd_max($0, $1.position) }
    }

    /// Appends `prototype` placed at `offset`. The scene's y axis points down and the renderer's up, so y
    /// is negated; polygons are flat-shaded with the grey (or colour) stored in their colour word.
    public mutating func append(_ prototype: Prototype, at offset: SIMD3<Int> = .zero) {
        for polygon in prototype.polygons {
            let points = polygon.vertexIndices.map { index -> SIMD3<Float> in
                let v = prototype.vertices[index]
                return SIMD3(Float(Int(v.x) + offset.x), -Float(Int(v.y) + offset.y), Float(Int(v.z) + offset.z))
            }
            // Newell's method: robust for any planar polygon, however it is wound.
            var normal = SIMD3<Float>(repeating: 0)
            for i in 0..<points.count {
                let a = points[i], b = points[(i + 1) % points.count]
                normal += SIMD3((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y))
            }
            let length = simd_length(normal)
            normal = length > 0 ? normal / length : SIMD3(0, 1, 0)

            let color = polygon.color == 0 ? Self.texturedPlaceholder : Self.color(fromRGB565: polygon.color)
            let first = UInt32(vertices.count)
            for point in points { vertices.append(MeshVertex(position: point, normal: normal, color: color)) }
            for i in 1..<(points.count - 1) { indices += [first, first + UInt32(i), first + UInt32(i + 1)] }
        }
    }

    /// Polygons with colour word 0 are textured (their look comes from the texture, which is not decoded
    /// yet). They are drawn in this grey so their shape shows.
    public static let texturedPlaceholder = SIMD3<Float>(repeating: 0.5)

    /// Appends one flat quad (y up). The corners go counter-clockwise seen from the side the normal points to.
    public mutating func appendQuad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, color: SIMD3<Float>) {
        let normal = simd_normalize(simd_cross(b - a, d - a))
        let first = UInt32(vertices.count)
        for point in [a, b, c, d] { vertices.append(MeshVertex(position: point, normal: normal, color: color)) }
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
