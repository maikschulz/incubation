import Foundation

public enum ObjectLibraryError: Error, Equatable, CustomStringConvertible {
    case badDirectory(String)
    case notFound(String)
    case truncated(String)
    /// Objects that do not follow the common layout (billboards and effects such as fire and panels).
    case unsupportedLayout(String)

    public var description: String {
        switch self {
        case .badDirectory(let reason): "bad object directory: \(reason)"
        case .notFound(let name): "no object named \(name)"
        case .truncated(let name): "object \(name) is truncated"
        case .unsupportedLayout(let name): "object \(name) does not use the standard mesh layout"
        }
    }
}

/// One texture coordinate pair of a polygon corner, as stored (unscaled 16-bit values).
public struct TextureCoordinate: Sendable, Equatable {
    public let u: UInt16
    public let v: UInt16
}

public struct Polygon: Sendable, Equatable {
    /// Signed index of the polygon's plane in the object's plane list (the sign is the side).
    public let planeID: Int
    /// Distance of the plane from the origin, in object units.
    public let planeDistance: Int
    /// The record's type word, the drawing kind (`Eng3d.dll` `0x40508c`, docs/reference/rendering.md): 0 flat, 4 Gouraud, 8 and 16 textured, 12 and 24 transparent, 20 masked (colour keyed), 28 added light, 32 darkening.
    public let kind: Int
    /// A 16-bit RGB565 colour: 0 or a tint. Mid grey (0x7BEF, about 0.5) is the usual value for level
    /// geometry, so it works as a tint that is neutral at 0.5 (the renderer multiplies the picture by
    /// `2 * colour`); 0 stands for "no tint". Used on its own it is a reasonable flat shade.
    public let color: UInt16
    /// The last 4 bytes of the record: the **index of the polygon's picture** in the world's
    /// `Textures/texture.dir` (0-based). Its maximum over a world stays below the picture count
    /// (A00: 59 of 61, D00: 36 of 37), and rendering the level and object polygons with it gives the
    /// right art (skylines on the sky box, machinery panels on the crates).
    public let material: Int32
    /// Indices into `Prototype.vertices`, in drawing order.
    public let vertexIndices: [Int]
    public let textureCoordinates: [TextureCoordinate]
}

/// A 3D object ("prototype", `*.3DI`): a vertex list and flat polygons. Vertices are signed 32-bit
/// object-space coordinates: **x right, y forward, z up** (not the scene's position system; see `RenderMesh.append`).
public struct Prototype: Sendable, Equatable {
    public let name: String
    public let radius: Int
    public let boundsMin: SIMD3<Int32>
    public let boundsMax: SIMD3<Int32>
    public let vertices: [SIMD3<Int32>]
    public let polygons: [Polygon]
    /// For a door: the vertices with its leaves raised into the closed position. The file stores them retracted, below the floor
    /// (the leaves of `L100EA00` span z -3,164 ... 473, and raised by 3,200 they span 36 ... 3,673, exactly the object's box).
    /// `vertices` is then the open door. Nil for everything else.
    public var closedVertices: [SIMD3<Int32>]? = nil

