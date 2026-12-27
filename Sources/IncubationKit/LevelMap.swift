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
    /// The highest the camera's eye may stand (a u32 at 0x224; the game's level struct at `0x4fced0`, read as 0x360 bytes by `0x4195a0`: `[0x4fd0f4]`, set by the map designer's "camera height (meter)" field as meters x 1,600). 19,200 to 64,000 in the shipped maps.
    static let cameraHeightOffset = 0x224
    /// The campaign step a mission belongs to, a byte (`[0x4fd0f3]`; `0x419b30` reads it, `0x419b20` writes it): the campaign map takes its step from the level that is loaded when it opens (`0x454221`) and writes it back when it closes (`0x45766e`).
    static let campaignStepOffset = 0x223
    /// What the level struct holds before a file is read (`0x41994a`).
    public static let defaultCameraHeight = 19200
    /// The game options the level struct carries (`0x4fced0` + offset): the equipment points of the four players (dwords from 0x20a, `0x419b00(player)`), the skill points (0x21a, `0x419b50`) and the technical level (0x21e, `0x419b70`),
    /// and the game type byte (0x222: 1 campaign, 2 skirmish, 3 multiplayer, 4 test and upgrade maps, 5 arena). Choosing a map in the Level Options window copies them into the game options (`0x44d7de`...).
    static let equipmentPointsOffset = 0x20a, skillPointsOffset = 0x21a, techLevelOffset = 0x21e
    static let cellsOffset = 0x360
    static let stringBufferSize = 261
    static let cellSize = 23
    static let unitSize = 91
    static let maxDimension = 255
    static let equipmentFlagsOffset = 33
    static let equipmentSlots = 20

    /// One grid cell.
    public struct Cell: Sendable, Equatable {
        /// Terrain class, an id of `GameRules.terrainClasses`: 0 Undefined, 1 Free Place, 2 Wall,
        /// 3 Hole, 4 Deep Hole, 5 Debris, 6 Poison, 7 Enormous Obstacle, 8 Ladder, 9 Teleporter Entry,
        /// 10 Teleporter Exit. Only 0...4 occur in the shipped maps.
        public let terrainClass: UInt8
        /// Index into `LevelMap.units` of the unit standing here, if any. Holds for about three
        /// quarters of the unit positions; the rest are recorded here as nil.
        public let unitIndex: Int?
        /// The four bytes at +1: the cell's obstacle height, one signed number (`0x46c720` reads it, `SetHeight` writes `h x 160`), non-zero in roughly one cell in five.
        /// Its byte 1 is the height / 256 (`heightByte`): every cell a script addresses with `Barrier` holds 12, every `OpenPlantTube` cell 6, `FixedStatue` 28.
        public let objectWord: UInt32
        /// The field's action points: the value the mission scripts read and write with `GetActPt` /
        /// `SetActPt` for mission state and use-costs (100 and 101 are common). Non-zero in 86% of the
        /// cells the scripts address, against 3% of all cells. The value 1 marks the squad's deployment
        /// area (see `LevelMap.deploymentCells`).
        public let actionPoints: UInt8

        /// `objectWord`'s second byte, 0 on a cell without an obstacle. It is a height (the word / 256), not the number of a model.
        public var heightByte: Int { Int((objectWord >> 8) & 0xFF) }
    }

    /// Who controls a unit (`Info.lcl`: "Player").
    public enum Owner: Sendable, Equatable, Codable {
        /// Human player 1...4 (stored as 0...3).
        case human(player: Int)
        /// Destroyable scenery such as barrels and cases (252).
        case equipment
        /// The computer opponent (255).
        case computer
        /// 254, or any other value.
        case other(UInt8)

        init(rawValue: UInt8) {
            switch rawValue {
            case 0...3: self = .human(player: Int(rawValue) + 1)
            case 252: self = .equipment
            case 255: self = .computer
            default: self = .other(rawValue)
            }
        }
    }

    /// A unit placed on the map at the start of the mission.
    ///
    /// Decoded from the 91-byte record, and cross-checked against the unit definitions in
    /// `DATA/Info.lcl` (see `GameRules`): the stat bytes are per-unit copies of the type's stats, so
    /// they equal the type's values for most units and differ where a mission tweaks them.
    public struct Unit: Sendable, Equatable {
        /// The instance name. Usually the type's name, but named characters ("Chainsaw Steele",
        /// "John Rambo") reuse a generic type, so use `typeID` to identify the kind of unit.
        public let name: String
        /// Position in the unit list, stored in the record itself at +68.
        public let index: Int
        /// The unit type, an id of `GameRules.unitTypes` (+76).
        public let typeID: Int
        public let owner: Owner
        public let x: Int
        public let y: Int
        /// Movement points (+21).
        public let movementPoints: Int
        /// Hit points (+22). Zero in about a fifth of records, mostly human units; meaning unclear.
        public let hitPoints: Int
        /// Fire points (+25).
        public let firePoints: Int
        /// Armour (+54, +55).
        public let frontArmour: Int
        public let rearArmour: Int
        /// The weapon the unit carries, an id of `GameRules.weapons` (+63).
        public let weapon: Int
        /// Rounds left in the weapon (+61); 255 for natural weapons such as claws. Equals the weapon's
        /// ammunition for 95% of units and exactly double it when the unit carries an Ammo Pack.
        public let ammunition: Int
        /// The unit's skill levels (+26...+31), in the order condition, light weapon, heavy weapon,
        /// technical, medical, leadership. Alien units have none.
        public let skills: Skills
        /// Ids of `GameRules.equipment` the unit carries, ascending: 20 flags at +33...+52, flag for
        /// equipment `e` at +33+e. Confirmed by the Ammo Pack (id 6) doubling ammunition.
        public let equipment: [Int]
        /// The full 91-byte record. Orders and scripts, and a few more bytes, are not decoded yet.
        public let record: [UInt8]

        /// Whether the soldier joins the player's squad when the mission is won: record byte +0x4d is not 0. `0x478e50` (called at the end of a campaign mission, `0x45d46a`) takes every unit of player 0 left on the field whose +0x4d is not 0 into the campaign's pool (`0x478f20`, `0x478c10`
        /// at the first free slot). The squad's own soldiers carry 1 (the hero 2); the named soldiers of `_C_102` (Casso) and `_C_103` (Bakee, Lee) carry 1 in the map file, the aliens, the barrels and the placeholders 0.
        public var joinsSquad: Bool { record.count > 0x4d && record[0x4d] != 0 }
        /// The soldier's experience score (+0x17, "Exp" in the Unit Menu) and skill points in the code's units (+0x18).
        public var experienceScore: Int { record.count > 0x17 ? Int(record[0x17]) : 0 }
        public var skillPointBytes: Int { record.count > 0x18 ? Int(record[0x18]) : 0 }
        /// The AI group (+78): scripts count and test units by it (`GetUnitsInGroup`, `GroupOnField`). Confirmed
        /// by the first mission with a group condition, `_C_104`, whose Gore'Ther has group 5, the group its win
        /// condition waits on; 57 of the 61 group numbers the scripts mention occur in their maps' records.
        public var group: Int { record.count > 78 ? Int(record[78]) : 0 }

        /// The AI order (+71). From the original's AI (`0x409940`, a jump table on this byte): 0 hunts, 8 (and 5 and 6) wait
        /// until a soldier sees the unit, and 7, 9 and 10 are other orders (patrols and the like) that are not decoded.
        public var order: Int { record.count > 71 ? Int(record[71]) : 0 }
        /// The order the unit takes when it is seen (+73): `0x47a810` copies bytes +73/+74 over +71/+72 for the whole group.
        public var alertOrder: Int { record.count > 73 ? Int(record[73]) : 0 }
        /// The order's argument (+72: a group number, a range or a count of turns, by the order) and the one the alert order takes (+74).
        public var orderArgument: Int { record.count > 72 ? Int(record[72]) : 0 }
        public var alertArgument: Int { record.count > 74 ? Int(record[74]) : 0 }

        /// The voice (+0x55, 1...12; `Speech`), 0 for none.
        public var voice: Int { record.count > 85 ? Int(record[85]) : 0 }

        /// The start direction code (+70), 0...7: the engine's numbering of directions, a permutation of the compass (see `Facing.engineOrder`: 0 north, 1 west, 2 south, 3 east, then the diagonals).
        public var facingCode: Int { record.count > 70 ? Int(record[70]) : 0 }
    }

    public let id: String
    public let followUpMission: String?
    public let levelName: String
    public let worldSet: String
    public let width: Int
    public let height: Int
    /// The highest the eye may stand in this level (`[0x4fd0f4]`).
    public let cameraHeight: Int
    /// The campaign step the level carries: 1-34 and 40-79 in the campaigns' missions, 0 in the maps that are none.
    public let campaignStep: Int
    /// The level's own equipment points for each of the four players, its skill points and its technical level (zero in the maps that do not set them).
    public let equipmentPoints: [Int]
    public let skillPoints: Int
    public let techLevel: Int
    /// Row-major: the cell at (x, y) is `cells[y * width + x]`.
    public let cells: [Cell]
    public let units: [Unit]
    /// An obstacle height for each cell, in object units (3,280 for a 2 m wall), row-major like `cells`; empty when the
    /// file has no such table. It equals the real height for walls, ramps and posts, but is not always the drawn height. It comes from the 70-byte per-cell records that fill the end of every `.lev`: a 40 x 40 array
    /// (cell (x, y) is record `y * width + x`) whose bytes 66...69 repeat the cell's x and y, whose x and y coordinates (in
    /// object units, 3,200 a cell) sit at +16 and +20 and whose height sits at +24. Negative and absurd values mark cells the
    /// game flags differently (their `heightByte` is 200 and up).
    public let objectHeights: [Int]

    /// A prop: one of the up to 150 scene objects (crates, doors, hatches, levers, markers...) the game creates when the map is loaded (`0x404e30`, whose records are 66 bytes), listed in the table in front of the per-cell one
    /// (`0x404c70` indexes it, `0x406f20` finds a record by position). Byte +0x40 is the world letter ('E') and +0x41 the model's object number (`L<number>E<letter>00`, or `L<number>EX00` from 100 on: 101 the
    /// supply crate, 115 and 116 the ammunition boxes, 100 a door), +0x10, +0x14, +0x18 its position (3,200 a cell; z the origin of the model), and the words +0x20, +0x22, +0x24 its turns about x, y and the vertical, 4096 to a turn.
    public struct Prop: Sendable, Equatable {
        public var letter: UInt8, number: Int
        public var x: Int, y: Int, z: Int
        /// The turn about the vertical, in 4096ths of a turn (the raw word, which can exceed a turn).
        public var yaw: Int
        /// The turns about x and y (words +0x20 and +0x22).
        public var tiltX = 0, tiltY = 0
        /// The turn about x of the model's first and second moving part (words +0x26 and +0x2c, 4096 to a turn): the drawbridge's two leaves stand raised at 960 and -960 when the map is loaded (the loader `0x404e30` makes them the yaw, the map's records keep what was saved).
        public var partTurns = [0, 0]
        /// The first moving part's turn about the vertical (word +0x2a, 4096 to a turn): a laser tower's emitter head, 0 where the tower's barrier is on and 2048 (turned away) where it is off (`Barrier`, `0x413653`).
        public var partYaw = 0
        public var cell: GridPoint { GridPoint(x / 3200, y / 3200) }
    }
    public let props: [Prop]

    /// The model `FootBridge2 (code, ...)` drops (`0x415110`): the prop `0x406f20` finds nearest to the point 160 beside and 4,800 below the object of the first cell (in the cell table's order) whose action points are
    /// `code`, within 500 x 500 x 12,800 of it (half sizes; nearest by the sum of the three distances, the first of equals), or, when there is none, the same round the object of the second such cell. A cell's object stands
    /// at the cell's corner on height 0 (`0x42ec20` makes one per cell at (x x 3,200, y x 3,200, 0)). In `_C_163` each code names two cells side by side and the model, a floor piece, stands on the second.
    public func footBridge2Prop(code: Int) -> Prop? {
        for index in cells.indices.filter({ Int(cells[$0].actionPoints) == code }).prefix(2) {
            let (x, y) = (index % width * 3200 + 160, index / width * 3200 + 160)
            var best: (distance: Int, prop: Prop)?
            for prop in props {
                let (dx, dy, dz) = (abs(x - prop.x), abs(y - prop.y), abs(-4800 - prop.z))
                guard dx < 500, dy < 500, dz < 12800, best == nil || dx + dy + dz < best!.distance else { continue }
                best = (dx + dy + dz, prop)
            }
            if let best { return best.prop }
        }
        return nil
    }

    /// The prop `CrushWall(x, y)` brings down (`0x415c70`): `0x406f20` finds nearest to the cell's object (the cell's middle at its obstacle height) within 5,000 x 5,000 x 9,600 (half sizes; nearest by the sum of the three
    /// distances, the first of equals). `gone` are the props an earlier command has already taken off the map.
    public func crushWallProp(x: Int, y: Int, excluding gone: [Prop] = []) -> Prop? {
        guard (0..<width).contains(x), (0..<height).contains(y) else { return nil }
        let z = objectHeights.indices.contains(y * width + x) ? objectHeights[y * width + x] : 0
        var best: (distance: Int, prop: Prop)?
        for prop in props where !gone.contains(prop) {
            let (dx, dy, dz) = (abs(x * 3200 - prop.x), abs(y * 3200 - prop.y), abs(z - prop.z))
            guard dx < 5000, dy < 5000, dz < 9600, best == nil || dx + dy + dz < best!.distance else { continue }
            best = (dx + dy + dz, prop)
        }
        return best?.prop
    }

    public func cell(x: Int, y: Int) -> Cell {
        cells[y * width + x]
    }

    /// The cells where the player may place the squad before the mission, those holding action points 1.
    /// Confirmed on the first mission, `_C_100` ("Secure the halls"), whose deployment screen shows three red
    /// dots at exactly the three cells (11,9), (11,10), (12,10) (an upper pair and one below on that
    /// screen, which also fixes its orientation: row 0 of the map is at the bottom). Campaign maps have 3 to
    /// 9 such cells in one block, and 19 maps have none.
    public var deploymentCells: [SIMD2<Int>] {
        cells.indices.compactMap { index in
            cells[index].actionPoints == 1 ? SIMD2(index % width, index / width) : nil
        }
    }

    /// Path of the 3D scene for this map, relative to the game folder (letter case as written here).
    public var scenePath: String {
        "WorldSet/World_\(worldSet)/Worlds/\(levelName.uppercased()).3DW"
    }

    init(id: String, followUpMission: String? = nil, levelName: String, worldSet: String, width: Int, height: Int, cells: [Cell], units: [Unit], objectHeights: [Int] = [], props: [Prop] = [], cameraHeight: Int = LevelMap.defaultCameraHeight,
         equipmentPoints: [Int] = [0, 0, 0, 0], skillPoints: Int = 0, techLevel: Int = 0, campaignStep: Int = 0) {
        precondition(cells.count == width * height)
        self.id = id
        self.followUpMission = followUpMission
        self.levelName = levelName
        self.worldSet = worldSet
        self.width = width
        self.height = height
        self.cameraHeight = cameraHeight
        self.campaignStep = campaignStep
        self.equipmentPoints = equipmentPoints
        self.skillPoints = skillPoints
        self.techLevel = techLevel
        self.cells = cells
        self.units = units
        self.objectHeights = objectHeights
        self.props = props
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
            //                          actionPoints(1) 0(1) terrain(1) 0(1) padding(9)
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
                actionPoints: bytes[base + 11]))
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
            guard Int(record[68]) == units.count else {
                throw LevelMapError.badUnit(index: units.count, reason: "record numbered \(record[68])")
            }
            units.append(Unit(
                name: String(decoding: name, as: UTF8.self), index: units.count, typeID: Int(record[76]),
                owner: Owner(rawValue: record[69]), x: x, y: y,
                movementPoints: Int(record[21]), hitPoints: Int(record[22]), firePoints: Int(record[25]),
                frontArmour: Int(record[54]), rearArmour: Int(record[55]), weapon: Int(record[63]),
                ammunition: Int(record[61]),
                skills: Skills(condition: Int(record[26]), lightWeapon: Int(record[27]), heavyWeapon: Int(record[28]),
                               technical: Int(record[29]), medical: Int(record[30]), leadership: Int(record[31])),
                equipment: (0..<Self.equipmentSlots).filter { record[Self.equipmentFlagsOffset + $0] != 0 },
                record: record))
            offset += Self.unitSize
        }

        self.id = string(at: Self.idOffset, limit: Self.stringBufferSize)
        let followUp = string(at: Self.followUpOffset, limit: Self.stringBufferSize)
        self.followUpMission = followUp.isEmpty ? nil : followUp
        self.levelName = string(at: Self.levelNameOffset, limit: Self.stringBufferSize)
        self.worldSet = string(at: Self.worldSetOffset, limit: 4)
        self.cameraHeight = word(Self.cameraHeightOffset)
        self.campaignStep = Int(bytes[Self.campaignStepOffset])
        self.equipmentPoints = (0..<4).map { word(Self.equipmentPointsOffset + 4 * $0) }
        self.skillPoints = word(Self.skillPointsOffset)
        self.techLevel = word(Self.techLevelOffset)
        self.cells = cells
        self.units = units
        self.objectHeights = Self.heightTable(bytes, cellCount: cellCount, width: width)
        self.props = Self.propTable(bytes)
    }

    /// The prop table: 150 records of 66 bytes ending where the per-cell table of 2,500 records of 70 begins, behind a header of 724 bytes that the loader reads into `0x4fa528` (`0x407c70`: header, props, per-cell table).
    /// The header's word at +0x28c is the number of props (`[0x4fa7b4]`), and only those records exist in the game: the records behind them are what the editor's delete leaves (`0x406c30` moves the later records down and
    /// lowers the count) or were never used (0xCD). In `_C_105` seventeen of them stand on the deployment terminal.
    private static func propTable(_ bytes: [UInt8]) -> [Prop] {
        let capacity = 150, record = 66
        let start = bytes.count - tableCapacity * tableRecord - capacity * record
        let header = start - propHeaderSize
        guard header > cellsOffset else { return [] }
        let countAt = header + propCountOffset
        let count = (0..<4).reduce(0) { $0 | Int(bytes[countAt + $1]) << (8 * $1) }
        func s32(_ o: Int) -> Int { Int(Int32(bitPattern: UInt32(bytes[o]) | UInt32(bytes[o + 1]) << 8 | UInt32(bytes[o + 2]) << 16 | UInt32(bytes[o + 3]) << 24)) }
        func s16(_ o: Int) -> Int { Int(Int16(bitPattern: UInt16(bytes[o]) | UInt16(bytes[o + 1]) << 8)) }
        return (0..<min(count, capacity)).compactMap { index in
            let base = start + index * record
            guard bytes[base + 0x40] != 0xCD, bytes[base + 0x41] != 0xCD, bytes[base + 0x40] != 0 else { return nil }
            return Prop(letter: bytes[base + 0x40], number: Int(bytes[base + 0x41]), x: s32(base + 0x10), y: s32(base + 0x14), z: s32(base + 0x18), yaw: s16(base + 0x24), tiltX: s16(base + 0x20), tiltY: s16(base + 0x22), partTurns: [s16(base + 0x26), s16(base + 0x2c)], partYaw: s16(base + 0x2a))
        }
    }

    /// Records in the per-cell table at the end of the file, and their size.
    private static let tableCapacity = 2500, tableRecord = 70
    /// The header in front of the prop table, and where it holds the number of props.
    private static let propHeaderSize = 0x2d4, propCountOffset = 0x28c

    /// The per-cell height table (see `objectHeights`), or empty when the end of the file does not look like it: every cell's
    /// record must repeat the cell's own x and y.
    private static func heightTable(_ bytes: [UInt8], cellCount: Int, width: Int) -> [Int] {
        let start = bytes.count - tableCapacity * tableRecord
        guard start > 0, cellCount <= 1600 else { return [] }
        var heights: [Int] = []
        heights.reserveCapacity(cellCount)
        for index in 0..<cellCount {
            let base = start + index * tableRecord
            guard Int(bytes[base + 68]) == index % width, Int(bytes[base + 69]) == index / width else { return [] }
            let value = Int32(bitPattern: UInt32(bytes[base + 24]) | UInt32(bytes[base + 25]) << 8 | UInt32(bytes[base + 26]) << 16 | UInt32(bytes[base + 27]) << 24)
            heights.append(Int(value))
        }
        return heights
    }
}

