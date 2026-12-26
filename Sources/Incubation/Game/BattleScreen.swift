import Foundation
import IncubationKit
import QuartzCore
import simd

/// The battle screen: the frame of `Graphics/GUI/plate_5.bmp` (side columns of buttons, the unit panel, the action buttons and the radar
/// at the bottom), the 3D battlefield in its window, and the play session behind it. Coordinates are those of the 640 x 480 screen.
@MainActor
final class BattleScreen {
    static let viewport = BattleView.window

    struct Button {
        let name: String
        let rect: (x: Int, y: Int, width: Int, height: Int)
        let library: String
        let sprite: Int            // the normal picture; the next one is the lit one
        let action: @MainActor (BattleScreen) -> Void
        /// Whether the button shows its lit picture while held (a mode that is on).
        var isOn: (@MainActor (BattleScreen) -> Bool)? = nil
    }

    /// The three views of the executable (`[0x5106d8]`; the buttons "unit view", "user view" and "free view"): the soldier's own eyes (mode 1, `0x452e90`), the camera that follows him from one of four corners (mode 2,
    /// `0x4529d0`), and the free view from above (mode 4, `0x453270`). The squad is placed from the free view; the battle begins in the user view.
    enum ViewMode { case firstPerson, follow, free }
    var viewMode = ViewMode.free
    private var wasDeploying = true
    /// The first turn's script is still playing (a platform's slide, tubes, cameras): the real interface shows then what it shows before the battle (the turn counter `0x43b280` is still 0, nothing is selected): the overview, the free
    /// view, load, briefing, give up and next player, an empty unit panel and the free view's camera (the user's screenshot of the real game's slide). When the script is done the user view comes by itself, on the first soldier.
    private var startSequence = false
    /// Called when the player gives up the mission.
    var onGiveUp: (() -> Void)?
    var onSave: (() -> Void)?
    var onLoad: (() -> Void)?
    var onBriefing: (() -> Void)?
    /// The magnifier (command 13, `0x45391c`: a flag at `0x5106cc` the button and the key G toggle, with the pointer turning into `mouse.LIB` 10 and back): while it is on, a click in the picture on a visible alien
    /// (`0x432ab0`: the cell's unit belongs to the computer and its visible state is 0) opens the window of the data base text (`info`); clicks elsewhere in the picture do nothing; the buttons still work.
    private(set) var magnifier = false
    /// The cursor level 3 of the options bar: the system draws the pointer, the game does not (`0x45f0f0` returns at once).
    var systemCursor = false
    /// The open information window: the name and the wrapped lines.
    private var info: (title: String, lines: [String])?
    private var pointer: (x: Int, y: Int)?
    private(set) var notice = ""
    private var noticeUntil = 0.0
    private var enemyCursor = 0

    let session: PlaySession
    let assets: GameAssets
    private let renderer: SceneRenderer
    /// The picture's exposure in the battle: 1.0 with no orientation shade matches a real screenshot of the first mission (the viewer's 1.6 was 1.55 times too bright, which also made the windows that keep one colour channel of the picture too see-through).
    static let exposure: Float = 1.0
    var camera: OrbitCamera
    private(set) var buttons: [Button] = []
    var showGrid = false
    private(set) var lit: String?
    private var litUntil = 0.0

    init(mapPath: String, assets: GameAssets, renderer: SceneRenderer, squad: [Int]? = nil, loadouts: [Loadout]? = nil, names: [String]? = nil, skills: [Skills]? = nil, skillPoints: [Int]? = nil) throws {
        self.assets = assets
        self.renderer = renderer
        session = try PlaySession(mapPath: mapPath, data: assets.data, renderer: renderer, squad: squad, loadouts: loadouts, names: names, skills: skills, skillPoints: skillPoints)
        camera = OrbitCamera.framing(gridWidth: session.state.width, gridHeight: session.state.height)
        camera.fieldOfView = BattleView.verticalFieldOfView
        let view = Self.view(direction: 0)
        camera.yaw = view.yaw
        camera.pitch = view.pitch
        camera.distance = view.distance
        compassYaw = view.yaw
        buttons = Self.makeButtons()
        session.plateCells = false
        // What an alien's shot asks of the camera (`0x453050`, `0x4536d0`): is the point on the screen, and is the free camera on.
        // The executable's tests: the attack function projects the cell object's point with the engine's own fixed-point matrix and projection (`0x403960`, `EngineProjection`, checked against the DLL: nothing at or nearer than the focal
        // length) and wants the screen row `y` of it within (20, 100) for the attacker and under 100 for the target (`0x40c2b8`...`0x40c31b`, the surface being the 520 x 340 one), and then (`0x453050`) a ray from the eye to the point 3,200 above
        // the cell object (`0x403e90`, `0x453490`) must meet nothing of the scene (the walls and the shut doors).
        session.cameraSees = { [unowned self] world, attacker in
            // The focal length follows the lens (the battle's is 400; a shown alien move has the wide one, `0x4034e0 (4)`).
            let focal = Int32((Float(EngineProjection.battleCentre.y) / tan(self.camera.fieldOfView / 2)).rounded())
            let (eye, target) = (EngineProjection.engine(self.camera.eye), EngineProjection.engine(self.camera.target))
            let matrix = EngineProjection.matrix(direction: target.x &- eye.x, target.y &- eye.y, target.z &- eye.z)
            guard let p = EngineProjection.project(point: EngineProjection.engine(world), eye: eye, matrix: matrix, focal: focal) else { return false }
            guard attacker ? (p.y > 20 && p.y < 100) : p.y < 100 else { return false }
            return self.session.scene.isClear(from: self.camera.eye, to: world + SIMD3(0, 3200, 0))
        }
        session.cameraIsFree = { [unowned self] in self.viewMode == .free }
        session.cameraIsMoving = { [unowned self] in self.viewGlide != nil }
        // The battle starts with the camera of `0x452420` (the middle of the map, high up, looking almost straight down), in the free view's mode; the placement of the squad goes on from there.
        let start = UserView.deploymentCamera(width: session.state.width, height: session.state.height, highest: session.state.cameraHeight)
        // The view setter that follows (`0x450f60`) goes to the soldier on the place (0, 0) when the map has one (`_O_055` only), in the free view; otherwise it leaves the camera.
        // (A rule that put the camera over a soldier the map places itself was an inference from one report and is gone: the real start of Way to the Fort A, with its own soldier next to the fields, is the free view over the first field.)
        if session.state.units.contains(where: { $0.position?.x == 0 && $0.position?.y == 0 }) { enterFreeView(lookingAt: .zero) } else {
            // `0x452420` first looks for a placement field and puts the eye over the first one in cell order (`0x404c40` of its cell number, then `0x403560`); only a map without one gets the middle.
            // *Measured on a real screenshot of Advance to the Fort (2026-12-10), not read:* the real start view is the free view's (`enterFreeView`: the eye 24000 over the first field, the ground 3200 further looked at), not the
            // middle of the eye limits and not the centre of all the fields (that map has a sixth field far off, (24, 12), which pulled the centroid out of view): the real picture has the first field's column in the middle of the
            // view and the next row 12 pixels off its centre, at 0.68 of the project's former marker spacing (the eye 24000 high, not 16400).
            if let first = session.state.deploymentCells.min(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
                enterFreeView(lookingAt: SIMD2(Float(first.x), Float(first.y)) * Battlefield.cellSize)
            } else {
                viewMode = .free
                camera.fixed = nil
                setOrbit(eye: start.eye, target: start.aim)
                compassYaw = 0
            }
        }
        focusOnSelection()
    }

    /// The free view (`0x453270`): the eye 24000 above the point it stands over, looking at the ground 3200 further on (a pitch of 82 degrees).
    func enterFreeView(lookingAt point: SIMD2<Float>? = nil, silently: Bool = false) {
        let wasFree = viewMode == .free
        viewMode = .free
        var ground = point
        if ground == nil {
            if let selected = session.selected, let cell = session.state.units[selected].position { ground = SIMD2(Float(cell.x), Float(cell.y)) * Battlefield.cellSize }
            else if wasFree, isDeploying { playCameraSound(); return }     // `0x450f60` -> `0x453150` finds no soldier on the map: the camera stays as the start (or the player's drag) left it
            else { ground = SIMD2(camera.target.x, camera.target.z - 3200) }
        }
        camera.fixed = nil
        camera.yaw = 0
        camera.pitch = atan2(24000, 3200)
        camera.distance = (24000 * 24000 + 3200 * 3200).squareRoot()
        camera.target = SIMD3(ground!.x, 0, ground!.y + 3200)
        compassYaw = 0
        if !silently { playCameraSound() }
    }

    /// The user view (`0x4529d0` with 8 and 7): the camera goes back to one of the four corners round the selected soldier and follows him, **gliding** there (`0x40eee0`: eye and point looked at together, `ViewGlide`).
    func enterFollowView() {
        viewMode = .follow
        camera.fixed = nil
        if let goal = followEye() {
            compassYaw = UserView.orbit(eye: goal.eye, aim: goal.aim).yaw
            glideCamera(eye: goal.eye, aim: goal.aim)
        } else {
            let view = Self.view(direction: viewDirection)
            camera.yaw = view.yaw; camera.pitch = view.pitch; camera.distance = view.distance
            compassYaw = view.yaw
        }
        playCameraSound()
    }

    /// The eye the user view takes for the soldier now selected and the view direction, and the point it looks at: the executable's eye (`UserView.eye`: the corner, the clamp to the map and the wall test of `0x453510`). nil without a soldier.
    func followEye() -> (eye: SIMD3<Float>, aim: SIMD3<Float>)? {
        guard let goal = followGoal() else { return nil }
        let state = session.state
        return (UserView.eye(aim: goal.aim, floor: goal.floor, direction: viewDirection, width: state.width, height: state.height, highest: state.cameraHeight, scene: session.scene), goal.aim)
    }

    /// The camera goes to an eye and a point looked at by the executable's glide (`0x40eee0`), or at once when the eye has more than 32,000 to go in height (the third coordinate).
    private func glideCamera(eye: SIMD3<Float>, aim: SIMD3<Float>) {
        camera.fixed = nil
        if let move = ViewGlide(eye: camera.eye, aim: camera.target, eyeGoal: eye, aimGoal: aim) { viewGlide = move } else { setOrbit(eye: eye, target: aim); viewGlide = nil }
    }

    /// The point the user view looks at (the soldier's base plus his body height, `0x452b3e`) and the floor under it.
    private func followGoal() -> (aim: SIMD3<Float>, floor: Float)? {
        let cell = session.selected.flatMap { session.state.units[$0].position } ?? session.state.deploymentCells.first
        guard let cell else { return nil }
        let body = session.selected.map { session.bodyHeight(of: $0) } ?? 1600
        let floor = session.floorHeight(at: cell)
        return (SIMD3(Float(cell.x) * Battlefield.cellSize, floor + body, Float(cell.y) * Battlefield.cellSize), floor)
    }

    /// The camera set again for the view mode (`0x4533d0`, after the next soldier is selected and after an order): the user view goes back to its corner of the soldier and glides to him (`0x4510a0` -> `0x4529d0`), the free view
    /// is centred on him (`0x450f60` -> `0x453150`), the unit view is his eyes (always), the overview stays. A view the player had turned or tilted with the right button is therefore put right.
    func refreshCamera() {
        switch viewMode {
        case .follow: enterFollowView()
        case .free: enterFreeView()
        case .firstPerson: break
        }
    }

    /// The battle begins when the last move of the placement is made: the first turn's script runs with the free view the placement left.
    private func syncPhase() {
        guard wasDeploying, !isDeploying else { return }
        wasDeploying = false
        // The first turn's script (`0x4402a0(0x42, 1)`) runs with the free view the placement left, standing over the selected soldier's cell (`0x450f60` -> `0x453150`: the eye 24,000 above it, the aim 3,200 ahead). A platform that carries
        // him glides from there with the eye it has, so the view first turns a quarter turn towards the platform's centre and then partly back as it follows (the user's screenshots of the real game). The camera stays where the script leaves it.
        if let selected = session.selected, let shown = session.displayedCell(of: selected) {
            // The free view stands over the first cell of the placement area, whichever soldier is selected or was placed last: the real game's first glide turns exactly a quarter turn (the platform is an upright square with the arrows
            // to its right at the turn's end, the user's screenshot), which only an eye on the platform's row and west of it gives, and that is the area's first cell (18, 2) in `Find Dr. Reich`.
            let over = session.state.deploymentCells.first ?? shown
            enterFreeView(lookingAt: SIMD2(Float(over.x), Float(over.y)) * Battlefield.cellSize)
            viewMode = .follow
            startSequence = true
        } else { enterFollowView() }
    }

    /// Centres the view on the selected unit (or the first deployment cell): the eye keeps its place relative to the point looked at (a view the player has not asked to change) and both glide to the soldier.
    func focusOnSelection() {
        // While his order's picture plays the camera follows him (`0x40ebb0`); it is set for the mode when the order is done.
        guard viewMode == .follow, !session.isAnimating else { return }
        // The camera looks at the soldier at his body height (`0x452b3e`: the unit type's height byte times 160 above his base).
        guard let goal = followGoal()?.aim else { return }
        let offset = (viewGlide?.eyeGoal ?? camera.eye) - (viewGlide?.aimGoal ?? camera.target)
        glideCamera(eye: goal + offset, aim: goal)
    }

    /// The glide of the camera (eye and point looked at together), stepped once a draw (20 a second) by `advance`.
    private var viewGlide: ViewGlide?
    private var lastGlideDraw: Int?
    /// Ends a glide at once (headless pictures, which are taken before any time has passed).
    /// Headless pictures: drops a glide in progress, so a camera set by hand stays.
    func cancelGlides() { viewGlide = nil }

    func finishGlide() {
        if let move = viewGlide { setOrbit(eye: move.eyeGoal, target: move.aimGoal) }
        viewGlide = nil
    }

