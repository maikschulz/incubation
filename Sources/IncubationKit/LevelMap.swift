import Foundation

public enum LevelMapError: Error, Equatable, CustomStringConvertible {
    case truncated
    case badDimensions(width: Int, height: Int)
    case badCell(index: Int, reason: String)
    case badUnit(index: Int, reason: String)

    public var description: String {
        switch self {
        case .truncated: "level map is truncated"
        case .badDimensions(let width, let height): "implausible map size \(width)x\(height)"
        case .badCell(let index, let reason): "bad map cell \(index): \(reason)"
        case .badUnit(let index, let reason): "bad unit record \(index): \(reason)"
        }
    }
}

/// A mission map (`Missions/*.lev`): the logical grid and the units standing on it.
///
/// The files are raw dumps of the editor's in-memory structures (unused bytes are the C runtime's
/// `0xCD` uninitialised-heap fill), so they are fixed-offset and little-endian throughout:
///
///     0x000  261-byte string   mission that follows this one (empty for skirmish maps)
///     0x105  261-byte string   this mission's own id, e.g. "_C_104" (matches the file name)
///     0x244  261-byte string   level name, e.g. "Level05b"
///     0x349  string            world set, e.g. "E00" -> WorldSet/World_E00/
///     0x357  u32 height        0x35B u32 width
///     0x360  width * height cells of 23 bytes, row-major (see `Cell`)
///     then   unit records of 91 bytes (see `Unit`), ending at the first record that starts with 0
///
/// The 3D terrain itself is not in this file: `worldSet` and `levelName` select the scene
/// `WorldSet/World_<worldSet>/Worlds/<LEVELNAME>.3DW`. This file holds the gameplay grid.
public struct LevelMap: Sendable, Equatable {
    static let followUpOffset = 0x000
    static let idOffset = 0x105
    static let levelNameOffset = 0x244
    static let worldSetOffset = 0x349
    static let heightOffset = 0x357
    static let widthOffset = 0x35B
    static let cellsOffset = 0x360
    static let stringBufferSize = 261
    static let cellSize = 23
    static let unitSize = 91
    static let maxDimension = 255

    /// One grid cell. Fields marked *unknown* are decoded structurally but their meaning is not yet
    /// understood; they are kept so nothing is lost.
    public struct Cell: Sendable, Equatable {
        /// Terrain class, 0...4 in the shipped maps. *Meaning of each value unknown.* Forms coherent
        /// regions (open ground, corridors, enclosed areas) when plotted.
        public let terrainClass: UInt8
        /// Index into `LevelMap.units` of the unit standing here, if any. Holds for about three
        /// quarters of the unit positions; the rest are recorded here as nil.
        public let unitIndex: Int?
        /// *Unknown.* Nonzero in roughly one cell in five, and the non-zero cells trace wall- and
        /// equipment-like shapes. Probably a placed scenery object: the low byte looks like a
        /// rotation (0x40, 0x80, 0xA0, 0xD0 are common) and the second byte like an object number.
        public let objectWord: UInt32
        /// *Unknown.* Zero in 97% of cells; scattered single cells otherwise.
        public let marker: UInt8
    }

    /// A unit placed on the map at the start of the mission.
    public struct Unit: Sendable, Equatable {
        /// The instance name, e.g. "Human Soldier (1)" or "Ray'Ther".
        public let name: String
        public let x: Int
        public let y: Int
        /// The full 91-byte record. Only the name and position are decoded so far.
        public let record: [UInt8]
    }

    public let id: String
    public let followUpMission: String?
    public let levelName: String
    public let worldSet: String
    public let width: Int
    public let height: Int
    /// Row-major: the cell at (x, y) is `cells[y * width + x]`.
    public let cells: [Cell]
    public let units: [Unit]

    public func cell(x: Int, y: Int) -> Cell {
        cells[y * width + x]
    }

    /// Path of the 3D scene for this map, relative to the game folder (letter case as written here).
    public var scenePath: String {
        "WorldSet/World_\(worldSet)/Worlds/\(levelName.uppercased()).3DW"
    }

