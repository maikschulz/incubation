import Foundation
import simd

/// A 3D view of a mission map built from the map's own data: optionally a block of ground per cell (shaped
/// and coloured by terrain class; the app uses the level scene as ground instead), the scenery the cell
/// object words name, and the units. What is established and used here:
///   * a cell is 3,200 vertex units (4 m): the "4 m" wall objects measure 6 x 4 half-cells;
///   * terrain classes and their names come from `Info.lcl`;
///   * a cell object's number is a 0-based position in the world's catalogue (`WorldCatalogue`) when it is
///     in range, and otherwise an L-number (`L<number>E<world set>.3DI`, e.g. `L100EX00.3DI`). Pinned by
///     the first mission, where the pipes the game draws (two end caps around two pipe pieces) sit on cells
///     numbered 15, 12, 12, 15 = "Tube wall ending", "Tube wall - 4 m", "Tube wall - 4 m", "Tube wall ending";
///   * scenery units use their unit type's model file; other units are drawn as pillars.
public enum Battlefield {
    public static let cellSize: Float = 3200

    /// Top height of a cell's ground block by terrain class, in vertex units (y up).
    static func topHeight(ofTerrainClass terrain: Int) -> Float {
        switch terrain {
        case 2: 2400        // Wall
        case 3: -1600       // Hole
        case 4: -6400       // Deep Hole
        case 5: 480         // Debris
        case 7: 4000        // Enormous obstacle
        default: 0
        }
    }

    static func color(ofTerrainClass terrain: Int) -> SIMD3<Float> {
        switch terrain {
        case 1: SIMD3(0.36, 0.56, 0.38)       // Free Place
        case 2: SIMD3(0.86, 0.76, 0.30)       // Wall
        case 3: SIMD3(0.30, 0.40, 0.66)       // Hole
        case 4: SIMD3(0.56, 0.34, 0.20)       // Deep Hole
        case 5: SIMD3(0.52, 0.52, 0.52)       // Debris
        case 6: SIMD3(0.55, 0.72, 0.20)       // Poison
        case 7: SIMD3(0.62, 0.30, 0.30)       // Enormous obstacle
        case 8: SIMD3(0.92, 0.62, 0.20)       // Ladder
        case 9, 10: SIMD3(0.72, 0.32, 0.90)   // Teleporter
        default: SIMD3(0.20, 0.20, 0.22)      // Undefined
        }
    }

    /// World position (x, z) of a cell's centre: cell (0, 0) is centred on the origin and the map covers
    /// -1,600 ... 64,000 - 1,600 (the level scenes' floor tiles span exactly that, and their walls stand
    /// on its edge). Row 0 is at z = 0, the bottom edge of a top-down view looking along +z, which is how
    /// the game's own deployment screen draws the map.
    static func center(x: Int, y: Int, in map: LevelMap) -> SIMD2<Float> {
        SIMD2(Float(x) * cellSize, Float(y) * cellSize)
    }

    /// The fires the stage draws each draw (`FigureStage.appendFires`): an alien tube's grate an explosion pack destroyed burns at phase 6 (`A_FIRE1`) for the rest of the mission, a flame thrower's fire at its phase.
    public static func fireObjects(state: GameState) -> [(cell: GridPoint, phase: Int)] {
        var result: [(cell: GridPoint, phase: Int)] = []
        for index in state.cellPoints.indices where Int(state.cellPoints[index]) == GameState.destroyedEntryPoint {
            result.append((GridPoint(index % state.width, index / state.width), 6))
        }
        return result + state.fires.map { ($0.cell, $0.phase) }
    }

    /// The L-number file name for a cell object number, e.g. 10 in world "D00" -> "L010ED00.3DI".
    public static func objectName(number: Int, worldSet: String) -> String {
        "L" + String(repeating: "0", count: max(0, 3 - String(number).count)) + String(number) + "E\(worldSet).3DI"
    }

    /// The library object a cell's object number stands for: the catalogue entry at that position when
    /// there is one, else the L-number name (the shared `EX` objects of numbers 100 and up are tried too).
    public static func resolveObjectName(number: Int, worldSet: String, catalogue: WorldCatalogue?, objects: ObjectLibrary?) -> String? {
        if let catalogue, number < catalogue.entries.count {
            let name = catalogue.entries[number].fileName
            return objects?.contains(name) ?? true ? name : nil
        }
        let candidates = [objectName(number: number, worldSet: worldSet), objectName(number: number, worldSet: "X00")]
        return candidates.first { objects?.contains($0) ?? true }
    }

    /// The top of each cell's schematic block: by terrain class, except in worlds E and F, whose catalogues are lists of editor
    /// parts (24 m floors, facades) rather than of things standing on cells, so that a cell with an object is a plain block as
    /// high as the height table says (terraces and walls; the level's real scenery is not in the cells).
    public static func cellTops(map: LevelMap, catalogue: WorldCatalogue?) -> [Float] {
        var tops = map.cells.map { topHeight(ofTerrainClass: Int($0.terrainClass)) }
        if usesHeightCodes(catalogue) {
            for (index, cell) in map.cells.enumerated() where cell.objectNumber != 0 && cell.objectNumber < 200 {
                let height = map.objectHeights.indices.contains(index) ? map.objectHeights[index] : cell.objectNumber * 267
                if height > 0 { tops[index] = Float(height) }
            }
        }
        // A supply box's cell is blocked and carries the crate's height, but what stands there is the supply crate (`appendMarkers`), on the floor: the ground is the neighbours' floor.
        for (index, cell) in map.cells.enumerated() where isSupplyBox(cell) {
            let (x, y) = (index % map.width, index / map.width)
            var floors: [Float] = []
            for dy in -1...1 { for dx in -1...1 where (dx, dy) != (0, 0) && (0..<map.width).contains(x + dx) && (0..<map.height).contains(y + dy) {
                let other = (y + dy) * map.width + x + dx
                if map.cells[other].terrainClass != 2 { floors.append(tops[other]) }
            } }
            if let floor = floors.min() { tops[index] = floor }
        }
        return tops
    }

    /// Whether a cell holds a supply box: action points 10...18 (the boxes of `ExecuteUse`) or 38...42 (items).
    public static func isSupplyBox(_ cell: LevelMap.Cell) -> Bool { (10...18).contains(Int(cell.actionPoints)) || (38...42).contains(Int(cell.actionPoints)) }

    /// The picture of the first "Floor" part of a catalogue of editor parts: its first textured polygon's material.
    static func floorMaterial(catalogue: WorldCatalogue?, objects: ObjectLibrary) -> Int32? {
        partMaterial(startingWith: "floor", catalogue: catalogue, objects: objects)
    }

    /// The picture of the first part of a catalogue of editor parts whose description starts with `prefix` ("floor", "wall").
    static func partMaterial(startingWith prefix: String, catalogue: WorldCatalogue?, objects: ObjectLibrary) -> Int32? {
        guard let entry = catalogue?.entries.first(where: { $0.description.lowercased().hasPrefix(prefix) }),
              let prototype = try? objects.prototype(named: entry.fileName) else { return nil }
        return prototype.polygons.first { $0.material >= 0 }?.material
    }

    /// Whether a world's catalogue is a list of editor parts (`PART_A` ...) for building the level's scene, as the one of worlds
    /// E and F, rather than of things standing on cells: its cell objects are then drawn as plain blocks, not as catalogue pieces.
    public static func usesHeightCodes(_ catalogue: WorldCatalogue?) -> Bool {
        (catalogue?.entries.filter { $0.type.lowercased().hasPrefix("part") }.count ?? 0) >= 20
    }

    /// Objects wider than this (in cells) are drawn as a marker: they are shafts and the like that
    /// cannot simply be stood on one cell (the Elevator, object 3, is 11 cells long).
    static let largestPlacedObject: Float = 4 * cellSize

    /// Two cells' worth of floor: the smallest surface taken for a floor by default.
    public static let floorMinimumArea: Float = 2 * cellSize * cellSize

    /// Where the floor of a cell is looked for: surfaces above this are roofs and upper decks, not what the soldiers stand on. The mesh is no longer cut at it (the engine draws everything), but the floor under a cell is still
    /// the highest upward-facing surface below it (a stand-in: the engine takes the cell's height from the level's tables); without it `_C_140`'s soldiers stood on a roof 26,400 up and its camera looked through it.
    public static let floorCeiling: Float = 9600

