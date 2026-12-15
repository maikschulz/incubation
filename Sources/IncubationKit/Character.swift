import Foundation
import simd

public enum CharacterError: Error, Equatable, CustomStringConvertible {
    case truncated(String)
    case unexpected(String)

    public var description: String {
        switch self {
        case .truncated(let what): "character file is truncated in \(what)"
        case .unexpected(let what): "character file has an unexpected \(what)"
        }
    }
}

/// A little-endian reader for the engine's serialised objects: `u16`, `u32`, `f32`, and strings as a `u32`
/// length followed by that many bytes.
struct CharacterReader {
    let bytes: [UInt8]
    var position = 0

    init(_ data: Data) { bytes = [UInt8](data) }

    mutating func take(_ count: Int, _ what: String) throws -> Int {
        guard count >= 0, position + count <= bytes.count else { throw CharacterError.truncated(what) }
        defer { position += count }
        return position
    }

    mutating func u16(_ what: String = "a number") throws -> Int {
        let o = try take(2, what)
        return Int(bytes[o]) | Int(bytes[o + 1]) << 8
    }

    mutating func u32(_ what: String = "a number") throws -> Int {
        let o = try take(4, what)
        return Int(bytes[o]) | Int(bytes[o + 1]) << 8 | Int(bytes[o + 2]) << 16 | Int(bytes[o + 3]) << 24
    }

    mutating func f32(_ what: String = "a number") throws -> Float {
        let o = try take(4, what)
        let bits = UInt32(bytes[o]) | UInt32(bytes[o + 1]) << 8 | UInt32(bytes[o + 2]) << 16 | UInt32(bytes[o + 3]) << 24
        return Float(bitPattern: bits)
    }

    mutating func string(_ what: String = "a string") throws -> String {
        let length = try u32(what)
        guard length < 4096 else { throw CharacterError.unexpected(what) }
        let o = try take(length, what)
        // Latin-1: the bone names have umlauts and "ß" (Wirbelsäule, Fuß).
        var text = String.UnicodeScalarView()
        for byte in bytes[o..<o + length] { text.append(Unicode.Scalar(byte)) }
        return String(text)
    }

    mutating func expect(_ text: String) throws {
        let found = try string(text)
        guard found == text else { throw CharacterError.unexpected("class tag \(found) (wanted \(text))") }
    }
}

/// A character model, `CHData/Objects/<name>.cho`: a list of parts and a skeleton ("Charisma" engine, from
/// 3ds Max Character Studio bipeds, hence the `Bip01` names).
///
///     u32 1, "V100ModelDesc", u32 0, u32 part count
///     per part: "V100PartDesc", u16 0, mesh name (may be empty), u16 0, "V100Part", part name, u32 1, u16 0
///     u16 1, "SkeletonDesc", u16 1, u32 node count, "SkeletonNode"
///     per node: u16 0, name, parent name ("ROOT" for the first), 16 floats: a 4x4 matrix, row by row, the
///       translation in the last column (column-vector convention), in units of 1/16 vertex unit, so a
///       cell (3,200 vertex units) is 200 skeleton units
///     u16 0, "V100Model", model name, ...
///
/// A part with a mesh names an object of the world's `prototyp.bin` (`P0_000_KOPF`); the skeleton node of
/// the same name as the part positions it, and the other parts are the bones themselves. The nodes' own
/// matrices are the bind pose; an animation's first frame equals it.
public struct CharacterModel: Sendable, Equatable {
    public struct Part: Sendable, Equatable {
        /// The object in the world's library; empty for a bone.
        public let mesh: String
        public let name: String
    }

    public struct Node: Sendable, Equatable {
        public let name: String
        public let parent: String?
        /// Local transform in the parent's space.
        public let local: simd_float4x4
    }

    public let name: String
    public let parts: [Part]
    public let nodes: [Node]
    private let indexByName: [String: Int]