extension LevelMap {
    /// A diagnostic picture of the map: one square per cell coloured by terrain class, with a dot for
    /// each unit (white human, red computer, tan destroyable scenery), a dim one for scenery objects and a
    /// bright red one for each deployment cell. Row 0 is at the bottom, as on the game's own screens.
    /// Not the game's own look.
    public func debugImage(cellSize: Int = 12) -> IndexedImage {
        // Palette: 0 grid, 1...5 terrain classes 0...4 (and beyond, clamped), 6 human unit, 7 object,
        // 8 field with action points, 9 computer unit, 10 destroyable equipment, 11 deployment cell
        var colors: [RGBA8] = [RGBA8(r: 20, g: 20, b: 24)]
        colors += [
            RGBA8(r: 72, g: 74, b: 84), RGBA8(r: 60, g: 140, b: 80), RGBA8(r: 200, g: 180, b: 60),
            RGBA8(r: 70, g: 100, b: 170), RGBA8(r: 200, g: 120, b: 50),
        ]
        colors += [RGBA8(r: 255, g: 255, b: 255), RGBA8(r: 40, g: 40, b: 40), RGBA8(r: 120, g: 220, b: 230)]
        colors += [RGBA8(r: 235, g: 30, b: 40), RGBA8(r: 215, g: 190, b: 140), RGBA8(r: 255, g: 40, b: 40)]

        let side = cellSize
        let pixelWidth = width * side
        let pixelHeight = height * side
        var pixels = [UInt8](repeating: 0, count: pixelWidth * pixelHeight)

        func fill(cellX: Int, cellY: Int, inset: Int, index: UInt8) {
            let row = height - 1 - cellY  // row 0 at the bottom
            for y in inset..<(side - 1 - inset) {
                for x in inset..<(side - 1 - inset) {
                    pixels[(row * side + y) * pixelWidth + cellX * side + x] = index
                }
            }
        }

        for y in 0..<height {
            for x in 0..<width {
                let cell = self.cell(x: x, y: y)
                fill(cellX: x, cellY: y, inset: 0, index: UInt8(1 + min(Int(cell.terrainClass), 4)))
                if cell.objectWord != 0 { fill(cellX: x, cellY: y, inset: side / 3, index: 7) }
                if cell.actionPoints != 0 { fill(cellX: x, cellY: y, inset: side / 3, index: cell.actionPoints == 1 ? 11 : 8) }
            }
        }
        for unit in units {
            let color: UInt8 = switch unit.owner {
            case .human: 6
            case .computer: 9
            case .equipment: 10
            case .other: 6
            }
            fill(cellX: unit.x, cellY: unit.y, inset: side / 4, index: color)
        }
        return IndexedImage(width: pixelWidth, height: pixelHeight, pixels: pixels, palette: Palette(colors: colors))
    }
}

