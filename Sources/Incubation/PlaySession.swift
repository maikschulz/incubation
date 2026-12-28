import IncubationKit
import Metal
import QuartzCore
import simd

/// One mission being played in the viewer: the game state, the static battlefield, and what the player has
/// selected. The state and the rules live in `GameState`; this class turns clicks and keys into calls on it
/// and keeps the overlay mesh (units, reachable cells) up to date.
@MainActor
final class PlaySession {
    private(set) var state: GameState
    /// Headless pictures: the selected soldier takes `weapon` and stands on the nearest free cell with a shot at `target`, then fires at it (`battle:<m>:shoot=<weapon>@<unit>`).
    func debugShoot(weapon: Int, at target: Int) {
        guard let me = selected, state.units.indices.contains(target), let there = state.units[target].position else { return }
        state.debugArm(me, weapon: weapon)
        for distance in 2...8 {
            for dx in -distance...distance { for dy in -distance...distance where max(abs(dx), abs(dy)) == distance {
                let cell = GridPoint(there.x + dx, there.y + dy)
                guard state.contains(cell), state.unit(at: cell) == nil else { continue }
                let before = state.units[me].position
                state.place(me, at: cell, facing: .west)
                if state.attackPreview(attacker: me, target: target) != nil { click(cell: there); return }
                if let before { state.place(me, at: before, facing: .west) }
            } }
        }
    }

    /// Stands a unit on a cell without any rules (headless pictures of a situation: `battle:<mission>:pull=<alien>`).
    func placeForPicture(_ id: Int, at cell: GridPoint) { state.place(id, at: cell, facing: .west) }
    private(set) var field: GPUMesh
    /// The field as it stands, which `MoveWorld` leaves and comes back to; the vertices of `sceneryMesh` that are the level's `.3DW` scene, and how far they have slid.
    private var fieldAtRest: GPUMesh
    private let sceneVertices: Range<Int>
    private var sceneOffset = SIMD3<Float>.zero
    private(set) var overlay: GPUMesh?
    private(set) var selected: Int?
    /// The soldiers still to be placed during the deployment (`DeploymentPool`).
    private var pool = DeploymentPool([])
    /// Selects a unit directly (for headless pictures).
    func select(unit id: Int) { selected = id; pool.select(id); refresh() }

    /// The soldiers' voices (`Speech`): the file to play, relative to `Waves/`.
    var onSpeech: ((String) -> Void)?
    private var speech = Speech()
    private var speechRandom = SystemRandomNumberGenerator()

    /// A soldier of the squad says something (`0x47b660`): nothing for a unit of the computer.
    func speak(_ id: Int, _ occasion: Speech.Occasion) {
        guard state.units.indices.contains(id), state.units[id].isHuman, let voice = state.units[id].voice else { return }
        let unit = state.units[id]
        if let file = speech.line(voice: voice, typeID: unit.typeID, occasion: occasion, using: &speechRandom) { onSpeech?(file) }
    }