    /// Whether a side slot shows its button or the blank one, as the executable's slot function (`0x451a70`) decides, with `0x43b280` the turn counter (0 until the first turn begins, so "playing" here),
    /// `0x43b700` the number of human players and `0x43b1f0` the network test (one human, no network here), `0x43b740` the game type (the campaign and the single game are 1 and 3: both allow saving) and `0x460450`
    /// the difficulty (0, 1 or 2): the undo buttons need 0, remembering and recalling a position anything but 2. The overview, the free view, the briefing, give up and load game always answer; the user view, the unit view,
    /// the visible enemy, the magnifier and save game need the battle to have begun; next unit also that the computer is not moving; next player answers before the battle too, as soon as a soldier is placed.
    /// *Read in the code (see the notes on saved states):* the recall button tests whether the interface's saved state 0x20 exists (`0x449400(0x20)`), made only by "remind position"; the two undo buttons' states (`0x1f`, `0x21`) are made at the start of the battle and of the turn.
    func slotAvailable(_ name: String) -> Bool {
        let state = session.state
        let playing = state.phase != .deployment && !startSequence
        // The overview map (the executable's view mode 0) keeps the unit panel of the selected soldier (the user's screenshots of the deployment in the overview: the soldier's model, name and weapon at the bottom); the earlier note that it shows
        // nothing came from a screenshot with nobody to deploy. The six action buttons are not offered during the deployment at all (see below).
        // The unit panel's six action buttons are offered by the selected unit's state (`0x472570`): the others leave the plate's empty mold.
        let actions: [String: ActionButton] = ["defend": .defend, "heal": .heal, "weapon mode": .weaponMode, "stimulant": .stimulant, "rest": .rest, "use": .use]
        // Nothing can be done in the deployment (the user: the original shows no action buttons there; the unit panel and weapon stay): the six slots stay empty molds until the battle begins.
        if let action = actions[name] { return playing && (session.selected.map { state.isOffered(action, to: $0) } ?? false) }
        switch name {
        case "user view", "unit view", "visible enemy", "magnifier", "save game": return playing
        case "next unit": return playing && state.side == .human && session.computerProgress == nil
        case "next player": return playing || state.units.contains { $0.isHuman && $0.position != nil }
        case "remind position": return playing && state.difficulty != 2
        case "recall position": return playing && state.difficulty != 2 && session.hasRememberedPosition
        case "undo turn", "undo mission": return playing && state.difficulty == 0
        default: return true
        }
    }

    /// The tooltip (`Txtmod_h`) each button shows in the top bar while the pointer is on it.
    static let tooltips: [String: Int] = [
        "remind position": 26, "recall position": 27, "save game": 24, "load game": 25, "briefing": 31, "undo turn": 39, "undo mission": 46, "give up": 29,
        "overview map": 38, "free view": 36, "user view": 35, "unit view": 34, "next unit": 30, "visible enemy": 37, "magnifier": 32, "next player": 28,
        "defend": 40, "heal": 43, "weapon mode": 42, "stimulant": 41, "rest": 44, "use": 45]

    // MARK: Buttons

    /// The side buttons are the executable's own (`InitMapInterface` 0x450a80; slot to command 0x451490, command to picture 0x451a70, to
    /// tooltip `Txtmod_h` 24-39 at 0x451570): slots are 31 pixels apart from y = 66 (the hit test at `0x451240` divides `y - 66` by 31 and takes y from 66 to 345; the plate's nine holes start at y = 67 and are 31 apart), the left column at x = 11 and the right one at
    /// x = 594; the pictures are `Libs/mi.LIB` sprites, the next one is the lit picture. The action buttons are `ui.LIB`, two rows of three
    /// at x = 407 (`0x472120`: defense, heal, change weapon / stimulants, rest, use; tooltips 40-45).
    private static func makeButtons() -> [Button] {
        var list: [Button] = []
        func side(_ column: Int, _ row: Int, _ name: String, _ sprite: Int, _ action: @escaping @MainActor (BattleScreen) -> Void,
                  on: (@MainActor (BattleScreen) -> Bool)? = nil) {
            list.append(Button(name: name, rect: (column == 0 ? 11 : 594, 66 + 31 * row, 39, 31), library: "mi", sprite: sprite, action: action, isOn: on))
        }
        side(0, 0, "remind position", 6) { $0.session.rememberPosition() }
        side(0, 1, "recall position", 8) { _ = $0.session.recallPosition() }
        side(0, 2, "save game", 2) { screen in
            // "Unselect unit before trying to save game." (`Errors.txt` M0)
            if screen.session.selected == nil { screen.onSave?() }
        }
        side(0, 3, "load game", 4) { $0.onLoad?() }
        side(0, 4, "briefing", 14) { $0.onBriefing?() }
        side(0, 5, "undo turn", 33) { _ = $0.session.undoTurn() }
        side(0, 6, "undo mission", 35) { _ = $0.session.undoMission() }
        side(0, 8, "give up", 16) { $0.onGiveUp?() }
        side(1, 0, "overview map", 20, { $0.toggleOverview() }, on: { $0.overview })
        // The camera modes are exclusive with the overview map (the executable's mode 0, `0x453410`; the real screenshot of the overview lights only its own button).
        side(1, 1, "free view", 24, { $0.enterFreeView() }, on: { $0.viewMode == .free && !$0.overview })
        side(1, 2, "user view", 26, { $0.enterFollowView() }, on: { $0.viewMode == .follow && !$0.overview })
        side(1, 3, "unit view", 28, { $0.viewMode = .firstPerson }, on: { $0.viewMode == .firstPerson && !$0.overview })
        side(1, 4, "next unit", 10) { $0.session.nextUnit() }
        side(1, 5, "visible enemy", 22) { $0.jumpToVisibleEnemy() }
        side(1, 6, "magnifier", 18, { $0.toggleMagnifier() }, on: { $0.magnifier })
        side(1, 8, "next player", 12) { $0.session.confirm() }
        func action(_ i: Int, _ name: String, _ sprite: Int, _ run: @escaping @MainActor (BattleScreen) -> Void) {
            list.append(Button(name: name, rect: ([402, 432, 463][i % 3], i < 3 ? 378 : 424, 31, 38), library: "ui", sprite: sprite, action: run))
        }
        action(0, "defend", 2) { $0.session.defend() }
        action(1, "heal", 4) { $0.session.heal() }
        action(2, "weapon mode", 6) { $0.session.weaponMode() }
        action(3, "stimulant", 8) { $0.session.stimulant() }
        action(4, "rest", 10) { $0.session.rest() }
        action(5, "use", 12) { $0.session.use() }
        return list
    }

    func tell(_ text: String) {
        notice = text
        noticeUntil = CACurrentMediaTime() + 3
    }

    /// The overview map (button 20, key 1): the viewport goes black and the whole map is shown from above in a small picture, with the soldiers as red dots and the aliens as green markers.
    private func toggleOverview() { overview.toggle() }
    private(set) var overview = false
    /// Set when the battle is over (`0x47c2c0`, state 1): the picture goes black, the interface is in mode 3 and the verdict ("Mission completed" or "Mission failed") waits for a click.
    var verdict: Bool?
    var onVerdictClick: (() -> Void)?

    private func toggleMagnifier() {
        magnifier.toggle()
    }

    /// The window of a visible alien (`0x432b20`: the file `Data`, x = 230, y = 200, 180 wide; the section is the unit type's key letter and `0`, else `**`; the title is the unit's name), its text wrapped at the width less 8.
    private func showInfo(at cell: GridPoint) {
        let state = session.state
        guard let unit = state.unit(at: cell), unit.owner == .computer, unit.isAlive, !state.unseenUnits.contains(unit.id) else { return }
        openInfo(for: unit)
    }

    /// Opens the window for a unit (headless pictures use it without the visibility test).
    func openInfo(for unit: GameState.Combatant, at point: (x: Int, y: Int)? = nil) {
        if let point { pointer = point }
        magnifier = true
        let state = session.state
        guard let font = assets.font(0) else { return }
        let key = state.rules.unitTypes[unit.typeID]?.key ?? ""
        let texts = assets.dataTexts
        guard let section = texts[tag: key + "0"] ?? texts[tag: "**"] else { return }
        var lines: [String] = []
        for part in section {
            var line = ""
            for word in part.text.split(separator: " ", omittingEmptySubsequences: true) {
                let candidate = line.isEmpty ? String(word) : line + " " + word
                if Canvas.width(of: candidate, font: font) > 172, !line.isEmpty { lines.append(line); line = String(word) } else { line = candidate }
            }
            lines.append(line)
        }
        info = (unit.name, lines)
    }

    /// Centres the camera on the next alien the squad can see (or has detected), one after the other.
    private func jumpToVisibleEnemy() {
        let state = session.state
        let hidden = state.unseenUnits.subtracting(state.markedUnits)
        let seen = state.units.filter { $0.isAlive && $0.owner == .computer && $0.position != nil && !hidden.contains($0.id) }
        guard !seen.isEmpty, let cell = seen[enemyCursor % seen.count].position else { tell(assets.textModule("h")[37] ?? ""); return }
        enemyCursor += 1
        camera.target = SIMD3(Float(cell.x) * Battlefield.cellSize, session.floorHeight(at: cell), Float(cell.y) * Battlefield.cellSize)
        if viewMode != .free { viewMode = .free }
    }

    /// The mouse wheel zooms, a drag turns and tilts the view (the executable's cursor tooltips, `Txtmod_h` 20-23, name viewing direction,
    /// camera position, height and centring; the exact gestures are not read, these are the usual ones).
    /// The camera, as the executable moves it (mouse-move handler `0x41b98d`, drag routine `0x452500`; the globals `0x5106e8`... eye and focus of the unit view, `0x510708`... of the user and free views). Only the **right
    /// button** moves it, by the pointer's movement in pixels and only while nothing moves (`0x406c10`), and the mode decides:
    ///  * **free view** (mode 4): the focus moves 300 units a pixel in the direction of the drag (x by dx, depth by -dy), kept in 800...(size - 1) x 3,200 and not turned;
    ///  * **user view** (mode 2): the eye and the focus move together 80 units a pixel along the picture's own directions, the eye kept inside the same limits; with the **left button also held** the vertical movement
    ///    moves the eye's height (64 units a pixel, between 4,800 below the focus and the level's camera height, `0x452733`) and the horizontal one turns the view about the eye (3 / 4096 of a turn a pixel);
    ///  * **unit view** (mode 1): the soldier looks about: 5 / 4096 of a turn a pixel sideways and 10 units a pixel up or down at the aim.
    /// There is no wheel, no zoom and no pitch key in the executable (the mouse messages it takes are 0x201...0x206 and the keys of the battle are the arrows left and right, which step the view direction).
    static let cameraMinimum: Float = 800

    /// The mouse wheel is not in the executable; here it is the user view's eye height, a step as 20 pixels of the left-and-right drag. Unlike the drag it stops at the floor (the eye never goes under the floor of the point looked at).
    func scroll(_ amount: Float) {
        guard viewMode == .follow, !overview, !session.isAnimating else { return }
        moveEyeHeight(by: amount > 0 ? -20 : 20, aboveFloor: true)
    }
    /// How far above the floor the wheel lets the eye down to.
    static let wheelEyeClearance: Float = 800
    /// No gesture of the executable uses another button.
    func drag(dx: Float, dy: Float) {}

    private func cameraLimits() -> (x: ClosedRange<Float>, z: ClosedRange<Float>) {
        let size = Battlefield.cellSize
        return (Self.cameraMinimum...max(Self.cameraMinimum, Float(session.state.width - 1) * size), Self.cameraMinimum...max(Self.cameraMinimum, Float(session.state.height - 1) * size))
    }

    /// The user view's eye height moves by `-dy * 64` (`0x452710`): the focus stays, the eye's distance from it along the ground too.
    private func moveEyeHeight(by dy: Float, aboveFloor: Bool = false) {
        let focusY = camera.target.y
        var lowest = focusY - 4800
        if aboveFloor {
            let cell = GridPoint(Int((camera.target.x / Battlefield.cellSize).rounded()), Int((camera.target.z / Battlefield.cellSize).rounded()))
            if session.state.contains(cell) { lowest = max(lowest, session.floorHeight(at: cell) + Self.wheelEyeClearance) }
        }
        let highest = max(lowest, session.state.cameraHeight)
        let wanted = camera.eye.y - dy * 64
        let height = wanted > lowest ? min(wanted, highest) : lowest
        let ground = camera.distance * cos(camera.pitch)
        let rise = height - focusY
        camera.pitch = atan2(rise, ground)
        camera.distance = (ground * ground + rise * rise).squareRoot()
    }

    func rightDrag(x: Int, y: Int, pixelsX: Float, pixelsY: Float, turnX: Float, turnY: Float, both: Bool = false) {
        if info != nil { info = nil; return }
        guard !overview, !session.isAnimating else { return }
        let (dx, dy) = (pixelsX, pixelsY)
        let (c, s) = (cos(camera.yaw), sin(camera.yaw))
        let right = SIMD2<Float>(c, s), forward = SIMD2<Float>(-s, c)
        let limits = cameraLimits()
        switch viewMode {
        case .free:
            viewGlide = nil
            let move = (right * dx - forward * dy) * 300
            camera.target.x = min(max(camera.target.x + move.x, limits.x.lowerBound), limits.x.upperBound)
            camera.target.z = min(max(camera.target.z + move.y, limits.z.lowerBound), limits.z.upperBound)
        case .follow:
            viewGlide = nil
            if both {
                let ground = camera.distance * cos(camera.pitch)
                let eye = camera.eye
                moveEyeHeight(by: dy)
                camera.yaw -= dx * 3 / 4096 * 2 * .pi   // to the right: clockwise seen from above
                camera.target.x = eye.x - ground * sin(camera.yaw)
                camera.target.z = eye.z + ground * cos(camera.yaw)
                compassYaw = camera.yaw
            } else {
                let eye = camera.eye
                let move = UserView.panDelta(dx: dx, dy: dy, eye: eye, aim: camera.target)
                // Each axis moves only if the eye stays inside the limits (`0x452500`); an eye that already lies outside (the soldier stands near the edge, the corner view is 14 cells off) may move back toward them.
                func allowed(_ now: Float, _ step: Float, _ range: ClosedRange<Float>) -> Bool {
                    range.contains(now + step) || abs(now + step - min(max(now + step, range.lowerBound), range.upperBound)) < abs(now - min(max(now, range.lowerBound), range.upperBound))
                }
                if allowed(eye.x, move.x, limits.x) { camera.target.x += move.x }
                if allowed(eye.z, move.y, limits.z) { camera.target.z += move.y }
            }
        case .firstPerson:
            lookTurn -= dx * 5 / 4096 * 2 * .pi
            lookRaise -= dy * 10
        }
    }
    /// How far the soldier has looked about in the unit view (turned and raised the aim), for the soldier it was done for.
    private var lookTurn: Float = 0, lookRaise: Float = 0
    private var lookUnit: Int?