    /// The height of the highest upward-facing surface of `scene` under the centre of each cell (nil where there is none): the
    /// floor the cell's object stands on. The roof is not in the mesh (`skippingAbove`), so what is highest is what the
    /// camera sees. Multi-level halls (`_C_118`) have floors at several heights that the terrain classes cannot tell.
    ///
    /// Only surfaces of at least `minimumArea` (in square units, seen from above) count: the tops of girders and railings
    /// inside a hall are not floors (the fallen girders in a corner of `_C_101` would lift its aliens 6 m).
    public static func groundHeights(of scene: RenderMesh, map: LevelMap, minimumArea: Float = 0, below ceiling: Float = .infinity) -> [Float?] {
        var heights = [Float?](repeating: nil, count: map.cells.count)
        let v = scene.vertices, size = cellSize
        var t = 0
        while t + 2 < scene.indices.count {
            defer { t += 3 }
            let a = v[Int(scene.indices[t])].position, b = v[Int(scene.indices[t + 1])].position, c = v[Int(scene.indices[t + 2])].position
            let normal = simd_cross(b - a, c - a)
            guard normal.y > 0.5 * simd_length(normal) else { continue }   // floors and ramps, not walls or undersides
            guard (a.y + b.y + c.y) / 3 <= ceiling else { continue }       // not the top of a roof or an upper deck: see `floorCeiling`
            guard abs(normal.y) / 2 >= minimumArea else { continue }       // not the top of a thin beam
            let (minX, maxX) = (min(a.x, b.x, c.x), max(a.x, b.x, c.x)), (minZ, maxZ) = (min(a.z, b.z, c.z), max(a.z, b.z, c.z))
            let (i0, i1) = (max(0, Int((minX / size).rounded(.up))), min(map.width - 1, Int((maxX / size).rounded(.down))))
            let (j0, j1) = (max(0, Int((minZ / size).rounded(.up))), min(map.height - 1, Int((maxZ / size).rounded(.down))))
            guard i0 <= i1, j0 <= j1 else { continue }
            // The plane's height at (x, z): y = a.y - (n.x (x - a.x) + n.z (z - a.z)) / n.y.
            for j in j0...j1 {
                for i in i0...i1 {
                    let p = SIMD2(Float(i) * size, Float(j) * size)
                    // Barycentric test in the xz plane.
                    let d = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
                    guard abs(d) > 1e-6 else { continue }
                    let l1 = ((b.z - c.z) * (p.x - c.x) + (c.x - b.x) * (p.y - c.z)) / d
                    let l2 = ((c.z - a.z) * (p.x - c.x) + (a.x - c.x) * (p.y - c.z)) / d
                    guard l1 >= -1e-4, l2 >= -1e-4, 1 - l1 - l2 >= -1e-4 else { continue }
                    let y = l1 * a.y + l2 * b.y + (1 - l1 - l2) * c.y
                    let index = j * map.width + i
                    if heights[index] == nil || y > heights[index]! { heights[index] = y }
                }
            }
        }
        return heights
    }

    /// Whether a level scene whose polygons span `low` ... `high` (x and z, scene units) can be the ground of `map`: the
    /// scene of a battlefield covers its grid, cell (cx, cy) centred at (3,200 cx, 3,200 cy), and reaches no more than a few
    /// grids beyond it (the surroundings: sky, other halls). The scenes of world E and F's levels are not like that: they
    /// are sets of objects spread over a hundred times the area: **not the ground, but the distant backdrop** (a city, pipes, machinery; `SceneLoader.battlefield` draws them behind the props, 2026-12-08, the user's screenshot of the real game shows them).
    public static func sceneCovers(_ map: LevelMap, low: SIMD2<Float>, high: SIMD2<Float>) -> Bool {
        let gridLow = SIMD2<Float>(repeating: -cellSize / 2)
        let gridHigh = SIMD2(Float(map.width), Float(map.height)) * cellSize - cellSize / 2
        let slack = cellSize
        let span = gridHigh - gridLow
        let reach = high - low
        return low.x <= gridLow.x + slack && low.y <= gridLow.y + slack && high.x >= gridHigh.x - slack && high.y >= gridHigh.y - slack
            && reach.x <= 9 * span.x && reach.y <= 9 * span.y
    }

    public struct Statistics: Sendable, Equatable {
        public var sceneryPlaced = 0
        public var sceneryMissing = 0
        public var sceneryTooLarge = 0
        /// Cells of worlds E and F, drawn as plain blocks as high as the height table says.
        public var sceneryAsHeights = 0
        /// Cells of supply boxes, which stand as the supply crate and take nothing from the catalogue.
        public var supplyBoxes = 0
        /// How often each catalogue entry (by description, else object number) was drawn as a stand-in box.
        public var missingNames: [String: Int] = [:]
        public var tooLargeNames: [String: Int] = [:]
        public var unitsWithModels = 0
        public var unitsAsPillars = 0
        /// Whether the ground is the level's own scene (set by the loader) rather than the schematic cell blocks.
        public var groundFromScene = false
    }