    /// A moving part that turns about its own origin: the last block of vertices (from `firstVertex` on), whose coordinates are relative to its origin, which lies at `offset` in the object (the record
    /// before the end of the file: the offset's three s32, the block's first vertex index, its first plane's index and a 0). The supply crate's lid and the ammunition boxes' lid are one; in the executable it is the first
    /// moving part, whose angles are the record's words +0x26, +0x28, +0x2a (`0x410780` turns the first for a box's lid).
    public struct Part: Sendable, Equatable {
        public var firstVertex: Int
        public var offset: SIMD3<Int32>
    }
    public var part: Part? = nil
    /// A fire model's flame cards (`A_FIRE1`...`A_FIRE3`): the part records at the end of the file (s32 x, y, z, first vertex, first plane, 0, one for each moving part; the engine turns a part by the three angle words of the scene object's record, +0x26... for the
    /// first, +0x2c... for the second), each part being one vertex block of the file. Their vertices are relative to the part's origin (the glow quad stands at the pivot's height: 80, 120 and 200 in the three models), the
    /// scene-object loop of `0x407100` gives the fire's two parts a new random z angle every draw (kind 1, `0x4071af`), which is the flicker. Empty for every other model.
    public struct TurningPart: Sendable, Equatable {
        public var vertices: Range<Int>
        public var pivot: SIMD3<Int32>
    }
    public var turningParts: [TurningPart] = []
    /// A wall lever (`L109EX00`, the console with the arrow display and the handle in front of it): its one moving part is the handle, which the lever animation (`0x416ad0`) turns 80 angle words a draw for 10 draws, 800 in all (70 degrees), about the x axis through the
    /// part's origin; the code 36 (up) is the stored pose and 37 (down) is turned the whole way (`leverPose`). The file stores its vertices below the object's box, which the door reading takes for a retracted leaf.
    public var isLever = false
    /// A plant tube's hatch (`L015EH00`): two flaps, each a moving part, stored shut and relative to its hinge. `OpenPlantTube` (`0x411150`) adds 51 to the first part's x angle word (`+0x26`) and takes 51 from the second's (`+0x2c`) for 19 draws.
    public var flaps: [Leaf] = []
    /// Whether the engine's ray meets the model. `_E3D_check_collision` (`Eng3d.dll` `0x406635`) walks the collision tree the file
    /// names at 0x2a (an offset from 0x2a itself) and answers no hit when that word is 0: the doors, the levers, the hatches, the
    /// fires, the panel and a few pieces of scenery, 29 models in all. A camera therefore looks through a shut door.
    public var blocksSight = true

    /// The same model with its vertices moved.
    private func reposed(_ moved: [SIMD3<Int32>]) -> Prototype {
        var result = Prototype(name: name, radius: radius, boundsMin: boundsMin, boundsMax: boundsMax, vertices: moved, polygons: polygons)
        result.blocksSight = blocksSight
        return result
    }

    /// A door leaf (`0x410a20`, the door sequence: a door prop has two moving parts whose vertical angle words `+0x2a` and `+0x30` the sequence changes by +100 and -100 a draw for 10 draws, 1,000 of 4,096 = 87.9 degrees):
    /// the vertices of one leaf and the hinge it turns about (the part record's offset). The leaf's vertices are stored relative to the hinge; `vertices` here are the open pose and `closedVertices` the shut one, both with the hinge added.
    public struct Leaf: Sendable, Equatable {
        public var range: Range<Int>
        public var hinge: SIMD3<Int32>
        public var sign: Float
    }
    public var leaves: [Leaf] = []
    /// The angle the leaves swing open by: 1,000 of 4,096 of a turn (10 draws of 100).
    public static let swingAngle: Float = 1000 * 2 * .pi / 4096

    /// The angle a tube's or hatch's lid opens by: `OpenTube` (`0x410f10`) adds 51 to the part's x angle word (`+0x26`) for 19 draws, 969 of 4,096; a word turns a part by its negative (as the crate's lid).
    public static let lidAngle: Float = 51 * 19 * 2 * .pi / 4096

    /// The plant tube's hatch between shut (0) and open (1): each flap turned about the x axis through its hinge, the two in opposite senses (a word turns a part by its negative, as for the lid).
    public func flapPose(_ open: Float) -> Prototype {
        var moved = vertices
        for flap in flaps {
            let turn = -flap.sign * open * Self.lidAngle
            let (sine, cosine) = (sin(turn), cos(turn))
            for i in flap.range {
                let (y, z) = (Float(vertices[i].y), Float(vertices[i].z))
                moved[i] = SIMD3(vertices[i].x + flap.hinge.x, flap.hinge.y + Int32((y * cosine - z * sine).rounded()), flap.hinge.z + Int32((y * sine + z * cosine).rounded()))
            }
        }
        return reposed(moved)
    }

    /// A model with one moving part and no leaves (a tube's lid, a laser tower's head): the part's vertices, stored relative to its origin, turned about the x axis through it by `open` of `lidAngle`, then about the
    /// vertical by `yaw` (the record word +0x2a, 4096 to a turn: a tower's head is 0 or half way round) and set at the part's offset.
    public func lidPose(_ open: Float, yaw: Int = 0) -> Prototype {
        guard let part else { return self }
        let turn = -open * Self.lidAngle
        let (sine, cosine) = (sin(turn), cos(turn))
        let about = -Float(yaw) * 2 * .pi / 4096
        let (yawSine, yawCosine) = (sin(about), cos(about))
        var moved = vertices
        for i in part.firstVertex..<vertices.count {
            let (x, y, z) = (Float(vertices[i].x), Float(vertices[i].y), Float(vertices[i].z))
            let (lifted, height) = (y * cosine - z * sine, y * sine + z * cosine)
            moved[i] = SIMD3(part.offset.x + Int32((x * yawCosine - lifted * yawSine).rounded()), part.offset.y + Int32((x * yawSine + lifted * yawCosine).rounded()), part.offset.z + Int32(height.rounded()))
        }
        return reposed(moved)
    }