    // MARK: Input

    /// A click at screen coordinates: a button, or a cell of the battlefield.
    func click(x: Int, y: Int, now: Double) {
        if verdict != nil { onVerdictClick?(); return }
        // A press of either button first closes an open window and does nothing else (`0x41bc8a`, `0x41bbe7`: `0x43f130` answers 1).
        if info != nil { info = nil; return }
        if let button = buttons.first(where: { x >= $0.rect.x && x < $0.rect.x + $0.rect.width && y >= $0.rect.y && y < $0.rect.y + $0.rect.height && slotAvailable($0.name) }) {
            lit = button.name; litUntil = now + 0.15
            button.action(self)
            focusOnSelection()
            return
        }
        if magnifier, inViewport(x, y) { if let cell = cell(atX: x, y: y) { showInfo(at: cell) }; return }
        // The overview map takes the deployment's clicks too (the click picks the cell through whatever camera is set, `0x473680`): a soldier is put on a red cell, or taken back off it, from the map.
        if overview, !isDeploying { return }
        guard let cell = cell(atX: x, y: y) else { if inViewport(x, y) { session.click(cell: nil); focusOnSelection() }; return }
        // A second mode that acts on a cell (a mine, the spider, the energy field) is placed with the click itself.
        if session.state.phase == .playing, let selected = session.selected, session.state.units[selected].isHuman,
           session.state.placementTargets(for: selected).contains(cell) {
            session.click(cell: cell)
            return
        }
        // The flame thrower's second mode marks the cells it reaches (`flameTargets`) in the place of the move numbers: a press on one is the shot, with or without a unit on it.
        if session.state.phase == .playing, let selected = session.selected, session.state.units[selected].isHuman, session.state.units[selected].weaponID == GameState.flameWeapon,
           session.state.unit(centredOn: cell) == nil, session.state.flameTargets(for: selected).contains(cell) {
            if !session.click(cell: cell) { focusOnSelection() }
            return
        }
        // A press on a cell the selected soldier can walk to starts the choice of the direction he will face there; the move happens when the button is released. His own cell is one of them (the move map gives it the type 10 too,
        // `0x430afa`, and the press tests the type before it asks for a unit, `0x471668`): choosing a direction there turns him on the spot, which costs nothing (the walk has no step, `0x472d40`).
        if session.state.phase == .playing, let selected = session.selected, session.state.units[selected].isHuman,
           (session.state.unit(at: cell)?.id ?? selected) == selected && session.state.reachableCells(for: selected)[cell] != nil || session.state.units[selected].position == cell {
            facingCell = cell; facingChoice = nil; facingCancels = false
            updateFacing(x: x, y: y)
            return
        }
        // A red zero is a jump with the jet pack. *Not in the original* (its release calls `0x472f10` with no facing): the press starts the same choice of the direction to face as a walk's, and the jump is made on the release.
        if session.state.phase == .playing, let selected = session.selected, session.state.units[selected].isHuman, session.state.unit(at: cell) == nil,
           session.state.jumpTargets(for: selected).contains(cell) {
            facingCell = cell; facingChoice = nil; facingCancels = false
            updateFacing(x: x, y: y)
            return
        }
        // A shot leaves the camera where it is while the soldier has points left.
        if !session.click(cell: cell) { focusOnSelection() }
    }

    /// The mouse button went up: the move is made, facing the chosen direction. The nearest of the nine marks wins (`0x406ca0`, the release handler `0x471b2a`); when that is the X in the middle (index 8) the
    /// handler only clears the order mode (`0x471d00`) and nothing happens.
    func release(x: Int, y: Int) {
        guard let cell = facingCell else { return }
        updateFacing(x: x, y: y)
        let facing = facingChoice, cancelled = facingCancels
        facingCell = nil; facingChoice = nil; facingCancels = false
        if cancelled { focusOnSelection(); return }
        if let selected = session.selected, session.state.phase == .playing, session.state.units[selected].isHuman, session.state.jumpTargets(for: selected).contains(cell) {
            session.click(cell: cell, facing: facing)
            focusOnSelection()
            return
        }
        // The release's kind (`0x471b3f`: `[0x5162f4]` is 2 when the pointer is more than 30 pixels from the nearest mark, else 1) decides how the walk is shown (`0x46e220`): kind 1 follows the walker (`0x40ebb0`; in the unit
        // view through his own eyes, `0x40ea30`), kind 2 goes into his eyes with the wide lens (`0x46e813`).
        carryOutOrder(to: cell, facing: facing, kind2: facingDistance > 30)
        focusOnSelection()
    }

    /// The order on the release (and the headless pictures' `go=`): see `release`.
    func carryOutOrder(to cell: GridPoint, facing: Facing?, kind2: Bool) {
        let mover = session.selected
        let before = mover.flatMap { session.state.units[$0].position }
        session.ownWalkLook = (eyes: kind2 || viewMode == .firstPerson, wide: kind2)
        session.click(cell: cell, facing: facing)
        if session.isAnimating, let mover, let before, before != cell { startWalkIntro(unit: mover, at: before, kind2: kind2) }
        else if !session.isAnimating { session.ownWalkLook = (false, false) }
    }

    /// The camera's first move of the player's walk (`0x46e480`...), which the executable makes before the first step and waits for (its glide `0x40eee0` is a loop that draws the frames): kind 1 glides the aim onto the soldier,
    /// the eye staying (`0x40edb0`, the user view only); kind 2 does the same when the soldier is hidden from the eye (the ray `0x453050` to 3,200 above his cell is blocked) and the eye is more than 12,800 up, otherwise the camera is set
    /// for him with `0x4529d0 (x, y, 6, 4)` (the user view's corner at the levels 6 and 4) or, in the free view, centred on him (`0x453150`); then the walk's own camera takes over. The unit view and the overview are left as they are.
    private func startWalkIntro(unit: Int, at cell: GridPoint, kind2: Bool) {
        guard !overview else { return }
        let size = Battlefield.cellSize, floor = session.floorHeight(at: cell)
        let head = SIMD3(Float(cell.x) * size, floor + session.bodyHeight(of: unit), Float(cell.y) * size)
        func aimOnHim() {
            if let move = ViewGlide(eye: camera.eye, aim: camera.target, eyeGoal: camera.eye, aimGoal: head) { camera.fixed = nil; viewGlide = move }
        }
        switch viewMode {
        case .firstPerson: return
        case .free:
            guard kind2 else { return }
            enterFreeView(lookingAt: SIMD2(Float(cell.x), Float(cell.y)) * size, silently: true)
        case .follow:
            if !kind2 { aimOnHim(); break }
            let blocked = !session.scene.isClear(from: camera.eye, to: SIMD3(head.x, floor + 3200, head.z))
            if blocked, camera.eye.y > 12800 { aimOnHim(); break }
            let state = session.state
            let eye = UserView.eye(aim: head, floor: floor, direction: viewDirection, width: state.width, height: state.height, highest: state.cameraHeight, scene: session.scene, level: 6, heightLevel: 4)
            glideCamera(eye: eye, aim: head)
        }
        walkIntro = viewGlide != nil
        lastStageNow = nil
    }
    /// The glide before a walk's first step is playing: the pictures of the walk wait for it (`stageClockShift` keeps their clock still meanwhile).
    private var walkIntro = false
    private var stageClockShift = 0.0
    private var lastStageNow: Double?

    private func inViewport(_ x: Int, _ y: Int) -> Bool {
        let v = Self.viewport
        return x >= v.x && x < v.x + v.width && y >= v.y && y < v.y + v.height
    }

    /// The cell a screen position means, nil outside the picture: of the cells with a mark or a unit, the one drawn nearest the pointer (`CellPicker`), whatever stands in front of it.
    private func cell(atX x: Int, y: Int) -> GridPoint? {
        guard inViewport(x, y) else { return nil }
        let v = Self.viewport, view = overview ? overviewCamera : camera
        let points = session.state.pointerCells(selected: session.selected, marks: !session.isAnimating).compactMap { cell -> (cell: GridPoint, x: Int, y: Int)? in
            let world = SIMD3(Float(cell.x) * Battlefield.cellSize, session.floorHeight(at: cell), Float(cell.y) * Battlefield.cellSize)
            guard let p = view.screenPoint(of: world, width: v.width, height: v.height, sceneRadius: session.field.radius) else { return nil }
            let (px, py) = (v.x + Int(p.x.rounded()), v.y + Int(p.y.rounded()))
            return inViewport(px, py) ? (cell, px, py) : nil
        }
        return CellPicker.nearest(x: x, y: y, among: points)
    }

    /// A Cmd+key, the Mac's Ctrl: the executable's key code of it (`ControlKey`) goes through the same switch (`0x41c0fc`). Returns whether the key was used.
    func command(_ characters: String) -> Bool {
        guard let code = ControlKey.code(forCommand: characters), code == ControlKey.startUpAgain else { return false }
        if info != nil { info = nil; return true }
        switch code {
        case ControlKey.startUpAgain: session.startUpAgain(); focusOnSelection(); return true
        default: return false
        }
    }

    func key(_ characters: String) {
        if info != nil { info = nil; return }      // any key closes the window and is not used otherwise (`0x41b9a9`)
        switch characters.lowercased() {
        // The cursor keys turn the view by one of its four directions: Left is key code 8 (`0x47eea0`: virtual key 0x25) and `0x451312` calls `0x452960(-1)`, which counts the direction up; Right is code 10 and `0x452960(1)`, down (read).
        case "\u{F702}": turnView(increment: true, now: CACurrentMediaTime())
        case "\u{F703}": turnView(increment: false, now: CACurrentMediaTime())
        case "q": session.rotate(by: -1)
        case "e": session.rotate(by: 1)
        case "d": session.defend()
        case "r": session.rest()
        case "p": session.stimulant()
        case "h": session.heal()
        case "u": session.use()
        case "n": session.nextUnit()
        case "\r": session.confirm()
        case "v": showGrid.toggle()
        // The executable's own hot keys (0x451240): 1 overview map, 2 unit view, 3 free view, 4 user view, G magnifier, T next visible enemy.
        case "1": toggleOverview()
        case "2": if slotAvailable("unit view") { viewMode = .firstPerson }
        case "3": enterFreeView()
        case "4": if slotAvailable("user view") { enterFollowView() }
        case "g": if slotAvailable("magnifier") { toggleMagnifier() }
        case "t": if slotAvailable("visible enemy") { jumpToVisibleEnemy() }
        default: break
        }
        focusOnSelection()
    }

    /// True while something moves and the screen must be redrawn every frame.
    var isAnimating: Bool { session.isAnimating || session.hasTurningMarkers || session.idleRedrawn || lit != nil || hoveredSpot != nil || facingCell != nil || viewGlide != nil || compassTurn != nil || hoveredCell != nil }

    func advance(now: Double) {
        syncPhase()
        session.viewYaw = camera.yaw
        // The picture's clock stands still while the camera's glide before a walk plays (the executable's glide is a loop of its own).
        if walkIntro, viewGlide == nil { walkIntro = false }
        if walkIntro, let last = lastStageNow { stageClockShift += max(0, now - last) }
        lastStageNow = now
        session.playerView = overview ? .overview : viewMode == .firstPerson ? .unit : .other
        if !walkIntro { _ = session.advance(now: now - stageClockShift) }
        applyEventCamera()   // first, so that the camera a walk left behind is the one the glide after the order starts from
        if session.takeCameraRefresh() { refreshCamera(); applyEventCamera() }
        if let request = session.takeCameraRequest() {
            startScriptCamera(request)
            // A script's own camera move (the grate that opens at the start of a turn, a lever's door) stays where it ends: nothing in the executable gives the squad's camera back after a script (`open-questions.md`), so the
            // return after the computer's turn below does not take it away; the camera a box or a circle keeps and restores itself stays too.
            if session.state.side == .human, !request.remember, !request.restore, request.circleHeight == nil, request.dive == 0 { computerWasMoving = false }
        }
        stepScriptCamera(now: now)
        // The camera request is taken above first: a script that only moves the camera (nothing animates after it) would otherwise be put right in the same draw it was set in, and never be seen.
        let settled = !session.isAnimating && viewGlide == nil && circlePlan == nil
        // The first turn's script has played: the buttons and the panel are offered, the camera is where the placement or the script left it.
        if startSequence, settled { startSequence = false }
        // The computer's turn is over and the player's begins: the cameras the aliens' moves and shots left behind give way to the squad, so orders can be given (*assumed*: the call at the turn's start was not found). The executable
        // refreshes the camera for its mode at a selection (`0x4533d0`: overview, unit view `0x451150`, user view `0x4510a0`, otherwise `0x450f60`), the user view standing on the selected soldier (`0x4529d0(x, y, 8, 7, 0, 1)`, the `next unit` camera).
        if session.computerProgress != nil { computerWasMoving = true }
        else if computerWasMoving, settled, session.state.phase == .playing {
            computerWasMoving = false
            circlePlan = nil
            if viewMode == .follow { enterFollowView() }
        }
        if var move = viewGlide {
            let draw = Int((now * FigureStage.drawsPerSecond).rounded(.down))
            var steps = lastGlideDraw.map { min(draw - $0, 20) } ?? 1
            lastGlideDraw = draw
            var arrived = false
            while steps > 0 {
                steps -= 1
                if !move.step() { arrived = true; break }
            }
            setOrbit(eye: move.eye, target: move.aim)
            viewGlide = arrived ? nil : move
        } else { lastGlideDraw = nil }
        if lit != nil, now > litUntil { lit = nil }
        func ease(_ t: Double) -> Float { let u = Float(min(max(t, 0), 1)); return u * u * (3 - 2 * u) }
        // The compass follows once the picture has turned.
        if let turn = compassTurn {
            let t = (now - turn.start) / 0.5
            compassYaw = turn.from + (turn.to - turn.from) * ease(t)
            if t >= 1 { compassTurn = nil }
        }
    }