    /// Selecting a soldier: category 1 for one with at least 3 hit points and 3 fire points, category 2 for a weak one. A press on him speaks while he has action points (`0x4714b0`); the other ways of
    /// selecting (next soldier, `0x471f00`) only while he has all of them.
    private func speakOnSelect(_ id: Int, byClick: Bool) {
        guard state.phase == .playing, state.units.indices.contains(id) else { return }
        let unit = state.units[id]
        guard byClick ? unit.actionPoints > 0 : unit.actionPoints >= unit.maxActionPoints else { return }
        speak(id, .select(strong: unit.hitPoints >= 3 && unit.firePoints >= 3))
        stage?.selectionRing(around: id)   // `0x473920` follows the voice: four red arrows circle the soldier's base, closing in
    }
    /// What the camera sees and whether it is the free one (set by the screen that owns the camera; the alien shot's camera asks them).
    var cameraSees: ((SIMD3<Float>, Bool) -> Bool)?
    /// The scene's triangles, for the camera's line to a point.
    private(set) var scene = RayScene()
    /// The walls `CrushWall` can bring down, the scenery without them and the ones the ray scene was last built without.
    private var crushWalls: [Battlefield.CrushWall] = []
    private var sceneryMesh = RenderMesh()
    private var rayWallsGone: Set<GridPoint> = []
    var cameraIsFree: (() -> Bool)?
    /// Called with the name of a sound (a file of `Waves/` without `.wav`) when something happens that makes one.
    var cameraIsMoving: () -> Bool = { false } { didSet { stage?.cameraIsMoving = cameraIsMoving } }
    var onSound: ((String) -> Void)? { didSet {
        stage?.onSound = { [weak self] name in self?.onSound?(name) }
        // The shot's sounds go with what is drawn: the weapon's when its animation starts; the stage sends the cry and the impact as it lands, and the footsteps as the walk goes.
        stage?.onShot = { [weak self] attacker, weapon, melee in
            guard let self, self.state.units.indices.contains(attacker) else { return }
            let id = melee && self.state.units[attacker].isHuman ? 30 : weapon
            if let name = self.state.rules.weaponSounds[id] { self.onSound?(name) }
        }
        stage?.onBlast = { [weak self] in self?.overlayStale = true }
    } }
    private var overlayStale = false
    /// For headless checks: the poses the stage gives the doors now.
    /// Headless pictures: the live effect records by type (`type:count`).
    var blobSummary: String {
        var counts: [Int: Int] = [:]
        for blob in stage?.blobs.blobs ?? [] where blob.life > 0 { counts[blob.type, default: 0] += 1 }
        return counts.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: " ")
    }
    var platformLagSummary: String { (stage?.platformLag ?? [:]).map { "(\($0.key.x),\($0.key.y))=\($0.value)" }.sorted().joined(separator: " ") }
    var doorPoseSummary: String { (stage?.doorPoses ?? [:]).sorted { ($0.key.y, $0.key.x) < ($1.key.y, $1.key.x) }.map { "(\($0.key.x),\($0.key.y))=\(String(format: "%.2f", $0.value))" }.joined(separator: " ") }
    private let objects: ObjectLibrary?
    private let map: LevelMap
    /// The floor under each cell: the scenery's and the cells' heights (`baseGroundHeights`, `updateFloors`), with the platforms' tops where they stand now.
    private final class FloorBox { var heights: [Float?]? }
    private let floorBox = FloorBox()
    private var groundHeights: [Float?]? { get { floorBox.heights } set { floorBox.heights = newValue } }
    private var baseGroundHeights: [Float?]?
    /// For headless checks: the doors of the map, by cell, with their model's name and number of hinged leaves.
    var doorList: [String] {
        doorProps.map { "prop door \($0.prop.cell) \($0.prototype.name) leaves \($0.prototype.leaves.count)" }
    }
    private let doorProps: [(prop: LevelMap.Prop, prototype: Prototype)]
    /// The platform models (the scenery leaves them out): drawn where `Platform` commands have moved them.
    private let platformProps: [(prop: LevelMap.Prop, prototype: Prototype)]
    /// The elevator models (`Elevator`), drawn apart from the scenery because they ride.
    private let elevatorProps: [(prop: LevelMap.Prop, prototype: Prototype)]
    /// The models of the footbridges the script lets collapse (`FootBridge`): drawn where they stand until the fall, which `Battlefield.bridgeMesh` shows.
    private let bridgeProps: [(prop: LevelMap.Prop, prototype: Prototype)]
    /// The drawbridge models (leaves that hinge about x, turned by `Bridge`).
    private let hingedProps: [(prop: LevelMap.Prop, prototype: Prototype)]
    private let renderer: SceneRenderer
    private let catalogue: CharacterCatalogue
    private var stage: FigureStage?
    /// The soldier the camera circles while his weapon's alert plays, and whether it ran hot, with how far the turn is (see `FigureStage.Cinematic`).
    var cinematic: FigureStage.Cinematic? { stage?.cinematic }
    var worldSlide: FigureStage.WorldSlide? { stage?.worldSlide }
    /// The eye and the aim of the camera while a seen alien walks (nil otherwise).
    var pointOfView: FigureStage.PointOfView? { stage?.pointOfView }
    var flightFocus: SIMD3<Float>? { stage?.flightFocus }
    var walkFocus: SIMD3<Float>? { stage?.walkFocus }
    var walkFocusIsOwn: Bool { stage?.walkFocusIsOwn ?? false }
    /// How the next walk of the player's soldier is shown (`FigureStage.ownWalkLook`).
    var ownWalkLook: (eyes: Bool, wide: Bool) { get { stage?.ownWalkLook ?? (false, false) } set { stage?.ownWalkLook = newValue } }
    /// The option "Enemy Move" (`Txtmod_h` 54): whether the computer's moves are shown at all.
    var enemyMoves = true { didSet { stage?.enemyMoveShown = enemyMoves } }
    /// The view the player has up (`FigureStage.playerView`): a walk is seen, and its walker drawn, according to it.
    var playerView = FigureStage.PlayerView.other { didSet { stage?.playerView = playerView } }
    /// Who earned experience with the latest attack, and how many points (nil when it earned none).
    var experienceNotice: (unit: Int, points: Int)? { stage?.experienceNotice }
    var floatingNumbers: [FigureStage.FloatingNumber] { stage?.floatingNumbers ?? [] }
    /// The `Events.txt` section of the box being opened while its window shows.
    var eventMessage: Int? { stage?.eventMessage }
    /// The camera of the box being opened (the soldier's cell looking at the box).
    var eventView: FigureStage.PointOfView? { stage?.eventView }
    /// The camera move a script asked for, once (the screen takes it).
    func takeCameraRequest() -> FigureStage.CameraRequest? { defer { stage?.cameraRequest = nil }; return stage?.cameraRequest }
    /// The sprite blobs of hits and kills to draw this frame.
    var spriteBlobs: [BlobSystem.Blob] { stage?.spriteBlobs ?? [] }
    /// The world set of the level (its texture library holds the effect sheets `anim`, `fx_1`, `fx_3`, `fx_4`).
    private(set) var worldSet = "A00"
    /// How far the computer's move has got (see `FigureStage.computerProgress`).
    var computerProgress: (done: Int, total: Int)? { stage?.computerProgress }
    /// Where a unit stands in world units (x, floor + 0, z) and how high its body is (the unit type's height byte times 160).
    func bodyHeight(of id: Int) -> Float { Float((state.rules.unitTypes[state.units[id].typeID]?.height ?? 10) * 160) }
    private var figures: GPUMesh?

    /// Whether the deployment cells, the cells in reach and the selected unit's cell are drawn as plates in the scene (the game screen draws its own sprites instead).
    /// Sets the selected soldier's heat and ammunition, and replays his weapon alert `later` seconds in (for headless pictures).
    func debugWeapon(heat: Int?, ammunition: Int?, alert: Bool?, later: Double) {
        guard let selected else { return }
        state.setWeaponState(of: selected, heat: heat, ammunition: ammunition)
        if let alert {
            stage?.enqueue([.weaponAlert(unit: selected, hot: alert)])
            _ = advance(now: 100)
            _ = advance(now: 100 + later)
        }
        refresh()
    }

    /// The heal circle, message and camera for the selected soldier, `later` seconds into it (for headless pictures).
    func debugHeal(amount: Int, later: Double) {
        guard let selected else { return }
        stage?.skipToHeal(unit: selected, amount: amount)
        _ = advance(now: 100)
        _ = advance(now: 100 + later)
        refresh()
    }

    /// The poison skulls, message and camera for the selected soldier, `later` seconds into it (for headless pictures).
    /// Sets the selected soldier's fire points (for headless pictures of the panel's panic words).
    /// Debug: puts every soldier in defence, ends the turn and describes what the turn's happenings were.
    func debugDefendAll() {
        for unit in state.units where unit.isHuman && unit.position != nil { selected = unit.id; defend() }
        selected = nil
    }
    /// Debug: the first soldier stands on `cell` turned toward `target` and goes into defence, the others stay where they are (for `battle:<m>:defendat=`).
    func debugDefendAt(_ cell: GridPoint, facing target: GridPoint) {
        guard let id = state.squad.first(where: { $0.isAlive })?.id else { return }
        state.place(id, at: cell, facing: Facing.nearest(to: target &- cell))
        selected = id
        defend()
        selected = nil
    }
    /// Debug: gives every alien that many hit points (so that a defender cannot kill it) and prints the event log after the turn.
    func debugToughAliens(_ points: Int) { for index in state.units.indices where state.units[index].owner == .computer && state.units[index].isAlive { state.debugSetHitPoints(points, of: index) } }
    /// Debug: the figures still on the stage whose units are dead.
    func debugRefresh() { refresh() }
    var debugModelNames: [String] { state.units.filter { $0.owner == .computer && $0.isAlive }.map { "\($0.id):\(catalogue.modelName(for: $0, rules: state.rules) ?? "nil")" } }
    var debugUnfigured: [String] { let unseen = state.unseenUnits; return state.units.filter { $0.owner == .computer && $0.isAlive && !unseen.contains($0.id) && !(stage?.figures.keys.contains($0.id) ?? false) }.map { "unit \($0.id) \($0.name) type \($0.typeID) at \(String(describing: $0.position)) pending \(stage?.pendingAppearances.contains($0.id) ?? false)" } }
    /// Where the soldier is in the picture when a platform has yet to carry him to the cell the state has him on.
    func displayedCell(of unit: Int) -> GridPoint? { stage?.cellOnPlatformStart(of: unit) }
    /// The computer's units that have a figure, with where it is drawn (x, z in cells), for the headless pictures' `figures` option.
    var debugAlienFigures: String { (stage?.figures ?? [:]).filter { state.units.indices.contains($0.key) && state.units[$0.key].owner == .computer }.sorted { $0.key < $1.key }.map { "\($0.key)@\(String(format: "%.1f,%.1f", $0.value.x / Battlefield.cellSize, $0.value.z / Battlefield.cellSize))" }.joined(separator: " ") + " pending " + (stage?.pendingAppearances.sorted().map(String.init).joined(separator: ",") ?? "") + " unseen " + state.unseenUnits.sorted().map(String.init).joined(separator: ",") + " blips " + String(stage?.hiddenMarkers.count ?? 0) + "/" + String(stage?.markedUnits.count ?? 0) }
    var debugStaleFigures: [Int] { (stage?.figures.keys.filter { state.units.indices.contains($0) && !state.units[$0].isAlive } ?? []).sorted() }
    var debugEventLog: [String] { state.eventLog }
    var debugHappenings: [String] { state.happenings.map { "\($0)" } }
    func debugClips(now: Double) -> String { (stage?.figures ?? [:]).filter { $0.value.clip != nil }.sorted { $0.key < $1.key }.map { "\($0.key) frame \($0.value.clip!.frame(at: now)) of \($0.value.clip!.animation.duration) yaw \($0.value.yaw)" }.joined(separator: "; ") }
    func debugFirePoints(_ points: Int) { if let selected { state.setFirePoints(points, of: selected) } }

    func debugPoison(later: Double) {
        // A soldier that stands on the map (the squad is not placed yet before the deployment).
        guard let unit = state.units.first(where: { $0.isHuman && $0.isAlive && $0.position != nil })?.id ?? selected else { return }
        stage?.skip()
        stage?.enqueue([.poisoned(unit: unit)])
        _ = advance(now: 100)
        _ = advance(now: 100 + later)
    }

    /// The `MoveWorld` of `_C_132`, `later` seconds into it (for headless pictures).
    func debugMoveWorld(later: Double) {
        stage?.skip()
        stage?.enqueue([.moveWorld(eye: SIMD3(5105, 3250, 16280) * 16, target: SIMD3(4755, 0, 4257) * 16, frames: 84, step: SIMD3(0, 0, 1600))])
        _ = advance(now: 100)
        _ = advance(now: 100 + later)
    }

    /// Opens the box at a cell without the sequence (for headless pictures).
    func debugOpenBox(_ cell: GridPoint) {
        state.setCellPoints(cell, to: 0)
        refresh()
    }

    /// Runs `MovePosition` (for headless pictures).
    func debugMovePosition(x: Int, y: Int, height: Int) {
        let mark = state.happenings.count
        state.movePosition(x: x, y: y, height: height)
        play(from: mark)
    }

    /// Runs `GroundUnit` on two cells (for headless pictures).
    func debugGroundUnit(hole: GridPoint, spot: GridPoint, type: Int) {
        let mark = state.happenings.count
        state.groundUnit(hole: hole, spot: spot, type: type)
        play(from: mark)
        refresh()
    }

    /// Runs `RoofUnit` on a cell (for headless pictures).
    func debugRoofUnit(spot: GridPoint, height: Int, type: Int) {
        let mark = state.happenings.count
        state.roofUnit(spot: spot, height: height, type: type)
        play(from: mark)
        refresh()
    }

    func debugCrushWall(_ cell: GridPoint) {
        let mark = state.happenings.count
        state.crushWall(at: cell)
        play(from: mark)
        refresh()
    }

    /// Drops the mines of a `ParaBombs` over the rectangle and a shield on a cell (for headless pictures).
    func debugMines(x: Int, y: Int, w: Int, h: Int, shield: GridPoint?) {
        var generator = SystemRandomNumberGenerator()
        state.dropMines(x: x, y: y, w: w, h: h, using: &generator)
        if let shield { state.addShield(at: shield) }
        refresh()
    }

    /// The window of a box message for the selected soldier, `later` seconds into it (for headless pictures).
    func debugFound(message: Int, later: Double) {
        guard let selected else { return }
        let cell = state.units[selected].position.map { GridPoint($0.x, $0.y + 3) } ?? GridPoint(0, 0)
        stage?.skipToFound(unit: selected, message: message, cell: cell)
        _ = advance(now: 100)
        _ = advance(now: 100 + later)
        refresh()
    }

    /// Draws every door prop at `pose` (for headless pictures).
    func debugDoorPose(_ pose: Float) {
        stage?.debugDoorPose(pose, cells: doorProps.map { $0.prop.cell })
        refresh()
    }

    /// Puts the selected soldier next to the nearest supply box, facing it, and shows the box being opened `later` seconds in (for headless pictures of its camera).
    func debugFoundAtBox(later: Double) {
        guard let selected, let from = state.units[selected].position else { return }
        let boxes = (0..<state.cellPoints.count).filter { (10...18).contains(Int(state.cellPoints[$0])) }.map { GridPoint($0 % state.width, $0 / state.width) }
        guard let box = boxes.min(by: { abs($0.x - from.x) + abs($0.y - from.y) < abs($1.x - from.x) + abs($1.y - from.y) }) else { return }
        for facing in (0..<4).compactMap({ Facing(rawValue: $0) }) {
            let stand = box &- facing.delta
            guard state.contains(stand), state.unit(at: stand) == nil, state.terrain[stand.y * state.width + stand.x] <= 1 else { continue }
            state.place(selected, at: stand, facing: facing)
            refresh()
            stage?.skipToFound(unit: selected, message: 2, cell: box)
            _ = advance(now: 100)
            refresh()
            return
        }
    }

    /// The skill-up camera and message for the selected soldier, `later` seconds into it (for headless pictures).
    func debugSkillUp(levels: Int, later: Double) {
        guard let selected else { return }
        stage?.enqueue([.shot(attacker: selected, target: selected, hit: false, killed: false, melee: false, levels: levels)])
        stage?.skipToSkillUp(unit: selected, levels: levels)
        _ = advance(now: 100)
        _ = advance(now: 100 + later)
        refresh()
    }

    /// A weapon's shot effect along a row of cells, then shown `later` seconds on (for headless pictures).
    func showShot(weapon: Int, from: GridPoint, to: GridPoint, later: Double) {
        let base = CACurrentMediaTime()
        stage?.spawnShot(weapon: weapon, fromCell: from, toCell: to, now: base)
        _ = advance(now: base + later)
    }

    /// Fires a burst of tracers along a row of cells, then shows them `later` seconds on (for headless pictures).
    func showTracers(from: GridPoint, to: GridPoint, later: Double) {
        let base = CACurrentMediaTime()
        stage?.spawnTracers(fromCell: from, toCell: to, count: 10, now: base)
        _ = advance(now: base + later)
    }

    /// Starts the effects of a hit or a kill on a cell, then shows them `later` seconds on (for headless pictures).
    func showEffects(atCell cell: GridPoint, killed: Bool, later: Double, weapon: Int? = nil) {
        let base = CACurrentMediaTime()
        stage?.spawnEffects(atCell: cell, killed: killed, now: base, weapon: weapon)
        _ = advance(now: base + later)
    }

    var debugBlobTypes: String { stage?.debugBlobTypes ?? "" }

    /// The camera's eye, for the effects' cards that are seen from one side only.
    var viewEye: SIMD3<Float>? { didSet { stage?.viewEye = viewEye } }
    var plateCells = true { didSet { if plateCells != oldValue { refresh() } } }

    init(mapPath: String, data: GameData, renderer: SceneRenderer, squad: [Int]? = nil, loadouts: [Loadout]? = nil, names: [String]? = nil, skills: [Skills]? = nil, skillPoints: [Int]? = nil) throws {
        let script = try? data.loadMissionScript(forMap: mapPath)
        // The models a `FootBridge2` drops are single props found by the executable's own search (`MissionScript.footBridge2Props`), so the map is read once ahead to name them.
        let level = try data.loadLevelMap(mapPath)
        let fallingProps = (script?.footBridge2Props(in: level)) ?? []
        // The walls a `CrushWall` brings down are drawn apart too: they sink and go.
        let crushCells = script?.crushWallCells ?? []
        let walls = crushCells.isEmpty ? [] : Battlefield.crushWalls(at: crushCells, map: level, objects: try? data.loadObjectLibrary(worldSet: level.worldSet))
        let built = try SceneLoader.battlefield(mapPath, from: data, staticOnly: true, movable: (script?.platformCentres ?? []).union(script?.elevatorCells ?? []).union(script?.footBridgeCentres ?? []).union(fallingProps.map(\.cell)).union(walls.map(\.prop.cell)))
        worldSet = built.map.worldSet
        let objects = try? data.loadObjectLibrary(worldSet: built.map.worldSet)
        var state = GameState(map: built.map, rules: try data.loadRules(), squad: squad, loadouts: loadouts, names: names, skills: skills, skillPoints: skillPoints, script: script)
        state.crushFootprints = Dictionary(uniqueKeysWithValues: walls.map { ($0.cell, $0.cells) })
        self.crushWalls = walls
        self.renderer = renderer
        self.objects = objects
        self.state = state
        self.map = built.map
        // A footbridge's model is drawn apart from the scenery (it falls), so the floor it makes is added here: where its top lies more than 20,000 above the scenery's floor (over a shaft) the cell's floor is the bridge's, as for the
        // props the scenery keeps (`SceneLoader.battlefield`). Without it the cells of an unstable bridge had the bottom of the shaft for a floor and could not be entered. The floor stays after a fall (the cells are holes then).
        let bridges = Battlefield.platformProps(map: built.map, objects: objects, centres: script?.footBridgeCentres ?? []) + Battlefield.modelled(fallingProps, map: built.map, objects: objects)
        var floors = built.groundHeights
        if floors != nil, !bridges.isEmpty {
            let tops = Battlefield.groundHeights(of: Battlefield.bridgeMesh(bridges, falls: [:], fallen: { _ in false }), map: built.map, minimumArea: Battlefield.floorMinimumArea / 4, below: Battlefield.floorCeiling)
            for index in tops.indices { if let top = tops[index], (floors?[index] ?? 0) < top - 20000 { floors?[index] = top } }
        }
        // The executable stands everything on its cell's object, at the height in the cell's record (`0x47af25`, the walk `0x40ea30`): the floors of the cells a unit can be on are those heights (`cellFloors`). The scenery's floors, which
        // stop at `Battlefield.floorCeiling`, stay under walls and holes. The cells a platform covers keep the scenery's too: once it has left, the shaft is under them.
        let platforms = Battlefield.platformProps(map: built.map, objects: objects, centres: script?.platformCentres ?? [])
        if floors != nil {
            var underPlatforms: Set<GridPoint> = []
            for (prop, _) in platforms { for dy in -1...1 { for dx in -1...1 { underPlatforms.insert(prop.cell &+ GridPoint(dx, dy)) } } }
            Self.cellFloors(&floors!, state: state, excluding: underPlatforms)
        }
        self.baseGroundHeights = floors
        self.floorBox.heights = floors
        self.sceneryMesh = built.mesh
        self.sceneVertices = built.sceneVertices
        var standing = built.mesh
        standing.append(Battlefield.crushWallMesh(walls, draws: [:], gone: []))
        self.scene = RayScene(standing)
        self.doorProps = Battlefield.propDoors(map: built.map, objects: objects)
        self.platformProps = platforms
        self.elevatorProps = Battlefield.platformProps(map: built.map, objects: objects, centres: script?.elevatorCells ?? [])
        self.bridgeProps = bridges
        self.hingedProps = Battlefield.hingedProps(map: built.map, objects: objects)
        let catalogue = try data.loadCharacterCatalogue()
        self.catalogue = catalogue

        // Load the character of every unit type in play and pool their meshes with the battlefield's, so one
        // texture array holds every picture the battlefield and the figures use.
        var pooled = built.mesh
        // The doors are drawn from the overlay, but their pictures belong in the shared texture array.
        pooled.append(Battlefield.propDoorMesh(doorProps, map: built.map, ground: { _ in 0 }, isShut: { _ in true }))
        // The things the Use button pushes (barrels, a case, a block) are drawn by the stage while they roll: their pictures belong in the shared array too.
        if let objects {
            var pushables = RenderMesh()
            for type in GameState.pushableTypes.sorted() {
                if let file = state.rules.unitTypes[type]?.modelFile, let prototype = try? objects.prototype(named: file), !prototype.polygons.isEmpty { Battlefield.place(prototype, atCell: .zero, ground: 0, in: &pushables) }
            }
            pooled.append(pushables)
        }
        pooled.append(Battlefield.platformMesh(platformProps, map: built.map, shifts: [:]))
        pooled.append(Battlefield.elevatorMesh(elevatorProps, rise: { _ in 0 }))
        pooled.append(Battlefield.bridgeMesh(bridgeProps, falls: [:], fallen: { _ in false }))
        pooled.append(Battlefield.hingedMesh(hingedProps, turns: { _ in [0, 0] }))
        pooled.append(Battlefield.crushWallMesh(walls, draws: [:], gone: []))
        // The markers the overlay draws (the placement disk, the hidden alien's spike, the supply and ammunition boxes, the fire of a destroyed entry point) also bring their pictures.
        // Every effect model of the world (`A_*.3DI`: the splatters, the blood, the debris, the hits, the barrels' pieces ...) brings its pictures: a model that was not named below was drawn without its texture.
        if let objects { var seen = Set<String>(); for name in (objects.names.filter { $0.hasPrefix("A_") && $0.hasSuffix(".3DI") } + (["A_BLIB.3DI", "A_MK_0A.3DI", "A_MK_1A.3DI", "A_MK_2A.3DI", "A_MK_3A.3DI", "A_MK_4A.3DI", "A_MK_0B.3DI", "A_MK_1B.3DI", "A_MK_2B.3DI", "A_MK_3B.3DI", "A_MK_4B.3DI", "A_MINE.3DI", "A_SHILD.3DI", "GLOW1.3DI", "GLOW2.3DI", "A_FIRE2.3DI", "A_FIRE3.3DI", "A_FUNKE.3DI", "A_LINE6.3DI", "A_BLUT1.3DI", "A_BLUT2.3DI", "A_BLUT3.3DI", "A_BLUT4.3DI", "A_SPLAT1.3DI", "A_SPLAT2.3DI", "A_SPLAT3.3DI", "A_SPLAT4.3DI", "A_SPLAT5.3DI", "A_BOX.3DI", "L101EX00.3DI", "L115EX00.3DI", "L116EX00.3DI", "A_FIRE1.3DI", "A_SKULL.3DI", "A_ARROW.3DI", "A_MINE1.3DI", "A_LASER.3DI", "A_LINE2.3DI", "A_EXPL03.3DI", "A_EXPL04.3DI", "A_BLIZ03.3DI", "A_MINE2.3DI", "A_PLSMA1.3DI", "A_BLIZ01.3DI", "A_BLIZ02.3DI", "A_FLIGHT.3DI"] + BlobSystem.modelNames)).filter({ seen.insert($0).inserted }) { if let prototype = try? objects.prototype(named: name) { pooled.append(prototype) } } }
        // A barrel that is destroyed flies apart as its own model (`0x429700`), so its pictures belong in the shared array too.
        if let objects {
            for model in Set(state.units.compactMap { unit -> String? in
                guard let type = state.rules.unitTypes[unit.typeID], type.special == 12 else { return nil }
                return type.modelFile
            }) { if let prototype = try? objects.prototype(named: model) { pooled.append(prototype) } }
        }
        var actors: [String: FigureStage.Actor] = [:]
        if let objects {
            func load(_ model: CharacterModel, _ name: String, _ category: String, exact: Bool = false) -> CharacterAnimation? {
                data.loadCharacterAnimation(for: model, named: name, category: category, in: catalogue, exact: exact)
            }
            // The units the script will insert later have no record yet, so their models are asked for by type (a unit inserted in `_C_103` is a Ray'Ther the map does not hold).
            var names = state.units.compactMap { catalogue.modelName(for: $0, rules: state.rules) }
            names += state.scriptedUnitTypes.sorted().compactMap { catalogue.scriptedModelName(forType: $0, rules: state.rules) }
            for name in names {
                guard actors[name] == nil, let model = try? data.loadCharacterModel(name) else { continue }
                let actor = FigureStage.Actor(model: model, standing: load(model, name, "S0"), walking: load(model, name, "M0"),
                                              fighting: load(model, name, "F0"), striking: load(model, name, "F1", exact: true))
                actors[name] = actor
                pooled.append(model.mesh(objects: objects, animation: actor.standing, frame: 0))
            }
            let stage = FigureStage(actors: actors, objects: objects)
            stage.goreLevel = data.goreLevel()
            stage.soundVolumes = state.rules.soundVolumes
            // On The Nest the executable keeps the first stand slot for unit record 0, the Norc'Yn (`0x406fc0`, type 61).
            if mapPath.contains("_C_118"), state.units.first?.typeID == 61 { stage.standFavourite = 0 }
            stage.instantDoors = Set(doorProps.filter { $0.prototype.leaves.isEmpty && $0.prototype.closedVertices != nil }.map(\.prop.cell))
            if let heights = built.groundHeights {
                let (width, height) = (built.map.width, built.map.height)
                // Bilinear between the four nearest cell centres, so a figure climbs a ramp instead of jumping.
                stage.floorAt = { [floorBox] x, z in
                    let heights = floorBox.heights ?? heights
                    let fx = min(max(x / Battlefield.cellSize, 0), Float(width - 1)), fz = min(max(z / Battlefield.cellSize, 0), Float(height - 1))
                    let (i, j) = (Int(fx), Int(fz)), (u, v) = (fx - Float(i), fz - Float(j))
                    func h(_ a: Int, _ b: Int) -> Float { heights[min(b, height - 1) * width + min(a, width - 1)] ?? 0 }
                    return (h(i, j) * (1 - u) + h(i + 1, j) * u) * (1 - v) + (h(i, j + 1) * (1 - u) + h(i + 1, j + 1) * u) * v
                }
            }
            self.stage = stage
        }
        var scenery = try renderer.upload(built.mesh, textures: SceneLoader.textures(worldSet: built.map.worldSet, from: data, using: pooled))
        scenery.culls = ProcessInfo.processInfo.environment["INCUBATION_NOCULL"] == nil
        self.field = scenery
        self.fieldAtRest = scenery
        // The first soldier still to be placed (a map's own soldier, like the lone one of `_C_101`, already stands where he is: selecting him first made the first click move *him* onto the red cell).
        pool = DeploymentPool(state.squad.filter { $0.position == nil }.map(\.id))
        selected = pool.current ?? state.squad.first?.id
        stage?.wallHeight = { [weak self] cell in self?.state.wallHeight(at: cell) }
        refresh()
    }

    /// The figures' mesh alone (soldiers, aliens, effects), for drawing something under them.
    var figureMesh: GPUMesh? { figures }
    var meshes: [GPUMesh] { sceneMeshes + (figures.map { [$0] } ?? []) }
    /// The level with the things that move (the platforms, the doors) but without the figures: what the overview map shows from above.
    var sceneMeshes: [GPUMesh] { [field] + (overlay.map { [$0] } ?? []) + (doorsDraw.map { [$0] } ?? []) + (platformsDraw.map { [$0] } ?? []) }

    /// Puts a saved battle back (`GameState.Snapshot`) and redraws: the figures stand where the state has them.
    @discardableResult
    func restore(_ snapshot: GameState.Snapshot) -> Bool {
        guard state.restore(snapshot) else { return false }
        stage?.skip()
        selected = state.firstToMove ?? state.squad.first(where: \.isAlive)?.id
        startUpAfterLoading()
        return true
    }

    /// Every way of putting a whole state back ends in the battle start-up (`0x419d90`): the load window's three battle codes (`0x44a601`, `0x44a612`, `0x44a656`), and recall position, undo turn and undo mission
    /// (`0x41da94`...`0x41da9c`) switch to state 7. So the acid takes its fire points again, this state is what "undo turn" goes back to, and the first soldier is selected with the camera set on them.
    private func startUpAfterLoading() {
        loggedEvents = state.eventLog.count
        playedCues = state.soundCues.count
        refresh()   // the figures stand where the state has them before the skulls turn round any
        let mark = state.happenings.count
        startUp()
        play(from: mark)
        refresh()
    }

    /// The options bar's difficulty (0, 1 or 2): the damage rolls' widening and which buttons answer (see `GameState.difficulty`).
    /// The soldiers' experience scores from the roster (`GameState.setExperience`).
    func setExperience(_ totals: [Int]) { state.setExperience(totals) }
    func setCommendations(_ counts: [Int]) { state.setCommendations(counts) }

    func setDifficulty(_ level: Int) {
        guard state.difficulty != level else { return }
        state.difficulty = level
        refresh()
    }

    /// Headless pictures: sets a cell's action points and redraws (the planted entry point's fire, for one).
    func setCellPoints(_ cell: GridPoint, to points: Int) {
        state.setCellPoints(cell, to: points)
        refresh()
    }

    /// True while units walk and shoot; the viewer then redraws every frame and calls `advance`.
    var isAnimating: Bool { stage?.isBusy ?? false }
    /// True while hidden aliens' markers are on the field: they turn, so the picture is redrawn every frame.
    var hasTurningMarkers: Bool { !(stage?.markerPositions.isEmpty ?? true) || !(stage?.beacons.isEmpty ?? true) || !(stage?.mineCells.isEmpty ?? true) || !(stage?.fireObjects.isEmpty ?? true) || !(stage?.glowObjects.isEmpty ?? true) || !(stage?.shieldCells.isEmpty ?? true) }
    /// True after an `advance` that drew a new frame of the standing figures' idle animation (30 times a second): the screen has to be drawn again.
    private(set) var idleRedrawn = false
    private var lastIdleDraw = -1

    /// Units with a character model are drawn as that character; the rest (scenery, models that did not
    /// load) as the overlay's objects and pillars. The state's changes are queued on the stage and shown there.
    /// Gives every cell a unit can be on, or stands on (on a wall too), the height in its record (`GameState`, which `Elevator`, `SetHeight` and the doors change). A wall or a hole without a unit keeps what `floors` has, as do the few cells whose
    /// word is no height.
    private static func cellFloors(_ floors: inout [Float?], state: GameState, excluding: Set<GridPoint> = []) {
        let occupied = Set(state.units.filter(\.isAlive).compactMap(\.position))
        for y in 0..<state.height {
            for x in 0..<state.width {
                let cell = GridPoint(x, y), index = y * state.width + x
                guard !excluding.contains(cell), state.isPassableTerrain(cell) || occupied.contains(cell) else { continue }
                let word = state.debugObjectWord(at: cell)
                if word != -1, abs(word) <= 64000 { floors[index] = Float(word) }
            }
        }
    }

    /// The floors as they are now: the cells' heights, the platforms' tops where they have got to, and the part of an elevator's ride still to come.
    ///
    /// A platform is its own floor: the cells it covers (its 3 x 3 block, the cell it stands on now and the eight round it) get the height of its top, the prop's `z` (absolute, as `Battlefield.platformMesh` draws it). **Checked
    /// against the level files:** the cells a platform covers at the start are walkable (class 1) and their height is the same number: 0 in `_C_105`, 11,200 in `_C_165` (prop z 11,200; one edge cell 11,359). The executable's slide
    /// copies the cell bytes +0xd...+0x10 but not the height (`0x413011`), so the cells' own heights stay where they were, as `GameState.movePlatform` leaves them; only the picture's floor follows the platform.
    private func updateFloors() {
        guard var heights = baseGroundHeights else { return }
        Self.cellFloors(&heights, state: state)
        for (prop, _) in platformProps {
            let centre = prop.cell &+ (state.platformShifts[prop.cell] ?? .zero)
            for dy in -1...1 { for dx in -1...1 {
                let cell = centre &+ GridPoint(dx, dy)
                if state.contains(cell) { heights[cell.y * state.width + cell.x] = Float(prop.z) }
            } }
        }
        for (cell, lag) in stage?.elevatorLag ?? [:] where state.contains(cell) { heights[cell.y * state.width + cell.x]? += lag }
        groundHeights = heights
    }

    private func refresh() {
        updateFloors()
        var drawn: Set<Int> = []
        // Aliens none of the soldiers sees are not drawn; the ones near enough are marked on the floor.
        // While a script's platforms have yet to slide, the sight is that of the battle with their riders not yet carried.
        let sight = stage.map { state.holdingBack($0.ridesAhead) } ?? state
        let unseen = sight.unseenUnits, marked = sight.markedUnits
        if let stage {
            stage.markedUnits = Dictionary(uniqueKeysWithValues: marked.compactMap { id in sight.units[id].position.map { (id, $0) } })
            stage.beacons = state.beacons
            stage.mineCells = state.mines.map(\.cell)
            stage.fireObjects = Battlefield.fireObjects(state: state)
            stage.glowObjects = state.glows
            stage.shieldCells = state.fields.map(\.cell)
            stage.reconcile(state, catalogue: catalogue, hiding: unseen)
            drawn = Set(stage.figures.keys)
        }
        // While figures are still walking, the plates would describe a place they have not reached.
        var mesh = Battlefield.overlay(state: state, selected: isAnimating ? nil : selected, objects: objects, skippingUnits: drawn.union(unseen.subtracting(marked)).union(stage?.pendingAppearances ?? []).union(stage?.pushedUnits ?? []), hiddenUnits: marked, unseenUnits: unseen, lingeringUnits: Set(stage?.pendingBlasts.keys ?? [:].keys), groundHeights: groundHeights, cellPlates: plateCells, groundObjectLag: stage?.groundObjectLag ?? [:], hiddenMines: stage == nil ? [] : Set(state.mines.map(\.cell)), firesDrawnElsewhere: stage != nil)
        mesh.append(Battlefield.holeMesh(state.holes, objects: objects, ground: { [groundHeights, map] in groundHeights?[$0.y * map.width + $0.x] ?? 0 }))
        mesh.append(Battlefield.growthMesh(state.growths, objects: objects, ground: { [groundHeights, map] in groundHeights?[$0.y * map.width + $0.x] ?? 0 }))
        overlay = try? renderer.upload(mesh, sharing: field.textures)
        redrawDoors()
        redrawFigures(now: stageNow ?? CACurrentMediaTime())
    }

    /// A wall that has come down no longer stands in the camera's way; the ray scene is rebuilt when one goes (or comes back with a loaded game).
    private func updateRayWalls() {
        guard rayWallsGone != state.crushedWalls else { return }
        rayWallsGone = state.crushedWalls
        var mesh = sceneryMesh
        mesh.append(Battlefield.crushWallMesh(crushWalls, draws: [:], gone: state.crushedWalls))
        scene = RayScene(mesh)
    }

    /// The doors, drawn at the pose the stage's steps give them (a slide or a swing in progress) or, with none, the state's: open when the cell is no wall or a script swung it open.
    private func redrawDoors() {
        let poses = stage?.doorPoses ?? [:]
        func stateOpen(_ cell: GridPoint) -> Float {
            guard (0..<state.width).contains(cell.x), (0..<state.height).contains(cell.y) else { return 1 }
            return state.terrain[cell.y * state.width + cell.x] != 2 || state.openedProps.contains(cell) ? 1 : 0
        }
        // A tube's lid (a model with a part and no leaves) is open only when a script opened it (`OpenTube`); a door's pose follows its cell.
        let leverCells = Set(doorProps.filter { $0.prototype.isLever }.map(\.prop.cell))
        let lidCells = Set(doorProps.filter { $0.prototype.closedVertices == nil && !$0.prototype.isLever }.map(\.prop.cell))
        var mesh = Battlefield.propDoorMesh(doorProps, map: map, ground: { _ in 0 }, headTurn: { [state, stage] prop in stage?.headTurns[prop.cell] ?? state.headTurns[prop.cell] ?? 0 }, pose: { prop in
            let cell = prop.cell
            // A wall lever's handle is up for the code 36 and turned down for 37, or where the stage's turn has got to.
            if leverCells.contains(cell) { return poses[cell] ?? (state.cellPoints[cell.y * state.width + cell.x] == 37 ? 1 : 0) }
            if lidCells.contains(cell) { return poses[cell] ?? (state.openedProps.contains(cell) ? 1 : 0) }
            // A front door a script opened (`OpenFrontDoor`) swings the other way from a door opened by its cell's code.
            if state.openedProps.contains(cell) { return -(poses[cell] ?? 1) }
            return poses[cell] ?? stateOpen(cell)
        })
        mesh.append(Battlefield.crushWallMesh(crushWalls, draws: stage?.wallDraws ?? [:], gone: state.crushedWalls))
        updateRayWalls()
        mesh.append(Battlefield.hingedMesh(hingedProps, turns: { [state, stage] cell in let turn = stage?.bridgeTurns[cell] ?? Float(state.bridgeTurns[cell] ?? 0); return [turn, -turn] }))
        doorsDraw = mesh.vertices.isEmpty ? nil : try? renderer.upload(mesh, sharing: field.textures)
        var platforms = Battlefield.platformMesh(platformProps, map: map, shifts: state.platformShifts, lag: stage?.platformLag ?? [:])
        // A collapsed bridge (its centre cell a deep hole) is gone; one that is falling is drawn by the stage's numbers.
        platforms.append(Battlefield.elevatorMesh(elevatorProps, rise: { [state, stage] cell in Float(state.elevatorShifts[cell] ?? 0) + (stage?.elevatorLag[cell] ?? 0) }))
        platforms.append(Battlefield.bridgeMesh(bridgeProps, falls: stage?.bridgeFalls ?? [:], fallen: { [state, map] cell in state.terrain[cell.y * map.width + cell.x] == 4 }))
        platformsDraw = platforms.vertices.isEmpty ? nil : try? renderer.upload(platforms, sharing: field.textures)
        platformsDraw?.culls = ProcessInfo.processInfo.environment["INCUBATION_NOCULL"] == nil
    }
    private(set) var doorsDraw: GPUMesh?
    /// The platform models, one-sided like the scenery they were cut from.
    private var platformsDraw: GPUMesh?

    /// `MoveWorld` slides the level's scene and nothing else: the props (the deck the squad rides), the units and the effects stay where they are.
    private func slideScene() {
        let offset = stage?.worldSlide?.scene ?? .zero
        guard offset != sceneOffset else { return }
        sceneOffset = offset
        guard offset != .zero else { field = fieldAtRest; return }
        var mesh = sceneryMesh
        for index in sceneVertices { mesh.vertices[index].position += offset }
        guard let slid = try? renderer.upload(mesh, sharing: fieldAtRest.textures) else { return }
        // The clipping range stays that of the field at rest.
        field = GPUMesh(vertices: slid.vertices, indices: slid.indices, indexCount: slid.indexCount, center: fieldAtRest.center, radius: fieldAtRest.radius,
                        textures: slid.textures, culls: fieldAtRest.culls, additiveStart: slid.additiveStart, subtractiveStart: slid.subtractiveStart)
    }

    private func redrawFigures(now: Double) {
        guard let stage else { return }
        slideScene()
        let mesh = stage.mesh(now: now)
        figures = mesh.vertices.isEmpty ? nil : try? renderer.upload(mesh, sharing: field.textures)
    }

    /// The stage's clock at the last `advance`. It stands still while the camera glides before a walk (`BattleScreen.stageClockShift`), so whatever is timed by the stage (a floating word's age) is measured against it, not against the screen's clock.
    private(set) var stageNow: Double?

    /// Plays the animations on to `now`. Returns true while something is still moving.
    func advance(now: Double) -> Bool {
        stageNow = now
        idleRedrawn = false
        guard let stage else { return false }
        if stage.onSightRefresh == nil { stage.onSightRefresh = { [weak self] in self?.overlayStale = true } }   // not tied to the sound callback: the headless pictures have none
        if reselectPending, !stage.isBusy, computerProgress == nil { performReselect() }
        if endTurnDue, !stage.isBusy, computerProgress == nil {
            endTurnDue = false
            if isSquadSpent { confirm() }
        }
        guard stage.isBusy else {
            if !stage.markerPositions.isEmpty || !stage.beacons.isEmpty || !stage.mineCells.isEmpty || !stage.fireObjects.isEmpty || !stage.glowObjects.isEmpty || !stage.shieldCells.isEmpty { redrawFigures(now: now) }   // the markers and the warning lights turn
            else if stage.hasIdleFigures {
                // Up to four figures play their stand animation (`StandSlots`): a new picture with each of the interface's draws.
                let draw = Int((now * FigureStage.interfaceDrawsPerSecond).rounded(.down))
                if draw != lastIdleDraw { lastIdleDraw = draw; redrawFigures(now: now); idleRedrawn = true }
            }
            return false
        }
        let moving = stage.advance(now: now)
        if overlayStale { overlayStale = false; refresh() }   // a barrel went up: its model leaves the picture
        if moving {
            if !stage.elevatorLag.isEmpty { updateFloors() }
            if !stage.doorPoses.isEmpty || !stage.bridgeTurns.isEmpty || !stage.platformLag.isEmpty || !stage.elevatorLag.isEmpty || !stage.bridgeFalls.isEmpty || !stage.wallDraws.isEmpty || !stage.headTurns.isEmpty { redrawDoors() }
            redrawFigures(now: now)
            return true
        }
        refresh()
        return false
    }

    /// Queues what the state just did for the stage to play.
    private func play(from mark: Int, sightRefreshes: Bool = true) {
        for happening in state.happenings[mark...] { sound(for: happening) }
        for line in state.eventLog.suffix(state.eventLog.count - min(loggedEvents, state.eventLog.count)) {
            if line.contains("finds") || line.contains("trains") || line.contains("gains") { onSound?("box") }
        }
        loggedEvents = state.eventLog.count
        for cue in state.soundCues.suffix(state.soundCues.count - min(playedCues, state.soundCues.count)) { onSound?(cue) }
        playedCues = state.soundCues.count
        guard let stage else { return }
        let unseen = state.unseenUnits
        stage.eyeHeights = Dictionary(uniqueKeysWithValues: state.units.filter { $0.owner == .computer && $0.isAlive && !unseen.contains($0.id) }.map { ($0.id, bodyHeight(of: $0.id)) })
        stage.traits = Dictionary(uniqueKeysWithValues: state.units.map { unit in
            let type = state.rules.unitTypes[unit.typeID]
            return (unit.id, (large: type?.size == 1, species: type?.species ?? 1, height: Float((type?.height ?? 10) * 160)))
        })
        stage.typeIDs = Dictionary(uniqueKeysWithValues: state.units.map { ($0.id, $0.typeID) })
        stage.specials = Dictionary(uniqueKeysWithValues: state.units.map { ($0.id, state.rules.unitTypes[$0.typeID]?.special ?? 0) })
        stage.objectModels = Dictionary(uniqueKeysWithValues: state.units.compactMap { unit in
            GameState.pushableTypes.contains(unit.typeID) ? state.rules.unitTypes[unit.typeID].map { (unit.id, $0.modelFile) } : nil
        })
        stage.leverMount = { [doorProps] cell in
            let (cx, cy) = (cell.x * 3200, cell.y * 3200)
            let near = doorProps.filter { $0.prototype.isLever && abs($0.prop.x - cx) < 5000 && abs($0.prop.y - cy) < 5000 }
                .min { abs($0.prop.x - cx) + abs($0.prop.y - cy) < abs($1.prop.x - cx) + abs($1.prop.y - cy) }
            return near.map { SIMD3(Float($0.prop.x), Float($0.prop.z), Float($0.prop.y)) }
        }
        stage.elevatorHeight = { [elevatorProps, state] cell in Float((elevatorProps.first { $0.prop.cell == cell }?.prop.z ?? 0) + (state.elevatorShifts[cell] ?? 0)) }
        stage.computerUnits = Set(state.units.filter { $0.owner == .computer }.map(\.id))
        stage.seenAt = { [state] id, cell in state.isSeen(id, at: cell) }
        stage.sightAfterSlide = { [state] in state.sight(ridesAhead: $0) }
        stage.cameraSees = cameraSees
        stage.cameraIsFree = cameraIsFree
        stage.enemyMoveShown = enemyMoves
        stage.playerView = playerView
        stage.sightRefreshesAfterSlides = sightRefreshes
        stage.enqueue(Array(state.happenings[mark...]))
    }

    private var loggedEvents = 0
    /// The state when the current turn began, and when the mission did (after the deployment), both from before the start-up's poison: what the side buttons "undo last turn" and "undo mission" go back to.
    private var turnStart: GameState?
    private var missionStart: GameState?

    /// The state "remind position" stored (`0x41dad0`: `0x448ad0(0x20)` writes a whole saved state, the same kind as the undo buttons' records, 31 and 33): "recall position" (`0x41da9c` -> `0x448e60(0x20)`) puts the battle
    /// back to it. It is **not a camera bookmark** (nothing of the camera block `0x5106d8`...`0x510778` is written by the state routines). The remind button prints no message.
    private var rememberedState: GameState?
    var hasRememberedPosition: Bool { rememberedState != nil }
    func rememberPosition() { if !isAnimating { rememberedState = state } }
    @discardableResult
    func recallPosition() -> Bool { restore(rememberedState) }

    /// Goes back to the start of the turn (or the mission). False when there is no such state.
    @discardableResult
    func undoTurn() -> Bool { restore(turnStart) }
    @discardableResult
    func undoMission() -> Bool { restore(missionStart) }

    private func restore(_ saved: GameState?) -> Bool {
        guard let saved, !isAnimating else { return false }
        state = saved
        selected = nil
        startUpAfterLoading()
        return true
    }
    private var playedCues = 0

    /// The sounds of what the state did: footsteps by kind of unit, the weapon's own sound (`SetWeaponInfo2`) for a shot or a blow, a
    /// ricochet for a miss, the cry of a killed alien.
    private func sound(for happening: GameState.Happening) {
        switch happening {
        case .moved(let id, _):
            guard stage == nil, let step = UnitSounds.step(type: state.units[id].typeID) else { break }   // the stage plays the footsteps as the walk goes
            onSound?(step.name)
        case .damageNumber, .defenceFire, .ignited, .elevator, .opened, .doorMoved, .healed, .poisoned, .moveWorld, .found, .planted, .paraBombs, .headTurned, .platform, .pushed, .shielded, .camera, .cameraCircle, .blast, .exploded, .appeared, .rose, .fell, .stood, .turned, .volley, .defused, .progress, .glowBurst, .transformed: break
        case .barrierBeam: if stage == nil { onSound?("lbarrier") }   // with a stage it starts with the beam
        case .crushedWall: if stage == nil { onSound?("crushwall") }   // with a stage it starts with the fall
        case .bridgeMoved: if stage == nil { onSound?("drawbridge") }   // with a stage it loops through the movement
        case .levered: if stage == nil { onSound?("lever") }
        case .bridgeFall: if stage == nil { onSound?("bridge2") }   // with a stage it starts with the fall
        case .jumped: break   // the stage plays jump.wav and drop.wav with the flight
        case .hurt: break   // the stage plays the cry
        case .weaponAlert, .malfunction: break   // the stage plays it when the camera starts to turn
        case .shot(let attacker, _, _, _, let melee, _, _, _):
            // With a stage the sounds come from it, when the animation starts and when the shot lands; without one (no picture) the weapon's play at once.
            guard stage == nil else { break }
            let unit = state.units[attacker]
            let weapon = melee && unit.isHuman ? 30 : unit.weaponID
            if let name = state.rules.weaponSounds[weapon] { onSound?(name) }
            if let name = UnitSounds.impact(weapon: weapon) { onSound?(name) }
        }
    }

    /// A key or click while units are moving ends the animation instead of acting.
    private func interruptsAnimation() -> Bool {
        guard let stage, stage.isBusy else { return false }
        if stage.isInScriptSequence { return true }   // swallowed: the executable's sequence loops ignore the mouse and the keys
        stage.skip()
        refresh()
        return true
    }

    // MARK: Picking

    /// The height of the floor under a cell, in renderer units.
    func floorHeight(at cell: GridPoint) -> Float {
        guard let groundHeights, cell.x >= 0, cell.y >= 0, cell.x < state.width, cell.y < state.height else { return 0 }
        return groundHeights[cell.y * state.width + cell.x] ?? 0
    }

    /// The cell under a click: where the ray through the screen position first meets the floor, which on maps with floors at
    /// several heights (platforms, ramps) is not where it meets the flat plane at height 0.
    func pickCell(camera: OrbitCamera, ndc: SIMD2<Float>, aspect: Float) -> GridPoint? {
        let (origin, direction) = camera.ray(ndc: ndc, aspect: aspect, sceneRadius: field.radius)
        func cell(at point: SIMD3<Float>) -> GridPoint {
            GridPoint(Int((point.x / Battlefield.cellSize).rounded()), Int((point.z / Battlefield.cellSize).rounded()))
        }
        if let groundHeights, abs(direction.y) > 1e-6 {
            let heights = groundHeights.compactMap { $0 }
            let (low, high) = (min(heights.min() ?? 0, 0), max(heights.max() ?? 0, 0))
            // March from the top of the highest floor down to the lowest, in steps of a fifth of a cell along the ray.
            let (t0, t1) = ((high - origin.y) / direction.y, (low - origin.y) / direction.y)
            let (start, end) = (max(min(t0, t1), 0), max(t0, t1))
            let length = simd_length(direction)
            let steps = max(Int((end - start) * length / (Battlefield.cellSize / 5)), 1)
            for i in 0...steps {
                let point = origin + direction * (start + (end - start) * Float(i) / Float(steps))
                let candidate = cell(at: point)
                if state.contains(candidate), point.y <= floorHeight(at: candidate) { return candidate }
            }
        }
        return camera.groundPoint(ndc: ndc, aspect: aspect, sceneRadius: field.radius).map(cell(at:))
    }

    // MARK: Text

    var headline: String {
        let name = selected.map { state.units[$0].name } ?? "no unit"
        let text: String
        switch state.phase {
        case .deployment:
            let placed = state.squad.filter { $0.position != nil }.count
            text = "Deployment \(placed)/\(state.squad.count): click a red cell to place \(name) · Q/E turn · N next unit · Return starts"
        case .finished(let outcome):
            text = outcome == .won
                ? "Mission accomplished\(state.nextMission.map { " — next: \($0)" } ?? "")"
                : "Mission failed — the squad is lost"
        case .playing:
            if let selected {
                let unit = state.units[selected]
                let unseen = state.unseenUnits
                let marksTargets = state.markRefusal(of: selected) == nil
                let targets = state.units.compactMap { target -> String? in
                    guard marksTargets, target.isAlive, !target.isHuman, !unseen.contains(target.id), let preview = state.attackPreview(attacker: selected, target: target.id) else { return nil }
                    return "\(target.name) \(preview.hitChance)%"
                }
                let aim = targets.isEmpty ? "" : " · click a target to fire (\(targets.joined(separator: ", ")))"
                let weapon = state.rules.weapons[unit.weaponID]
                let gear = "\(weapon?.name ?? "?") \(unit.ammunition == 255 ? "∞" : String(unit.ammunition)) · armour \(unit.frontArmour)/\(unit.rearArmour)"
                    + (unit.defending ? " · defending" : "")
                let use = state.usableCell(for: selected) != nil ? " · U uses the object ahead" : ""
                text = "Turn \(state.turn): \(unit.name) AP \(unit.actionPoints)/\(unit.maxActionPoints) HP \(unit.hitPoints)/\(unit.maxHitPoints) · \(gear) · click a pale cell to move\(aim)\(use) · Q/E turn · D defend · R rest · P pill · H heal · N next · Return ends turn"
            } else {
                text = "Turn \(state.turn): click a unit · Return ends turn"
            }
        }
        return text
    }

    // MARK: Input

    /// A click on a map cell (nil: outside the map). Returns true when the camera is to stay where it is: a weapon was used and the soldier still has points, or the order was refused.
    ///
    /// After a shot the executable sets the camera for its view mode again only when the shooter has no action points left, with the next soldier (`0x4717ba`...`0x4717e8`: `0x471e00(0)`, `0x4533d0`); with points left
    /// it recomputes the marks and returns (`0x4717f7`...`0x47185c`), so the player can take the next shot from the same view.
    @discardableResult
    func click(cell: GridPoint?, facing: Facing? = nil) -> Bool {
        if interruptsAnimation() { return false }
        let mark = state.happenings.count
        var orderMade = false, weaponUsed = false
        defer {
            // After a shot with points left the soldier turns to his best target (`0x4717f7`...`0x471852`).
            if weaponUsed, let selected { state.faceBestTarget(selected) }
            play(from: mark); refresh(); endTurnDue = true
            if orderMade { noteOrderMade(); if !weaponUsed || reselectPending { cameraRefreshRequested = true } }
        }
        guard let cell, state.contains(cell) else { selected = nil; return false }

        // The order on the selected soldier's own cell (the move map's origin is a cell of type 10 like the others): he turns to the chosen direction and no points are spent.
        if state.phase == .playing, state.side == .human, let selected, state.units[selected].isHuman, state.units[selected].position == cell, let facing {
            try? state.turn(selected, to: facing)
            orderMade = true
            return false
        }
        // While the squad is placed, a click on a soldier standing on a red cell takes him back off the map, to the end of the pool; the one in hand stays in hand (`0x4633a0`).
        if state.phase == .deployment, let unit = state.unit(at: cell), unit.isHuman, state.deploymentCells.contains(cell), state.squad.contains(where: { $0.id == unit.id }) {
            // The click does nothing on a soldier with 0 at `+0x4d` of his record: a map's own who is not one of the squad.
            guard !unit.fromMap || unit.joinsSquad else { return false }
            try? state.unplace(unit.id)
            pool.add(unit.id)
            selected = pool.current
            return false
        }
        // A large soldier's own surroundings carry its number too (`0x47a240`): a move number there comes first (the click handler tests the cell's type before its occupant, `0x471668`), and without one the press is no order.
        let ownSurroundings = state.phase == .playing && selected != nil && state.unit(at: cell)?.id == selected && state.unit(centredOn: cell) == nil
        if ownSurroundings, let selected, state.reachableCells(for: selected)[cell] == nil { return true }
        if !ownSurroundings, let unit = state.unit(at: cell), unit.isHuman {
            // A soldier with no action points left is not selected at all (`0x4714b0`).
            if state.phase == .playing, unit.actionPoints == 0 { return false }
            let alreadySelected = selected == unit.id
            selected = unit.id
            if !alreadySelected {   // a press on the selected soldier changes no selection: no voice, no arrows, no turn
                speakOnSelect(unit.id, byClick: true)
                state.faceBestTarget(unit.id)   // `0x4719a2`
                refresh()
            }
            return false
        }
        do {
            switch state.phase {
            case .deployment:
                // The soldier in hand goes on the cell (`0x478d10`); one already on the map is never moved. With the pool empty no soldier is shown (empty unit panel, "No Units To Deploy!").
                guard state.deploymentCells.contains(cell), let target = pool.current else { return false }
                try state.place(target, at: cell)
                pool.removeCurrent()
                selected = pool.current
            case .finished:
                return false
            case .playing:
                guard let selected else { return false }
                if state.placementTargets(for: selected).contains(cell) {
                    var generator = SystemRandomNumberGenerator()
                    try state.place(selected, at: cell, using: &generator)
                    orderMade = true; weaponUsed = true
                } else if state.units[selected].weaponID == GameState.flameWeapon, state.unit(centredOn: cell) == nil, state.flameTargets(for: selected).contains(cell) {
                    // The flame thrower's second mode at a marked cell with no unit on it, or beside a large unit's own cell (a flame mark is not moved to the occupant's cell, `0x4716d1`).
                    var generator = SystemRandomNumberGenerator()
                    try state.attack(selected, atCell: cell, using: &generator)
                    orderMade = true; weaponUsed = true
                } else if let target = state.unit(at: cell), target.id != selected {
                    guard !state.unseenUnits.contains(target.id) else { return true }
                    var generator = SystemRandomNumberGenerator()
                    let result = try state.attack(selected, target: target.id, using: &generator)
                    orderMade = true; weaponUsed = true
                    // A kill (the attack's loop sets a flag when a target died; the attacker says it, `0x46c15e`).
                    if state.happenings[mark...].contains(where: { if case .shot(let attacker, _, _, true, _, _, _, _) = $0 { attacker == selected } else if case .hurt(_, true, _) = $0 { true } else { false } }) { speak(selected, .kill) }
                    _ = result   // the executable shows no such text: the damage numbers float up from the cells instead
                } else if state.jumpTargets(for: selected).contains(cell) {
                    try state.jump(selected, to: cell, facing: facing)
                    orderMade = true
                } else {
                    try state.move(selected, to: cell, facing: facing)
                    orderMade = true
                    // The order is carried out: the soldier stands on the clicked cell and still has points: he says so (`0x471cf3`).
                    if state.units[selected].position == cell, state.units[selected].actionPoints > 0 { speak(selected, .order) }
                }
            }
        } catch {
            // The executable prints no text for a refused order (the project's `error` descriptions are for tests and the headless pictures).
            return true
        }
        return weaponUsed && !reselectPending
    }

    /// D, R, P, H: defense mode, rest, take a stimulant, first aid.
    func act(_ action: (inout GameState, Int) throws -> Void, done: String) {
        guard !interruptsAnimation(), let selected else { return }
        let mark = state.happenings.count
        do {
            try action(&state, selected)
        } catch {
            // The executable prints no text for a refused order (the project's `error` descriptions are for tests and the headless pictures).
        }
        // What the action made (the heal's circle and message, the skill-ups...) is played like any other step's.
        play(from: mark); refresh(); cameraRefreshRequested = true; noteOrderMade()
    }

    func defend() { act({ try $0.defend($1) }, done: "defense mode on") }
    func rest() { act({ try $0.rest($1) }, done: "resting") }
    func stimulant() { act({ try $0.takeStimulant($1) }, done: "stimulant taken") }
    func heal() { act({ try $0.heal($1) }, done: "healed") }
    /// The weapon-mode button: the unit's weapon becomes its other mode (or the unit has none: the message says so).
    func weaponMode() {
        guard let selected, state.units.indices.contains(selected) else { return }
        guard state.canToggleWeapon(selected) else { refresh(); return }
        act({ try $0.toggleWeaponMode($1) }, done: "")
        refresh()
    }

    /// U: use the object in front of the selected unit.
    func use() {
        guard !interruptsAnimation(), let selected else { return }
        let mark = state.happenings.count
        defer { play(from: mark); refresh() }
        do {
            try state.use(selected)
            speak(selected, .use)
        } catch {
            // The executable prints no text for a refused order (the project's `error` descriptions are for tests and the headless pictures).
        }
    }

    /// Headless pictures: stands a soldier beside `cell`, facing it, and uses it, so the script's `Use` handler runs as in play (`battle:<m>:use=x,y`).
    /// Headless pictures: the first two soldiers stand on the bridge whose centre is `centre`, and the script's move handler runs as if the second had just arrived (the bridge collapses with more than one on it).
    func debugCollapse(centre: GridPoint) {
        let squad = state.squad.filter(\.isAlive).map(\.id)
        guard squad.count >= 2 else { return }
        let mark = state.happenings.count
        state.place(squad[0], at: centre, facing: .north)
        state.place(squad[1], at: GridPoint(centre.x + 1, centre.y), facing: .north)
        state.debugFireMove(unit: squad[1], at: GridPoint(centre.x + 1, centre.y))
        play(from: mark)
        refresh()
    }

    func debugUse(cell: GridPoint) {
        guard let id = selected ?? state.squad.first(where: { $0.isAlive })?.id else { return }
        for facing in Facing.allCases where facing.delta.x == 0 || facing.delta.y == 0 {
            let standing = GridPoint(cell.x - facing.delta.x, cell.y - facing.delta.y)
            guard state.contains(standing), state.unit(at: standing) == nil else { continue }
            state.place(id, at: standing, facing: facing)
            select(unit: id)
            let mark = state.happenings.count
            if ProcessInfo.processInfo.environment["INCUBATION_DEBUG"] != nil { var copy = state; do { try copy.use(id) } catch { print("debugUse error:", error) } }
            use()
            if ProcessInfo.processInfo.environment["INCUBATION_DEBUG"] != nil { print("debugUse: unit \(id) at \(standing) facing \(facing) usable \(String(describing: state.usableCell(for: id))) ap \(state.units[id].actionPoints) happenings +\(state.happenings.count - mark) cell \(state.cellPoints[cell.y * state.width + cell.x])") }
            if ProcessInfo.processInfo.environment["INCUBATION_DEBUG"] != nil { for unit in state.units where unit.group != 0 { print("group unit \(unit.id) \(unit.name) type \(unit.typeID) owner \(unit.owner) at \(String(describing: unit.position)) hp \(unit.hitPoints)") }; print("happenings:", state.happenings.suffix(state.happenings.count - mark).map { "\($0)" }) }
            return
        }
    }

    /// The next soldier (`0x453b00` -> `0x471e00(1)` -> `0x4721f0` -> `0x477d40`): the next one in the unit list after the selected, wrapping, that is alive and has action points; with none the selected stays (while alive).
    /// Then the camera is set again for the view mode (`0x4533d0`).
    func nextUnit() {
        guard !interruptsAnimation() else { return }
        if state.phase == .deployment { return }   // the executable's next unit (Tab and its button, command 12) answers only once the battle has begun (`0x451a70`)
        let squad = state.squadInRecordOrder.map(\.id)
        guard !squad.isEmpty else { return }
        let start = selected.flatMap { squad.firstIndex(of: $0) } ?? -1
        let order = (1...squad.count).map { squad[(start + $0 + squad.count) % squad.count] }
        guard let pick = order.first(where: { state.units[$0].isAlive && state.units[$0].actionPoints > 0 }) ?? selected.flatMap({ state.units[$0].isAlive ? $0 : nil }) ?? squad.first(where: { state.units[$0].isAlive }) else { return }
        selected = pick
        state.faceBestTarget(pick)   // every selection through `0x471e00` ends in the turn (`0x471e99`)
        speakOnSelect(pick, byClick: false)
        cameraRefreshRequested = true
        refresh()
    }

    /// The soldier before or after the one in hand, during the deployment (a click on the unit panel's left or right half).
    func stepPool(by step: Int) {
        guard state.phase == .deployment, pool.current != nil else { return }
        if step < 0 { pool.previous() } else { pool.next() }
        selected = pool.current
        refresh()
    }

    /// Set when the selection changed by itself (next soldier, or the one who gave way): the screen sets the camera for its view mode again (`0x4533d0`).
    private var cameraRefreshRequested = false
    /// The refresh waits until the order's picture has ended: the executable sets the camera for its mode after the order has been carried out (`0x471c42`, `0x471cfb`: `0x4533d0`), the walk's own camera work before that.
    func takeCameraRefresh() -> Bool {
        guard cameraRefreshRequested, !isAnimating else { return false }
        cameraRefreshRequested = false
        return true
    }

    /// The turn ends by itself once no soldier has an action point left. After a press or a release of the mouse the executable counts the player's living units with action points (`0x478180`); with none, the turn counter running
    /// and one human player, its battle loop issues "next player" (`0x41be7c` and `0x41bf9e` -> `0x41d9d0`, command 0x10). Due after a click, looked at once the picture has stopped. The key path (`0x41ba03`...) makes no
    /// such check: after an order by key the turn ends with the next click.
    func noteMouseButton() { endTurnDue = true }
    private var endTurnDue = false
    private var isSquadSpent: Bool {
        state.phase == .playing && state.side == .human && !state.units.contains { $0.owner == .human(player: 1) && $0.isAlive && $0.position != nil && $0.actionPoints > 0 }
    }

    /// An order has been carried out: when the soldier has no points left (or is dead) the next one is selected once the picture has stopped (`0x471cb6`: action points 0, the computer not moving, then `0x471e00(0)` and `0x4533d0`;
    /// the same tail follows the other orders, `0x4717ba`).
    private var reselectPending = false
    private func noteOrderMade() {
        guard state.phase == .playing, state.side == .human, let selected, state.units.indices.contains(selected) else { return }
        if !state.units[selected].isAlive || state.units[selected].actionPoints == 0 { reselectPending = true }
    }

    /// `0x477ec0`: of the living soldiers with action points left, the one nearest (the straight distance between cells cut to a whole number, `0x44ae10`; the first, lowest index, of equals) to the one who is done; with none the selected stays if he is alive.
    private func performReselect() {
        reselectPending = false
        guard state.phase == .playing, state.side == .human else { return }
        let here = selected.flatMap { state.units.indices.contains($0) ? state.units[$0].position : nil }
        let candidates = state.squadInRecordOrder.filter { $0.id != selected && $0.isAlive && $0.actionPoints > 0 && $0.position != nil }
        var best: (id: Int, distance: Double)?
        for unit in candidates {
            let p = unit.position!
            var distance = 0.0
            if let here {
                let dx = here.x - p.x, dy = here.y - p.y
                distance = Double(Int(Double(dx * dx + dy * dy).squareRoot()))   // `0x44ae10` truncates the root to a whole number, so soldiers 2.0 and 2.9 away tie and the lower index wins
            }
            if distance < (best?.distance ?? .infinity) { best = (unit.id, distance) }
        }
        guard let pick = best?.id else { return }
        selected = pick
        state.faceBestTarget(pick)   // every selection through `0x471e00` ends in the turn (`0x471e99`)
        speakOnSelect(pick, byClick: false)
        cameraRefreshRequested = true
        refresh()
    }

    func rotate(by steps: Int) {
        guard !interruptsAnimation(), let selected else { return }
        try? state.turn(selected, to: state.units[selected].facing.turned(by: steps))
        refresh()
    }

    /// What the battle start-up (`0x419d90`) does at the start of each of the player's turns, the first included, and after a state is loaded: the states the undo buttons go back to are stored (`0x419df7`...`0x419e49`; the
    /// mission's only on the first turn), then the acid takes fire points from the soldiers standing in it and the skulls turn round them (`ExecutePoision`, `0x41a6d1`; the user's report of the real game).
    private func startUp() {
        guard state.phase == .playing else { return }
        if missionStart == nil && state.turn == 1 { missionStart = state }
        turnStart = state
        turnStartDue = true
        state.executePoison()
    }

    /// The battle start-up runs again at the start of every player turn: the turn screen that follows the computer's moves and the scripts sends itself a click (`0x47c425`, `SendMessageA` 0x201), `0x47d503` answers with state 7,
    /// the battle screen (`0x419d90`), and that start-up, with no soldier selected, selects the first in the unit list with action points (`0x41a73a` -> `0x471e00(1)`) and sets the camera for the view mode (`0x4533d0`).
    private var turnStartDue = false
    /// True once, when the new turn's pictures have ended: the soldier is selected, and the screen sets its camera.
    func takeTurnStart() -> Bool {
        guard turnStartDue, !isAnimating, computerProgress == nil else { return false }
        turnStartDue = false
        guard state.phase == .playing, state.side == .human, let pick = state.firstToMove else { return false }
        selected = pick
        state.faceBestTarget(pick)
        reselectPending = false
        cameraRefreshRequested = false
        speakOnSelect(pick, byClick: false)
        refresh()
        return true
    }

    /// Return: begin the mission once the squad is placed, otherwise end the turn.
    func confirm() {
        if interruptsAnimation() { return }
        let mark = state.happenings.count
        var startsMission = false   // no unit is selected yet for the first turn's script
        defer { play(from: mark, sightRefreshes: !startsMission); refresh() }
        do {
            let logged = state.eventLog.count
            switch state.phase {
            case .deployment:
                startsMission = true
                try state.startMission()
                if selected == nil { selected = state.squad.first { $0.isAlive }?.id }   // the battle begins with a soldier selected
            case .playing: try state.endTurn()
            case .finished: break
            }
            startUp()
            // The rules' event log (`eventLog`: "Bratt fires in defense: hits ..." and the like) is the project's own bookkeeping for tests and the headless pictures: the executable has no such text, so the top bar does not show it
            // (the user's report: the message cannot be seen in the real game).
            _ = logged
        } catch {
            // The executable prints no text for a refused order (the project's `error` descriptions are for tests and the headless pictures).
        }
    }
}