    public static func mesh(map: LevelMap, rules: GameRules, objects: ObjectLibrary?, catalogue: WorldCatalogue? = nil,
                            groundBlocks: Bool = true, includeUnits: Bool = true, includeDoors: Bool = true,
                            groundHeights: [Float?]? = nil, sceneryFromProps: Bool = false) -> (mesh: RenderMesh, statistics: Statistics) {
        var mesh = RenderMesh()
        var stats = Statistics()
        let size = cellSize
        let heightCoded = usesHeightCodes(catalogue)
        let tops = cellTops(map: map, catalogue: catalogue)
        // Worlds E and F build their ground from floor parts: the walkable blocks take the picture of the first one.
        let floorTexture: Int32? = heightCoded ? objects.flatMap { floorMaterial(catalogue: catalogue, objects: $0) } : nil
        let wallTexture: Int32? = heightCoded ? objects.flatMap { partMaterial(startingWith: "wall", catalogue: catalogue, objects: $0) } : nil
        let floorLevel = (tops.min() ?? 0) - 800

        func top(_ x: Int, _ y: Int) -> Float? { (0..<map.width).contains(x) && (0..<map.height).contains(y) ? tops[y * map.width + x] : nil }

        for y in 0..<map.height where groundBlocks {
            for x in 0..<map.width {
                let terrain = isSupplyBox(map.cell(x: x, y: y)) ? 1 : Int(map.cell(x: x, y: y).terrainClass)
                let color = color(ofTerrainClass: terrain)
                let height = tops[y * map.width + x]
                let c = center(x: x, y: y, in: map)
                let (x0, x1, z0, z1) = (c.x - size / 2, c.x + size / 2, c.y - size / 2, c.y + size / 2)
                if let floor = floorTexture, terrain != 2, terrain != 4 {
                    // A floor tile of the world, one cell of it (its texture covers four cells a side).
                    let step: Float = 4032 / 32768
                    let (u0, v0) = (Float((x % 4) * 4032 + 64) / 32768, Float((y % 4) * 4032 + 320) / 32768)
                    mesh.appendQuad(SIMD3(x0, height, z0), SIMD3(x0, height, z1), SIMD3(x1, height, z1), SIMD3(x1, height, z0), color: SIMD3(0.48, 0.48, 0.48),
                                    texture: floor, uv: [SIMD2(u0, v0), SIMD2(u0, v0 + step), SIMD2(u0 + step, v0 + step), SIMD2(u0 + step, v0)])
                } else if let wall = wallTexture, terrain == 2 {
                    mesh.appendQuad(SIMD3(x0, height, z0), SIMD3(x0, height, z1), SIMD3(x1, height, z1), SIMD3(x1, height, z0), color: SIMD3(0.48, 0.48, 0.48),
                                    texture: wall, uv: [SIMD2(0.05, 0.05), SIMD2(0.05, 0.17), SIMD2(0.17, 0.17), SIMD2(0.17, 0.05)])
                } else {
                    mesh.appendQuad(SIMD3(x0, height, z0), SIMD3(x0, height, z1), SIMD3(x1, height, z1), SIMD3(x1, height, z0), color: color)
                }

                // Side faces wherever the neighbour is lower (or the map ends), so blocks read as solid.
                // Row y+1 lies at larger z.
                let neighbours: [(dx: Int, dy: Int, a: SIMD3<Float>, b: SIMD3<Float>)] = [
                    (-1, 0, SIMD3(x0, 0, z1), SIMD3(x0, 0, z0)),
                    (1, 0, SIMD3(x1, 0, z0), SIMD3(x1, 0, z1)),
                    (0, 1, SIMD3(x1, 0, z1), SIMD3(x0, 0, z1)),
                    (0, -1, SIMD3(x0, 0, z0), SIMD3(x1, 0, z0)),
                ]
                for n in neighbours {
                    let below = top(x + n.dx, y + n.dy) ?? floorLevel
                    guard below < height else { continue }
                    if let wall = wallTexture {
                        // The side of a block: the wall part's picture, a cell across and a metre and a half (as the cell is wide) high.
                        let rise = (height - below) / size * 0.12
                        mesh.appendQuad(SIMD3(n.a.x, below, n.a.z), SIMD3(n.b.x, below, n.b.z), SIMD3(n.b.x, height, n.b.z), SIMD3(n.a.x, height, n.a.z), color: SIMD3(0.4, 0.4, 0.4),
                                        texture: wall, uv: [SIMD2(0.05, 0.05 + rise), SIMD2(0.17, 0.05 + rise), SIMD2(0.17, 0.05), SIMD2(0.05, 0.05)])
                    } else {
                        mesh.appendQuad(SIMD3(n.a.x, below, n.a.z), SIMD3(n.b.x, below, n.b.z), SIMD3(n.b.x, height, n.b.z), SIMD3(n.a.x, height, n.a.z), color: color * 0.8)
                    }
                }
            }
        }

        // The squad's deployment cells, as the game's red dots.
        for spot in map.deploymentCells where includeUnits {
            let c = center(x: spot.x, y: spot.y, in: map)
            let h = (groundHeights?[spot.y * map.width + spot.x] ?? tops[spot.y * map.width + spot.x]) + 60
            let r = size * 0.3
            mesh.appendQuad(SIMD3(c.x - r, h, c.y - r), SIMD3(c.x - r, h, c.y + r), SIMD3(c.x + r, h, c.y + r), SIMD3(c.x + r, h, c.y - r), color: SIMD3(1, 0.1, 0.1))
        }

        let wallCap = objects.flatMap { endCapTemplate(catalogue: catalogue, objects: $0) }
        let post = objects.flatMap { wallPost(catalogue: catalogue, objects: $0) }
        /// How many of the four neighbours of a cell hold a piece of tube wall.
        func isWall(_ i: Int, _ j: Int) -> Bool {
            guard (0..<map.width).contains(i), (0..<map.height).contains(j), let catalogue else { return false }
            let number = map.cell(x: i, y: j).objectNumber
            return number > 0 && number < catalogue.entries.count && catalogue.entries[number].description.localizedCaseInsensitiveContains("tube wall")
        }
        func describe(_ number: Int) -> String {
            guard let catalogue, number < catalogue.entries.count else { return "#\(number)" }
            return "#\(number) \(catalogue.entries[number].description)"
        }
        /// The catalogue's models by the height of their top, for cells whose number does not name what stands on them (see below).
        var heightModels: [Int: [String]] = [:]
        if let objects, let catalogue {
            for entry in catalogue.entries where entry.type == "Equipment" && !entry.description.lowercased().hasPrefix("dead") {
                if let prototype = try? objects.prototype(named: entry.fileName), !prototype.polygons.isEmpty { heightModels[Int(prototype.boundsMax.z), default: []].append(entry.fileName) }
            }
        }
        func modelByHeight(_ height: Int) -> String? { (-1...1).lazy.compactMap { heightModels[height + $0]?.first }.first }
        /// Cells already covered by a big object placed from another cell of the same cluster.
        var claimed = [Bool](repeating: false, count: map.cells.count)
        for y in 0..<map.height where !sceneryFromProps {
            cellLoop: for x in 0..<map.width {
                let cell = map.cell(x: x, y: y)
                guard cell.objectNumber != 0 else { continue }
                // A supply box's cell holds a height (the crate's) and nothing to draw from the catalogue: the box itself is the supply crate that `appendMarkers` stands there.
                if isSupplyBox(cell) { stats.supplyBoxes += 1; continue }
                if heightCoded { stats.sceneryAsHeights += 1; continue }
                if let skip = ProcessInfo.processInfo.environment["INCUBATION_SKIP"].flatMap({ Int($0) }), skip == cell.objectNumber { continue }
                let ground = groundHeights?[y * map.width + x] ?? tops[y * map.width + x]
                var name = resolveObjectName(number: cell.objectNumber, worldSet: map.worldSet, catalogue: catalogue, objects: objects)
                // A cell's object word is the height of what stands on it (`LevelMap.objectHeights`, which the line of sight compares with), and for the catalogue's "Dead" and symbol entries the number does not say what
                // stands there: in the first mission the 16 cells of number 29 (7489 high, two blocks of 2 x 4 cells) hold the Small storage house, the only model of that height and of the blocks' size (12.8 x 6.4 m), and the
                // 8 cells of number 11 (2862) hold crates. So such a cell takes the catalogue model whose top is that high; a "Dead" cell with none is not drawn (a screenshot shows no corpses there).
                if let catalogue, cell.objectNumber < catalogue.entries.count {
                    let entry = catalogue.entries[cell.objectNumber]
                    let isDead = entry.description.lowercased().hasPrefix("dead")
                    if isDead || entry.type == "Symbolobject" {
                        if let byHeight = modelByHeight(Int(cell.objectWord)) {
                            name = byHeight
                            // Two neighbouring cells of crate height are one long crate (`Crate - 2x4 m`), not two (a screenshot of the first mission shows one long box where the cells (14, 12) and (14, 13) are).
                            if let objects, let small = catalogue.entries.first(where: { $0.description.hasPrefix("Crate - 2x2") })?.fileName, name == small,
                               let longName = catalogue.entries.first(where: { $0.description.hasPrefix("Crate - 2x4") })?.fileName, let long = try? objects.prototype(named: longName), !long.polygons.isEmpty {
                                if claimed[y * map.width + x] { continue }
                                for (dx, dy) in [(1, 0), (0, 1)] where x + dx < map.width && y + dy < map.height {
                                    let other = (y + dy) * map.width + x + dx
                                    guard !claimed[other], map.cells[other].objectWord == cell.objectWord else { continue }
                                    claimed[y * map.width + x] = true; claimed[other] = true
                                    let middle = SIMD2((Float(x) + Float(x + dx)) / 2 * size, (Float(y) + Float(y + dy)) / 2 * size)
                                    let midX = (Int(long.boundsMin.x) + Int(long.boundsMax.x)) / 2, midY = (Int(long.boundsMin.y) + Int(long.boundsMax.y)) / 2
                                    let floorHeight = Float(groundHeights?[y * map.width + x] ?? tops[y * map.width + x]), lowest = Float(long.boundsMin.z)
                                    mesh.append(long, mapping: { v in
                                        let (ox, oy) = (Float(Int(v.x) - midX), Float(Int(v.y) - midY))
                                        return dx == 1 ? SIMD3(middle.x + ox, floorHeight + Float(v.z) - lowest, middle.y + oy) : SIMD3(middle.x + oy, floorHeight + Float(v.z) - lowest, middle.y + ox)
                                    })
                                    stats.sceneryPlaced += 2   // both cells (the second is skipped when its turn comes)
                                    continue cellLoop
                                }
                            }
                        }
                        else if isDead { stats.sceneryPlaced += 1; continue }
                    }
                }
                if let objects, let name, var prototype = try? objects.prototype(named: name), !prototype.polygons.isEmpty {
                    // A door stands closed; the play view draws the doors itself, open or shut as the game has them (`doors`).
                    if prototype.closedVertices != nil {
                        if !includeDoors { stats.sceneryPlaced += 1; continue }
                        prototype = prototype.closed()
                    }
                    let extent = prototype.boundsMax &- prototype.boundsMin
                    let c = center(x: x, y: y, in: map)
                    if isAreaObject(prototype) || (Float(max(extent.x, extent.y)) > largestPlacedObject && Float(max(extent.x, extent.y)) <= 30 * cellSize) {
                        // A ramp, hangar or crate tower covers many cells that all carry its number: one copy per cluster.
                        if !claimed[y * map.width + x] {
                            placeArea(prototype, cellX: x, cellY: y, number: cell.objectNumber, in: map, ground: ground, claimed: &claimed, mesh: &mesh)
                        }
                        stats.sceneryPlaced += 1
                    } else if Float(max(extent.x, extent.y)) > largestPlacedObject {
                        mesh.appendBox(min: SIMD3(c.x - 700, ground, c.y - 700), max: SIMD3(c.x + 700, ground + 2400, c.y + 700), color: SIMD3(0.3, 0.75, 0.85))
                        stats.sceneryTooLarge += 1
                        stats.tooLargeNames["\(name) \(describe(cell.objectNumber))", default: 0] += 1
                    } else {
                        placeScenery(prototype, cellX: x, cellY: y, in: map, ground: ground, wallCap: wallCap, belongs: isWall(x, y) ? isWall : nil, mesh: &mesh)
                        // The game closes a wall with a big post (the "Tube wall crossing"), one cell wide, on its ending's cell. A
                        // straight piece that merely ends in the open is closed flat by its tube's cap instead (see `placeScenery`).
                        if let post, let catalogue, cell.objectNumber < catalogue.entries.count,
                           catalogue.entries[cell.objectNumber].description.localizedCaseInsensitiveContains("wall ending") {
                            place(post, atCell: c, ground: ground, in: &mesh)
                        }
                        stats.sceneryPlaced += 1
                    }
                } else {
                    // A number with no model at all (the symbol "Arrow", and the filler numbers that mark solid parts of the hall)
                    // or a symbol with nothing to draw is not shown: the cell's own block already shows that it is blocked. A model
                    // that exists but cannot be read still gets a box, so that it is noticed.
                    var reason = name == nil ? "not in library" : "no polygons"
                    var unreadable = objects == nil   // no library at all: every object is a stand-in
                    if let objects, let name { do { _ = try objects.prototype(named: name) } catch { reason = "\(error)"; unreadable = true } }
                    if unreadable {
                        let c = center(x: x, y: y, in: map)
                        mesh.appendBox(min: SIMD3(c.x - 500, ground, c.y - 500), max: SIMD3(c.x + 500, ground + 1200, c.y + 500), color: SIMD3(0.8, 0.7, 0.5))
                    }
                    stats.sceneryMissing += 1
                    stats.missingNames["\(name ?? "-") [\(reason)] \(describe(cell.objectNumber))", default: 0] += 1
                }
            }
        }

        for unit in map.units where includeUnits {
            let ground = groundHeights?[unit.y * map.width + unit.x] ?? tops[unit.y * map.width + unit.x]
            let c = center(x: unit.x, y: unit.y, in: map)
            if let objects, let model = rules.unitTypes[unit.typeID]?.modelFile, unit.owner == .equipment,
               let prototype = try? objects.prototype(named: model), !prototype.polygons.isEmpty {
                place(prototype, atCell: c, ground: ground, in: &mesh)
                stats.unitsWithModels += 1
            } else {
                let color: SIMD3<Float> = switch unit.owner {
                case .human: SIMD3(0.95, 0.95, 1.0)
                case .computer: SIMD3(0.92, 0.15, 0.15)
                default: SIMD3(0.8, 0.7, 0.5)
                }
                mesh.appendBox(min: SIMD3(c.x - 450, ground, c.y - 450), max: SIMD3(c.x + 450, ground + 1700, c.y + 450), color: color)
                stats.unitsAsPillars += 1
            }
        }
        return (mesh, stats)
    }

    // MARK: Props

    /// The model a prop's object number names in a world's library: `L<number>E<world letter>00` below 100 (`L011EE00` in world E), `L<number>EX00` from 100 on (the crates, doors and hatches shared by all worlds); the first
    /// model of that number if the exact name is not there (`L100EA00` and `L100EX00` are both doors).
    public static func propModelName(number: Int, worldSet: String, objects: ObjectLibrary) -> String? {
        let prefix = String(format: "L%03dE", number)
        let exact = prefix + (number >= 100 ? "X" : String(worldSet.prefix(1))) + "00.3DI"
        if objects.contains(exact) { return exact }
        return objects.names.first { $0.hasPrefix(prefix) && $0.hasSuffix("00.3DI") }
    }