    public init(data: Data) throws {
        let bytes = [UInt8](data)
        guard bytes.count >= Self.cellsOffset else { throw LevelMapError.truncated }

        func string(at offset: Int, limit: Int) -> String {
            let end = min(offset + limit, bytes.count)
            let slice = bytes[offset..<end].prefix { $0 != 0 }
            return String(decoding: slice, as: UTF8.self)
        }
        func word(_ offset: Int) -> Int {
            Int(bytes[offset]) | Int(bytes[offset + 1]) << 8 | Int(bytes[offset + 2]) << 16 | Int(bytes[offset + 3]) << 24
        }

        height = word(Self.heightOffset)
        width = word(Self.widthOffset)
        guard (1...Self.maxDimension).contains(width), (1...Self.maxDimension).contains(height) else {
            throw LevelMapError.badDimensions(width: width, height: height)
        }

        let cellCount = width * height
        let unitsOffset = Self.cellsOffset + cellCount * Self.cellSize
        guard unitsOffset <= bytes.count else { throw LevelMapError.truncated }

        var cells: [Cell] = []
        cells.reserveCapacity(cellCount)
        for index in 0..<cellCount {
            let base = Self.cellsOffset + index * Self.cellSize
            // Records are laid out as: flag(1) object(4) index(2) occupant(2) x(1) y(1)
            //                          marker(1) 0(1) terrain(1) 0(1) padding(9)
            let storedIndex = Int(bytes[base + 5]) | Int(bytes[base + 6]) << 8
            guard storedIndex == index else {
                throw LevelMapError.badCell(index: index, reason: "records out of order (found cell \(storedIndex))")
            }
            guard Int(bytes[base + 9]) == index % width, Int(bytes[base + 10]) == index / width else {
                throw LevelMapError.badCell(index: index, reason: "stored position does not match its place in the grid")
            }
            let occupant = Int(bytes[base + 7]) | Int(bytes[base + 8]) << 8
            cells.append(Cell(
                terrainClass: bytes[base + 13],
                unitIndex: occupant == 0xFFFF ? nil : occupant,
                objectWord: UInt32(truncatingIfNeeded: word(base + 1)),
                marker: bytes[base + 11]))
        }

        var units: [Unit] = []
        var offset = unitsOffset
        while offset + Self.unitSize <= bytes.count, bytes[offset] != 0 {
            let record = Array(bytes[offset..<offset + Self.unitSize])
            let name = record[0..<21].prefix { $0 != 0 }
            guard name.allSatisfy({ (32..<127).contains($0) }) else {
                throw LevelMapError.badUnit(index: units.count, reason: "name is not printable text")
            }
            let x = Int(record[66])
            let y = Int(record[67])
            guard x < width, y < height else {
                throw LevelMapError.badUnit(index: units.count, reason: "position (\(x), \(y)) is outside the \(width)x\(height) map")
            }
            units.append(Unit(name: String(decoding: name, as: UTF8.self), x: x, y: y, record: record))
            offset += Self.unitSize
        }

        self.id = string(at: Self.idOffset, limit: Self.stringBufferSize)
        let followUp = string(at: Self.followUpOffset, limit: Self.stringBufferSize)
        self.followUpMission = followUp.isEmpty ? nil : followUp
        self.levelName = string(at: Self.levelNameOffset, limit: Self.stringBufferSize)
        self.worldSet = string(at: Self.worldSetOffset, limit: 4)
        self.cells = cells
        self.units = units
    }
}

extension LevelMap {
    /// A diagnostic picture of the map: one square per cell coloured by terrain class, with a bright
    /// dot for each cell holding a unit and a dim one for scenery. Not the game's own look.
    public func debugImage(cellSize: Int = 12) -> IndexedImage {
        // Palette: 0 grid, 1...5 terrain classes 0...4 (and beyond, clamped), 6 unit, 7 object, 8 marker
        var colors: [RGBA8] = [RGBA8(r: 20, g: 20, b: 24)]
        colors += [
            RGBA8(r: 150, g: 70, b: 60), RGBA8(r: 60, g: 140, b: 80), RGBA8(r: 200, g: 180, b: 60),
            RGBA8(r: 70, g: 100, b: 170), RGBA8(r: 200, g: 120, b: 50),
        ]
        colors += [RGBA8(r: 255, g: 255, b: 255), RGBA8(r: 40, g: 40, b: 40), RGBA8(r: 120, g: 220, b: 230)]

        let side = cellSize
        let pixelWidth = width * side
        let pixelHeight = height * side
        var pixels = [UInt8](repeating: 0, count: pixelWidth * pixelHeight)

        func fill(cellX: Int, cellY: Int, inset: Int, index: UInt8) {
            for y in inset..<(side - 1 - inset) {
                for x in inset..<(side - 1 - inset) {
                    pixels[(cellY * side + y) * pixelWidth + cellX * side + x] = index
                }
            }
        }

        for y in 0..<height {
            for x in 0..<width {
                let cell = self.cell(x: x, y: y)
                fill(cellX: x, cellY: y, inset: 0, index: UInt8(1 + min(Int(cell.terrainClass), 4)))
                if cell.objectWord != 0 { fill(cellX: x, cellY: y, inset: side / 3, index: 7) }
                if cell.marker != 0 { fill(cellX: x, cellY: y, inset: side / 3, index: 8) }
            }
        }
        for unit in units {
            fill(cellX: unit.x, cellY: unit.y, inset: side / 4, index: 6)
        }
        return IndexedImage(width: pixelWidth, height: pixelHeight, pixels: pixels, palette: Palette(colors: colors))
    }
}