    // MARK: Event cameras

    /// A script's camera move (`MoveCamera`, `MovePosition`, `MoveTarget`; `0x40eee0`): the eye and the point looked at each approach their goal by `CameraGlide` a draw, or jump when the eye has more than 32,000 to go in height. The orbit
    /// camera takes the result (the distance, yaw and pitch of the eye round the target), so the player's own camera moves go on from there.
    private var computerWasMoving = false
    private var lastScriptDraw: Int?

    /// `RotatingCamera` (`0x40ff30`): glide to the eye beside the cell, 40 draws of the circle (the offset turns 100 units of 4,096 a draw), glide back to the saved camera.
    private var circlePlan: (center: SIMD3<Float>, height: Float, saved: (eye: SIMD3<Float>, target: SIMD3<Float>), frame: Int?)?

    /// The camera a box's glide started from (`0x410780` keeps it and glides back at the end).
    private var boxCameraSaved: (eye: SIMD3<Float>, target: SIMD3<Float>)?

    private func startScriptCamera(_ request: FigureStage.CameraRequest) {
        if request.restore {
            guard let saved = boxCameraSaved else { return }
            boxCameraSaved = nil
            startScriptCamera(FigureStage.CameraRequest(eye: saved.eye, target: saved.target))
            return
        }
        if request.set, let target = request.target {
            camera.fixed = nil
            viewGlide = nil
            var eye = request.eye ?? camera.eye, aim = target
            if request.dive > 0, let saved = boxCameraSaved {
                // A falling bridge's camera (`0x414d76`, `0x414d7c`): the eye sinks from the height it had, the point looked at from the height the kept camera looked at.
                eye.y = saved.eye.y - 2400 * Float(request.dive)
                aim.y = saved.target.y - 3360 * Float(request.dive)
            }
            setOrbit(eye: eye, target: aim)
            return
        }
        if request.remember { boxCameraSaved = (camera.eye, camera.target) }
        if let height = request.circleHeight, let center = request.target {
            let cell = GridPoint(Int((center.x / Battlefield.cellSize).rounded()), Int((center.z / Battlefield.cellSize).rounded()))
            let target = SIMD3(center.x, session.floorHeight(at: cell), center.z)
            circlePlan = (target, height, (camera.eye, camera.target), nil)
            startScriptCamera(FigureStage.CameraRequest(eye: target + SIMD3(0, height, 3200), target: target))
            return
        }
        let eye = camera.eye, aim = camera.target
        var eyeGoal = request.eye ?? eye
        let targetGoal = request.target ?? aim
        if let lift = request.liftEye {
            // A glow's burst (`0x4157b0`): the eye as the camera has it, at least `lift` high; the first burst's turned about the glow's cell until it is in sight (`0x453510`).
            eyeGoal.y = max(eyeGoal.y, lift)
            if request.wallTest { eyeGoal = UserView.turnedClear(eye: eyeGoal, about: targetGoal, width: session.state.width, height: session.state.height, highest: session.state.cameraHeight, scene: session.scene) }
        }
        camera.fixed = nil
        glideCamera(eye: eyeGoal, aim: targetGoal)
        lastScriptDraw = nil
    }

    private func stepScriptCamera(now: Double) {
        // The glide in has ended: the circle runs a draw at a time, then the camera goes back.
        guard viewGlide == nil, var plan = circlePlan else { return }
        let draw = Int((now * FigureStage.drawsPerSecond).rounded(.down))
        guard lastScriptDraw == nil || lastScriptDraw != draw else { return }
        lastScriptDraw = draw
        let frame = (plan.frame ?? 0) + 1
        if frame > FigureStage.cinematicFrames {
            circlePlan = nil
            startScriptCamera(FigureStage.CameraRequest(eye: plan.saved.eye, target: plan.saved.target))
            return
        }
        plan.frame = frame
        circlePlan = plan
        let angle = Float(frame) * 100 / 4096 * 2 * .pi
        setOrbit(eye: plan.center + SIMD3(sin(angle) * 3200, plan.height, cos(angle) * 3200), target: plan.center)
    }

    /// Puts the orbit camera where an eye and a target say.
    private func setOrbit(eye: SIMD3<Float>, target: SIMD3<Float>) {
        let offset = eye - target
        let length = max(simd_length(offset), 1)
        camera.target = target
        camera.distance = length
        camera.yaw = atan2(offset.x, -offset.z)
        camera.pitch = asin(min(max(offset.y / length, -1), 1))
    }

    /// The option "Enemy Move" (`Txtmod_h` 54): whether a seen alien's walk is shown through its eyes.
    var showsEnemyMoves = true { didSet { session.enemyMoves = showsEnemyMoves } }

    /// While a weapon's alert plays (`0x4104a0`) the eye circles the soldier: it starts 3200 to the north of him, 3200 above his body height, looks at his body height, and turns 100 angle
    /// units a frame (*assumed 4096 to the turn, so 40 frames are one turn*). While a seen alien walks (`0x46e41b`) the eye is on the alien at its body height, looking at where it goes
    /// 160 lower. Both replace the orbit camera until they end.
    private var flightEye: SIMD3<Float>?
    /// The point the camera looked at when the walk or flight last set it.
    private var followedAim: SIMD3<Float>?

    /// The engine's clip planes for the placed cameras: front 256 (`Eng3d.dll` `[0x414fe8]`), back `0x7fffffff` inside the viewing box of +-4,194,304 the exe sets at start (`0x402f49`, `0x402f66`). The far plane is 8 million here
    /// (a float depth buffer; nothing in the shipped maps lies beyond the box). It was 400,000 (our own number), which cut away the sky ring `L096EE00` (1.2 million out) of the city maps.
    private static let engineClip: (near: Float, far: Float) = (256, 8_000_000)

    private func applyEventCamera() {
        let state = session.state
        camera.fieldOfView = BattleView.verticalFieldOfView
        // A computer unit that is in sight walks (`0x40ebb0`): in the user view the eye stays and the camera looks at the walker each draw (not in the overview or the free view, `0x4536d0` 0 and 4; the unit view has its own step).
        let watched = (showsEnemyMoves || session.walkFocusIsOwn) && viewMode == .follow && !overview ? session.walkFocus : nil
        if let focus = session.flightFocus ?? watched {
            // The jet pack's flight (`0x411460`) and every walk (`0x40ebb0`, the player's soldier's too): the eye stays where it was, the camera looks at the walker each draw.
            if flightEye == nil { flightEye = camera.eye }
            camera.fixed = (flightEye!, focus)
            camera.clip = Self.engineClip
            followedAim = focus
            return
        }
        // The camera the walk left is the camera there is (nothing puts it back); the glide that follows the order starts from it.
        if let eye = flightEye, let aim = followedAim { setOrbit(eye: eye, target: aim); camera.fixed = nil }
        flightEye = nil; followedAim = nil
        if let slide = session.worldSlide {
            camera.fixed = (slide.eye, slide.target)
            camera.clip = Self.engineClip
        } else if let event = session.cinematic, state.units.indices.contains(event.unit), let cell = state.units[event.unit].position {
            let size = Battlefield.cellSize
            let height = session.bodyHeight(of: event.unit)
            let centre = SIMD3(Float(cell.x) * size, session.floorHeight(at: cell) + height, Float(cell.y) * size)
            // The alert and the skill-up circle at 3200 turning +100 units a frame; the heal at 6400 turning -40 (`0x40fd18`).
            let healing = event.healAmount != nil || event.poisoned
            let angle = event.progress * Float(FigureStage.cinematicFrames) * (healing ? -40 : 100) / 4096 * 2 * .pi
            let reach: Float = healing ? 6400 : 3200
            let eye = centre + SIMD3(sin(angle) * reach, 3200, cos(angle) * reach)
            camera.fixed = (eye, centre)
            camera.clip = Self.engineClip
        } else if let view = session.eventView {
            camera.fixed = (view.eye, view.target)
            camera.clip = Self.engineClip
        } else if let view = session.pointOfView, showsEnemyMoves || view.own {
            camera.fixed = (view.eye, view.target)
            camera.clip = Self.engineClip
            if view.wide { camera.fieldOfView = BattleView.walkFieldOfView }   // the wide lens of a shown alien move or of the soldier's walk of kind 2 (`0x4034e0 (4)`)
        } else if viewMode == .firstPerson, let selected = session.selected, state.units.indices.contains(selected), let cell = state.units[selected].position {
            // The unit view (`0x452e90`): the soldier's own eyes. The eye stands 800 ahead of him in the way he faces (per axis: a diagonal facing goes 800 along both), 640 above his body height, and looks 1600 further
            // on and 320 lower.
            let size = Battlefield.cellSize
            let face = state.units[selected].facing.delta
            let eye = SIMD3(Float(cell.x) * size + Float(face.x) * 800, session.floorHeight(at: cell) + session.bodyHeight(of: selected) + 640, Float(cell.y) * size + Float(face.y) * 800)
            // The soldier may have looked about with the right button (`0x452870`): the aim turns about the eye and rises or falls (it is set afresh for each soldier, `0x452e90`).
            if lookUnit != selected { lookUnit = selected; lookTurn = 0; lookRaise = 0 }
            let (c, s) = (cos(lookTurn), sin(lookTurn))
            let ahead = SIMD2(Float(face.x) * 1600, Float(face.y) * 1600)
            camera.fixed = (eye, eye + SIMD3(ahead.x * c - ahead.y * s, -320 + lookRaise, ahead.x * s + ahead.y * c))
            camera.clip = Self.engineClip
        } else if camera.fixed != nil {
            camera.fixed = nil
            camera.clip = nil
        }
    }

    // MARK: View directions

    /// The four views of the battlefield (`0x452960` steps the direction 0...3; the camera positions are in `0x452c33`...: the eye stands (level + 6) * 1600 along x and
    /// level * 1600 along z from the point looked at, on either side, (level + 3) * 1600 above the floor, looking at a point 1600 above it). Level 10 is what a screenshot gives
    /// (pitch about 35 degrees, yaw 58 degrees off the x axis).
    static func view(direction: Int) -> (yaw: Float, pitch: Float, distance: Float) {
        // The call that sets the user view (`0x4510a0`) passes 8 and 7: the eye stands (8 + 6) * 1600 along x and 8 * 1600 along y from the soldier, on either side, and (7 + 3) * 1600 above the point it looks at.
        UserView.orbit(eye: UserView.offset(direction: direction), aim: .zero)
    }

    private(set) var viewDirection = 0

    /// Sets the view direction at once (for headless pictures).
    func setViewDirection(_ direction: Int) {
        viewDirection = direction
        viewGlide = nil
        if let goal = followEye() { setOrbit(eye: goal.eye, target: goal.aim); compassYaw = camera.yaw }
        else { let view = Self.view(direction: direction); camera.yaw = view.yaw; camera.pitch = view.pitch; camera.distance = view.distance; compassYaw = view.yaw }
    }
    private var compassTurn: (from: Float, to: Float, start: Double)?
    private(set) var compassYaw: Float = 0

    /// Steps the view direction (`0x452960`, then the camera set again for its mode, `0x4533d0`): the user view turns to the next corner of the soldier (its eye found by the wall test again, `UserView`) with the `select.wav` of the camera
    /// setter, and the compass follows afterwards. The free view is only centred on the soldier again (with the same sound); the unit view and the overview map change the direction and nothing else.
    func turnView(increment: Bool, now: Double) {
        viewDirection = (viewDirection + (increment ? 1 : 3)) % 4
        guard !overview else { return }
        switch viewMode {
        case .follow:
            camera.fixed = nil
            guard let goal = followEye() else { return }
            // The eye glides to the next corner of the soldier (`0x40eee0`), which takes as many draws as the glide has; the compass follows once the picture has turned.
            let from = camera.yaw
            let yaw = UserView.orbit(eye: goal.eye, aim: goal.aim).yaw
            var difference = yaw - from.truncatingRemainder(dividingBy: 2 * .pi)
            while difference > .pi { difference -= 2 * .pi }
            while difference < -.pi { difference += 2 * .pi }
            glideCamera(eye: goal.eye, aim: goal.aim)
            compassTurn = (compassYaw, from + difference, now + Double(viewGlide?.draws ?? 0) / FigureStage.drawsPerSecond)
            playCameraSound()
        case .free: enterFreeView()
        case .firstPerson: break
        }
    }

    /// A right click without a drag (`0x41bc29`, the release of the right button -> `0x450ea0`, read): when nothing moves (`0x406c10`) and the pointer is above y = 400 (the picture and the plate's top), the half of the screen it
    /// is on turns the view: **left of x = 320 steps the direction up** (`0x452960(-1)`, the same as the cursor key Left, key code 8), **right of it down** (`0x452960(1)`, as Right, code 10), exactly 320 neither; the
    /// camera is then set again for its mode (`0x4533d0`). A press that moved the pointer (a pan) does not count.
    func rightClickTurn(x: Int, y: Int, now: Double) {
        if info != nil { info = nil; return }
        guard !session.isAnimating, y < 400, x != 320 else { return }
        turnView(increment: x < 320, now: now)
    }