    /// The numbers of the props the play view animates itself: the supply crate and the two ammunition boxes (their lids, `overlay`).
    static let crateNumbers: Set<Int> = [101, 115, 116]

    /// Where a prop's model goes: its record's position (x, y, and z above `ground`), turned about the vertical by the record's word (4096 to a turn, the sense the crates' ring in `_C_126` fixes). Returns the vertex mapping to the
    /// renderer's space (x right, y up, z forward).
    public static func propMapping(_ prop: LevelMap.Prop, ground: Float) -> (SIMD3<Int32>) -> SIMD3<Float> {
        let turn = -Float(prop.yaw) * 2 * .pi / 4096
        let (sine, cosine) = (sin(turn), cos(turn))
        return { v in
            let (x, y) = (Float(v.x), Float(v.y))
            return SIMD3(Float(prop.x) + x * cosine - y * sine, ground + Float(prop.z) + Float(v.z), Float(prop.y) + x * sine + y * cosine)
        }
    }

    /// The scenery the map's own prop table lists (up to 150 records, `LevelMap.Prop`): what stands on the floor, exactly where and how turned the designer put it. In the worlds E and F these props are the whole battlefield
    /// (12-cell floors, walls, a long beam, buildings far off; the cells there only carry collision data). The crates and ammunition boxes (`overlay` draws them with their lids) and the models with moving parts (doors, hatches:
    /// `propDoors`) are left out. `ground` is the floor under a cell, `ceiling` drops the polygons whose middle is above it (roofs, as for the level scenes).
    public static func propScenery(map: LevelMap, objects: ObjectLibrary, ground: (GridPoint) -> Float = { _ in 0 }, ceiling: Float? = nil, excluding movable: Set<GridPoint> = []) -> RenderMesh {
        var mesh = RenderMesh()
        var models: [Int: Prototype?] = [:]
        for prop in map.props where !crateNumbers.contains(prop.number) && !movable.contains(prop.cell) {
            if let skip = ProcessInfo.processInfo.environment["INCUBATION_SKIPPROP"], skip.split(separator: ",").contains(where: { Int($0) == prop.number }) { continue }   // debug: leave these model numbers out
            let model: Prototype?
            if let known = models[prop.number] { model = known } else {
                model = propModelName(number: prop.number, worldSet: map.worldSet, objects: objects).flatMap { try? objects.prototype(named: $0) }.flatMap { $0.polygons.isEmpty || $0.closedVertices != nil || $0.part != nil || !$0.turningParts.isEmpty ? nil : $0 }
                models[prop.number] = model
            }
            guard let model else { continue }
            if isEntryPoint(prop, in: map), model.withCapLid() != nil { continue }   // an alien tube's grate is drawn with its lid by `propDoors`
            let cell = prop.cell
            let floor = (0..<map.width).contains(cell.x) && (0..<map.height).contains(cell.y) ? ground(cell) : 0
            mesh.append(model, skippingAbove: ceiling, mapping: propMapping(prop, ground: floor))
        }
        return mesh
    }

    /// Whether a prop stands on an alien entry point (action points 70: the tubes `OpenTube` opens).
    static func isEntryPoint(_ prop: LevelMap.Prop, in map: LevelMap) -> Bool {
        let cell = prop.cell
        return (0..<map.width).contains(cell.x) && (0..<map.height).contains(cell.y) && map.cell(x: cell.x, y: cell.y).actionPoints == 70
    }

    /// The props whose model has moving parts (doors, hatches), with the model: the play view draws them shut or open (`propDoorMesh`).
    public static func propDoors(map: LevelMap, objects: ObjectLibrary?) -> [(prop: LevelMap.Prop, prototype: Prototype)] {
        guard let objects else { return [] }
        return map.props.compactMap { prop in
            guard !crateNumbers.contains(prop.number), let name = propModelName(number: prop.number, worldSet: map.worldSet, objects: objects),
                  let prototype = try? objects.prototype(named: name), !prototype.polygons.isEmpty else { return nil }
            if prototype.closedVertices != nil || prototype.part != nil { return (prop, prototype) }
            // An alien tube whose model has no moving part (`_C_101`'s grates) opens by its lid: the grate's flat plate.
            if isEntryPoint(prop, in: map), let lidded = prototype.withCapLid() { return (prop, lidded) }
            return nil
        }
    }

    /// The props whose model hinges its leaves about x (the drawbridge `L026E`: `Prototype.turningParts`), drawn by `hingedMesh`.
    public static func hingedProps(map: LevelMap, objects: ObjectLibrary?) -> [(prop: LevelMap.Prop, prototype: Prototype)] {
        guard let objects else { return [] }
        return map.props.compactMap { prop in
            guard !crateNumbers.contains(prop.number), let name = propModelName(number: prop.number, worldSet: map.worldSet, objects: objects),
                  let prototype = try? objects.prototype(named: name), !prototype.polygons.isEmpty, !prototype.turningParts.isEmpty, prototype.closedVertices == nil, prototype.part == nil else { return nil }
            return (prop, prototype)
        }
    }

    /// The drawbridge at the turns of its parts (`turns(cell)`: the angle words of the first and second part about x, 4096 to a turn, in the executable's record words +0x26 and +0x2c). A part's vertices are relative to its pivot; a turn
    /// `a` takes (y, z) to (y cos a - z sin a, y sin a + z cos a) about the pivot (model axes: y forward, z up), so +960 raises the first leaf's tip and -960 the second's, the stored words of a raised bridge.
    public static func hingedMesh(_ props: [(prop: LevelMap.Prop, prototype: Prototype)], turns: (GridPoint) -> [Float]) -> RenderMesh {
        var mesh = RenderMesh()
        for (prop, prototype) in props {
            let words = turns(prop.cell)
            var turned = prototype.vertices
            for (index, part) in prototype.turningParts.enumerated() where index < words.count {
                let angle = words[index] * 2 * .pi / 4096
                let (s, c) = (sin(angle), cos(angle))
                for i in part.vertices {
                    let v = prototype.vertices[i]
                    let (y, z) = (Float(v.y), Float(v.z))
                    turned[i] = SIMD3(part.pivot.x + v.x, part.pivot.y + Int32((y * c - z * s).rounded()), part.pivot.z + Int32((y * s + z * c).rounded()))
                }
            }
            let shown = Prototype(name: prototype.name, radius: prototype.radius, boundsMin: prototype.boundsMin, boundsMax: prototype.boundsMax, vertices: turned, polygons: prototype.polygons)
            mesh.append(shown, mapping: propMapping(prop, ground: 0))
        }
        return mesh
    }

    /// The platform models: the props that stand on a centre of the script's `Platform` commands (the static scenery leaves them out; `platformMesh` draws them where they have got to).
    public static func platformProps(map: LevelMap, objects: ObjectLibrary?, centres: Set<GridPoint>) -> [(prop: LevelMap.Prop, prototype: Prototype)] {
        guard !centres.isEmpty else { return [] }
        return modelled(map.props.filter { centres.contains($0.cell) }, map: map, objects: objects)
    }

    /// The props of `props` that have a plain model to draw apart from the scenery (not a crate, not a model with parts).
    public static func modelled(_ props: [LevelMap.Prop], map: LevelMap, objects: ObjectLibrary?) -> [(prop: LevelMap.Prop, prototype: Prototype)] {
        guard let objects else { return [] }
        return props.compactMap { prop in
            guard !crateNumbers.contains(prop.number), let name = propModelName(number: prop.number, worldSet: map.worldSet, objects: objects),
                  let prototype = try? objects.prototype(named: name), !prototype.polygons.isEmpty, prototype.closedVertices == nil, prototype.part == nil else { return nil }
            return (prop, prototype)
        }
    }

    /// A wall a `CrushWall` command brings down: the command's cell, the model, and the cells the model covers.
    public struct CrushWall: Sendable {
        public var cell: GridPoint
        public var prop: LevelMap.Prop
        public var prototype: Prototype
        public var cells: [GridPoint]
    }

    /// The walls of the commands at `cells`, in that order: each takes the nearest prop still standing.
    public static func crushWalls(at cells: [GridPoint], map: LevelMap, objects: ObjectLibrary?) -> [CrushWall] {
        var walls: [CrushWall] = []
        for cell in cells where !walls.contains(where: { $0.cell == cell }) {
            guard let prop = map.crushWallProp(x: cell.x, y: cell.y, excluding: walls.map(\.prop)), let model = modelled([prop], map: map, objects: objects).first else { continue }
            walls.append(CrushWall(cell: cell, prop: prop, prototype: model.prototype, cells: coveredCells(prop, model.prototype, map: map)))
        }
        return walls
    }

    /// The cells a model covers (`0x42f410`): those where a ray straight down meets it 200 to either side of the cell's middle along x or along y.
    public static func coveredCells(_ prop: LevelMap.Prop, _ prototype: Prototype, map: LevelMap) -> [GridPoint] {
        var mesh = RenderMesh()
        mesh.append(prototype, mapping: propMapping(prop, ground: 0))
        let scene = RayScene(mesh)
        let (low, high) = (mesh.boundsMin, mesh.boundsMax)
        guard !mesh.vertices.isEmpty else { return [] }
        var covered: [GridPoint] = []
        for y in 0..<map.height where Float(y) * cellSize >= low.z - 200 && Float(y) * cellSize <= high.z + 200 {
            for x in 0..<map.width where Float(x) * cellSize >= low.x - 200 && Float(x) * cellSize <= high.x + 200 {
                let (cx, cz) = (Float(x) * cellSize, Float(y) * cellSize)
                let probes: [SIMD2<Float>] = [SIMD2(cx - 200, cz), SIMD2(cx + 200, cz), SIMD2(cx, cz - 200), SIMD2(cx, cz + 200)]
                if probes.contains(where: { !scene.isClear(from: SIMD3($0.x, 100_000, $0.y), to: SIMD3($0.x, -100_000, $0.y), forward: true) }) { covered.append(GridPoint(x, y)) }
            }
        }
        return covered
    }