    /// The lever's turn: `down` 0 is the handle as stored (code 36), 1 the handle turned by -800 words (code 37). A word turns a part by its negative, as for the lid.
    public static let leverAngle: Float = 800 * 2 * .pi / 4096

    public func leverPose(_ down: Float) -> Prototype {
        guard let part else { return self }
        let turn = down * Self.leverAngle
        let (sine, cosine) = (sin(turn), cos(turn))
        var moved = vertices
        for i in part.firstVertex..<vertices.count {
            let (y, z) = (Float(vertices[i].y), Float(vertices[i].z))
            moved[i] = SIMD3(vertices[i].x + part.offset.x, part.offset.y + Int32((y * cosine - z * sine).rounded()), part.offset.z + Int32((y * sine + z * cosine).rounded()))
        }
        return reposed(moved)
    }

    /// The model between shut (0) and open (1). Door leaves turn about their hinges (`0x410a20`, 100 words a draw for 10 draws); a sliding door's vertices move in a straight line from their closed places.
    public func blended(_ open: Float, headYaw: Int = 0) -> Prototype {
        if isLever { return leverPose(open) }
        if !flaps.isEmpty { return flapPose(open) }
        if closedVertices == nil, part != nil { return lidPose(open, yaw: headYaw) }
        guard let closedVertices else { return self }
        if open >= 1 { return self }
        if open == 0 || (open < 0 && leaves.isEmpty) { return closed() }
        if !leaves.isEmpty {
            // A negative `open` is the front door of `OpenFrontDoor` (`0x4112e0`): +51 a draw on the first part's word for 19 draws, the opposite sense of the door sequence's -100, 969 words in all.
            let angle = open < 0 ? -Self.lidAngle : Self.swingAngle
            let open = abs(open)
            // Each leaf turns about its hinge: opening (the odd code's branch, `ebx` = -100) subtracts 100 a draw from the first part's word and adds it to the second's, and a word turns a part by its negative, as the engine's matrix builder (`Eng3d.dll` `0x411bf6`, `neg` of the three angles) does for every object (a prop's own yaw, `Battlefield.propMapping`, and the crate's lid).
            var turned = closedVertices
            for leaf in leaves {
                let turn = leaf.sign * open * angle
                let (sine, cosine) = (sin(turn), cos(turn))
                for i in leaf.range {
                    let (x, y) = (Float(closedVertices[i].x - leaf.hinge.x), Float(closedVertices[i].y - leaf.hinge.y))
                    turned[i].x = leaf.hinge.x + Int32((x * cosine - y * sine).rounded())
                    turned[i].y = leaf.hinge.y + Int32((x * sine + y * cosine).rounded())
                }
            }
            return reposed(turned)
        }
        let mixed = zip(closedVertices, vertices).map { shut, wide in
            SIMD3<Int32>(Int32((Float(shut.x) + Float(wide.x - shut.x) * open).rounded()), Int32((Float(shut.y) + Float(wide.y - shut.y) * open).rounded()), Int32((Float(shut.z) + Float(wide.z - shut.z) * open).rounded()))
        }
        return reposed(mixed)
    }

    /// The same object with its door closed (itself when it has no door).
    public func closed() -> Prototype {
        guard let closedVertices else { return self }
        return reposed(closedVertices)
    }
}