    /// `select.wav`, which the camera setters of the user view (`0x4510a0`) and of the free view (`0x450f60`) play each time they run (the volume the sound option gives, centred): the turn of the view, the next soldier, an order's end,
    /// the mode buttons. The unit view (`0x451150`) and the overview map (`0x453410`) are silent, and so are the glides of the computer's moves (`0x4529d0` called directly).
    func playCameraSound() { session.onSound?("select") }

    // MARK: Effect sprites

    /// The sprite blobs of hits and kills (`BlobSystem`): a cell of the `anim` sheet each (row = the effect, column = its frame), added to the picture, sized by the camera.
    private func drawBlobs(on canvas: Canvas) {
        guard !overview, let sheet = assets.effectSheet(worldSet: session.worldSet) else { return }
        let v = Self.viewport
        // A tube's smoke (type 10) is a sprite in the engine's transparent list (`0x4040a0` -> `ENG3DFX` `0x40c940`), drawn after the solid polygons with the depth test on: a lid or door shows over it only where
        // the lid is nearer to the eye than the sprite's own depth (the centre's less a quarter of its width), so the smoke stands in front of the far part of the open grate and behind its near part (the user's observation: it covers some of the open grate).
        // The lid's picture is drawn once for each depth the sprites lie at (the back plane at that depth keeps only what is nearer), the key colour marks where nothing is.
        let blobs = session.spriteBlobs
        var lidMasks: [Int: [UInt8]] = [:]
        // The depth the engine tests the sprite at: `0x40a6cf` gives all four corners of the quad the depth of the centre less a quarter of the sprite's width (`[esi + 0xc]` = size x 160, times 0.25 at `ENG3DFX` `0x41104c`).
        func depthKey(_ blob: BlobSystem.Blob) -> Int { Int(((camera.viewDepth(of: blob.position) - blob.size / 4) / 128).rounded()) }
        if let doors = session.doorsDraw, !overview {
            for key in Set(blobs.filter { $0.type == 10 }.map(depthKey)) {
                var slice = camera
                slice.farLimit = Float(key) * 128
                lidMasks[key] = try? renderer.renderToBytes([session.field, doors], camera: slice, width: v.width, height: v.height, firstDrawn: 1, clear: MTLClearColor(red: 1, green: 0, blue: 1, alpha: 1))
            }
        }
        for blob in blobs {
            guard let placed = camera.screenPoint(of: blob.position, size: blob.size, width: v.width, height: v.height, sceneRadius: session.field.radius) else { continue }
            let behindLid: ((Int, Int) -> Bool)? = blob.type == 10 ? lidMasks[depthKey(blob)].map { bytes in
                { (x: Int, y: Int) -> Bool in
                    let (mx, my) = (x - v.x, y - v.y)
                    guard mx >= 0, my >= 0, mx < v.width, my < v.height else { return false }
                    let i = (my * v.width + mx) * 4
                    return !(bytes[i] == 255 && bytes[i + 1] == 0 && bytes[i + 2] == 255)   // not the key colour: a lid nearer than the sprite is there
                }
            } : nil
            canvas.addCell(of: sheet.rgba, sheetWidth: sheet.width, cellX: min(max(blob.frame, 0), 7) * 32, cellY: blob.row * 32, cellSize: 32,
                           centreX: v.x + Int(placed.point.x), centreY: v.y + Int(placed.point.y), pixels: Int(placed.pixels), clip: v, skipping: behindLid)
        }
    }

    // MARK: Deployment spots

    /// The deployment cell under the pointer, while the squad is being placed.
    private(set) var hoveredSpot: GridPoint?
    /// The cell under the pointer while the squad plays: its number gets the yellow arrows, an alien on it the reticle.
    private(set) var hoveredCell: GridPoint?
    /// While the button is held on a cell to walk to: that cell and the direction chosen so far (nil: the way he walks).
    private(set) var facingCell: GridPoint?
    private(set) var facingChoice: Facing?
    /// True while the nearest mark is the X in the middle: releasing there cancels the order.
    private(set) var facingCancels = false
    /// How far the pointer is from the nearest mark (the executable's `[esp+0x44]`): within 20 pixels the chosen mark of a blocked direction blinks instead of staying green.
    private var facingDistance = 0.0
    /// The button under the pointer: lit, and its tooltip is in the top bar.
    private(set) var hoveredButton: String?
    /// True while the squad is placed: the pointer is the hand over the whole screen then (screenshot of the real game).
    var isDeploying: Bool { session.state.phase == .deployment }

    func spotPosition(_ cell: GridPoint) -> (x: Int, y: Int)? {
        let v = Self.viewport
        let world = SIMD3(Float(cell.x) * Battlefield.cellSize, session.floorHeight(at: cell) + 40, Float(cell.y) * Battlefield.cellSize)
        guard let point = camera.screenPoint(of: world, width: v.width, height: v.height, sceneRadius: session.field.radius) else { return nil }
        return (v.x + Int(point.x.rounded()), v.y + Int(point.y.rounded()))
    }

    /// The mouse moved to (x, y): the cell it means gets the yellow arrows, and its mark starts to blink.
    func hover(x: Int, y: Int) {
        pointer = (x, y)
        hoveredButton = buttons.first { x >= $0.rect.x && x < $0.rect.x + $0.rect.width && y >= $0.rect.y && y < $0.rect.y + $0.rect.height && slotAvailable($0.name) }?.name
        hoveredCell = session.state.phase == .playing && !overview && facingCell == nil ? cell(atX: x, y: y) : nil
        if facingCell != nil { updateFacing(x: x, y: y) }
        // The placement field under the pointer, in the normal view and in the overview alike (the same arrows and blink).
        hoveredSpot = isDeploying ? cell(atX: x, y: y).flatMap { session.state.deploymentCells.contains($0) ? $0 : nil } : nil
    }

    /// The red spots of the cells to deploy on (`mp1.LIB` 18); the one under the pointer blinks on and off (100 ms each) inside four converging yellow arrows (`mp.LIB` 48).
    /// BGRA of the figures alone, magenta where there are none (deployment only).
    private var figureMask: [UInt8]?

    private func drawSpots(on canvas: Canvas, now: Double) {
        guard isDeploying, !overview, let (library, palette) = assets.library("mp1"), library.sprites.count > 18, let (arrowLibrary, arrowPalette) = assets.library("mp"), arrowLibrary.sprites.count > 48 else { return }
        let v = Self.viewport
        // The executable's cell overlay (`0x417f93`...): a placement field (cell type 70-73) is `mp1.LIB` sprite 18 (`0x4182c5`), drawn whoever stands on it. For the cell under the pointer the four converging yellow arrows (`mp.LIB`
        // 48, `0x418334`) are always drawn and the spot itself only while bit 0 of `[0x523068]` is clear: that counter goes up whenever more than 100 ms have passed (`0x47f1da`), so the spot is on for 100 ms and off for 100 ms.
        for spot in session.state.deploymentCells {
            guard let p = spotPosition(spot), p.x >= v.x, p.x < v.x + v.width, p.y >= v.y, p.y < v.y + v.height else { continue }
            let hovered = spot == hoveredSpot
            if !hovered || Int(now * 10) % 2 == 0 {
                let dot = library.sprites[18]
                let mask = figureMask
                canvas.draw(dot, palette: palette, x: p.x - dot.width / 2, y: p.y - dot.height / 2, skipping: mask.map { bytes in
                    { (x: Int, y: Int) -> Bool in
                        let (mx, my) = (x - v.x, y - v.y)
                        guard mx >= 0, my >= 0, mx < v.width, my < v.height else { return false }
                        let i = (my * v.width + mx) * 4
                        return !(bytes[i] == 255 && bytes[i + 1] == 0 && bytes[i + 2] == 255)   // not the key colour: a figure is there
                    }
                })
            }
            if hovered {
                let arrows = arrowLibrary.sprites[48]
                canvas.draw(arrows, palette: arrowPalette, x: p.x - arrows.width / 2, y: p.y - arrows.height / 2)
            }
        }
    }

    /// "Deploy your units" (`Txtmod_h` 123) in the middle of the picture while soldiers are left to place, "No Units To Deploy!" (133) when all are.
    private func drawDeployText(on canvas: Canvas) {
        guard isDeploying, let font = assets.font(0) else { return }
        let left = session.state.squad.contains { $0.position == nil }
        canvas.draw(text: assets.textModule("h")[left ? 123 : 133] ?? "", font: font, x: 320, y: 63, align: .center, style: .bright)
    }

    /// The overview map's camera (`0x4532a0`), also what a click in the overview is picked with.
    private var overviewCamera: OrbitCamera {
        let state = session.state
        var view = OrbitCamera()
        // The executable's overview camera (`0x4532a0`): the eye 146,000 (`0x23a50`) straight above the middle of the eye's limits ((800 + (size - 1) x 3,200) / 2 on both axes), looking down, through the battle lens of focal length 400
        // (`0x403460`: the surface's width x 10 / 13): a cell of 3,200 is 400 x 3,200 / 146,000 = 8.77 pixels, so the 224-pixel square shows 25.5 cells, the map with a margin of its surroundings. (Before, the square held exactly the map: 11.2 pixels
        // a cell, and every marker stood too far from the middle by a factor 1.28 against the real screenshot.)
        view.target = SIMD3((Float(state.width - 1) * Battlefield.cellSize + 800) / 2, 0, (Float(state.height - 1) * Battlefield.cellSize + 800) / 2)
        view.yaw = 0
        view.pitch = .pi / 2 - 0.001
        view.fieldOfView = BattleView.verticalFieldOfView
        view.distance = 146000
        return view
    }

    /// The overview picture: the whole picture window as the level seen from above, then the markers.
    private func drawOverview(on canvas: Canvas, now: Double) {
        let state = session.state, v = Self.viewport, left = v.x, top = v.y
        let view = overviewCamera
        // The whole picture window is the scene seen from there (user's screenshot of `_C_105`: the level fills the window, with its surroundings; the earlier 224-pixel square was fitted to one screenshot of the 20 x 20 map `_C_100`).
        if let bytes = try? renderer.renderToBytes(session.meshes, camera: view, width: v.width, height: v.height) { canvas.draw(bgra: bytes, width: v.width, height: v.height, x: left, y: top) }
        // The overview's icons are the 10 x 10 pictures of `map.LIB`: 0 a red dot for a soldier, 6 the green alien emblem for a detected alien (state 1), 4 the same emblem in a yellow ring for one in sight (state 0; the first mission's
        // single alien in sight is the awake one at (6, 12)).
        guard let (library, palette) = assets.library("map"), library.sprites.count > 6 else { return }
        // While the squad is placed, the red cells of the deployment are the red dots (the real screen shows three before and after the soldiers stand on them); a soldier on one draws the same dot.
        if isDeploying {
            for cell in state.deploymentCells {
                let world = SIMD3(Float(cell.x) * Battlefield.cellSize, session.floorHeight(at: cell), Float(cell.y) * Battlefield.cellSize)
                guard let p = view.screenPoint(of: world, width: v.width, height: v.height, sceneRadius: session.field.radius) else { continue }
                let sprite = library.sprites[0]
                // The cell under the pointer blinks (`0x418329`) inside the four converging arrows (`mp.LIB` 48) as in the normal view.
                let hovered = cell == hoveredSpot
                if !hovered || Int(now * 10) % 2 == 0 { canvas.draw(sprite, palette: palette, x: left + Int(p.x.rounded()) - sprite.width / 2, y: top + Int(p.y.rounded()) - sprite.height / 2) }
                if hovered, let (arrowLibrary, arrowPalette) = assets.library("mp"), arrowLibrary.sprites.count > 48 {
                    let arrows = arrowLibrary.sprites[48]
                    canvas.draw(arrows, palette: arrowPalette, x: left + Int(p.x.rounded()) - arrows.width / 2, y: top + Int(p.y.rounded()) - arrows.height / 2)
                }
            }
        }
        // The icon follows the unit's visibility state (`0x418449`, for a camera 96,000 or more up): a visible unit has its owner's icon (sprite 4 for an alien: the yellow ring), a detected one sprite 6 (the green skull), a hidden one
        // none. An alien that stands next to a marked one is hidden, so the overview shows one icon for such a pair.
        let unseen = state.unseenUnits, marked = state.markedUnits
        for unit in state.units where unit.isAlive {
            guard let cell = unit.position, unit.owner != .equipment else { continue }
            let world = SIMD3(Float(cell.x) * Battlefield.cellSize, session.floorHeight(at: cell), Float(cell.y) * Battlefield.cellSize)
            guard let p = view.screenPoint(of: world, width: v.width, height: v.height, sceneRadius: session.field.radius) else { continue }
            let x = left + Int(p.x.rounded()), y = top + Int(p.y.rounded())
            let sprite: Sprite? = unit.isHuman ? library.sprites[Self.overviewIcon(of: unit)] : (unit.owner == .computer ? (!unseen.contains(unit.id) ? library.sprites[4] : marked.contains(unit.id) ? library.sprites[6] : nil) : nil)
            if let sprite { canvas.draw(sprite, palette: palette, x: x - sprite.width / 2, y: y - sprite.height / 2) }
        }
        drawVictoryPoints(view: view, left: left, top: top, on: canvas)
    }

    /// A soldier's icon on the overview (`0x418449`, state 0: `map.LIB` 0...3 for the owner byte `+0x45` 0...3, 4 for the computer): the squad of the player at the keyboard is 0, a soldier the map placed for another player (Dr. Reich is player 1) has the next colour.
    private static func overviewIcon(of unit: GameState.Combatant) -> Int {
        if case .human(let player) = unit.owner { return min(max(player, 0), 3) }
        return 0
    }

