import Foundation
import simd

/// The scene's triangles for a ray test: what the executable's collision vector (`_E3D_set_collision_vector`, `0x403e90`, then the walk over the scene's objects in `0x453490`) asks of the scene. Used for "can the camera's eye see this point".
public struct RayScene: Sendable {
    private let triangles: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)]

    public init(_ mesh: RenderMesh) {
        var list: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []
        list.reserveCapacity(mesh.indices.count / 3)
        var i = 0
        while i + 2 < mesh.indices.count {
            list.append((mesh.vertices[Int(mesh.indices[i])].position, mesh.vertices[Int(mesh.indices[i + 1])].position, mesh.vertices[Int(mesh.indices[i + 2])].position))
            i += 3
        }
        triangles = list
    }

    public init() { triangles = [] }

    /// A scene made of the given triangles (tests).
    public init(triangles: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)]) { self.triangles = triangles }

    /// The distance along `direction` (a unit vector) to the nearest triangle (Moller-Trumbore, both sides), if it is within `limit`.
    public func nearestHit(from origin: SIMD3<Float>, direction: SIMD3<Float>, within limit: Float = .infinity) -> Float? {
        var best: Float?
        for (a, b, c) in triangles {
            let e1 = b - a, e2 = c - a
            let p = simd_cross(direction, e2)
            let det = simd_dot(e1, p)
            guard abs(det) > 1e-9 else { continue }
            let inverse = 1 / det
            let t0 = origin - a
            let u = simd_dot(t0, p) * inverse
            guard u >= 0, u <= 1 else { continue }
            let q = simd_cross(t0, e1)
            let v = simd_dot(direction, q) * inverse
            guard v >= 0, u + v <= 1 else { continue }
            let t = simd_dot(e2, q) * inverse
            if t > 0.01, t < limit, t < (best ?? .infinity) { best = t }
        }
        return best
    }

    /// Whether nothing of the scene stands between `from` and `to`.
    public func isClear(from: SIMD3<Float>, to: SIMD3<Float>) -> Bool {
        let d = to - from
        let length = simd_length(d)
        guard length > 1 else { return true }
        return nearestHit(from: from, direction: d / length, within: length) == nil
    }
}