/// The objects of one world: `WorldSet/World_<X>/Objects/prototyp.{din,bin}`.
///
/// `prototyp.din` is the directory: records of `u32 name length`, the name, a NUL, and a `u32` offset
/// into `prototyp.bin`. An object ends where the next one starts. (The text `prototyp.dir` repeats the
/// names; its last column is the object's bounding radius, not a size.)
///
/// An object, all little-endian and packed:
///
///     0x00  s32 radius, then s32 xmin xmax ymin ymax zmin zmax          (28 bytes)
///     0x1c  a chunk table; for standard meshes the vertex count is the u16 at 0x52
///     0x54  vertices: count * (s32 x, y, z)
///     then  u16 k, k planes of (s16 x, y, z) unit normals in 2.14 fixed point, u16 polygon count
///     then  polygon records, 18 + 6n bytes each:
///             u16 type, s16 plane, s32 distance, u16 record length, u16 colour (RGB565 tint), u16 n,
///             n * u16 vertex index, n * (u16 u, u16 v), s32 material (texture index)
///     last  38 bytes: a BSP tree
///
/// Large objects (terrain chunks) interleave BSP nodes with the polygon lists, so polygons are located by
/// scanning for records whose length is exactly `18 + 6n` and whose indices are valid; on the 17,234
/// objects that follow the simple layout this finds exactly the same polygons as following it.
public struct ObjectLibrary: Sendable {
    public let names: [String]
    private let offsets: [Int]
    private let payload: Data