    /// The victory points on the overview map (`0x417e70`: the cell overlay draws them only while the camera is 96,000 or more up, `cmp [esp+0x40], 0x17700` at `0x418345`; the overview's eye is 146,000 up). A cell
    /// whose action points are 80...89 (the editor's list: 80 victory point A neutral, 81...84 A of players 1...4, 85 B neutral, 86...89 B of players 1...4) gets `mp.LIB` sprite `points - 63` (`0x41835b`): the
    /// letters A and B, 17 grey, 18 red, 19 white, 20 blue, 21 yellow, then 22...26 the same for B. The user's red A is the target tile of `_C_101` (81).
    private func drawVictoryPoints(view: OrbitCamera, left: Int, top: Int, on canvas: Canvas) {
        let v = Self.viewport
        let state = session.state
        guard let (lib, palette) = assets.library("mp") else { return }
        for index in state.cellPoints.indices where (80...89).contains(Int(state.cellPoints[index])) {
            let sprite = lib.sprites.indices.contains(Int(state.cellPoints[index]) - 63) ? lib.sprites[Int(state.cellPoints[index]) - 63] : nil
            guard let sprite else { continue }
            let cell = GridPoint(index % state.width, index / state.width)
            let world = SIMD3(Float(cell.x) * Battlefield.cellSize, session.floorHeight(at: cell), Float(cell.y) * Battlefield.cellSize)
            guard let p = view.screenPoint(of: world, width: v.width, height: v.height, sceneRadius: session.field.radius) else { continue }
            canvas.draw(sprite, palette: palette, x: left + Int(p.x.rounded()) - sprite.width / 2, y: top + Int(p.y.rounded()) - sprite.height / 2)
        }
    }

    // MARK: Drawing

    func draw(on canvas: Canvas, now: Double) {
        renderer.exposure = ProcessInfo.processInfo.environment["INCUBATION_EXPOSURE"].flatMap(Float.init) ?? Self.exposure
        let savedUnlit = renderer.unlit
        // The battle's polygons are their pictures alone, as the Glide driver draws them (no light on textured or flat polygons, `ENG3DFX.DLL` `0x4028a8`...; the user's screenshot of `_C_100` from the third corner: with no shade the picture's
        // brightness percentiles (25, 50, 75, 90, 99) are 15, 22, 31, 42, 69 against the real 16, 22, 30, 40, 69; with the project's old orientation shade they were 13, 19, 28, 37, 60). `INCUBATION_SHADE` brings the old shade back for experiments.
        renderer.unlit = ProcessInfo.processInfo.environment["INCUBATION_SHADE"] == nil
        defer { renderer.exposure = SceneRenderer.defaultExposure; renderer.unlit = savedUnlit }
        syncPhase()
        let v = Self.viewport
        if let won = verdict { drawVerdict(won: won, on: canvas); return }
        if overview {
            canvas.fill(x: v.x, y: v.y, width: v.width, height: v.height, RGBA8(r: 0, g: 0, b: 0))
            drawOverview(on: canvas, now: now)
        } else if let bytes = try? renderer.renderToBytes(session.meshes, camera: camera, width: v.width, height: v.height) {
            // The placement spots are 2D pictures that go under the soldiers standing on them: where the figures cover the picture is found by drawing them alone against a key colour (magenta).
            figureMask = nil
            if isDeploying, let figures = session.figureMesh {
                figureMask = try? renderer.renderToBytes([session.field, figures], camera: camera, width: v.width, height: v.height, firstDrawn: 1, clear: MTLClearColor(red: 1, green: 0, blue: 1, alpha: 1))
            }
            canvas.draw(bgra: bytes, width: v.width, height: v.height, x: v.x, y: v.y)
        }
        if let frame = assets.image("Graphics/GUI/plate_5.bmp") {
            // The frame is drawn over the picture; its window (nearly black) is cut out by drawing the 3D view first and keeping
            // the frame's own pixels only outside the window.
            drawFrame(frame, on: canvas)
        }
        drawBlobs(on: canvas)
        drawSpots(on: canvas, now: now)
        drawCellMarkers(on: canvas)
        drawDeployText(on: canvas)
        drawExperienceNotice(on: canvas)
        drawFloatingNumbers(on: canvas)
        drawSkillNotice(on: canvas)
        drawEventWindow(on: canvas)
        drawInfoWindow(on: canvas)
        // The pointer is the last thing drawn, over the buttons and the panel too.
        defer { drawMagnifierCursor(on: canvas) }
        if inMode3 {
            drawMode3(alert: session.cinematic, on: canvas)
            return
        }
        litCells = 0
        drawButtons(on: canvas)
        drawPanel(on: canvas)
        drawCompass(on: canvas)
        drawTitleBar(on: canvas)
    }

    /// The words that float up from the cells a shot touched (`0x40bbc9`...: drawn while the fight loop runs, `[0x4fc0a0]` counting 15 down): "Missed", the damage, "0" for a hit that did nothing, "Paralyzed"; none for a kill. Each starts at the cell's
    /// point, rises 2 pixels a draw (20 a second) and, in its last 6 draws, fades from white to black (RGB565 grey of `count * 255 / 7`); the edge colour is 0x5acb. It is centred (`0x439610`'s last flag).
    private func drawFloatingNumbers(on canvas: Canvas) {
        guard !overview, let font = assets.font(0), let now = session.stageNow else { return }
        let texts = assets.textModule("h")
        for number in session.floatingNumbers {
            let draw = Int(max(0, now - number.started) * FigureStage.drawsPerSecond) + 1
            let left = FigureStage.floatingDraws - draw
            guard left > 0, let p = markerPoint(number.cell, lift: 700) else { continue }
            let text: String
            switch number.kind {
            case .missed: text = texts[10] ?? "Missed"
            case .nothing: text = "0"
            case .paralyzed: text = texts[19] ?? "Paralyzed"
            case .points(let n): text = "\(n)"
            }
            let level = left < 7 ? left * 255 / 7 : 255
            // RGB565 as the engine builds it: five bits of red, six of green, five of blue.
            let grey = UInt8(((level >> 3) & 0x1f) << 3 | ((level >> 3) & 0x1f) >> 2)
            canvas.draw(text: text, font: font, x: p.x, y: p.y - 2 * draw, align: .center, style: TextStyle(main: RGBA8(r: grey, g: UInt8(level & 0xfc | (level >> 6) & 3), b: grey), edge: RGBA8(r: 90, g: 90, b: 90)))
        }
    }

    /// "<name> received <n> experience points" (`Txtmod_h` 17 and 18 around the number, the format `%s %s %d %s` at `0x40bf32`), written in the small font at (80, 54) in white on a dark shadow (RGB565 0xffff on 0x632c,
    /// drawn from `0x40bb79`) while the shot is played (the frame renderer the attack animation runs draws it, `0x40bb79`, and the normal screen does not). Drawn 9 above the stored y (screenshot: the text's middle is about 2 below it).
    private func drawExperienceNotice(on canvas: Canvas) {
        guard !overview, let notice = session.experienceNotice, session.state.units.indices.contains(notice.unit), let font = assets.font(0) else { return }
        let texts = assets.textModule("h")
        let line = "\(session.state.units[notice.unit].name) \(texts[17] ?? "received") \(notice.points) \(texts[18] ?? "experience points")"
        canvas.draw(text: line, font: font, x: 80, y: 45, style: TextStyle(main: RGBA8(r: 255, g: 255, b: 255), edge: RGBA8(r: 99, g: 101, b: 99)))
    }

    /// The window of an opened box, as the executable draws it (`0x43e740` opens the text window with the file `Events`, x = 230, y = 200, 180 wide, and the section `E<n>`; kind 0 of `0x43ed15`, case `0x43ee2b`): a band 186 x 20 from
    /// (224, 197) keeps only the red of the picture behind it, the pane under it (from y = 216, as tall as the text less 20) only its blue (`0x43f2b0` ANDs the 16-bit pixels with 0xf800 and 0x001f), and a one pixel outline in 0xc800 runs from
    /// (224, 196) to (410, 196 + height + 1). The text (`0x43e0a0`) starts at x = 230; every line is 12 high in both fonts (`0x439440` registers `font_0` and `font_1` with line height 12) and its baseline is 12 below the one before, the first 12
    /// below y = 200; the height of the window is 12 x (the number of lines + 1) (`0x43dd1c`: the count it keeps starts after the section's own header). `{§1}` is the second font in white (0xffff on 0x632c), the rest the first in the same colours.
    private func drawEventWindow(on canvas: Canvas) {
        guard ProcessInfo.processInfo.environment["NO_EVENT_WINDOW"] == nil, !overview, let message = session.eventMessage, let lines = assets.eventMessages[message], let small = assets.font(0), let heading = assets.font(1) else { return }
        let height = 12 * (lines.count + 1)
        canvas.keep(channel: .red, x: 224, y: 197, width: 186, height: 20)
        canvas.keep(channel: .blue, x: 224, y: 216, width: 186, height: height - 20)
        canvas.outline(x: 224, y: 196, width: 186, height: height + 1, RGBA8(r: 200, g: 0, b: 0))
        for (index, line) in lines.enumerated() where !line.text.isEmpty {
            canvas.draw(text: line.text, font: line.heading ? heading : small, x: 230, y: 202 + 12 * index,
                        style: TextStyle(main: RGBA8(r: 255, g: 255, b: 255), edge: RGBA8(r: 99, g: 101, b: 99)))
        }
    }

    /// The window of the magnifier (kind 2 of `0x43ed15`, case `0x43ed47`, built by `0x43e850`): a pane 186 wide from (224, 176) as high as the text plus 20 (`0x43f2b0` with the letter `'G'`: only the green of the picture behind it), a one pixel
    /// green outline (0x0320, `0x43f4c0`) from (225, 176), 184 x (height + 19), the name at (230, 192) in the second font (white on 0x632c, `0x439610`) and the text from there on as in the box message window. The text's height is
    /// 12 x (lines + 1).
    private func drawInfoWindow(on canvas: Canvas) {
        guard !overview, let info, let small = assets.font(0), let heading = assets.font(1) else { return }
        let height = 12 * (info.lines.count + 1)
        canvas.keep(channel: .green, x: 224, y: 176, width: 186, height: height + 20)
        canvas.outline(x: 225, y: 176, width: 184, height: height + 19, RGBA8(r: 0, g: 100, b: 0))
        let style = TextStyle(main: RGBA8(r: 255, g: 255, b: 255), edge: RGBA8(r: 99, g: 101, b: 99))
        canvas.draw(text: info.title, font: heading, x: 230, y: 182, style: style)
        for (index, line) in info.lines.enumerated() where !line.isEmpty { canvas.draw(text: line, font: small, x: 230, y: 202 + 12 * index, style: style) }
    }

    /// The pointer while the magnifier is on (`0x45f030` with 10: the cursor picture 10 of `mouse.LIB`).
    private func drawMagnifierCursor(on canvas: Canvas) {
        guard magnifier, !systemCursor, let pointer, let (library, palette) = assets.library("mouse"), library.sprites.indices.contains(10) else { return }
        canvas.draw(library.sprites[10], palette: palette, x: pointer.x, y: pointer.y, anchored: true)
    }

    /// "increased skill level n" (`Txtmod_h` 3 and the number, format `%s %d` at `0x41038c`) while the camera circles the soldier (`0x410190`): centred at x = 320 (the surface's half width plus 60), y = 84 (`0x40bb30`),
    /// white on the same dark shadow (0xffff on 0x632c). The screenshot shows the normal interface (buttons and unit panel) during it.
    private func drawSkillNotice(on canvas: Canvas) {
        guard !overview, let event = session.cinematic, let font = assets.font(0) else { return }
        let texts = assets.textModule("h")
        let line: String
        if let levels = event.skillLevels { line = "\(texts[3] ?? "increased skill level") \(levels)" }
        else if let amount = event.healAmount, session.state.units.indices.contains(event.unit) {
            line = "\(session.state.units[event.unit].name): \(texts[4] ?? "increased hit points by") \(amount)"      // `%s: %s %d` at 0x4c12d0
        } else if event.poisoned { line = texts[5] ?? "Fightingpower reduced!" }
        else { return }
        canvas.draw(text: line, font: font, x: 320, y: 75, align: .center,
                    style: TextStyle(main: RGBA8(r: 255, g: 255, b: 255), edge: RGBA8(r: 99, g: 101, b: 99)))
    }

    /// The screen after the last move (`0x47c2c0`): the picture is black, the frame stays with the interface in mode 3 (the bar of cells at the bottom with one lit, no buttons or panel), and two
    /// lines in the middle: text 25 "Mission completed" or 26 "Mission failed" of the mode-0 table (`Txtmod_g`) in the small font, white on grey (RGB565 0xffff on 0x6b4d) at (320, 200; drawn 11 higher here, as for the window titles), then text
    /// 125 of the mode-3 table (`Txtmod_h`) "(Press left mouse button to continue)" in the second font, grey on dark (0x9cd3 on 0x31a6) at (320, 220). The game waits for the click.
    private func drawVerdict(won: Bool, on canvas: Canvas) {
        // The picture's place shows the plate's own window (nearly black, a faint stone texture), as in the screenshot of the real game.
        if let frame = assets.image("Graphics/GUI/plate_5.bmp") { canvas.draw(frame) } else { canvas.clear() }
        drawMode3(alert: nil, on: canvas)
        if let small = assets.font(0) {
            canvas.draw(text: assets.textModule("g")[won ? 25 : 26] ?? "", font: small, x: 320, y: 189, align: .center,
                        style: TextStyle(main: RGBA8(r: 255, g: 255, b: 255), edge: RGBA8(r: 107, g: 105, b: 107)))
        }
        if let heading = assets.font(1) {
            canvas.draw(text: assets.textModule("h")[125] ?? "", font: heading, x: 320, y: 209, align: .center,
                        style: TextStyle(main: RGBA8(r: 156, g: 154, b: 156), edge: RGBA8(r: 49, g: 53, b: 49)))
        }
    }

    private func drawFrame(_ frame: IndexedImage, on canvas: Canvas) {
        let v = Self.viewport
        for y in 0..<frame.height {
            for x in 0..<frame.width where !(x >= v.x && x < v.x + v.width && y >= v.y && y < v.y + v.height) {
                canvas.setPixel(x: x, y: y, frame.palette.colors[Int(frame.pixels[y * frame.width + x])])
            }
        }
    }