    /// The walls that stand, or are on their way down: `draws` is how far each falling one has got (`0x415de8`: 480 down and 102 of 4,096 round its x axis, the word +0x20, a draw); one in `gone` with no entry there is left out.
    public static func crushWallMesh(_ walls: [CrushWall], draws: [GridPoint: Float], gone: Set<GridPoint>) -> RenderMesh {
        var mesh = RenderMesh()
        for wall in walls where draws[wall.cell] != nil || !gone.contains(wall.cell) {
            let fallen = draws[wall.cell] ?? 0
            let turn = -fallen * 102 * 2 * Float.pi / 4096
            let (sine, cosine) = (sin(turn), cos(turn))
            let map = propMapping(wall.prop, ground: -fallen * 480)
            mesh.append(wall.prototype, mapping: { v in
                guard fallen > 0 else { return map(v) }
                let (y, z) = (Float(v.y), Float(v.z))
                return map(SIMD3(v.x, Int32((y * cosine - z * sine).rounded()), Int32((y * sine + z * cosine).rounded())))
            })
        }
        return mesh
    }

    /// The platform models at their places: moved by the cells in `shifts` (keyed by the cell a model started on) and by `lag` world units besides (the part of a slide still to come).
    /// **The prop's height is absolute** (`prop.z`, 0, 6,400 or 11,200 in the shipped maps), not above the floor under its cell: that floor is the bottom of the shaft the platform runs in (-360,000 in `_C_105`), and a model
    /// put on it was drawn 112 cells down, a few pixels wide in the overview (the user's screenshot shows two clear blocks).
    public static func platformMesh(_ platforms: [(prop: LevelMap.Prop, prototype: Prototype)], map: LevelMap, shifts: [GridPoint: GridPoint], lag: [GridPoint: SIMD2<Float>] = [:]) -> RenderMesh {
        var mesh = RenderMesh()
        for (prop, prototype) in platforms {
            let shift = shifts[prop.cell] ?? .zero, extra = lag[prop.cell] ?? .zero
            let moved = LevelMap.Prop(letter: prop.letter, number: prop.number, x: prop.x + shift.x * 3200 + Int(extra.x.rounded()), y: prop.y + shift.y * 3200 + Int(extra.y.rounded()), z: prop.z, yaw: prop.yaw)
            mesh.append(prototype, mapping: propMapping(moved, ground: 0))
        }
        return mesh
    }

    /// The elevator models (`Elevator`), each raised by `rise` of its cell from where the map put it.
    public static func elevatorMesh(_ elevators: [(prop: LevelMap.Prop, prototype: Prototype)], rise: (GridPoint) -> Float) -> RenderMesh {
        var mesh = RenderMesh()
        for (prop, prototype) in elevators {
            mesh.append(prototype, mapping: propMapping(prop, ground: rise(prop.cell)))
        }
        return mesh
    }

    /// The footbridge models (`FootBridge`): each stands where its prop is, one that has fallen (`fallen`, by its centre cell) is left out, one that is falling (`falls`) is dropped by `drop` and turned by `yaw` more about the vertical and
    /// tilted by `tiltY` (the angle words +0x24 and +0x22 of its record, 4,096 to a turn, which `0x414d5b` and `0x414d5f` add to every draw; the engine's matrix turns the model about the vertical first and then about the world's depth axis, `E3D_init_matrix_RzRxRy`).
    public static func bridgeMesh(_ bridges: [(prop: LevelMap.Prop, prototype: Prototype)], falls: [GridPoint: FigureStage.BridgeFall], fallen: (GridPoint) -> Bool) -> RenderMesh {
        var mesh = RenderMesh()
        for (prop, prototype) in bridges {
            let fall = falls[prop.cell]
            if fall == nil, fallen(prop.cell) { continue }
            var turned = prop
            turned.yaw += Int((fall?.yaw ?? 0).rounded())
            let (drop, tilt) = (fall?.drop ?? 0, (fall?.tiltY ?? 0) * 2 * .pi / 4096)
            let base = propMapping(turned, ground: 0)
            let origin = SIMD3(Float(prop.x), Float(prop.z), Float(prop.y))
            let (ts, tc) = (sin(tilt), cos(tilt))
            mesh.append(prototype, mapping: { v in
                // The yaw first, then the tilt about the world's depth axis through the model's origin (`E3D_init_matrix_RzRxRy`).
                let placed = base(v), d = placed - origin
                var out = origin + SIMD3(tc * d.x + ts * d.y, -ts * d.x + tc * d.y, d.z)
                out.y -= drop
                return out
            })
        }
        return mesh
    }

    /// The pieces of land `GrowingLand` has grown (`GameState.growths`): each model (a slab 3,200 across, centred on its own origin) on the floor of its cell's centre.
    public static func growthMesh(_ growths: [GameState.Growth], objects: ObjectLibrary?, ground: (GridPoint) -> Float = { _ in 0 }) -> RenderMesh {
        var mesh = RenderMesh()
        guard let objects else { return mesh }
        for growth in growths {
            guard let model = try? objects.prototype(named: growth.model), !model.polygons.isEmpty else { continue }
            let prop = LevelMap.Prop(letter: 69, number: 0, x: growth.cell.x * 3200, y: growth.cell.y * 3200, z: 0, yaw: 0)
            mesh.append(model, mapping: propMapping(prop, ground: ground(growth.cell)))
        }
        return mesh
    }

    /// The holes `GroundUnit` opened: the model `L110EX00.3DI` (a quad 2,400 across, 160 above the floor, drawn as type 32: the floor behind it is multiplied by its inverted picture, a dark pit) on the cell
    /// it was made on, standing where the executable puts it (`0x411fb0`: `0x404e30` at the cell object's own position).
    public static func holeMesh(_ holes: [GridPoint], objects: ObjectLibrary?, ground: (GridPoint) -> Float = { _ in 0 }) -> RenderMesh {
        var mesh = RenderMesh()
        guard let objects, !holes.isEmpty, let model = try? objects.prototype(named: "L110EX00.3DI"), !model.polygons.isEmpty else { return mesh }
        for cell in holes {
            let prop = LevelMap.Prop(letter: 69, number: 0, x: cell.x * 3200, y: cell.y * 3200, z: 0, yaw: 0)
            mesh.append(model, mapping: propMapping(prop, ground: ground(cell)))
        }
        return mesh
    }

    /// The door props, each shut (its leaves across the opening) while `isShut` says so and open (the leaves retracted below the floor, as stored) otherwise.
    public static func propDoorMesh(_ doors: [(prop: LevelMap.Prop, prototype: Prototype)], map: LevelMap, ground: (GridPoint) -> Float = { _ in 0 }, isShut: (LevelMap.Prop) -> Bool) -> RenderMesh {
        propDoorMesh(doors, map: map, ground: ground, pose: { isShut($0) ? 0 : 1 })
    }

    /// The same with each door's pose between shut (0) and open (1).
    public static func propDoorMesh(_ doors: [(prop: LevelMap.Prop, prototype: Prototype)], map: LevelMap, ground: (GridPoint) -> Float = { _ in 0 }, pose: (LevelMap.Prop) -> Float) -> RenderMesh {
        var mesh = RenderMesh()
        for (prop, prototype) in doors {
            let cell = prop.cell
            let floor = (0..<map.width).contains(cell.x) && (0..<map.height).contains(cell.y) ? ground(cell) : 0
            mesh.append(prototype.blended(pose(prop)), mapping: propMapping(prop, ground: floor))
        }
        return mesh
    }

    // MARK: Doors

    /// The cells of a map that hold a door, with the object that stands there.
    public static func doorCells(map: LevelMap, objects: ObjectLibrary?, catalogue: WorldCatalogue?) -> [(index: Int, prototype: Prototype)] {
        // (In worlds E and F the cell numbers are not objects at all.)
        guard let objects, !usesHeightCodes(catalogue) else { return [] }
        return map.cells.indices.compactMap { index in
            let number = map.cells[index].objectNumber
            guard number != 0, let name = resolveObjectName(number: number, worldSet: map.worldSet, catalogue: catalogue, objects: objects),
                  let prototype = try? objects.prototype(named: name), prototype.closedVertices != nil else { return nil }
            return (index, prototype)
        }
    }

    /// The doors of a map, each closed while its cell is still blocked terrain in `state` and open (its leaves retracted below the
    /// floor, as stored) once a script has cleared it. Placed exactly as `mesh` places them.
    public static func doors(_ doors: [(index: Int, prototype: Prototype)], map: LevelMap, state: GameState, groundHeights: [Float?]? = nil) -> RenderMesh {
        self.doors(doors, map: map, pose: { cell in state.terrain[cell.y * map.width + cell.x] != 2 || state.openedProps.contains(cell) ? 1 : 0 }, groundHeights: groundHeights)
    }

    /// The same with each door's pose between shut (0) and open (1), as a slide or a swing in progress shows it.
    public static func doors(_ doors: [(index: Int, prototype: Prototype)], map: LevelMap, pose: (GridPoint) -> Float, groundHeights: [Float?]? = nil) -> RenderMesh {
        var mesh = RenderMesh()
        for (index, prototype) in doors {
            let cell = GridPoint(index % map.width, index / map.width)
            let ground = groundHeights?[index] ?? topHeight(ofTerrainClass: Int(map.cells[index].terrainClass))
            placeScenery(prototype.blended(pose(cell)), cellX: cell.x, cellY: cell.y, in: map, ground: ground, mesh: &mesh)
        }
        return mesh
    }