    public init(data: Data) throws {
        var reader = CharacterReader(data)
        guard try reader.u32("version") == 1 else { throw CharacterError.unexpected("version") }
        try reader.expect("V100ModelDesc")
        _ = try reader.u32()
        let partCount = try reader.u32("part count")
        guard partCount < 1000 else { throw CharacterError.unexpected("part count") }
        var parts: [Part] = []
        for _ in 0..<partCount {
            try reader.expect("V100PartDesc")
            _ = try reader.u16()
            let mesh = try reader.string("mesh name")
            _ = try reader.u16()
            try reader.expect("V100Part")
            let name = try reader.string("part name")
            _ = try reader.u32()
            _ = try reader.u16()
            parts.append(Part(mesh: mesh, name: name))
        }

        _ = try reader.u16()
        try reader.expect("SkeletonDesc")
        _ = try reader.u16()
        let nodeCount = try reader.u32("node count")
        guard nodeCount < 1000 else { throw CharacterError.unexpected("node count") }
        try reader.expect("SkeletonNode")
        var nodes: [Node] = []
        for _ in 0..<nodeCount {
            _ = try reader.u16()
            let name = try reader.string("node name")
            let parent = try reader.string("parent name")
            var rows: [SIMD4<Float>] = []
            for _ in 0..<4 { rows.append(SIMD4(try reader.f32("matrix"), try reader.f32("matrix"), try reader.f32("matrix"), try reader.f32("matrix"))) }
            nodes.append(Node(name: name, parent: parent == "ROOT" ? nil : parent, local: simd_float4x4(rows: rows)))
        }

        // The trailer names the model; tolerate its absence.
        var modelName = ""
        if (try? reader.u16()) != nil, (try? reader.expect("V100Model")) != nil, let found = try? reader.string() { modelName = found }
        self.name = modelName
        self.parts = parts
        self.nodes = nodes
        self.indexByName = Dictionary(nodes.enumerated().map { ($1.name, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func nodeIndex(named name: String) -> Int? { indexByName[name] }
}

/// A character animation, `CHData/Animations/<name>.cha`: keyframe tracks per bone.
///
///     u32 1, "KeyFramedAnimationDesc", u16 version (1, or 0 in three older files)
///     version 1: u32 event count, events (f32 frame, name; "BREAK" marks the frame a blow lands), u16 0
///     version 0: u16 event count, events
///     u32 track count, then per track:
///       "Linear|Bezier" + "Vector|Rotation|Float" + "MovementDesc", u16 version (0: another u16 follows), u32 key count,
///       the key class name, the keys, a trailer of 2, 4 or 6 bytes and u32 100, bone name, property name
///       ("Position", "Rotation matrix" or "Visibility"), 6 bytes, "...Movement", "<bone>.<property>", u32 3, u16 0
///     then a copy of the skeleton, "KeyFramedAnimation" and the model's name
///
/// A key is `u16, f32 frame, values`: 3 floats for a position, 4 for a rotation (a quaternion x, y, z, w), 9
/// for a Bezier position (value and two tangents), 3 for a Bezier float. **Position keys are offsets from
/// the node's bind translation; a rotation key's matrix is the transpose of the standard one** (the stored node
/// matrices are in that convention). Frame 0 reproduces the bind pose, which pins both.
public struct CharacterAnimation: Sendable, Equatable {
    public enum Property: Sendable, Equatable { case position, rotation, visibility }

    public struct Key: Sendable, Equatable {
        public let frame: Float
        /// 3 (position), 4 (rotation) or 1 (visibility) numbers; Bezier tangents are dropped.
        public let values: [Float]
    }

    public struct Track: Sendable, Equatable {
        public let bone: String
        public let property: Property
        public let keys: [Key]
    }

    public struct Event: Sendable, Equatable {
        public let frame: Float
        public let name: String
    }

    public let events: [Event]
    public let tracks: [Track]
    /// The last key frame of any track.
    public let duration: Float

    init(tracks: [Track], events: [Event], duration: Float) {
        self.tracks = tracks
        self.events = events
        self.duration = duration
    }

    public init(data: Data) throws {
        var reader = CharacterReader(data)
        guard try reader.u32("version") == 1 else { throw CharacterError.unexpected("version") }
        try reader.expect("KeyFramedAnimationDesc")
        let version = try reader.u16("version")
        let eventCount = version == 0 ? try reader.u16("event count") : try reader.u32("event count")
        guard eventCount < 1000 else { throw CharacterError.unexpected("event count") }
        var events: [Event] = []
        for _ in 0..<eventCount { events.append(Event(frame: try reader.f32("event"), name: try reader.string("event"))) }
        if version != 0 { _ = try reader.u16() }
        let trackCount = try reader.u32("track count")
        guard trackCount < 1000 else { throw CharacterError.unexpected("track count") }

        var tracks: [Track] = []
        var duration: Float = 0
        for _ in 0..<trackCount {
            let tag = try reader.string("track kind")
            guard tag.hasSuffix("MovementDesc") else { throw CharacterError.unexpected("track kind \(tag)") }
            let kind = String(tag.dropLast("MovementDesc".count))
            let width: Int, keep: Int
            switch kind {
            case "LinearVector": (width, keep) = (3, 3)
            case "BezierVector": (width, keep) = (9, 3)
            case "LinearRotation", "BezierRotation": (width, keep) = (4, 4)
            case "BezierFloat": (width, keep) = (3, 1)
            case "LinearFloat": (width, keep) = (1, 1)
            default: throw CharacterError.unexpected("track kind \(kind)")
            }
            let trackVersion = try reader.u16()
            if trackVersion == 0 { _ = try reader.u16() }
            let keyCount = try reader.u32("key count")
            guard keyCount < 100_000 else { throw CharacterError.unexpected("key count") }
            _ = try reader.string("key class")
            var keys: [Key] = []
            keys.reserveCapacity(keyCount)
            for _ in 0..<keyCount {
                _ = try reader.u16()
                let frame = try reader.f32("key")
                var values: [Float] = []
                for _ in 0..<width { values.append(try reader.f32("key")) }
                keys.append(Key(frame: frame, values: Array(values.prefix(keep))))
            }
            // A trailer of 2, 4 or 6 bytes precedes the constant 100.
            var skipped = false
            for skip in [2, 4, 6, 8] where reader.position + skip + 4 <= reader.bytes.count {
                let o = reader.position + skip
                let value = Int(reader.bytes[o]) | Int(reader.bytes[o + 1]) << 8 | Int(reader.bytes[o + 2]) << 16 | Int(reader.bytes[o + 3]) << 24
                if value == 100 { reader.position = o + 4; skipped = true; break }
            }
            guard skipped else { throw CharacterError.unexpected("track trailer") }
            let bone = try reader.string("bone name")
            let propertyName = try reader.string("property name")
            _ = try reader.take(6, "track")
            _ = try reader.string("movement class")
            _ = try reader.string("track name")
            _ = try reader.u32()
            _ = try reader.u16()

            let property: Property
            switch propertyName {
            case "Position": property = .position
            case "Rotation matrix": property = .rotation
            case "Visibility": property = .visibility
            default: throw CharacterError.unexpected("property \(propertyName)")
            }
            if let last = keys.last { duration = max(duration, last.frame) }
            tracks.append(Track(bone: bone, property: property, keys: keys))
        }
        self.events = events
        self.tracks = tracks
        self.duration = duration
    }

    /// Frame of the first event with this name (e.g. "BREAK"), if any.
    public func frame(ofEvent name: String) -> Float? { events.first { $0.name == name }?.frame }

    /// A track's value at `frame`, linearly interpolated (rotations normalised), holding the end keys.
    static func value(of track: Track, at frame: Float) -> [Float]? {
        guard let first = track.keys.first, let last = track.keys.last else { return nil }
        if frame <= first.frame { return first.values }
        if frame >= last.frame { return last.values }
        var low = 0, high = track.keys.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if track.keys[middle].frame <= frame { low = middle } else { high = middle }
        }
        let a = track.keys[low], b = track.keys[high]
        let span = b.frame - a.frame
        let t = span > 0 ? (frame - a.frame) / span : 0
        var result = zip(a.values, b.values).map { $0 + ($1 - $0) * t }
        if track.property == .rotation, result.count == 4 {
            // Take the short way round, then renormalise.
            if zip(a.values, b.values).map(*).reduce(0, +) < 0 { result = zip(a.values, b.values).map { $0 - ($1 + $0) * t } }
            let length = result.map { $0 * $0 }.reduce(0, +).squareRoot()
            if length > 0 { result = result.map { $0 / length } }
        }
        return result
    }
}

extension CharacterModel {
    /// The local transforms of every node (in `nodes` order) at an animation frame: the bind matrices, with
    /// position keys added to the translation and rotation keys replacing the rotation.
    ///
    /// With `inPlace`, the root's horizontal travel is dropped (a walk cycle carries the figure one cell
    /// forward in its root bone) so the caller can move the figure itself; the root's bobbing stays.
    public func localTransforms(animation: CharacterAnimation?, frame: Float, inPlace: Bool = false) -> [simd_float4x4] {
        var locals = nodes.map(\.local)
        guard let animation else { return locals }
        for track in animation.tracks {
            guard let index = nodeIndex(named: track.bone), let value = CharacterAnimation.value(of: track, at: frame) else { continue }
            switch track.property {
            case .position where value.count >= 3:
                let isRoot = nodes[index].parent.flatMap { nodeIndex(named: $0) } == nil
                locals[index].columns.3 += inPlace && isRoot ? SIMD4(0, 0, value[2], 0) : SIMD4(value[0], value[1], value[2], 0)
            case .rotation where value.count == 4:
                let rotation = simd_float3x3(simd_quatf(ix: value[0], iy: value[1], iz: value[2], r: value[3])).transpose
                locals[index].columns.0 = SIMD4(rotation.columns.0, 0)
                locals[index].columns.1 = SIMD4(rotation.columns.1, 0)
                locals[index].columns.2 = SIMD4(rotation.columns.2, 0)
            default: break
            }
        }
        return locals
    }

    /// Whether a node has an ancestor named like a biped bone (`Bip01 Pelvis`): a figure's part, not a set piece.
    func hangsOffBiped(_ index: Int) -> Bool {
        var current = nodes[index].parent
        var steps = 0
        while let name = current, steps < 64 {
            if name.hasPrefix("Bip") { return true }
            current = nodeIndex(named: name).flatMap { nodes[$0].parent }
            steps += 1
        }
        return false
    }

    /// The model-space transform of every node (parents before children, as stored).
    public func globalTransforms(animation: CharacterAnimation?, frame: Float, inPlace: Bool = false) -> [simd_float4x4] {
        let locals = localTransforms(animation: animation, frame: frame, inPlace: inPlace)
        var globals = locals
        for (index, node) in nodes.enumerated() {
            if let parent = node.parent, let parentIndex = nodeIndex(named: parent), parentIndex < index {
                globals[index] = globals[parentIndex] * locals[index]
            }
        }
        return globals
    }

    /// Whether a part is shown at a frame: a "Visibility" track below one half hides it.
    func isVisible(_ name: String, animation: CharacterAnimation?, frame: Float) -> Bool {
        guard let animation, let track = animation.tracks.first(where: { $0.bone == name && $0.property == .visibility }),
              let value = CharacterAnimation.value(of: track, at: frame)?.first else { return true }
        return value >= 0.5
    }

    /// The posed character as a render mesh, feet near y = 0 and facing +z (north). `placement` (renderer
    /// space: x right, y up, z forward) moves and turns it. Meshes come from the world's object library and are
    /// 16 vertex units to a skeleton unit, as the skeleton's cell-per-stride (200 units) shows.
    ///
    /// Skeleton space is the biped's: z up, the figure facing -y; the engine's object space is x right, y
    /// forward, z up, so skeleton (x, y, z) becomes (-x, -y, z).
    public func mesh(objects: ObjectLibrary, animation: CharacterAnimation? = nil, frame: Float = 0,
                     placement: simd_float4x4 = matrix_identity_float4x4, showsBanner: Bool = false,
                     inPlace: Bool = false, only: Set<String>? = nil) -> RenderMesh {
        let globals = globalTransforms(animation: animation, frame: frame, inPlace: inPlace)
        var mesh = RenderMesh()
        for part in parts where !part.mesh.isEmpty {
            guard only == nil || only!.contains(part.name) else { continue }
            guard showsBanner || !part.name.uppercased().contains("WIMPEL"),
                  isVisible(part.name, animation: animation, frame: frame),
                  let index = nodeIndex(named: part.name), let prototype = try? objects.prototype(named: part.mesh) else { continue }
            var node = globals[index]
            node.columns.3 = SIMD4(node.columns.3.x * 16, node.columns.3.y * 16, node.columns.3.z * 16, 1)
            let matrix = placement * Self.engineToRenderer * Self.skeletonToEngine * node
            let first = mesh.vertices.count
            mesh.append(prototype) { v in
                let p = matrix * SIMD4(Float(v.x), Float(v.y), Float(v.z), 1)
                return SIMD3(p.x, p.y, p.z)
            }
            // A planet is one picture wrapped round a coarse ball whose polygons carry no tint (colour 0): lit per polygon it shows every facet, so it is drawn unlit (mode 3: no shading, the picture repeats).
            let planet = part.name.lowercased().contains("planet")
            // Black is see-through (the Glide chroma key: `ENG3DFX.DLL` `0x4029c0` switches `grChromakeyMode(1)` with value 0 on around one pass of the polygon lists, `0x40c69d`...`0x40c6b2`).
            // *Which polygons* land in that pass: the polygons whose type word is 20 do by the dispatch table at `0x41013c` (column 5 of its 11 by 4, `0x40b37a`...), and the others take the class from a global the
            // game sets before it draws (`[0x411064]`, stored in each polygon's list entry at `0x40aa3e`), which was not traced to its setter. What is known from pictures: the aliens' atlases are drawn on black
            // and keyed whatever their polygons' type words say (every polygon of the cut-scene alien is type 16), while the soldiers' polygons are not keyed, or their black armour would be holes (the user's report
            // of see-through soldiers). So a human soldier model (`P0`...`P3`) is keyed only where its polygons are type 20 (mode 7 from `RenderMesh.append`), every other figure in all its parts (assumed from the aliens).
            let soldier = name.count > 2 && name.hasPrefix("P") && (name.dropFirst().first?.isNumber ?? false)
            if planet {
                for i in first..<mesh.vertices.count { mesh.vertices[i].clampsEdges = 3 }
            } else if hangsOffBiped(index) {
                for i in first..<mesh.vertices.count where soldier ? mesh.vertices[i].clampsEdges == 7 : mesh.vertices[i].clampsEdges != 6 { mesh.vertices[i].clampsEdges = 4 }
            } else {
                // A set piece is one-sided (mode 5): seen from outside, the tunnel's roof is not there. A figure is not: its limbs are open sleeves and show their inside.
                for i in first..<mesh.vertices.count where mesh.vertices[i].clampsEdges == 0 { mesh.vertices[i].clampsEdges = 5 }
            }
        }
        return mesh
    }

    /// The place of a skeleton node (the point itself, no mesh) in renderer space for a pose and a placement: the weapons' muzzle is the node `M` of the soldiers' models (`0x42c660` asks for the attachment "M", the string
    /// at `0x4c10d8`). nil when the model has no such node (the aliens' do not).
    public func nodePosition(named name: String, animation: CharacterAnimation?, frame: Float, placement: simd_float4x4, inPlace: Bool = true) -> SIMD3<Float>? {
        guard let index = nodeIndex(named: name) else { return nil }
        var node = globalTransforms(animation: animation, frame: frame, inPlace: inPlace)[index]
        node.columns.3 = SIMD4(node.columns.3.x * 16, node.columns.3.y * 16, node.columns.3.z * 16, 1)
        let p = placement * Self.engineToRenderer * Self.skeletonToEngine * node * SIMD4(0, 0, 0, 1)
        return SIMD3(p.x, p.y, p.z)
    }

    /// Where a unit's character stands: the centre of a map cell on the floor, turned to its facing (renderer
    /// space; the model faces +z, north, and a turn clockwise seen from above takes it east).
    public static func placement(at cell: GridPoint, facing: Facing) -> simd_float4x4 {
        placement(x: Float(cell.x) * Battlefield.cellSize, z: Float(cell.y) * Battlefield.cellSize, yaw: Float(facing.rawValue) * .pi / 4)
    }

    /// The same for a figure between cells: at renderer (x, z), turned `yaw` radians clockwise seen from above
    /// (0 faces north), tilted nose up by `pitch` radians (the jet pack's flight) and by `roll`
    /// about the depth axis. The two tilts are the engine's: `0x42c900` hands `E3D_init_matrix_RzRxRy` the tilt about x, the second tilt and the yaw (+ 0x800), and the matrix is **the yaw first, then the turn about the world's x axis,
    /// then the one about the world's depth axis** (Eng3d run in the emulator, `rendering.md`: the matrix reaches the character as its transpose, a column-vector matrix, and `0x4a62b1`...`0x4a63f0` store a character's
    /// matrix into the engine record as the transpose again, so the engine draws what the character's matrix says; the figure's own matrix is the outermost of its joints' chain, each joint's world matrix being `local x parent`, `0x404ecf`). So the pitch is about the world's x whichever way the figure faces (a flight towards east banks by it instead of lifting the nose), as is the roll about the depth axis;
    /// a point's x and height become x cos + h sin and -x sin + h cos for the roll (the falling soldiers of a footbridge).
    public static func placement(x: Float, z: Float, yaw angle: Float, pitch: Float = 0, roll: Float = 0, height: Float = 0) -> simd_float4x4 {
        let (s, c) = (sin(angle), cos(angle))
        let yaw = simd_float4x4(columns: (SIMD4(c, 0, -s, 0), SIMD4(0, 1, 0, 0), SIMD4(s, 0, c, 0), SIMD4(0, 0, 0, 1)))
        var move = matrix_identity_float4x4
        move.columns.3 = SIMD4(x, height, z, 1)
        // About the x axis: y turns toward z by `tilt`, so a negative tilt lays the head down behind the figure.
        func aboutX(_ tilt: Float) -> simd_float4x4 {
            let (ts, tc) = (sin(tilt), cos(tilt))
            return simd_float4x4(columns: (SIMD4(1, 0, 0, 0), SIMD4(0, tc, ts, 0), SIMD4(0, -ts, tc, 0), SIMD4(0, 0, 0, 1)))
        }
        let nose = aboutX(-pitch)   // the engine's first tilt word, after the yaw: about the world's x
        let (rs, rc) = (sin(roll), cos(roll))
        let tilt2 = simd_float4x4(columns: (SIMD4(rc, -rs, 0, 0), SIMD4(rs, rc, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1)))
        return move * tilt2 * nose * yaw
    }

    /// Skeleton space to engine object space: a half turn about z.
    static let skeletonToEngine = simd_float4x4(diagonal: SIMD4(-1, -1, 1, 1))
    /// Engine object space (x right, y forward, z up) to the renderer (x right, y up, z forward).
    static let engineToRenderer = simd_float4x4(columns: (SIMD4(1, 0, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 0, 1)))
}

extension GameData {
    public func loadCharacterModel(_ name: String) throws -> CharacterModel {
        try CharacterModel(data: data(for: "CHData/Objects/\(name).cho"))
    }

    public func loadCharacterAnimation(_ name: String) throws -> CharacterAnimation {
        try CharacterAnimation(data: data(for: "CHData/Animations/\(name).cha"))
    }

    /// Model names (`P0_000`, `PC_003`...). Files with more than one underscore (`PC_S0_002`, `P4_000_OLD`) are not
    /// characters: they name meshes that no world contains. The exceptions are the Norc'Yn's two arms (`PC_ArmL_011`,
    /// `PC_ArmR_011`, the models of the unit types 62 and 63). The template `Model` is skipped too.
    public func characterModelNames() throws -> [String] {
        try files(under: "CHData/Objects", extensions: ["cho"]).compactMap { path in
            let name = String(path.split(separator: "/").last!.dropLast(4))
            return name.split(separator: "_").count == 2 || name == "PC_ArmL_011" || name == "PC_ArmR_011" ? name : nil
        }
    }

    public func characterAnimationNames() throws -> [String] {
        try files(under: "CHData/Animations", extensions: ["cha"]).map { String($0.split(separator: "/").last!.dropLast(4)) }
    }
}