    /// The interface in mode 3 (`0x471090`) while the camera circles a soldier or the computer moves: no side buttons, no unit panel and no compass letters, and at the bottom the bar of the
    /// computer's progress (`0x47da00`: 22 cells of `vp.LIB` from x = 59 at y = 406, 1 + 21 * done / total of them lit, `progress.wav` with each change). An alert also shows its message in the
    /// picture (`Txtmod_h` 6 "Weapon runs hot!" or 7 "Out of ammo!").
    private func drawMode3(alert: FigureStage.Cinematic?, on canvas: Canvas) {
        // Only a weapon alert shows its words: the camera circling for a skill level, a heal or the acid also runs while the interface is in mode 3 (the computer's turn) and has `hot` false, which showed "Out of ammo!" for no reason.
        if let alert, let kind = alert.malfunction, let font = assets.font(1) {
            canvas.draw(text: assets.textModule("h")[13 + kind] ?? "", font: font, x: 320, y: 70, align: .center, style: .bright)   // `Txtmod_h` 14 "Technical problems with weapon", 15 "Weapon jammed", 16 "Weapon damaged"
        }
        if let alert, alert.isWeaponAlert, let font = assets.font(1) {
            canvas.draw(text: assets.textModule("h")[alert.hot ? 6 : 7] ?? "", font: font, x: 320, y: 70, align: .center, style: .bright)
        }
        let progress = session.computerProgress
        let lit = progress.map { 1 + 21 * $0.done / max($0.total, 1) } ?? 1
        if lit != litCells { litCells = lit; session.onSound?("progress") }
        if let (library, palette) = assets.library("vp"), library.sprites.count > 1 {
            let width = library.sprites[0].width
            for cell in 0..<22 {
                canvas.draw(library.sprites[cell < lit ? 0 : 1], palette: palette, x: 59 + cell * width, y: 406)
            }
        }
    }
    private var litCells = 0

    /// True while the computer moves, or a seen alien walks with "Enemy Move" on, or an alert plays: the interface is in mode 3.
    private var inMode3: Bool { session.worldSlide != nil || (session.cinematic != nil && session.cinematic?.skillLevels == nil && session.cinematic?.healAmount == nil && session.cinematic?.poisoned != true) || session.computerProgress != nil || (session.pointOfView.map { showsEnemyMoves || $0.own } ?? false) }

    private func drawButtons(on canvas: Canvas) {
        // The side slots with no function (the eighth of each column always) show the blank button, `mi.LIB` 31 (`0x451dbe`: a slot that answers -1 draws sprite 0x1f); the executable draws a slot's picture at its top-left corner.
        if let (library, palette) = assets.library("mi"), library.sprites.indices.contains(31) {
            for column in 0..<2 {
                let x = column == 0 ? 11 : 594
                for row in 0..<9 {
                    let shown = buttons.contains { $0.library == "mi" && $0.rect.x == x && $0.rect.y == 66 + 31 * row && slotAvailable($0.name) }
                    if !shown { canvas.draw(library.sprites[31], palette: palette, x: x, y: 66 + 31 * row) }
                }
            }
        }
        for button in buttons where slotAvailable(button.name) {
            guard let (library, palette) = assets.library(button.library), button.sprite + 1 < library.sprites.count else { continue }
            let sprite = library.sprites[button.sprite + (lit == button.name || hoveredButton == button.name || button.isOn?(self) == true || (button.name == "grid" && showGrid) ? 1 : 0)]
            if button.library == "mi" { canvas.draw(sprite, palette: palette, x: button.rect.x, y: button.rect.y) }
            else {
                // The hand's picture sits off-centre in its sprite: nudged so that it is in the middle of its mold. The stimulant's pill does too: the sprite's top seven rows are empty, so its visible part (rows 7...21 of 22) lies
                // 3.5 pixels below the middle (the user: the pill is not vertically centred in its mold); the other pictures are within 1.5 and stay.
                let nudge = button.name == "use" ? (-3, -1) : button.name == "stimulant" ? (0, -3) : (0, 0)
                canvas.draw(sprite, palette: palette, x: button.rect.x + (button.rect.width - sprite.width) / 2 + nudge.0, y: button.rect.y + (button.rect.height - sprite.height) / 2 + nudge.1)
            }
        }
    }

    private func drawTitleBar(on canvas: Canvas) {
        guard let font = assets.font(0) else { return }
        let note = CACurrentMediaTime() < noticeUntil ? notice : ""
        // The top bar names the button under the pointer (`Txtmod_h` 24-46); a notice or a message of the rules takes its place for a while.
        let tip = hoveredButton.flatMap { Self.tooltips[$0] }.flatMap { assets.textModule("h")[$0 == 32 && magnifier ? 33 : $0] } ?? ""
        // Both stand with their baseline at y = 22 (the tooltip `0x45187c`, `0x4720d1` at x = 60; the counter `0x41b21b`, ending at x = 560): 10 above that for `Canvas.draw(text:)`.
        canvas.draw(text: !note.isEmpty ? note : tip, font: font, x: 60, y: 12, style: .bright)
        guard !isDeploying else { return }
        // On a mission with a turn limit (`SetTurnControl`) the counter reads "turn/limit", red when fewer than 3 turns lie between them (`0x41b1bc`...`0x41b1f2`).
        let turn = session.state.turn
        let limit = session.state.turnLimit
        let last = limit.map { abs($0 - turn) < 3 } ?? false
        canvas.draw(text: limit.map { "\(turn)/\($0)" } ?? "\(turn)", font: font, x: 560, y: 12, align: .right, style: last ? TextStyle(main: RGBA8(r: 255, g: 0, b: 0), edge: RGBA8(r: 0, g: 0, b: 0)) : .bright)
    }

    /// The unit panel (bottom left; sprites of `uicons.LIB`, positions from screenshots): the name with its status after it (`Txtmod_h` 72 "- Weapon is hot" in orange, 73 "- Out of
    /// ammo!" in red; 70 "In panic" at 0 fire points and 71 "Light panic" at 1 come first, as `0x474c40` has it), the hexagonal plate with the soldier, the fire points in yellow, the hit points, the vertical gauge, and the weapon: its
    /// name and picture (`uweapons.LIB`), the ramp that fills with its heat (green to red, up to the weapon's limit), then the action points a shot costs (orange), the damage (white, with the burst
    /// symbol) and the ammunition left / carried, and the blue ring with the action points the soldier has left.
    private func drawPanel(on canvas: Canvas) {
        guard let small = assets.font(0), assets.font(1) != nil else { return }
        let state = session.state
        guard !startSequence, let selected = session.selected, state.units.indices.contains(selected) else {
            return
        }
        let unit = state.units[selected]
        let texts = assets.textModule("h")
        func centred(_ library: String, _ index: Int, _ x: Int, _ y: Int) {
            guard let (lib, palette) = assets.library(library), lib.sprites.indices.contains(index) else { return }
            let sprite = lib.sprites[index]
            canvas.draw(sprite, palette: palette, x: x - sprite.width / 2, y: y - sprite.height / 2)
        }
        // name and status
        let nameWidth = canvas.draw(text: unit.name, font: small, x: 59, y: 388, style: .bright)
        let weapon = state.rules.weapons[unit.weaponID]
        let limit = weapon.flatMap { $0.heat == 255 ? nil : $0.heat }
        let usesAmmunition = unit.ammunition != 255
        // `0x474c40`: fighting strength (the fire points, +0x19) of 0 shows `Txtmod_h` 70 "- In panic" (red), of 1 shows 71 "- Light panic" (0x9980 on 0x60e0); only otherwise the ammunition and the heat.
        if unit.firePoints == 0 {
            canvas.draw(text: texts[70] ?? "", font: small, x: 59 + nameWidth + 4, y: 388, style: .alarm)
        } else if unit.firePoints == 1 {
            canvas.draw(text: texts[71] ?? "", font: small, x: 59 + nameWidth + 4, y: 388, style: .lightPanic)
        } else if usesAmmunition, unit.ammunition == 0 {
            canvas.draw(text: texts[73] ?? "", font: small, x: 59 + nameWidth + 4, y: 388, style: .alarm)
        } else if let limit, unit.heat >= limit {
            canvas.draw(text: texts[72] ?? "", font: small, x: 59 + nameWidth + 4, y: 388, style: .orange)
        }
        // plate, soldier, fire points, hit points, gauge
        centred("uicons", 11, 88, 441)
        centred("uicons", 12, 93, 423)
        let baseFire = state.rules.unitTypes[unit.typeID]?.firePoints == 255 ? nil : max(3, unit.experienceTotal / Roster.pointsPerSkillLevel)
        canvas.drawProfileLamps(assets: assets, x: 60, y: 415, front: unit.frontArmour, rear: unit.rearArmour, firePoints: baseFire)   // the plate's top left is the block's origin (60, 415), `0x4757a4`
        canvas.draw(text: "\(unit.firePoints)", font: small, x: 113, y: 408, style: unit.firePoints <= 1 ? .alarm : .amber)   // `0x474dd0`: red (0xf800 on 0x5800) at 0 or 1, yellow otherwise
        canvas.draw(text: "\(unit.hitPoints)/\(unit.maxHitPoints)", font: small, x: 61, y: 447, style: .bright)
        canvas.drawGauge(assets: assets, x: 134, y: 405, experience: unit.experienceTotal, skillLevels: unit.skillBase / Roster.pointsPerSkillLevel, commendations: unit.commendations)
        // weapon
        canvas.draw(text: weapon?.name ?? "-", font: small, x: 197, y: 403, style: .bright)
        if let (lib, palette) = assets.library("uicons"), lib.sprites.indices.contains(7) { canvas.draw(lib.sprites[7], palette: palette, x: 206, y: 417) }
        // `0x474300`: the picture is sprite `+0x42` of the weapon's record (0 when the library has fewer), drawn with its anchor on the frame's (x + 33, y + 7); a weapon with a second mode (its toggle is another weapon)
        // gets the lamps of `uicons` 25 (the first mode, weapons below 40) or 24 at (frame x - 22, frame y + 31) (`0x474726`...`0x474784`).
        if let (lib, palette) = assets.library("uweapons"), let weapon {
            let wanted = state.rules.weaponPictures[weapon.id] ?? weapon.id
            let sprite = lib.sprites[lib.sprites.indices.contains(wanted) ? wanted : 0]
            canvas.draw(sprite, palette: palette, x: 239 - Int(sprite.anchorX), y: 424 - Int(sprite.anchorY))
        }
        if let weapon, let toggle = state.rules.weaponToggles[weapon.id], toggle != weapon.id, let (lib, palette) = assets.library("uicons"), lib.sprites.indices.contains(25) {
            canvas.draw(lib.sprites[weapon.id < 40 ? 25 : 24], palette: palette, x: 184, y: 448)
        }
        // The heat ramp (`0x474220`): 30 * heat / limit columns (at most 30) from x = 247, each one pixel wide, in RGB (255, 8 * column, 0) - red to yellow - and as high as the ramp has risen:
        // one row at first, one more every 5 columns, then every 5, 4, 3, 2 and 1 columns, to 16 rows; the bottom row is y = 439.
        if let limit, limit > 0, unit.heat > 0 {
            let columns = min(30, 30 * unit.heat / limit)
            var height = 1, countdown = 5, step = 6
            for column in 0..<columns {
                if countdown == 0 {
                    height = min(height + 1, 16)
                    step = max(step - 1, 1)
                    countdown = step
                }
                countdown -= 1
                canvas.fill(x: 247 + column, y: 440 - height, width: 1, height: height, RGBA8(r: 255, g: UInt8(min(255, column * 8)), b: 0))
            }
        }
        if let weapon {
            canvas.draw(text: "\(weapon.actionPoints)", font: small, x: 215, y: 443, style: .cost)
            canvas.draw(text: "\(weapon.damage)", font: small, x: 238, y: 443, style: .bright)
            // An ammunition pack doubles what he carries.
            let maximum = weapon.ammunition == 255 ? 255 : weapon.ammunition * (unit.equipment.contains(Loadout.Item.ammoPack) ? 2 : 1)
            canvas.draw(text: unit.ammunition == 255 ? "-" : "\(unit.ammunition)/\(maximum)", font: small, x: 262, y: 443, style: .bright)
        }
        centred("uicons", 17, 314, 446)
        canvas.draw(text: "\(unit.actionPoints)", font: small, x: 314, y: 439, align: .center, style: .bright)
        if unit.hitPoints > 0 { canvas.drawCarried(assets: assets, equipment: unit.equipment, x: 335, y: 415) }
    }