    // MARK: Play overlay

    /// The moving parts of a game in progress, drawn over the static battlefield: units (humans white, the
    /// computer's red, with a small nose showing the facing), scenery units such as barrels, the cells the
    /// selected unit can reach (bluer and darker the more action points the step costs) and, while the
    /// squad is deployed, the deployment cells. Heights are the floor's: the real ground is the level scene.
    public static func overlay(state: GameState, selected: Int?, objects: ObjectLibrary?, skippingUnits drawnElsewhere: Set<Int> = [], hiddenUnits hidden: Set<Int> = [], unseenUnits unseen: Set<Int> = [], lingeringUnits lingering: Set<Int> = [],
                               groundHeights: [Float?]? = nil, cellPlates: Bool = true, groundObjectLag: [GridPoint: SIMD2<Float>] = [:], hiddenMines: Set<GridPoint> = [], firesDrawnElsewhere: Bool = false) -> RenderMesh {
        var mesh = RenderMesh()
        let size = cellSize
        /// Where a ground object stands: its cell's middle, less the part of a platform's slide still to come.
        func objectPlace(_ cell: GridPoint) -> SIMD2<Float> { SIMD2(Float(cell.x) * size, Float(cell.y) * size) + (groundObjectLag[cell] ?? .zero) }

        /// The floor under a cell, on maps whose scene has floors at several heights.
        func floor(_ point: GridPoint) -> Float {
            guard let groundHeights, point.x >= 0, point.y >= 0, point.x < state.width, point.y < state.height else { return 0 }
            return groundHeights[point.y * state.width + point.x] ?? 0
        }
        func plate(_ point: GridPoint, radius: Float, height raised: Float, color: SIMD3<Float>) {
            let c = SIMD2(Float(point.x) * size, Float(point.y) * size)
            let r = size * radius
            let height = raised + floor(point)
            mesh.appendQuad(SIMD3(c.x - r, height, c.y - r), SIMD3(c.x - r, height, c.y + r), SIMD3(c.x + r, height, c.y + r), SIMD3(c.x + r, height, c.y - r), color: color)
        }

        /// The game's own models for the markers: `A_MK_0A` (the red disk of a placement field of player 0, a flat square 3200 wide with its picture), `A_BLIB` (the green spike of a hidden alien) and `A_BOX` (a supply box).
        func model(_ name: String) -> Prototype? {
            guard let objects, let prototype = try? objects.prototype(named: name), !prototype.polygons.isEmpty else { return nil }
            return prototype
        }
        // The placement spots are not drawn here: the game screen draws its own small marker over each free spot (a 2D picture of the game's `mp.LIB`).
        if state.phase == .deployment, cellPlates {
            for spot in state.deploymentCells { plate(spot, radius: 0.4, height: 40, color: SIMD3(1, 0.1, 0.1)) }
        }
        // The map's props that are crates: the supply crate (number 101, `L101EX00`: a body and a lid) on the cells of codes 10...18 and 38...42, the ammunition boxes (115, 116) on code 12. The table holds each one's
        // place and turn (see `LevelMap.Prop`); a crate on a cell that was a box stays after it is opened, its lid up by the executable's 400 of 4096 (35 degrees: `0x410780` adds 20 twenty times to the lid's first angle
        // word, +0x26, and never turns it back), the lid's own origin being its hinge corner. **The height is the record's own** (`prop.z`, absolute: the executable adds no floor to it, as `platformMesh` says of the platforms): the crates of the footbridge missions stand on the footpaths 7,200 up, over pedestals the scenery's floor lists at 3,200, and a stack is just records with higher z.
        let crates = Dictionary(uniqueKeysWithValues: [101, 115, 116].compactMap { number in model(String(format: "L%03dEX00.3DI", number)).map { (number, $0) } })
        let boxCells = Set(state.supplyBoxCells)
        for prop in state.props where crates[prop.number] != nil {
            let cell = prop.cell
            guard state.supplyBoxCells.isEmpty || (0..<state.width).contains(cell.x) && (0..<state.height).contains(cell.y) else { continue }
            let opened = boxCells.contains(cell) && state.cellPoints[cell.y * state.width + cell.x] == 0
            Self.append(crates[prop.number]!, at: SIMD2(Float(prop.x), Float(prop.y)), ground: Float(prop.z), turn: -Float(prop.yaw) * 2 * .pi / 4096, opened: opened, to: &mesh)
        }
        // The victory points: `0x431e30` (the cell loop of the map's set-up) puts the model `A_MK_<n>A` (action points 80...84, n = points - 80: neutral and the players 1...4) or `A_MK_<n>B` (85...89) on every cell whose action points are 80...89,
        // at the position of the cell's own object: a flat tile 3,200 across with the letter (white for neutral, red for the first player, ...). The red A of the missions' target cell (81) is this.
        for index in state.cellPoints.indices where (80...89).contains(Int(state.cellPoints[index])) {
            let n = Int(state.cellPoints[index]) - 80
            guard let marker = model("A_MK_\(n % 5)\(n < 5 ? "A" : "B").3DI") else { continue }
            let cell = GridPoint(index % state.width, index / state.width)
            // The model's own height (80: its vertices lie at z = 80) is kept, as the executable keeps it (the object's position plus the model's vertices): standing the tile's bottom on the floor made it coplanar with the floor, which flickered.
            let (x, y, base) = (Float(cell.x) * size, Float(cell.y) * size, floor(cell))
            mesh.append(marker) { v in SIMD3(x + Float(v.x), base + Float(v.z), y + Float(v.y)) }
        }
        // An entry point an explosion pack destroyed (cell code 71) burns for the rest of the mission. `0x42f840`, called with kind 6 from `ExecuteUse` case 16 (`0x46e0bf`), copies the name `A_FIRE1.3DI` (kinds 0-1 take
        // `A_FIRE3`, 2-3 `A_FIRE2`, the rest `A_FIRE1`), creates a scene object of kind 1 (`0x4069c0`, in a table of 80 records of 66 bytes) at the position of the cell's own object record (x, y, height) moved by a random -300...300 along x and y,
        // and notes the fire in the cell (+0x0e the kind, +0x0f the object, +0x10 a one). **The fire flickers** (2026-12-11): the per-draw loop (`0x407179`) gives a kind 1 object's two parts a new random z angle every draw (`0x4071af`);
        // that is drawn by `FigureStage.appendFires`. This static picture (one frame: the parts as stored) only serves where there is no stage (`firesDrawnElsewhere` false).
        if !firesDrawnElsewhere, let fire = model("A_FIRE1.3DI") {
            for index in state.cellPoints.indices where Int(state.cellPoints[index]) == GameState.destroyedEntryPoint {
                let cell = GridPoint(index % state.width, index / state.width)
                // The game draws the jitter at random when the pack goes off; a hash of the cell stands in, so the picture is the same every time.
                func jitter(_ salt: Int) -> Float { Float(((cell.x &* 7919 &+ cell.y &* 104729 &+ salt &* 15485863) % 601 + 601) % 601 - 300) }
                let (x, z, base) = (Float(cell.x) * size + jitter(1), Float(cell.y) * size + jitter(2), floor(cell))
                let start = mesh.vertices.count
                mesh.append(fire) { v in SIMD3(x + Float(v.x), base + Float(v.z), z + Float(v.y)) }
                _ = start   // type 28 polygons: added to what lies behind (mode 6), left as `RenderMesh` marks them
            }
        }
        if let selected, state.units.indices.contains(selected) {
            if state.phase == .playing, state.side == .human, cellPlates {
                for (point, cost) in state.reachableCells(for: selected) {
                    let shade: SIMD3<Float> = switch cost {
                    case 1: SIMD3(0.85, 0.95, 1.0)
                    case 2: SIMD3(0.55, 0.82, 1.0)
                    case 3: SIMD3(0.35, 0.65, 1.0)
                    default: SIMD3(0.25, 0.45, 0.9)
                    }
                    plate(point, radius: 0.36, height: 50, color: shade)
                }
            }
            if cellPlates, let position = state.units[selected].position { plate(position, radius: 0.5, height: 60, color: SIMD3(0.2, 1, 0.3)) }
        }

        // The ground objects of the cells (`0x42fa70`, `0x42fb90`): a mine is `A_MINE.3DI` on its cell, a shield `A_SHILD.3DI`.
        for (name, cells) in [("A_MINE.3DI", state.mines.map(\.cell).filter { !hiddenMines.contains($0) }), ("A_SHILD.3DI", firesDrawnElsewhere ? [] : state.fields.map(\.cell))] {   // the stage draws the shields, turning, when there is one
            guard let prototype = model(name) else { continue }
            for cell in cells {
                place(prototype, atCell: objectPlace(cell), ground: floor(cell), in: &mesh)   // the shield's polygons are type 28: added to what lies behind
            }
        }
        // The flame thrower's fires (`0x42f840`: the model by phase, 4 and up `A_FIRE1`, 2-3 `A_FIRE2`, 0-1 `A_FIRE3`; type 28 polygons, added to what lies behind).
        for fire in state.fires where !firesDrawnElsewhere {
            guard let prototype = model(fire.phase >= 4 ? "A_FIRE1.3DI" : fire.phase >= 2 ? "A_FIRE2.3DI" : "A_FIRE3.3DI") else { continue }
            place(prototype, atCell: objectPlace(fire.cell), ground: floor(fire.cell), in: &mesh)
        }
        // The glows `SetGroundFire` scattered (`0x42fcb0`): `GLOW1.3DI` (kind 2) and `GLOW2.3DI` (kind 1) a little off the cell's middle. Type 28 polygons, like the fires: added to what lies behind (the stage draws them, turning, when there is one).
        for glow in state.glows where !firesDrawnElsewhere {
            guard let prototype = model(glow.model) else { continue }
            place(prototype, atCell: SIMD2(Float(glow.cell.x) * size, Float(glow.cell.y) * size) + glow.offset, ground: floor(glow.cell), in: &mesh)
        }
        for unit in state.units where (unit.isAlive || lingering.contains(unit.id)) && !drawnElsewhere.contains(unit.id) {
            guard let position = unit.position else { continue }
            let c = SIMD2(Float(position.x) * size, Float(position.y) * size)
            let base = floor(position)
            if hidden.contains(unit.id) {
                // The game marks an alien no soldier sees with a green spike standing in a green ring: its own model `A_BLIB`.
                if model("A_BLIB.3DI") != nil { continue }   // the stage draws it, turning (`FigureStage.hiddenMarkers`)
                let green = SIMD3<Float>(0.15, 0.95, 0.3)
                // An octagonal ring of green light on the floor, and a thin spike rising from its middle.
                let (inner, outer): (Float, Float) = (size * 0.16, size * 0.24), y = base + 95
                for k in 0..<8 {
                    let (a, b) = (Float(k) * .pi / 4, Float(k + 1) * .pi / 4)
                    func point(_ r: Float, _ t: Float) -> SIMD3<Float> { SIMD3(c.x + r * cos(t), y, c.y + r * sin(t)) }
                    mesh.appendQuad(point(inner, a), point(outer, a), point(outer, b), point(inner, b), color: green)
                }
                mesh.appendBox(min: SIMD3(c.x - 30, base + 100, c.y - 30), max: SIMD3(c.x + 30, base + 3000, c.y + 30), color: green)
                continue
            }
            if unit.owner == .equipment, let objects, let model = state.rules.unitTypes[unit.typeID]?.modelFile,
               let prototype = try? objects.prototype(named: model), !prototype.polygons.isEmpty {
                place(prototype, atCell: c, ground: base, in: &mesh)
                continue
            }
            let color: SIMD3<Float> = switch unit.owner {
            case .human: unit.defending ? SIMD3(0.7, 0.9, 1.0) : SIMD3(0.95, 0.95, 1.0)
            case .computer: SIMD3(0.92, 0.15, 0.15)
            default: SIMD3(0.8, 0.7, 0.5)
            }
            mesh.appendBox(min: SIMD3(c.x - 450, base + 80, c.y - 450), max: SIMD3(c.x + 450, base + 1700, c.y + 450), color: color)
            let front = SIMD2(Float(unit.facing.delta.x), Float(unit.facing.delta.y))
            let nose = c + front * 700
            mesh.appendBox(min: SIMD3(nose.x - 180, base + 900, nose.y - 180), max: SIMD3(nose.x + 180, base + 1300, nose.y + 180), color: color * 0.6)
        }
        return mesh
    }

