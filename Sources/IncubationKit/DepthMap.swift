import simd

/// The view depth of the nearest solid triangle behind every pixel of a picture, for the sprites painted over it: the engine draws a sprite after the solid polygons with the depth test on, all four of its corners at
/// the depth of its centre less a quarter of its width (`ENG3DFX` `0x40a6cf`), so a building hides just the part of a puff it covers.
public struct DepthMap: Sendable {
    public let width: Int, height: Int
    /// 1 / view depth of the nearest surface, 0 where there is none (larger is nearer, and it runs linearly across a triangle on the screen).
    private var nearness: [Float]

    /// The engine's front clip (`Eng3d.dll` `[0x414fe8]`).
    static let near: Float = 256

    /// `viewProjection` takes a world point to clip space with the view depth in w.
    public init(width: Int, height: Int, viewProjection: simd_float4x4, triangles: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)]) {
        self.width = width
        self.height = height
        nearness = [Float](repeating: 0, count: width * height)
        for (a, b, c) in triangles {
            let corners = [a, b, c].map { viewProjection * SIMD4($0.x, $0.y, $0.z, 1) }
            // Cut at the front clip: a corner behind it is replaced by the points where its two edges cross.
            var kept: [SIMD4<Float>] = []
            for i in 0..<3 {
                let p = corners[i], q = corners[(i + 1) % 3]
                if p.w >= Self.near { kept.append(p) }
                if (p.w >= Self.near) != (q.w >= Self.near) { kept.append(p + (q - p) * ((Self.near - p.w) / (q.w - p.w))) }
            }
            guard kept.count >= 3 else { continue }
            let screen = kept.map { SIMD3<Float>(($0.x / $0.w * 0.5 + 0.5) * Float(width), (0.5 - $0.y / $0.w * 0.5) * Float(height), 1 / $0.w) }
            for i in 1..<(screen.count - 1) { fill(screen[0], screen[i], screen[i + 1]) }
        }
    }

    private mutating func fill(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
        let area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        guard abs(area) > 1e-6 else { return }
        let low = simd_max(simd_min(a, simd_min(b, c)), SIMD3(0, 0, 0)), high = simd_min(simd_max(a, simd_max(b, c)), SIMD3(Float(width), Float(height), .infinity))
        guard low.x < high.x, low.y < high.y else { return }
        for y in Int(low.y)..<Int(high.y.rounded(.up)) {
            for x in Int(low.x)..<Int(high.x.rounded(.up)) {
                let p = SIMD2(Float(x) + 0.5, Float(y) + 0.5)
                // The three edge functions, divided by the area so that either winding counts.
                let u = ((c.x - b.x) * (p.y - b.y) - (c.y - b.y) * (p.x - b.x)) / area
                let v = ((a.x - c.x) * (p.y - c.y) - (a.y - c.y) * (p.x - c.x)) / area
                let w = 1 - u - v
                guard u >= 0, v >= 0, w >= 0 else { continue }
                let value = u * a.z + v * b.z + w * c.z
                if value > nearness[y * width + x] { nearness[y * width + x] = value }
            }
        }
    }

    /// Whether something at pixel (x, y) is nearer to the eye than `depth`; false outside the picture.
    public func hides(depth: Float, x: Int, y: Int) -> Bool {
        guard x >= 0, y >= 0, x < width, y < height, depth > 0 else { return false }
        return nearness[y * width + x] * depth > 1
    }
}