    /// The compass (the green panel at the bottom right): the four letters stand where the map's directions point in the picture (`sm.LIB` 6 N, 7 S, 8 W, 9 E; north is towards
    /// larger rows) and turn after the picture has, and every unit is a small cross at its place relative to the selected soldier, 2.5 pixels to a cell: aliens green, the
    /// squad yellow (colours as in the screenshots; the exact rule is not decoded). `compassYaw` is the picture's yaw, a world vector (x, z) is seen at
    /// right = x cos + z sin, up = z cos - x sin.
    private func drawCompass(on canvas: Canvas) {
        let centre = (x: 547.0, y: 424.0), radius = 25.0
        let sinY = Double(sin(compassYaw)), cosY = Double(cos(compassYaw))
        func place(_ dx: Double, _ dz: Double) -> (Int, Int) {
            let right = dx * cosY + dz * sinY, up = dz * cosY - dx * sinY
            return (Int((centre.x + right).rounded()), Int((centre.y - up).rounded()))
        }
        if let (library, palette) = assets.library("sm"), library.sprites.count > 9 {
            for (index, direction) in [(6, (0.0, 1.0)), (7, (0.0, -1.0)), (8, (-1.0, 0.0)), (9, (1.0, 0.0))] {
                let p = place(direction.0 * radius, direction.1 * radius)
                let sprite = library.sprites[index]
                canvas.draw(sprite, palette: palette, x: p.0 - sprite.width / 2, y: p.1 - sprite.height / 2)
            }
        }
        let state = session.state
        // The compass is relative to the selected soldier: with none selected (the deployment with nobody left to place) it shows nothing, and in the map mode (the overview) it shows no aliens (the real screenshots).
        guard let origin = session.selected.flatMap({ state.units.indices.contains($0) ? state.units[$0].position : nil }) else { return }
        let unseen = state.unseenUnits
        for unit in state.units where unit.isAlive && unit.owner != .equipment {
            guard let cell = unit.position else { continue }
            var dx = Double(cell.x - origin.x) * 2.5, dz = Double(cell.y - origin.y) * 2.5
            let length = (dx * dx + dz * dz).squareRoot()
            if length > radius - 2 { dx *= (radius - 2) / length; dz *= (radius - 2) / length }
            let p = place(dx, dz)
            if unit.isHuman {
                let color = unit.id == session.selected ? RGBA8(r: 255, g: 255, b: 255) : RGBA8(r: 255, g: 235, b: 60)
                for (ox, oy) in [(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1)] { canvas.setPixel(x: p.0 + ox, y: p.1 + oy, color) }
            } else if overview {
                continue
            } else if unit.owner == .computer, !unseen.contains(unit.id) {
                // an alien a soldier can see: a red dot
                for (ox, oy) in [(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, -1), (-1, 1), (1, 1)] { canvas.setPixel(x: p.0 + ox, y: p.1 + oy, RGBA8(r: 235, g: 30, b: 30)) }
            } else if unit.owner == .computer {
                // an alien none of them has a line of sight to: a green cross
                for (ox, oy) in [(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1)] { canvas.setPixel(x: p.0 + ox, y: p.1 + oy, RGBA8(r: 90, g: 255, b: 60)) }
            }
        }
    }

    // MARK: Cell markers

    /// Where a point on the floor of `cell` lands on the screen. The cell overlay (`0x417fd2`) projects the cell object's position (`+0x10`, `+0x14`, `+0x18`: the middle of the cell at its floor, `0x403960`) and draws every
    /// sprite at that one point, whatever it is (the hit-point digit, the reticle, the arrows): no lift. (An earlier version raised the reticle 900 and the rest 60 from a screenshot; the target reticle then hung over the alien's head.)
    private func markerPoint(_ cell: GridPoint, lift: Float = 0, dx: Float = 0, dz: Float = 0) -> (x: Int, y: Int)? {
        let v = Self.viewport
        let size = Battlefield.cellSize
        let world = SIMD3((Float(cell.x) + dx) * size, session.floorHeight(at: cell) + lift, (Float(cell.y) + dz) * size)
        guard let point = camera.screenPoint(of: world, width: v.width, height: v.height, sceneRadius: session.field.radius) else { return nil }
        return (v.x + Int(point.x.rounded()), v.y + Int(point.y.rounded()))
    }

    /// The eight places the direction choice puts its marks: the facing, and where the mark stands (a cell away from the one clicked).
    private func facingHandles(around cell: GridPoint) -> [(facing: Facing, x: Int, y: Int)] {
        Facing.allCases.compactMap { facing in
            let delta = facing.delta
            let length = (Float(delta.x * delta.x + delta.y * delta.y)).squareRoot()
            guard let p = markerPoint(cell, lift: 300, dx: Float(delta.x) / length, dz: Float(delta.y) / length) else { return nil }
            return (facing, p.x, p.y)
        }
    }

    /// The nearest of the nine marks to the pointer (`0x406ca0`: it projects each mark's point and keeps the one with the smallest straight distance to the mouse; index 8 is the X in the middle).
    private func updateFacing(x: Int, y: Int) {
        guard let cell = facingCell else { return }
        func distance(_ p: (x: Int, y: Int)) -> Double { (Double((p.x - x) * (p.x - x) + (p.y - y) * (p.y - y))).squareRoot() }
        var best: (facing: Facing?, distance: Double)?
        for handle in facingHandles(around: cell) where distance((handle.x, handle.y)) < (best?.distance ?? .infinity) {
            best = (handle.facing, distance((handle.x, handle.y)))
        }
        if let middle = markerPoint(cell, lift: 300), distance(middle) < (best?.distance ?? .infinity) {
            best = (nil, distance(middle))
        }
        facingChoice = best?.facing
        facingDistance = best?.distance ?? 0
        facingCancels = best != nil && best?.facing == nil
    }

    /// While a soldier is selected on his turn: his cell has the four green corners (`mp.LIB` 51), every cell he can walk to the number of action points he has left there
    /// (`mp1.LIB` 0-14), the one under the pointer yellow arrows (`mp.LIB` 48), an alien under it the target reticle (`mp.LIB` 43-47, a gauge of bars that fills from red to
    /// green), and a held button the eight directions to face (`dir.LIB`: grey letters N S W E, a dot between, an X in the middle; green when chosen).
    private func drawCellMarkers(on canvas: Canvas) {
        let state = session.state
        guard state.phase == .playing, state.side == .human, !overview, !session.isAnimating else { return }
        let v = Self.viewport
        func draw(_ library: String, _ index: Int, at p: (x: Int, y: Int)) {
            guard let (lib, palette) = assets.library(library), lib.sprites.indices.contains(index), p.x >= v.x, p.x < v.x + v.width, p.y >= v.y, p.y < v.y + v.height else { return }
            let sprite = lib.sprites[index]
            // The overlay puts the sprite's anchor on the point (`0x4187b1`...: x + the window's x - the sprite's `+0x1c`, y + the window's y - its `+0x20`). The anchors of `mp.LIB` are the centre except the reticles' (12, 5) and a few
            // small ones; the garbage ones of the other libraries (more than the sprite is wide) fall back to the centre.
            let sane = sprite.anchorX >= 0 && sprite.anchorX < sprite.width && sprite.anchorY >= 0 && sprite.anchorY < sprite.height
            canvas.draw(sprite, palette: palette, x: p.x - (sane ? Int(sprite.anchorX) : sprite.width / 2), y: p.y - (sane ? Int(sprite.anchorY) : sprite.height / 2))
        }
        // A soldier in defence mode carries the yellow shield (`mp.LIB` 49): the cell overlay (`0x418710`: a unit of the player to move whose state byte +0x41 is 1 gets sprite 0x31) draws it on the unit's cell for
        // every such soldier, selected or not, in place of the green corners; like the other markers it is gone while anything moves and back when it has stopped (the user's report).
        let defenders = Set(state.units.filter { $0.isHuman && $0.isAlive && $0.defending }.map(\.id))
        for id in defenders { if let position = state.units[id].position, let p = markerPoint(position) { draw("mp", 49, at: p) } }
        // The hit points at the soldier's base (`0x41867a`...: for a unit of the player to move that has action points left, the cell overlay's sprite is `mp.LIB` sprite number = the unit's hit points, 15 at most (the small digits 0-9 and
        // the pairs 10-15 of the library); on the selected soldier's cell it alternates every 100 ms (`[0x523068]` bit 0): the green corners with the number, then the green cross (52). A soldier in defence has the shield instead of
        // the main picture; his number still shows next to the corners.
        let blink = Int(CACurrentMediaTime() * 10) & 1 == 1
        // A soldier whose weapon is jammed or damaged (the status byte +0x40 not 0) carries the red slashed circle (`mp.LIB` 50) in place of the shield (`0x418710`: the shield for defence first, else this).
        for unit in state.units where unit.isHuman && unit.isAlive && unit.weaponStatus != 0 && !defenders.contains(unit.id) { if let position = unit.position, let p = markerPoint(position) { draw("mp", 50, at: p) } }
        // A paralysed soldier (state byte 5) carries the blue ring (`mp.LIB` 54, `0x41872f`) beside his other marks.
        for unit in state.units where unit.isHuman && unit.isAlive && unit.paralysed { if let position = unit.position, let p = markerPoint(position) { draw("mp", 54, at: p) } }
        for unit in state.units where unit.isHuman && unit.isAlive && unit.actionPoints > 0 && unit.id != session.selected && !defenders.contains(unit.id) {
            if let position = unit.position, let p = markerPoint(position) { draw("mp", min(max(unit.hitPoints, 0), 15), at: p) }
        }
        guard let selected = session.selected, state.units.indices.contains(selected), state.units[selected].isHuman else { return }
        let unit = state.units[selected]
        if let position = unit.position, let p = markerPoint(position) {
            let number = unit.actionPoints > 0 && blink
            if !defenders.contains(selected) { draw("mp", unit.actionPoints > 0 && !blink ? 52 : 51, at: p) }
            if number { draw("mp", min(max(unit.hitPoints, 0), 15), at: p) }
        }
        // The marks of the weapon in hand (`0x42ff30` sets the cell record's type, the overlay draws it in the place of the move number): the mine and the spider (weapons 42 and 46) mark the free cells they can be put on with the
        // swirl (type 36, `mp1` 21), the energy field (weapon 43) the units it can be raised on with the star (type 37, `mp1` 19). The flame thrower's second mode, weapon 40, marks the cells it reaches with the flame (type 35,
        // `mp1` 20; `flameTargets`: the terrain classes 0, 1, 6, 8 and the reach test `0x46a4e0`). These are not marks of the fires, mines and fields that lie on the ground: those are drawn by their own models.
        var weaponMarks: [GridPoint: Int] = [:]
        switch unit.weaponID {
        case GameState.mineWeapon, GameState.spiderWeapon: for cell in state.placementTargets(for: selected) { weaponMarks[cell] = 21 }
        case GameState.sparkWeapon: for cell in state.placementTargets(for: selected) { weaponMarks[cell] = 19 }
        case GameState.flameWeapon: for cell in state.flameTargets(for: selected) { weaponMarks[cell] = 20 }
        default: break
        }
        // The picture of the cell under the pointer blinks (`0x418329`: for the cell types 10 and 30-73 the main picture is dropped while bit 0 of the 100 ms counter `[0x523068]` is set, the arrows stay): on for 100 ms, off for 100 ms,
        // like the deployment spots.
        let mainShows = Int(CACurrentMediaTime() * 10) & 1 == 0
        func blinks(_ cell: GridPoint) -> Bool { cell == hoveredCell && facingCell == nil && !mainShows }
        for (cell, cost) in state.reachableCells(for: selected) where cell != unit.position && weaponMarks[cell] == nil && !blinks(cell) {
            let left = unit.actionPoints - cost
            if left >= 0, let p = markerPoint(cell) { draw("mp1", min(left, 14), at: p) }
        }
        for (cell, picture) in weaponMarks where !blinks(cell) { if let p = markerPoint(cell) { draw("mp1", picture, at: p) } }
        // The jet pack's jump cells are red zeros (`mp1` 17).
        for cell in state.jumpTargets(for: selected) where !blinks(cell) { if let p = markerPoint(cell) { draw("mp1", 17, at: p) } }
        if let cell = facingCell {
            for handle in facingHandles(around: cell) {
                let cardinal: Int? = switch handle.facing { case .north: 0; case .south: 1; case .west: 2; case .east: 3; default: nil }
                let chosen = facingChoice == handle.facing
                // `0x418bd9`...`0x418d92`: a blocked direction's mark shows only on the odd ticks of the 100 ms counter (`0x523068`), red (+12) when it is not chosen and green when it is and the pointer is within 20 of it;
                // a chosen mark further off stays green; a free direction's is grey, green when chosen.
                let blocked = state.facingBlocked(from: cell, toward: handle.facing)
                let lit = Int(CACurrentMediaTime() * 10) & 1 == 1
                if chosen, facingDistance > 20 || !blocked { draw("dir", (cardinal ?? 4) + 6, at: (handle.x, handle.y)) }
                else if blocked { if lit { draw("dir", (cardinal ?? 4) + (chosen ? 6 : 12), at: (handle.x, handle.y)) } }
                else { draw("dir", cardinal ?? 4, at: (handle.x, handle.y)) }
            }
            if let p = markerPoint(cell, lift: 300) { draw("dir", facingCancels ? 11 : 5, at: p) }
            return
        }
        // The target marks (`0x42ff30`, run when the soldier is selected and after every order: it writes the cell types 30...34 on the cell of **every** unit of another owner he can hit, the barrels and cases too, but no concrete block): the overlay draws the reticle (`mp.LIB` 43...47) of each, all the time and **steady**. Only the picture in `edi` (`mp1`: the move number, the weapon's mark, the red zero) is dropped on the odd
        // 100 ms ticks (`0x418329`), and only on the cell under the pointer; the reticle, the arrows and the corners are other pictures (`mp.LIB`, `[esp+0x10]`, `[esp+0x24]`) and never blink.
        var marked: Set<GridPoint> = []
        for target in state.units where target.isAlive && target.owner != state.units[selected].owner && !state.unseenUnits.contains(target.id) {
            guard let cell = target.position, let preview = state.attackPreview(attacker: selected, target: target.id), let reticle = preview.reticle, let p = markerPoint(cell) else { continue }
            draw("mp", reticle, at: p)
            marked.insert(cell)
        }
        // A mine's cell gets **no** reticle in the real game (the user's screenshots of `_C_110`, 2026-12-11: the mines lie unmarked in front of a soldier with a gun that reaches them), and it cannot be shot.
        guard let cell = hoveredCell else { return }
        // The yellow arrows (`mp.LIB` 48) of the cell under the pointer (`0x4182da`...`0x418334`): always for a cell of the types 10 (a move number) and 30-73 (the target reticles, the weapons' marks, the corners, the placement
        // fields); for any other cell only when a unit stands on it (word +7 of the record is not 0xffff) whose visibility byte (+0x4f, `0x477ae0`) is 0. So pointing at another soldier, or at the selected one, puts the arrows at
        // his base too.
        var arrows = marked.contains(cell)
        if !arrows, (state.reachableCells(for: selected)[cell] != nil || state.jumpTargets(for: selected).contains(cell) || state.placementTargets(for: selected).contains(cell)) { arrows = true }
        if !arrows, let unit = state.unit(at: cell), unit.isAlive, !state.unseenUnits.contains(unit.id) { arrows = true }
        if arrows, let p = markerPoint(cell) { draw("mp", 48, at: p) }
    }
}
