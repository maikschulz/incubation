import Foundation

public enum SceneError: Error, Equatable, CustomStringConvertible {
    case notAScene
    case badInstance(String)

    public var description: String {
        switch self {
        case .notAScene: "not a 3DW scene"
        case .badInstance(let name): "bad scene instance \(name)"
        }
    }
}

/// A `.3DW` scene: where each object of a world is placed. Plain text:
///
///     3DW
///     [COORD_SYSTEM] X_RIGHT_Z_INFRONT_Y_DOWN
///     [GRP] <editor path>            a group, then the names of its members, then ENDGRP
///      LEVEL04C.000
///     [CLO] LEVEL04C.000             one placed object ...
///     PROTOTYP LEVEL04C.000          ... which prototype it is (always equal to its name)
///     ROTATION 0 0 0                 ... rotation (zero in every shipped scene)
///     POSITION 8633 -1967 4833       ... position in object units
///     TYP OBJECT
///     EDITORDETAIL 0
///     ENDCLO
///     [END3DW]
public struct Scene3DW: Sendable, Equatable {
    public struct Instance: Sendable, Equatable {
        public let name: String
        public let prototype: String
        public let rotation: SIMD3<Int>
        public let position: SIMD3<Int>

        /// `position` expressed in the same units as object vertices. Scene positions are 16 times
        /// coarser than vertex coordinates.
        public var vertexSpaceOffset: SIMD3<Int> { position &* Scene3DW.positionScale }
    }

    /// Vertex units per scene position unit. Established from the geometry: with this factor 77% of
    /// all vertices of a level land on one 800-unit lattice along x; with any other factor only a third do.
    public static let positionScale = 16

    public let coordinateSystem: String
    public let instances: [Instance]

    public init(text: String) throws {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.first == "3DW" else { throw SceneError.notAScene }

        var system = ""
        var instances: [Instance] = []
        var name: String?
        var prototype: String?
        var rotation = SIMD3<Int>(repeating: 0)
        var position = SIMD3<Int>(repeating: 0)

        func triple(_ words: [Substring]) -> SIMD3<Int>? {
            guard words.count == 4, let x = Int(words[1]), let y = Int(words[2]), let z = Int(words[3]) else { return nil }
            return SIMD3(x, y, z)
        }

        for line in lines.dropFirst() {
            let words = line.split(separator: " ", omittingEmptySubsequences: true)
            guard let keyword = words.first else { continue }
            switch keyword {
            case "[COORD_SYSTEM]":
                system = words.dropFirst().joined(separator: " ")
            case "[CLO]":
                name = words.count > 1 ? String(words[1]) : nil
                prototype = nil
                rotation = .zero
                position = .zero
            case "PROTOTYP":
                prototype = words.count > 1 ? String(words[1]) : nil
            case "ROTATION":
                if let value = triple(words) { rotation = value }
            case "POSITION":
                guard let value = triple(words) else { throw SceneError.badInstance(name ?? "?") }
                position = value
            case "ENDCLO":
                guard let name, let prototype else { throw SceneError.badInstance(name ?? "?") }
                instances.append(Instance(name: name, prototype: prototype, rotation: rotation, position: position))
            default:
                break  // [GRP] and its member names, ENDGRP, TYP, EDITORDETAIL, [END3DW]
            }
        }
        coordinateSystem = system
        self.instances = instances
    }
}

extension GameData {
    public func loadScene(_ relativePath: String) throws -> Scene3DW {
        try Scene3DW(text: String(decoding: data(for: relativePath), as: UTF8.self))
    }

    /// Every scene (`WorldSet/World_*/Worlds/*.3DW`).
    public func scenePaths() throws -> [String] {
        try files(under: "WorldSet", extensions: ["3dw"])
    }
}