    /// How well a footprint (renderer x and z ranges, relative to nothing: absolute) lies over cells of the same
    /// terrain class: the area on such cells minus the area on others and outside the map, in cells.
    private static func fit(x0: Float, x1: Float, z0: Float, z1: Float, class cls: UInt8, in map: LevelMap, belongs: ((Int, Int) -> Bool)? = nil) -> Float {
        var score: Float = 0
        let size = cellSize
        for j in Int((z0 / size).rounded()) - 1...Int((z1 / size).rounded()) + 1 {
            for i in Int((x0 / size).rounded()) - 1...Int((x1 / size).rounded()) + 1 {
                let width = min(x1, (Float(i) + 0.5) * size) - max(x0, (Float(i) - 0.5) * size)
                let depth = min(z1, (Float(j) + 0.5) * size) - max(z0, (Float(j) - 0.5) * size)
                guard width > 0, depth > 0 else { continue }
                let area = width * depth / (size * size)
                let same = (0..<map.width).contains(i) && (0..<map.height).contains(j) && (belongs?(i, j) ?? (map.cell(x: i, y: j).terrainClass == cls))
                score += same ? area : -area
            }
        }
        return score
    }

    /// The closed end of a wall piece: the polygon that caps the tube of the catalogue's "wall ending", with
    /// the cross-section it closes. The straight wall pieces are open tubes, so a wall's free ends get a copy.
    struct EndCap {
        let polygon: Polygon
        /// The polygon's corners, all at object x `x`.
        let corners: [SIMD3<Int32>]
        /// True when the cap closes the high-x end (it faces +x).
        let facesPositiveX: Bool
    }

    /// The cap polygon of `prototype`, if one end of it is closed: a polygon of five or more corners (the tube's
    /// cross-section is a hexagon) lying flat across the lowest or highest x.
    static func endCap(of prototype: Prototype) -> EndCap? {
        for polygon in prototype.polygons where polygon.vertexIndices.count >= 5 {
            let corners = polygon.vertexIndices.map { prototype.vertices[$0] }
            guard let x = corners.first?.x, corners.allSatisfy({ $0.x == x }) else { continue }
            if x == prototype.boundsMax.x { return EndCap(polygon: polygon, corners: corners, facesPositiveX: true) }
            if x == prototype.boundsMin.x { return EndCap(polygon: polygon, corners: corners, facesPositiveX: false) }
        }
        return nil
    }

    /// The post a wall ends in: the catalogue's "wall crossing", a one-cell tube standing upright.
    static func wallPost(catalogue: WorldCatalogue?, objects: ObjectLibrary) -> Prototype? {
        guard let entry = catalogue?.entries.first(where: { $0.description.localizedCaseInsensitiveContains("wall crossing") }),
              let prototype = try? objects.prototype(named: entry.fileName), !prototype.polygons.isEmpty else { return nil }
        return prototype
    }

    /// The cap of the catalogue's "wall ending" piece, to close the ends of straight wall pieces with.
    static func endCapTemplate(catalogue: WorldCatalogue?, objects: ObjectLibrary) -> EndCap? {
        guard let entry = catalogue?.entries.first(where: { $0.description.localizedCaseInsensitiveContains("wall ending") }),
              let prototype = try? objects.prototype(named: entry.fileName) else { return nil }
        return endCap(of: prototype)
    }

    /// Scenery on a cell. On open floor an object stands with the middle of its footprint over the cell. On
    /// blocked cells (walls, consoles) the object is an asymmetric piece: the original's wall segments reach
    /// 1.5 cells to one side of their origin and half a cell to the other, and the end pieces 1.25 and 0.5, so that
    /// pieces anchored at their origins and turned to run along their wall cover exactly the blocked cells, where
    /// centring them made walls overhang their ends into open cells. The turn (the cell stores none) and the
    /// anchor are chosen by which fit lies best over cells of the cell's own terrain class, or over the cells `belongs`
    /// names (the cells of the same wall: other blocked cells, such as marker symbols, then do not pull a piece sideways).
    ///
    /// The tubes of a wall are open at their ends. An end piece carries a cap on one end only, so it is turned half a
    /// turn about the middle of its footprint (which keeps the footprint) if the cap would face into the wall, and
    /// an end of a straight piece that faces open ground is closed with a copy of `wallCap`.
    /// An object wider than a cell and a half in both directions: ramps, hangars, platforms, crate towers. The cells under it all
    /// hold its number, so it is placed once for the whole cluster (`placeArea`), not once per cell like the pieces of a wall.
    /// A long thin piece (a rail, a beam, a wall of more than four cells) is placed that way too.
    static func isAreaObject(_ prototype: Prototype) -> Bool {
        let extent = prototype.boundsMax &- prototype.boundsMin
        return Float(min(extent.x, extent.y)) >= 1.75 * cellSize
    }

    /// Places an area object once, for the cluster of cells with its number that holds (`cellX`, `cellY`): of its four turns and every
    /// way of laying its origin on a cell so that the footprint covers this cell, the one that covers the most cells still
    /// unclaimed with the same number (and the fewest empty or differently numbered ones). The cells it covers are claimed.
    static func placeArea(_ prototype: Prototype, cellX: Int, cellY: Int, number: Int, in map: LevelMap, ground: Float,
                          claimed: inout [Bool], mesh: inout RenderMesh) {
        let (lo, hi) = (prototype.boundsMin, prototype.boundsMax)
        func turned(_ x: Float, _ y: Float, _ quarter: Int) -> SIMD2<Float> {
            switch quarter { case 1: SIMD2(-y, x); case 2: SIMD2(-x, -y); case 3: SIMD2(y, -x); default: SIMD2(x, y) }
        }
        let size = cellSize
        var best: (score: Float, quarter: Int, origin: SIMD2<Int>, covered: [Int])?
        for quarter in 0..<4 {
            let corners = [turned(Float(lo.x), Float(lo.y), quarter), turned(Float(hi.x), Float(lo.y), quarter),
                           turned(Float(lo.x), Float(hi.y), quarter), turned(Float(hi.x), Float(hi.y), quarter)]
            /// A piece thinner than a cell counts as one cell wide, centred on its middle.
            func span(_ values: [Float]) -> (Float, Float) {
                let (low, high) = (values.min()!, values.max()!)
                return high - low < size ? ((low + high) / 2 - size / 2, (low + high) / 2 + size / 2) : (low, high)
            }
            let (x0, x1) = span(corners.map(\.x)), (y0, y1) = span(corners.map(\.y))
            // Origins (in cells) whose footprint contains this cell's centre.
            for ox in Int((Float(cellX) - x1 / size).rounded(.up))...Int((Float(cellX) - x0 / size).rounded(.down)) {
                for oy in Int((Float(cellY) - y1 / size).rounded(.up))...Int((Float(cellY) - y0 / size).rounded(.down)) {
                    var score: Float = 0
                    var covered: [Int] = []
                    for j in (oy + Int((y0 / size).rounded(.up)))...(oy + Int((y1 / size).rounded(.down))) {
                        for i in (ox + Int((x0 / size).rounded(.up)))...(ox + Int((x1 / size).rounded(.down))) {
                            guard (0..<map.width).contains(i), (0..<map.height).contains(j) else { score -= 1.5; continue }
                            let index = j * map.width + i, other = map.cells[index].objectNumber
                            if other == number {
                                if claimed[index] { score -= 0.2 } else { score += 1; covered.append(index) }
                            } else {
                                score -= other == 0 ? 1 : 0.6
                            }
                        }
                    }
                    if best == nil || score > best!.score + 0.01 { best = (score, quarter, SIMD2(ox, oy), covered) }
                }
            }
        }
        guard let best else { return }
        for index in best.covered { claimed[index] = true }
        claimed[cellY * map.width + cellX] = true
        let origin = SIMD2(Float(best.origin.x), Float(best.origin.y)) * size
        let lift = Float(lo.z) - ground
        mesh.append(prototype) { v in
            let p = turned(Float(v.x), Float(v.y), best.quarter) + origin
            return SIMD3(p.x, Float(v.z) - lift, p.y)
        }
    }