extension LevelMap {
    /// A plain-text table of the units, with type, weapon, skill and equipment names resolved through `rules`.
    public func unitReport(rules: GameRules) -> String {
        func pad(_ text: String, _ width: Int) -> String { text.count >= width ? text : text + String(repeating: " ", count: width - text.count) }
        func owner(_ unit: Unit) -> String {
            switch unit.owner {
            case .human(let player): "human \(player)"
            case .computer: "computer"
            case .equipment: "scenery"
            case .other(let raw): "other \(raw)"
            }
        }

        var lines = ["\(id)  \(levelName)  \(worldSet)  \(width)x\(height)  \(units.count) units",
                     pad("  #", 5) + pad("name", 20) + pad("type", 20) + pad("owner", 10) + pad("at", 9)
                         + pad("MP", 4) + pad("HP", 4) + pad("FP", 5) + pad("armour", 8) + pad("weapon", 24) + pad("ammo", 6)
                         + pad("skills", 14) + "equipment"]
        for unit in units {
            let type = rules.unitTypes[unit.typeID]?.name ?? "type \(unit.typeID)"
            let weapon = unit.weapon == 0 && unit.owner == .equipment ? "-" : (rules.weapons[unit.weapon]?.name ?? "#\(unit.weapon)")
            let skills = unit.skills
            let skillText = skills.total == 0 ? "-" : [skills.condition, skills.lightWeapon, skills.heavyWeapon, skills.technical, skills.medical, skills.leadership]
                .map(String.init).joined(separator: "/")
            let equipment = unit.equipment.map { rules.equipment[$0]?.name ?? "#\($0)" }.joined(separator: ", ")
            lines.append(pad("  \(unit.index)", 5) + pad(unit.name, 20) + pad(type, 20) + pad(owner(unit), 10)
                         + pad("(\(unit.x),\(unit.y))", 9) + pad("\(unit.movementPoints)", 4) + pad("\(unit.hitPoints)", 4)
                         + pad("\(unit.firePoints)", 5) + pad("\(unit.frontArmour)/\(unit.rearArmour)", 8) + pad(weapon, 24)
                         + pad(unit.ammunition == 255 ? "inf" : "\(unit.ammunition)", 6) + pad(skillText, 14) + equipment)
        }
        return lines.joined(separator: "\n")
    }
}