    public init(directory: Data, payload: Data) throws {
        let bytes = [UInt8](directory)
        var names: [String] = []
        var offsets: [Int] = []
        var position = 0
        while position < bytes.count {
            guard position + 4 <= bytes.count else { throw ObjectLibraryError.badDirectory("record cut off") }
            let length = Int(bytes[position]) | Int(bytes[position + 1]) << 8 | Int(bytes[position + 2]) << 16 | Int(bytes[position + 3]) << 24
            position += 4
            guard length > 0, length < 256, position + length + 5 <= bytes.count else { throw ObjectLibraryError.badDirectory("bad name length \(length)") }
            names.append(String(decoding: bytes[position..<position + length], as: UTF8.self))
            position += length + 1  // the NUL
            let offset = Int(bytes[position]) | Int(bytes[position + 1]) << 8 | Int(bytes[position + 2]) << 16 | Int(bytes[position + 3]) << 24
            position += 4
            guard offset < payload.count, offsets.last.map({ offset > $0 }) ?? true else {
                throw ObjectLibraryError.badDirectory("offsets are not increasing and inside the file")
            }
            offsets.append(offset)
        }
        self.names = names
        self.offsets = offsets
        self.payload = payload
        self.index = Dictionary(names.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private let index: [String: Int]

    public func contains(_ name: String) -> Bool { index[name] != nil }

    /// The file's bytes of one object (for the survey tools).
    public func rawBytes(named name: String) -> [UInt8]? {
        guard let i = index[name] else { return nil }
        let end = i + 1 < offsets.count ? offsets[i + 1] : payload.count
        return [UInt8](payload[(payload.startIndex + offsets[i])..<(payload.startIndex + end)])
    }

    public func prototype(named name: String) throws -> Prototype {
        guard let i = index[name] else { throw ObjectLibraryError.notFound(name) }
        let end = i + 1 < offsets.count ? offsets[i + 1] : payload.count
        return try Self.parse(name: name, bytes: [UInt8](payload[(payload.startIndex + offsets[i])..<(payload.startIndex + end)]))
    }

    static func parse(name: String, bytes: [UInt8]) throws -> Prototype {
        var prototype = try parseMesh(name: name, bytes: bytes)
        prototype.blocksSight = bytes[0x2a..<0x2e].contains { $0 != 0 }
        return prototype
    }

    private static func parseMesh(name: String, bytes: [UInt8]) throws -> Prototype {
        guard bytes.count >= 0x56 else { throw ObjectLibraryError.truncated(name) }
        func s32(_ o: Int) -> Int32 {
            Int32(bitPattern: UInt32(bytes[o]) | UInt32(bytes[o + 1]) << 8 | UInt32(bytes[o + 2]) << 16 | UInt32(bytes[o + 3]) << 24)
        }
        func u16(_ o: Int) -> Int { Int(bytes[o]) | Int(bytes[o + 1]) << 8 }

        let radius = Int(s32(0))
        let low = SIMD3<Int32>(s32(4), s32(12), s32(20))
        let high = SIMD3<Int32>(s32(8), s32(16), s32(24))
        /// The vertices if `count` of them start at `start` and all lie inside the object's bounding box. (Real meshes keep
        /// every vertex inside their own box; billboards and the like do not.)
        func vertexBlock(at start: Int, count: Int, margin: SIMD3<Int32> = .zero) -> [SIMD3<Int32>]? {
            guard count > 0, start + 12 * count <= bytes.count else { return nil }
            var result: [SIMD3<Int32>] = []
            result.reserveCapacity(count)
            for i in 0..<count {
                let v = SIMD3<Int32>(s32(start + 12 * i), s32(start + 12 * i + 4), s32(start + 12 * i + 8))
                guard v.x >= low.x - 1 - margin.x, v.x <= high.x + 1 + margin.x, v.y >= low.y - 1 - margin.y, v.y <= high.y + 1 + margin.y,
                      v.z >= low.z - 1 - margin.z, v.z <= high.z + 1 + margin.z else { return nil }
                result.append(v)
            }
            return result
        }

        // Standard meshes keep the vertex count at 0x52. Doors, hatches and bridges have a longer chunk table (one record
        // per moving part); it ends in 0xFFFF and the count, so the vertices start after the first such marker that is
        // followed by a run of vertices inside the bounding box (give or take two boxes: the leaves of a door are stored in
        // a swung pose, partly outside it).
        var found = vertexBlock(at: 0x54, count: u16(0x52))
        var vertexStart = 0x54
        if found == nil {
            var marker = 0x1c
            while found == nil, marker + 4 <= min(bytes.count, 0x400) {
                if u16(marker) == 0xFFFF, let candidate = vertexBlock(at: marker + 4, count: u16(marker + 2), margin: (high &- low) &* 2) {
                    found = candidate
                    vertexStart = marker + 4
                }
                marker += 1
            }
        }
        guard var vertices = found else { throw ObjectLibraryError.unsupportedLayout(name) }
        var vertexEnd = vertexStart + 12 * vertices.count
        var blocks = [0..<vertices.count]
        if vertexStart != 0x54 {
            // Such an object keeps its parts' vertices in blocks one after another, each behind a small plane table
            // (u16 k, k planes, u16 count); the polygons number the vertices across all of them. A moving part (a door leaf) may
            // lie outside the object's box in the pose stored here, so these blocks get two boxes of slack.
            // The part records at the file's end (s32 x, y, z, the block's first vertex, its first plane, 0) say where every block starts in the numbering of the polygons.
            func partRecord(first: Int) -> Bool {
                var at = max(vertexEnd, bytes.count - 0x100)
                while at + 24 <= bytes.count {
                    if Int(s32(at + 12)) == first, (0...64).contains(Int(s32(at + 16))), s32(at + 20) == 0, [s32(at), s32(at + 4), s32(at + 8)].allSatisfy({ abs($0) < 10_000 }) { return true }
                    at += 1
                }
                return false
            }
            blockLoop: while vertexEnd + 2 <= bytes.count {
                // Behind a block there may be a few vertices that belong to no block (`L068EE00`, the front door: its first leaf is followed by four vertices that repeat its last four): when the next part record names the
                // vertex number the next block would start at, the table is looked for after such a gap.
                for gap in 0...(partRecord(first: vertices.count) ? 8 : 0) {
                    let tableAt = vertexEnd + 12 * gap
                    guard tableAt + 2 <= bytes.count else { break }
                    let planes = u16(tableAt)
                    let countAt = tableAt + 2 + 6 * planes
                    guard (1...64).contains(planes), countAt + 2 <= bytes.count,
                          let block = vertexBlock(at: countAt + 2, count: u16(countAt), margin: (high &- low) &* 2) else { continue }
                    blocks.append(vertices.count..<vertices.count + block.count)
                    vertices += block
                    vertexEnd = countAt + 2 + 12 * block.count
                    continue blockLoop
                }
                break
            }
        }

        var polygons: [Polygon] = []
        var o = vertexEnd
        while o + 14 <= bytes.count {
            let n = u16(o + 12)
            let length = u16(o + 8)
            // A flat polygon (a colour word and no picture) has no texture coordinates: its record is 14 + 2 n bytes. A colour of 0 would be a picture, so those records (the six huge planes round a level, `LEVEL05A.025`...) stay out.
            if (3...32).contains(n), length == 14 + 2 * n, o + length <= bytes.count, u16(o + 10) != 0 {
                let indices = (0..<n).map { u16(o + 14 + 2 * $0) }
                if indices.allSatisfy({ $0 < vertices.count }) {
                    polygons.append(Polygon(
                        planeID: Int(Int16(truncatingIfNeeded: u16(o + 2))),
                        planeDistance: Int(s32(o + 4)),
                        kind: u16(o),
                        color: UInt16(u16(o + 10)),
                        material: -1,
                        vertexIndices: indices,
                        textureCoordinates: Array(repeating: TextureCoordinate(u: 0, v: 0), count: n)))
                    o += length
                    continue
                }
            }
            if (3...32).contains(n), length == 18 + 6 * n, o + length <= bytes.count {
                let indices = (0..<n).map { u16(o + 14 + 2 * $0) }
                if indices.allSatisfy({ $0 < vertices.count }) {
                    let uvBase = o + 14 + 2 * n
                    polygons.append(Polygon(
                        planeID: Int(Int16(truncatingIfNeeded: u16(o + 2))),
                        planeDistance: Int(s32(o + 4)),
                        kind: u16(o),
                        color: UInt16(u16(o + 10)),
                        material: s32(o + length - 4),
                        vertexIndices: indices,
                        textureCoordinates: (0..<n).map { TextureCoordinate(u: UInt16(u16(uvBase + 4 * $0)), v: UInt16(u16(uvBase + 4 * $0 + 2))) }))
                    o += length
                    continue
                }
            }
            o += 1
        }
        var prototype = Prototype(name: name, radius: radius, boundsMin: low, boundsMax: high, vertices: vertices, polygons: polygons)
        // The plant tube's hatch is no door, though its flaps' vertices (relative to their hinges) look like retracted leaves: its two part records name the hinges, at the two ends.
        if name.hasPrefix("L015EH"), blocks.count == 3 {
            for (index, block) in blocks.dropFirst().enumerated() {
                var at = max(vertexEnd, bytes.count - 0x100)
                while at + 24 <= bytes.count {
                    let (x, y, z) = (s32(at), s32(at + 4), s32(at + 8))
                    if Int(s32(at + 12)) == block.lowerBound, (1...64).contains(Int(s32(at + 16))), s32(at + 20) == 0, [x, y, z].allSatisfy({ abs($0) < 10_000 }), (x, y, z) != (0, 0, 0) {
                        prototype.flaps.append(Prototype.Leaf(range: block, hinge: SIMD3(x, y, z), sign: index == 0 ? 1 : -1))
                        break
                    }
                    at += 1
                }
            }
            if prototype.flaps.count == 2 { return prototype }
            prototype.flaps = []
        }
        // A block that hangs below the object's own bottom and ends well under its top is a door leaf stored retracted.
        var closed = vertices
        var retracted = false
        for block in blocks where block.count > 0 {
            let zs = vertices[block].map(\.z)
            guard let top = zs.max(), let bottom = zs.min(), top < high.z - 200, bottom < low.z - 200 else { continue }
            for index in block { closed[index].z += high.z - top }
            retracted = true
        }
        if retracted {
            prototype.closedVertices = closed
            // The part records at the file's end give each leaf's hinge (s32 x, y, z, the leaf's first vertex, its first plane, 0): the leaf's vertices are relative to it, so the shut door is the vertices plus the hinge and
            // it swings about it (`0x410a20`). Without such records the leaves are taken as stored retracted and slid back up.
            var leaves: [Prototype.Leaf] = []
            // A door whose first block is its frame (`L068EE00`, the front door: the frame, then its two leaves) has no part record for that block; it stays as it is.
            var frames = 0
            for (index, block) in blocks.enumerated() {
                var at = max(vertexEnd, bytes.count - 0x100), found = false
                while at + 24 <= bytes.count {
                    let (x, y, z) = (s32(at), s32(at + 4), s32(at + 8))
                    if Int(s32(at + 12)) == block.lowerBound, (0...64).contains(Int(s32(at + 16))), s32(at + 20) == 0, [x, y, z].allSatisfy({ abs($0) < 10_000 }), (x, y, z) != (0, 0, 0) {
                        leaves.append(Prototype.Leaf(range: block, hinge: SIMD3(x, y, z), sign: leaves.count % 2 == 0 ? 1 : -1))
                        found = true
                        break
                    }
                    at += 1
                }
                if !found { if index == 0, blocks.count > 2 { frames = 1; continue } else { break } }
            }
            if leaves.count == blocks.count - frames, leaves.count >= 2 {
                var shut = vertices, open = vertices
                for leaf in leaves { for i in leaf.range { shut[i] &+= leaf.hinge } }
                for leaf in leaves {
                    let turn = leaf.sign * Prototype.swingAngle
                    let (sine, cosine) = (sin(turn), cos(turn))
                    for i in leaf.range {
                        let (x, y) = (Float(vertices[i].x), Float(vertices[i].y))
                        open[i] = SIMD3(leaf.hinge.x + Int32((x * cosine - y * sine).rounded()), leaf.hinge.y + Int32((x * sine + y * cosine).rounded()), vertices[i].z + leaf.hinge.z)
                    }
                }
                prototype = Prototype(name: name, radius: radius, boundsMin: low, boundsMax: high, vertices: open, polygons: polygons)
                prototype.closedVertices = shut
                prototype.leaves = leaves
            }
        }
        if retracted, name.hasPrefix("L109"), prototype.leaves.isEmpty, blocks.count == 2 {
            // The lever: the handle's block hangs below the box like a retracted leaf, but its part record (hinge x, y, z, first vertex, first plane, 0) says it turns about a point on the console.
            var at = max(vertexEnd, bytes.count - 0x100)
            while at + 24 <= bytes.count {
                let (x, y, z) = (s32(at), s32(at + 4), s32(at + 8))
                if Int(s32(at + 12)) == blocks[1].lowerBound, (1...64).contains(Int(s32(at + 16))), s32(at + 20) == 0, [x, y, z].allSatisfy({ abs($0) < 10_000 }), (x, y, z) != (0, 0, 0) {
                    prototype = Prototype(name: name, radius: radius, boundsMin: low, boundsMax: high, vertices: vertices, polygons: polygons)
                    prototype.part = Prototype.Part(firstVertex: blocks[1].lowerBound, offset: SIMD3(x, y, z))
                    prototype.isLever = true
                    return prototype
                }
                at += 1
            }
        }
        if !retracted, blocks.count > 1, let last = blocks.last {
            // The part record sits in the last 0x80 bytes: s32 x, y, z, then first vertex, first plane and 0.
            var at = max(vertexEnd, bytes.count - 0x80)
            while at + 24 <= bytes.count {
                let (x, y, z) = (s32(at), s32(at + 4), s32(at + 8))
                if Int(s32(at + 12)) == last.lowerBound, (1...64).contains(Int(s32(at + 16))), s32(at + 20) == 0, [x, y, z].allSatisfy({ abs($0) < 10_000 }) {
                    prototype.part = Prototype.Part(firstVertex: last.lowerBound, offset: SIMD3(x, y, z))
                    break
                }
                at += 1
            }
        }
        if name.hasPrefix("A_FIRE") || name.hasPrefix("L026E"), blocks.count > 1 {
            var starts: [(first: Int, pivot: SIMD3<Int32>)] = []
            var at = max(vertexEnd, bytes.count - 0x100)
            while at + 24 <= bytes.count {
                let (x, y, z, first, count) = (s32(at), s32(at + 4), s32(at + 8), Int(s32(at + 12)), Int(s32(at + 16)))
                if (1..<vertices.count).contains(first), (1...64).contains(count), s32(at + 20) == 0, [x, y, z].allSatisfy({ abs($0) < (name.hasPrefix("L026E") ? 20_000 : 10_000) }), first > (starts.last?.first ?? 0) {
                    starts.append((first, SIMD3(x, y, z)))
                    at += 24
                } else { at += 1 }
            }
            for (index, start) in starts.enumerated() {
                prototype.turningParts.append(Prototype.TurningPart(vertices: start.first..<(index + 1 < starts.count ? starts[index + 1].first : vertices.count), pivot: start.pivot))
            }
        }
        return prototype
    }
}

extension GameData {
    /// The objects of a world set such as "D00" (the folder `WorldSet/World_D00`).
    public func loadObjectLibrary(worldSet: String) throws -> ObjectLibrary {
        let folder = "WorldSet/World_\(worldSet)/Objects"
        return try ObjectLibrary(directory: data(for: "\(folder)/prototyp.din"), payload: data(for: "\(folder)/prototyp.bin"))
    }
}