    static func placeScenery(_ prototype: Prototype, cellX: Int, cellY: Int, in map: LevelMap, ground: Float, wallCap: EndCap? = nil,
                             belongs: ((Int, Int) -> Bool)? = nil, mesh: inout RenderMesh) {
        let c = center(x: cellX, y: cellY, in: map)
        let cls = map.cell(x: cellX, y: cellY).terrainClass
        guard cls != 0 else { place(prototype, atCell: c, ground: ground, in: &mesh); return }

        let (lo, hi) = (prototype.boundsMin, prototype.boundsMax)
        let middle = SIMD2(Float(lo.x + hi.x) / 2, Float(lo.y + hi.y) / 2)
        func turned(_ x: Float, _ y: Float, _ quarter: Int) -> SIMD2<Float> {
            switch quarter { case 1: SIMD2(-y, x); case 2: SIMD2(-x, -y); case 3: SIMD2(y, -x); default: SIMD2(x, y) }
        }
        func corners(_ quarter: Int, _ shift: SIMD2<Float>) -> [SIMD2<Float>] {
            [turned(Float(lo.x), Float(lo.y), quarter), turned(Float(hi.x), Float(lo.y), quarter),
             turned(Float(lo.x), Float(hi.y), quarter), turned(Float(hi.x), Float(hi.y), quarter)].map { $0 + shift + c }
        }
        // Candidates: (quarter turns, anchored at the origin) for the four turns, and the old centred one.
        var best: (score: Float, quarter: Int, shift: SIMD2<Float>) = (-.infinity, 0, -middle)
        for (quarter, anchored) in [(0, false), (0, true), (1, true), (2, true), (3, true)] {
            let shift = anchored ? SIMD2<Float>(0, 0) : -middle
            let box = corners(quarter, shift)
            let score = fit(x0: box.map(\.x).min()!, x1: box.map(\.x).max()!, z0: box.map(\.y).min()!, z1: box.map(\.y).max()!, class: cls, in: map, belongs: belongs)
            if score > best.score + 0.01 { best = (score, quarter, shift) }
        }
        let box = corners(best.quarter, best.shift)
        let footprintMiddle = SIMD2((box.map(\.x).min()! + box.map(\.x).max()!) / 2, (box.map(\.y).min()! + box.map(\.y).max()!) / 2)
        func world(_ x: Float, _ y: Float, flipped: Bool) -> SIMD2<Float> {
            let p = turned(x, y, best.quarter) + best.shift + c
            return flipped ? 2 * footprintMiddle - p : p
        }
        /// Whether the ground half a cell beyond the piece's end at object x `end` is not part of its wall.
        func facesOpenGround(_ end: Int32, flipped: Bool) -> Bool {
            let sign: Float = end == hi.x ? 1 : -1
            let point = world(Float(end), middle.y, flipped: flipped)
            let outward = world(Float(end) + sign, middle.y, flipped: flipped) - point
            let probe = point + outward * (cellSize / 2 / max(simd_length(outward), 0.001))
            let (i, j) = (Int((probe.x / cellSize).rounded()), Int((probe.y / cellSize).rounded()))
            return !((0..<map.width).contains(i) && (0..<map.height).contains(j) && (belongs?(i, j) ?? (map.cell(x: i, y: j).terrainClass == cls)))
        }

        let ownCap = endCap(of: prototype)
        let ownEnd: Int32? = ownCap.map { $0.facesPositiveX ? hi.x : lo.x }
        let flipped = ownEnd.map { !facesOpenGround($0, flipped: false) } ?? false

        let lift = Float(lo.z) - ground
        func map3(_ v: SIMD3<Int32>) -> SIMD3<Float> {
            let p = world(Float(v.x), Float(v.y), flipped: flipped)
            return SIMD3(p.x, Float(v.z) - lift, p.y)
        }
        mesh.append(prototype, mapping: map3)

        // Close the open tube ends that face open ground, if the template's cross-section is the piece's.
        guard let wallCap else { return }
        let section = Set(wallCap.corners.map { SIMD2($0.y, $0.z) })
        for end in [lo.x, hi.x] where end != ownEnd && facesOpenGround(end, flipped: flipped) {
            let here = Set(prototype.vertices.filter { $0.x == end }.map { SIMD2($0.y, $0.z) })
            guard here == section else { continue }
            let reversed = (end == hi.x) != wallCap.facesPositiveX
            let order = reversed ? Array(wallCap.corners.indices.reversed()) : Array(wallCap.corners.indices)
            let capPrototype = Prototype(
                name: prototype.name, radius: prototype.radius, boundsMin: prototype.boundsMin, boundsMax: prototype.boundsMax,
                vertices: order.map { SIMD3(end, wallCap.corners[$0].y, wallCap.corners[$0].z) },
                polygons: [Polygon(planeID: wallCap.polygon.planeID, planeDistance: wallCap.polygon.planeDistance, kind: wallCap.polygon.kind,
                                   color: wallCap.polygon.color, material: wallCap.polygon.material, vertexIndices: Array(0..<order.count),
                                   textureCoordinates: order.map { wallCap.polygon.textureCoordinates[$0] })])
            mesh.append(capPrototype, mapping: map3)
        }
    }

    /// A crate with a lid: the body (the polygons not on the part's vertices) and the lid (the part: the last block of vertices, relative to its own origin, which lies at the part's offset in the object, the lid's
    /// hinge corner). The supply crate and both ammunition boxes have one (`Prototype.part`); a model without it is one piece.
    struct SupplyCrate {
        var body: Prototype, lid: Prototype?
        var hinge: SIMD3<Float>, base: Float
    }

    static func supplyCrate(_ prototype: Prototype?) -> SupplyCrate? {
        guard let prototype else { return nil }
        let base = Float(prototype.boundsMin.z)
        guard let part = prototype.part else { return SupplyCrate(body: prototype, lid: nil, hinge: .zero, base: base) }
        let bodyPolygons = prototype.polygons.filter { $0.vertexIndices.contains { $0 < part.firstVertex } }
        let lidPolygons = prototype.polygons.filter { $0.vertexIndices.allSatisfy { $0 >= part.firstVertex } }
        func piece(_ polygons: [Polygon]) -> Prototype {
            Prototype(name: prototype.name, radius: prototype.radius, boundsMin: prototype.boundsMin, boundsMax: prototype.boundsMax, vertices: prototype.vertices, polygons: polygons)
        }
        return SupplyCrate(body: piece(bodyPolygons), lid: piece(lidPolygons), hinge: SIMD3(Float(part.offset.x), Float(part.offset.y), Float(part.offset.z)), base: base)
    }

    /// Stands a crate on the ground at a point, turned about the vertical by `turn`, its lid shut or up by 35 degrees (turned about the hinge edge, the x axis of the lid's own origin).
    static func append(_ prototype: Prototype, at center: SIMD2<Float>, ground: Float, turn: Float, opened: Bool, to mesh: inout RenderMesh) {
        guard let crate = supplyCrate(prototype) else { return }
        let (sine, cosine) = (sin(turn), cos(turn))
        let lift: Float = opened ? -400.0 / 4096 * 2 * .pi : 0
        let (lidSine, lidCosine) = (sin(lift), cos(lift))
        // Object space is x right, y forward, z up; the renderer's is x right, y up, z forward.
        func place(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> {
            SIMD3(center.x + x * cosine - y * sine, ground + z, center.y + x * sine + y * cosine)
        }
        mesh.append(crate.body) { v in place(Float(v.x), Float(v.y), Float(v.z)) }
        if let lid = crate.lid {
            mesh.append(lid) { v in
                let y = Float(v.y), z = Float(v.z)
                return place(crate.hinge.x + Float(v.x), crate.hinge.y + y * lidCosine - z * lidSine, crate.hinge.z + y * lidSine + z * lidCosine)
            }
        }
    }

    /// Stands `prototype` on the ground with the middle of its footprint over the cell centre.
    public static func place(_ prototype: Prototype, atCell center: SIMD2<Float>, ground: Float, in mesh: inout RenderMesh) {
        // Object space is x right, y forward, z up: stand the lowest z on the ground and put the middle of
        // the x/y footprint over the cell centre. The scene offset's y component points down.
        let middleX = (Int(prototype.boundsMin.x) + Int(prototype.boundsMax.x)) / 2
        let middleY = (Int(prototype.boundsMin.y) + Int(prototype.boundsMax.y)) / 2
        let offset = SIMD3(Int(center.x) - middleX, Int(prototype.boundsMin.z) - Int(ground), Int(center.y) - middleY)
        mesh.append(prototype, at: offset)
    }
}
