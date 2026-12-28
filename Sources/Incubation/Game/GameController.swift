import AppKit
import IncubationKit

/// The view of the game window: shows the 640 x 480 canvas scaled to fit (keeping its proportions), and passes clicks (in canvas
/// coordinates) and keys on.
final class GameView: NSView {
    var onClick: (@MainActor (Int, Int) -> Void)?
    var onRightClick: (@MainActor (Int, Int) -> Void)?
    /// The right button went up without the pointer having moved while it was down (`0x41bc29` -> `0x450ea0`: a right click turns the battle's view).
    var onRightRelease: (@MainActor (Int, Int) -> Void)?
    private var rightMoved = false
    var onKey: (@MainActor (NSEvent) -> Void)?
    var onScroll: (@MainActor (_ amount: Float, _ precise: Bool) -> Void)?
    var onDrag: (@MainActor (Float, Float) -> Void)?
    var onSwipe: (@MainActor (_ left: Bool) -> Void)?
    private var gesture = TrackpadGesture()
    /// A right-button drag: the pointer's canvas position, its movement in canvas pixels (down is positive), then the raw movement for turning (up is positive).
    var onPan: (@MainActor (Int, Int, Float, Float, Float, Float, Bool) -> Void)?
    /// Called as the mouse moves; returns whether the pointer should be a hand.
    var onMove: (@MainActor (Int, Int) -> Bool)?
    /// Called when the mouse button goes up.
    var onRelease: (@MainActor (Int, Int) -> Void)?
    /// What the pointer is now: the hand, the magnifier (`mouse.LIB` 10) or nothing.
    enum PointerMode { case hand, magnifier, blank }
    var pointerMode: (@MainActor () -> PointerMode)?
    private var shownMode = PointerMode.hand
    /// The game's own hand (`mouse.LIB`), the pointer everywhere; without it the system's arrow.
    var pointer: PointerSprites?
    private var pressed = false
    private static let blankCursor = NSCursor(image: NSImage(size: NSSize(width: 1, height: 1)), hotSpot: .zero)

    /// The pointer to show now: blank where the game draws its own, else the hand, in its second picture while a button is down (`0x45f030(1)` on the press, `0(0)` on the release).
    private var currentCursor: NSCursor {
        switch shownMode {
        case .blank, .magnifier: return Self.blankCursor
        case .hand: break
        }
        guard let pointer else { return NSCursor.arrow }
        let scale = min(bounds.width / CGFloat(Canvas.width), bounds.height / CGFloat(Canvas.height))
        return pointer.cursor(pressed ? 1 : 0, scale: scale, backing: window?.backingScaleFactor ?? 2)
    }

    @MainActor private func updateCursor(force: Bool = false) {
        let mode = pointerMode?() ?? .hand
        if mode != shownMode || force {
            shownMode = mode
            window?.invalidateCursorRects(for: self)
            currentCursor.set()
        }
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: currentCursor) }
    override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); window?.invalidateCursorRects(for: self) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil))
    }

    @MainActor override func mouseMoved(with event: NSEvent) {
        guard let (x, y) = canvasPoint(convert(event.locationInWindow, from: nil)) else { return }
        _ = onMove?(x, y)
        updateCursor()
    }
    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }

    override func awakeFromNib() { super.awakeFromNib() }

    func show(_ image: CGImage?) {
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.contentsGravity = .resizeAspect
        layer?.magnificationFilter = .linear
        layer?.contents = image
        updateCursor()
    }

    /// How large the screen's picture is on this display, in the display's own pixels.
    var pictureScale: CanvasScale {
        let size = convertToBacking(bounds.size)
        return CanvasScale.fitting(width: size.width, height: size.height)
    }

    /// The canvas position under a point of the view (nil outside the picture).
    private func canvasPoint(_ point: CGPoint) -> (Int, Int)? {
        let scale = min(bounds.width / CGFloat(Canvas.width), bounds.height / CGFloat(Canvas.height))
        let width = CGFloat(Canvas.width) * scale, height = CGFloat(Canvas.height) * scale
        let left = (bounds.width - width) / 2, top = (bounds.height - height) / 2
        let x = Int((point.x - left) / scale), y = Int((point.y - top) / scale)
        return (0..<Canvas.width).contains(x) && (0..<Canvas.height).contains(y) ? (x, y) : nil
    }

    @MainActor override func mouseDown(with event: NSEvent) {
        pressed = true; updateCursor(force: true)
        if let (x, y) = canvasPoint(convert(event.locationInWindow, from: nil)) { onClick?(x, y) }
    }

    @MainActor override func rightMouseDown(with event: NSEvent) {
        rightMoved = false
        if let (x, y) = canvasPoint(convert(event.locationInWindow, from: nil)) { onRightClick?(x, y) }
    }

    @MainActor override func mouseDragged(with event: NSEvent) {
        guard let (x, y) = canvasPoint(convert(event.locationInWindow, from: nil)) else { return }
        _ = onMove?(x, y)
    }

    @MainActor override func mouseUp(with event: NSEvent) {
        pressed = false; updateCursor(force: true)
        if let (x, y) = canvasPoint(convert(event.locationInWindow, from: nil)) { onRelease?(x, y) }
    }

    /// A trackpad's scroll is in points and goes on in canvas pixels; a wheel's is in lines and goes on as it is. A trackpad's gesture (the events with a phase) is a scroll or a sideways swipe.
    @MainActor override func scrollWheel(with event: NSEvent) {
        if event.phase != [] || event.momentumPhase != [] {
            if event.phase.contains(.mayBegin) || event.phase.contains(.began) { gesture = TrackpadGesture() }
            // With natural scrolling the delta goes the way the fingers do, without it the other way.
            let fingers = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
            switch gesture.move(x: Float(fingers), y: Float(event.scrollingDeltaY)) {
            case .none: return
            case .swipe(let left): onSwipe?(left); return
            case .scroll: break
            }
        }
        let precise = event.hasPreciseScrollingDeltas, scale = min(bounds.width / CGFloat(Canvas.width), bounds.height / CGFloat(Canvas.height))
        onScroll?(Float(precise ? event.scrollingDeltaY / max(scale, 0.01) : event.scrollingDeltaY), precise)
    }
    /// Holding the right button drags the map: the pointer's canvas position now and how far it moved, in canvas pixels (the raw point deltas go to `onDrag` when the pointer is off the picture).
    @MainActor override func rightMouseUp(with event: NSEvent) {
        if !rightMoved, let (x, y) = canvasPoint(convert(event.locationInWindow, from: nil)) { onRightRelease?(x, y) }
    }
    @MainActor override func rightMouseDragged(with event: NSEvent) {
        if event.deltaX != 0 || event.deltaY != 0 { rightMoved = true }
        let scale = min(bounds.width / CGFloat(Canvas.width), bounds.height / CGFloat(Canvas.height))
        if let (x, y) = canvasPoint(convert(event.locationInWindow, from: nil)), let onPan {
            // Both buttons (the left one held, or Option on a trackpad) is the executable's second gesture (`0x452710`).
            onPan(x, y, Float(event.deltaX / scale), Float(event.deltaY / scale), Float(event.deltaX), Float(-event.deltaY), pressed || event.modifierFlags.contains(.option))
        } else { onDrag?(Float(event.deltaX), Float(-event.deltaY)) }
    }
    @MainActor override func otherMouseDragged(with event: NSEvent) { onDrag?(Float(event.deltaX), Float(-event.deltaY)) }

    @MainActor override func keyDown(with event: NSEvent) { onKey?(event) }

    /// Cmd+key is the Mac's Ctrl: the game takes it before the menu bar does, except for the keys the game has no use for (Cmd+Q still quits).
    var onCommand: ((String) -> Bool)?
    @MainActor override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, let keys = event.charactersIgnoringModifiers, onCommand?(keys) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

/// The game: title, main menu, briefing, loading, battle and the report, in the order the original shows them.
@MainActor
final class GameFlow {
    indirect enum Phase {
        case title
        /// The opening screens: the 3dfx logo, then the Blue Byte logo, then the title. `started` is when this one appeared.
        case splash(Splash, started: Double)
        case menu
        case briefing(mission: String, page: ScreenPainter.BriefingPage)
        case control(mission: String, notice: String)
        case upgrade(UpgradeScreen, mission: String)
        /// The cut-scene of a supply place (`BackdropScene`) before its menus: it runs until its last picture or until a mouse button or a key breaks it off; the Unit Menu follows (`0x45c0c0`).
        case supplyFlight(BackdropScene, place: Int, started: Double)
        /// A menu-system window (`MenuScreen`); `back` is where it returns to.
        case screen(MenuScreen, role: ScreenRole, back: Phase)
        case loading(mission: String, step: Int)
        case battle(BattleScreen, mission: String)
        case end(won: Bool, mission: String, next: String?, report: ReportData)
        /// A cut-scene, started at `started` seconds on the media clock; `after` says where it leads.
        case sequence(SequencePlayer, started: Double, after: AfterSequence)
    }

    /// What the report window shows.
    struct ReportData {
        var report: MissionReport?
        var record = CampaignRecord()
        var points = 0
        /// Set after an instant-action game, whose report is laid out differently.
        var instant: ScreenPainter.InstantReport?
    }

    private func instantReport(turns: Int) -> ScreenPainter.InstantReport? {
        instant.map { ScreenPainter.InstantReport(playerName: $0.playerName, map: assets.data.loadMissionNames().name(of: $0.map), turns: turns) }
    }

    enum Splash { case threeDfx, blueByte }

    /// What a menu window is for, so the flow knows what its results mean.
    enum ScreenRole { case campaign, arena, levelOptions, credits, slideShow, map, recruit(mission: String), unitMenu, itemList, loadSave, briefingView, mainMap, confirmExit, commendation }

    /// Where a cut-scene leads when it ends or is skipped.
    enum AfterSequence {
        case briefing(mission: String)
        case menu
        case mainMap
        /// The closing slide show and credits, after the last cut-scene.
        case slideShow
    }

    /// Called with each new picture and when the player quits.
    var onFrame: ((CGImage?) -> Void)?
    var onQuit: (() -> Void)?
    private let data: GameData
    private let assets: GameAssets
    private let painter: ScreenPainter
    private let canvas = Canvas()
    /// How large the picture is composed (`Canvas`): the window's size with "Full resolution", else the screen's own 640 x 480.
    var pictureScale = CanvasScale() {
        didSet {
            guard canvas.setScale(pictureScale) else { return }
            backdrops = [:]   // rendered for the old size
            dirty = true
        }
    }
    /// The size a picture for this window of the screen is rendered at.
    private func pictureSize(_ window: (x: Int, y: Int, width: Int, height: Int)) -> (width: Int, height: Int) {
        canvas.pictureSize(x: window.x, y: window.y, width: window.width, height: window.height)
    }
    private var backdropWindow: (x: Int, y: Int, width: Int, height: Int) { (BriefingBackdrop.x, BriefingBackdrop.y, BriefingBackdrop.width, BriefingBackdrop.height) }
    private let sounds: GameSounds
    private let renderer: SceneRenderer
    private(set) var phase = Phase.title
    /// What the 3dfx splash of the Glide driver shows (read from `3DfxSpl.dll`), for the first screen.
    private var splash3dfx: ThreeDfxSplash?
    private var splashPlayer: SplashPlayer?
    var dirty = true
    /// The row of option buttons at the bottom edge, and where the pointer is.
    let options = OptionsBar()
    private var pointer = (x: 0, y: 0)
    private var notice = ""
    private var battleFinished = false
    /// The squad and its equipment points, carried from mission to mission.
    private var roster: Roster?
    /// The settings of the instant-action game being played (nil in a campaign).
    private var instant: InstantAction?
    /// 1 for Human City (`_C_100`), 2 for the wilderness campaign (`_C_140`). The executable's campaign switch (0x450950) also decides whether the soldier pool starts with soldiers (the second campaign's is empty). Cut-scenes: the opening and the closing fill the screen,
    /// the dialogues sit in a framed window (`plate_7.bmp`, 518 x 306 at 65, 57) in both campaigns (`CutScene.isFullScreen`).
    private var campaign = 1
    /// The place of the main map being played (a battle's number, for `finish`).
    private var currentLocation: Int?
    private var backdrops: [String: BriefingBackdrop.Picture] = [:]
    private let saves = SaveStore.standard

    /// How long the Blue Byte logo stays: the executable shows it and sleeps 1500 ms (`Sleep(0x5dc)` at `0x44bcf1`) before it puts up the title.
    static let blueByteSeconds = 1.5
    /// The CD programs the executable sets: the menus play tracks 2 to 7 one after the other (`2,3,4,5,6,7` at `0x4ca1e0`), the mission report 7, 3, 2 (`0x4cae2c`, in the mission-end code), the credits track 8 and the
    /// mission-control windows 5, 4, 2, 5 (`0x4ca7b0`, not used here).
    static let menuProgram = [2, 3, 4, 5, 6, 7]
    static let reportProgram = [7, 3, 2]

    init(data: GameData, sound: Bool = true, intro: Bool = false) throws {
        self.data = data
        assets = GameAssets(data: data)
        painter = ScreenPainter(assets: assets)
        sounds = GameSounds(data: data, enabled: sound)
        renderer = try SceneRenderer(device: try PaletteRenderer().device, colorFormat: PaletteRenderer.pixelFormat)
        if intro {
            // The Glide driver's own splash comes first (3dfx logo), then the game's Blue Byte picture.
            let dll = ["3DfxSpl.dll", "3DfxSpl2.dll", "3DfxSpl3.dll"].lazy.compactMap { try? data.data(for: $0) }.first
            splash3dfx = dll.flatMap { ThreeDfxSplash(dll: $0) }
            splashPlayer = splash3dfx?.animation.map { SplashPlayer(animation: $0) }
            phase = .splash(.threeDfx, started: CACurrentMediaTime())
        } else {
            sounds.playMusic(program: Self.menuProgram)
        }
    }

    // MARK: Scripted run (for checking the flow without hands)

    /// One step of `INCUBATION_SCRIPT` / `--game-script`: `click x,y`, `key c`, `tick n`, `scroll lines` (a wheel), `swipe left|right`, `scale n` (the picture composed n times as large, "Full resolution"), `shot file.png`, `quit`.
    func run(step: String) {
        let parts = step.split(separator: " ", maxSplits: 1).map(String.init)
        switch parts.first {
        case "cmd":
            if parts.count > 1, command(parts[1]) { dirty = true }
        case "click":
            let xy = (parts.count > 1 ? parts[1] : "0,0").split(separator: ",").compactMap { Int($0) }
            if xy.count == 2 { click(x: xy[0], y: xy[1]) }
        case "key":
            if let c = parts.dropFirst().first, case .battle(let screen, _) = phase { screen.key(c); dirty = true } else if case .title = phase { phase = .menu; dirty = true }
        case "shot":
            render(now: CACurrentMediaTime())
            if let path = parts.dropFirst().first {
                try? Snapshot.writePNG(bgra: canvas.pixels, width: canvas.pixelWidth, height: canvas.pixelHeight, to: URL(fileURLWithPath: path))
            }
        case "tick":
            for _ in 0..<(parts.dropFirst().first.flatMap(Int.init) ?? 1) { tick() }
        case "move":
            let xy = (parts.count > 1 ? parts[1] : "0,0").split(separator: ",").compactMap { Int($0) }
            if xy.count == 2 { _ = hover(x: xy[0], y: xy[1]) }
        case "scroll": if let lines = parts.dropFirst().first.flatMap(Float.init) { scroll(lines, precise: false) }
        case "swipe": if let side = parts.dropFirst().first { swipe(left: side == "left") }
        case "scale": if let factor = parts.dropFirst().first.flatMap(Double.init) { pictureScale = CanvasScale(factor) }
        case "quit": onQuit?()
        case "sequence":
            // sequence <folder> [seconds into it]: start a cut-scene, optionally jumping ahead (for pictures of later shots).
            let words = (parts.count > 1 ? parts[1] : "Seq_1").split(separator: " ").map(String.init)
            startSequence(words[0], then: .menu)
            if words.count > 1, let skip = Double(words[1]), case .sequence(let player, _, let after) = phase {
                phase = .sequence(player, started: CACurrentMediaTime() - skip, after: after)
            }
        default: break
        }
    }

    // MARK: Frames

    func tick() {
        let now = CACurrentMediaTime()
        switch phase {
        case .loading(let mission, let step):
            if step == 0 { dirty = true; phase = .loading(mission: mission, step: 1) } else if step == 1 { loadBattle(mission) }
        case .battle(let screen, let mission):
            screen.advance(now: now)
            if screen.isAnimating { dirty = true }
            if !battleFinished, case .finished(let outcome) = screen.session.state.phase, !screen.session.isAnimating {
                battleFinished = true
                sounds.stopMusic()
                let report = screen.session.state.report
                if outcome == .won, !ownSoldiers(mission) { ensureRoster(mission); roster?.finish(report) }
                else if outcome == .won { roster?.points += report.equipmentGained }
                // The battle ends on a black picture with the verdict, which waits for a click (`0x47c2c0`); then comes the report.
                screen.verdict = outcome == .won
                screen.onVerdictClick = { [weak self, weak screen] in
                    guard let self, let screen else { return }
                    self.sounds.playMusic(program: Self.reportProgram)
                    let ending = Phase.end(won: outcome == .won, mission: mission, next: screen.session.state.nextMission,
                                           report: ReportData(report: report, record: self.roster?.record ?? CampaignRecord(), points: self.roster?.points ?? 0,
                                                              instant: self.instantReport(turns: screen.session.state.turn)))
                    // A squad that earned a commendation sees the medal first (the script's `SetGameControl (11, n)`).
                    self.phase = outcome == .won && report.commendations > 0 && self.instant == nil ? .screen(CommendationScreen(assets: self.assets), role: .commendation, back: ending) : ending
                    self.dirty = true
                }
                dirty = true
            }
        case .splash(let kind, let started):
            dirty = true
            let length = kind == .threeDfx ? (splash3dfx?.duration ?? 3) : Self.blueByteSeconds
            if now - started >= length {
                if kind == .threeDfx { phase = .splash(.blueByte, started: now); sounds.playMusic(program: Self.menuProgram) }     // the music starts with the Blue Byte picture (the user's observation of the real game) and runs on into the title
                else { phase = .title }
            }
        case .briefing(let mission, let page):
            // The text is typed: a word more each draw, the beep of `textbeep.wav` for the new ones (a Play on a buffer that is still sounding does nothing, so it runs on in 0.116 s pieces).
            let total = painter.briefingWordCount(mission: mission, page: page), shown = min(briefingWords(now: now), total)
            if shown < total || briefingWordsHeard < total { dirty = true }
            if shown > briefingWordsHeard {
                briefingWordsHeard = shown
                if now >= briefingBeepUntil { sounds.play("textbeep"); briefingBeepUntil = now + 0.1156 }
            }
        case .upgrade: dirty = true
        case .supplyFlight(let scene, let place, let started):
            dirty = true
            if flightFrame(scene, started: started, now: now).finished, now - started >= Double(scene.frameCount) / FigureStage.drawsPerSecond { endSupplyFlight(place: place) }
        case .screen:
            dirty = true
        case .sequence(let player, let started, let after):
            if let until = sequenceHoldUntil {
                if now >= until { sequenceHoldUntil = nil; finishSequence(after) }   // the picture stays as it was: `Sleep(1000)` repaints nothing
            } else if now - started >= player.duration { nextSequencePart(after) } else { dirty = true }
        default: break
        }
        guard dirty else { return }
        dirty = false
        render(now: now)
        onFrame?(canvas.cgImage())
    }

    private func render(now: Double) {
        renderPhase(now: now)
        // The options bar shows over every window while the pointer is at the bottom edge.
        switch phase {
        case .splash, .sequence, .loading: break
        default: options.draw(on: canvas, assets: assets, pointer: pointer, inBattle: { if case .battle = phase { true } else { false } }())
        }
    }

    /// Applies the options: the volumes, "Enemy Move" and the difficulty of the battle in progress.
    private func applyOptions() {
        sounds.setLevels(music: options.music, effects: options.effects, speech: options.speech)
        sounds.speaker = options.speaker
        if case .battle(let screen, _) = phase {
            screen.showsEnemyMoves = options.enemyMove
            screen.session.setDifficulty(options.difficulty)
        }
        dirty = true
    }

    private func renderPhase(now: Double) {
        switch phase {
        case .splash(let kind, let started):
            canvas.clear()
            if kind == .blueByte {
                if let image = assets.image("Graphics/Bluebyte.bmp") { canvas.draw(image) }
            } else if let player = splashPlayer {
                // the Glide driver's own animation, drawn the way its DLL draws it
                if let bytes = player.picture(at: now - started) { canvas.draw(bgra: bytes, width: SplashAnimation.width, height: SplashAnimation.height, x: 0, y: 0) }
            } else if let logo = splash3dfx?.logo {
                // the logo, doubled, in the middle (when the animation cannot be read)
                var bytes = [UInt8](repeating: 0, count: logo.width * 2 * logo.height * 2 * 4)
                for y in 0..<(logo.height * 2) { for x in 0..<(logo.width * 2) {
                    let source = ((y / 2) * logo.width + x / 2) * 4, target = (y * logo.width * 2 + x) * 4
                    bytes[target] = logo.rgba[source + 2]; bytes[target + 1] = logo.rgba[source + 1]; bytes[target + 2] = logo.rgba[source]; bytes[target + 3] = 255
                } }
                canvas.draw(bgra: bytes, width: logo.width * 2, height: logo.height * 2, x: (Canvas.width - logo.width * 2) / 2, y: (Canvas.height - logo.height * 2) / 2)
            }
        case .title:
            painter.title(on: canvas)
        case .menu:
            painter.mainMenu(on: canvas)
            if let font = assets.font(0), !notice.isEmpty { canvas.draw(text: notice, font: font, x: 320, y: 420, align: .center, style: .amber) }
        case .briefing(let mission, let page):
            if backdrops[mission] == nil { backdrops[mission] = BriefingBackdrop.make(mission: mission, data: data, renderer: renderer, size: pictureSize(backdropWindow)) ?? .missing }
            painter.briefing(on: canvas, mission: mission, page: page, backdrop: backdrops[mission].flatMap { $0.bytes.isEmpty ? nil : $0 }, words: briefingWords(now: now))
        case .control(let mission, let note):
            let map = try? data.loadLevelMap("Missions/\(mission).lev")
            painter.missionControl(on: canvas, mission: mission, player: instant?.playerName ?? assets.textModule("h")[60] ?? "Bratt", placeFields: map?.deploymentCells.count ?? 0,
                                   squad: min(roster?.count ?? 0, map?.deploymentCells.count ?? 0), equipmentPoints: roster?.points ?? Roster.startingPoints)
            if let font = assets.font(0), !note.isEmpty { canvas.draw(text: note, font: font, x: 320, y: 340, align: .center, style: .amber) }
        case .upgrade(let screen, _): screen.draw(on: canvas, now: now, painter: painter)
        case .supplyFlight(let scene, _, let started):
            if let image = assets.image("Graphics/GUI/plate_7.bmp") { canvas.draw(image) } else { canvas.clear() }   // `0x417510` loads plate_7 (0x417580) and draws it on both buffers before the flight
            flightFrame(scene, started: started, now: now).picture?.draw(on: canvas)
        case .screen(let screen, _, _): screen.draw(on: canvas, now: now)
        case .loading: break   // no screen of its own (the user's report: a screen flashed between the briefing and the deployment that is not there in the original): the picture before stays up while the mission loads
        case .battle(let screen, _): screen.draw(on: canvas, now: now)
        case .end(let won, _, _, let data): painter.missionEnd(on: canvas, won: won, report: data.report, record: data.record, points: data.points, instant: data.instant)
        case .sequence(let player, let started, _):
            if !CutScene.isFullScreen(folder: player.scene.name) {
                if let image = assets.image("Graphics/GUI/plate_7.bmp") { canvas.draw(image) }
                let size = canvas.pictureSize(x: 65, y: 57, width: 518, height: 306)
                if let bytes = player.render(at: now - started, width: size.width, height: size.height) { canvas.draw(bgra: bytes, width: size.width, height: size.height, x: 65, y: 57, as: (518, 306)) }
            } else if let bytes = player.render(at: now - started, width: canvas.pixelWidth, height: canvas.pixelHeight) {
                canvas.draw(bgra: bytes, width: canvas.pixelWidth, height: canvas.pixelHeight, x: 0, y: 0, as: (Canvas.width, Canvas.height))
            }
        }
    }

    /// Plays a cut-scene from `Video/<name>`, or carries straight on when it cannot be loaded.
    func startSequence(_ name: String, then after: AfterSequence) { startSequence([name], then: after) }

    /// The parts of a sequence still to play after the one on the screen (`CutScene.folders(forSequence:)`): when a part ends the player loads the next, and the sequence is over when there is none.
    private var sequenceQueue: [String] = []
    /// The lens the sequence player holds after the last part (one player, one lens, for the whole sequence).
    private var sequenceLens: Float?

    /// Plays the folders one after the other (the first that loads starts at once); a click skips the rest as well.
    func startSequence(_ names: [String], then after: AfterSequence) {
        sequenceLens = nil
        sequenceHoldUntil = nil
        playSequenceParts(names, then: after)
    }

    private func playSequenceParts(_ names: [String], then after: AfterSequence) {
        var rest = names
        while !rest.isEmpty {
            let name = rest.removeFirst()
            guard let scene = try? data.loadCutScene(name, lensBefore: sequenceLens) else { continue }
            sequenceLens = scene.lensAfter
            sequenceQueue = rest
            sounds.playSequence(name)
            phase = .sequence(SequencePlayer(scene: scene, renderer: renderer), started: CACurrentMediaTime(), after: after)
            dirty = true
            return
        }
        sequenceQueue = []
        finishSequence(after)
    }

    private func nextSequencePart(_ after: AfterSequence) {
        if sequenceQueue.isEmpty { endSequence(after) } else { playSequenceParts(sequenceQueue, then: after) }
    }

    /// The moment the sequence is over, **the same for the last part's end and for any click, key or right click** (the player's last frame posts a left click to the window): all parts are dropped, the music stops (`0x465c00`), the last picture stays for one second (`Sleep(1000)`, `0x4571d1`), then `after`.
    private var sequenceHoldUntil: Double?
    private func endSequence(_ after: AfterSequence) {
        sequenceQueue = []
        sounds.stopAll()
        sequenceHoldUntil = CACurrentMediaTime() + 1
    }

    private func finishSequence(_ after: AfterSequence) {
        switch after {
        case .briefing(let mission): startBriefing(mission)
        case .menu: sounds.playMusic(program: Self.menuProgram); phase = .menu
        case .slideShow: sounds.playSlideShow(); phase = .screen(SlideShowScreen(assets: assets), role: .slideShow, back: .menu)
        case .mainMap: openMainMap()
        }
        dirty = true
    }

    /// A battle read from a save, put back once the mission's files are loaded (`loadBattle`).
    private var savedBattle: GameState.Snapshot?

    /// The window the upgrade menu asked for (the recruit window, the item list).
    /// The tech levels the upgrade windows offer: the last upgrade place's range in a campaign (`[0x510c5c]`, `[0x510c5d]`), 0 up to the level option in an instant-action game.
    private func currentTech(_ roster: Roster?) -> ClosedRange<Int> {
        if let instant { return 0...instant.techLevel }
        return roster?.techRange ?? 0...0
    }

    private func answerUpgradeRequest(of screen: UpgradeScreen, mission: String) {
        switch screen.takeRequest() {
        case .recruit: roster = screen.roster; openRecruit(mission)
        case .unitMenu:
            roster = screen.roster
            if let rules = try? data.loadRules() {
                phase = .screen(UnitMenuScreen(assets: assets, rules: rules, roster: roster ?? Roster(squad: []), selected: screen.slot, backdrop: itemBackdrop(), canRecruit: recruitShown(roster ?? Roster(squad: []), mission: mission), canSell: instant != nil, gridPositions: gridPositions(mission)), role: .unitMenu, back: .upgrade(screen, mission: mission))
            }
        case .itemList(let weapons):
            roster = screen.roster
            if let rules = try? data.loadRules() {
                phase = .screen(ItemListScreen(assets: assets, rules: rules, roster: roster ?? Roster(squad: []), tech: currentTech(roster), weapons: weapons, slot: screen.slot, backdrop: itemBackdrop()), role: .itemList, back: .upgrade(screen, mission: mission))
            }
        case nil: break
        }
    }

    private func loadBattle(_ mission: String) {
        do {
            // The roster follows the campaign; a map with fewer grid positions takes the first soldiers. Outside a campaign a map that places its own soldiers takes none.
            let map = try data.loadLevelMap("Missions/\(mission).lev")
            let places = map.deploymentCells.count
            let ownSoldiers = ownSoldiers(mission)
            let kept = ownSoldiers ? nil : roster
            let screen = try BattleScreen(mapPath: "Missions/\(mission).lev", assets: assets, renderer: renderer,
                                          squad: ownSoldiers ? nil : kept.map { Array($0.types.prefix(places)) }, loadouts: kept.map { Array($0.loadouts.prefix(places)) },
                                          names: kept.map { Array($0.names.prefix(places)) }, skills: kept.map { Array($0.skills.prefix(places)) },
                                          skillPoints: kept.map { Array($0.skillPoints.prefix(places)) })
            screen.showsEnemyMoves = options.enemyMove
            screen.session.setDifficulty(options.difficulty)
            if let kept { screen.session.setExperience((0..<min(places, kept.count)).map { kept.experience(of: $0) }); screen.session.setCommendations((0..<min(places, kept.count)).map { kept.commendations(of: $0) }) }
            _ = savedBattle.map { screen.session.restore($0) }   // a saved battle that is loaded again replaces the fresh state
            savedBattle = nil
            screen.onSave = { [weak self, weak screen] in
                guard let self, let screen else { return }
                self.openLoadSave(.save, back: self.phase, mission: mission, screen: screen)
            }
            screen.onLoad = { [weak self] in
                guard let self else { return }
                self.openLoadSave(.load, back: self.phase, mission: mission, screen: nil)
            }
            screen.onBriefing = { [weak self] in
                guard let self else { return }
                self.phase = .screen(BriefingViewScreen(assets: self.assets, mission: mission), role: .briefingView, back: self.phase)
            }
            screen.session.onSound = { [weak self] name in self?.sounds.play(name) }
            screen.session.onSpeech = { [weak self] file in self?.sounds.playSpeech(file) }
            screen.onGiveUp = { [weak self, weak screen] in
                guard let self else { return }
                self.battleFinished = true
                self.sounds.stopMusic()
                self.phase = .end(won: false, mission: mission, next: nil, report: ReportData(report: screen?.session.state.report, record: self.roster?.record ?? CampaignRecord(), points: self.roster?.points ?? 0,
                                                                                               instant: self.instantReport(turns: screen?.session.state.turn ?? 1)))
                self.dirty = true
            }
            battleFinished = false
            // With nobody in the pool there is nothing to place and the battle begins at once (`0x41a067`: turn 1), with the soldiers the map has: the start of the second campaign.
            if instant == nil, kept?.count == 0, screen.session.state.phase == .deployment { screen.session.confirm() }
            phase = .battle(screen, mission: mission)
            let program = (try? data.loadMissionScript(forMap: "Missions/\(mission).lev"))?.musicProgram ?? []
            sounds.playMusic(program: program.isEmpty ? [4] : program)
        } catch {
            notice = "could not load \(mission): \(error)"
            phase = .menu
        }
        dirty = true
    }


    // MARK: Input

    /// The button of a GUI script screen under (x, y), by its id.
    private func buttonID(screen name: String, script: String, x: Int, y: Int, skipping: Set<Int> = []) -> Int? {
        for element in assets.script(script)[name] {
            guard case .button(let id, _, _, _, let bx, let by, let width) = element, !skipping.contains(id) else { continue }
            let size = ScreenPainter.buttonSize(width: width)
            if x >= bx, x < bx + size.width, y >= by, y < by + size.height { return id }
        }
        return nil
    }

    /// The right button on the options bar steps a setting back (`0x460549`).
    func rightClick(x: Int, y: Int) {
        if case .sequence(_, _, let after) = phase { if sequenceHoldUntil == nil { endSequence(after) }; return }
        guard let button = OptionsBar.button(atX: x, y: y) else { return }
        switch phase {
        case .splash, .sequence, .loading: return
        default:
            options.click(button, reverse: true, inBattle: { if case .battle = phase { true } else { false } }())
            applyOptions()
            sounds.playInterface("click_2", pointerX: x, pan: button == 0 ? options.speaker * 1000 : nil)
            dirty = true
        }
    }

    /// The right button released without a drag: in the battle it turns the view (`BattleScreen.rightClickTurn`).
    func rightRelease(x: Int, y: Int) {
        guard case .battle(let screen, _) = phase, OptionsBar.button(atX: x, y: y) == nil else { return }
        screen.rightClickTurn(x: x, y: y, now: CACurrentMediaTime())
        dirty = true
    }

    func click(x: Int, y: Int) {
        let now = CACurrentMediaTime()
        dirty = true
        // A click on the options bar (shown while the pointer is at the bottom edge) steps that setting and goes no further.
        if let button = OptionsBar.button(atX: x, y: y) {
            switch phase {
            case .splash, .sequence, .loading: break
            default:
                options.click(button, inBattle: { if case .battle = phase { true } else { false } }())
                applyOptions()
                sounds.playInterface("click_2", pointerX: x, pan: button == 0 ? options.speaker * 1000 : nil)
                return
            }
        }
        // A click on a control answers with the executable's click sound (PlayGUIClickSound(1) = `click_2.wav`); the tick of `click_1.wav` came when the pointer reached it.
        if case .screen(let screen, _, _) = phase {
            screen.pointerHeld = true
            if let sound = screen.clickSound(atX: x, y: y) { sounds.playInterface(sound, pointerX: x) }
        } else if clickHitsControl(x: x, y: y) { sounds.playInterface("click_2", pointerX: x) }
        ScreenPainter.hoveredButton = nil
        switch phase {
        case .splash: break   // the logos are not interrupted (the executable sleeps through them)
        case .title:
            sounds.playInterface("click_1", pointerX: x); phase = .menu
        case .menu:
            guard let id = buttonID(screen: "MainMenu", script: "a", x: x, y: y) else { return }
            notice = ""
            switch id {
            case 0: phase = .screen(CampaignScreen(assets: assets), role: .campaign, back: .menu)
            case 2: phase = .screen(ArenaScreen(assets: assets), role: .arena, back: .menu)
            case 3: openLoadSave(.load, back: .menu, mission: nil, screen: nil)
            case 5: onQuit?()
            case 1: notice = "Network games are not available in this version."
            default: notice = "Play by mail is not available in this version."
            }
        case .briefing(let mission, let page):
            // Buttons 2 and 3 share a place: 2 ("Tips") shows on the mission page, 3 ("Briefing") on the tips page, as `ScreenPainter.briefing` draws them.
            guard let id = buttonID(screen: "Briefing", script: "b", x: x, y: y, skipping: page == .tips ? [2] : [3]) else { return }
            switch id {
            case 0:
                if instant == nil, roster?.campaign ?? 0 > 0 { openMainMap() } else { sounds.stopAll(); sounds.playMusic(program: Self.menuProgram); phase = .menu }
            case 1:
                // A campaign battle goes from its briefing straight to the loading screen: the squad is kept on the main map (the Upgrade places), there is no "Prepare for battle" screen between (the user's correction).
                // The mission-control screen stays for instant-action and arena games, which have no main map to build the squad on.
                if instant == nil, roster?.campaign ?? 0 > 0 {
                    ensureRoster(mission)
                    if !hasSoldiers(mission) { openMainMap(); return }
                    sounds.stopAll(); phase = .loading(mission: mission, step: 0)
                } else { phase = .control(mission: mission, notice: "") }
            case 2: enterBriefing(mission, page: .tips)
            default: enterBriefing(mission, page: .full)
            }
        case .control(let mission, _):
            // The overview-map text (`GUI_SetTextOnly`, 510, 50, 90 x 30) and the "Briefing:" line open their windows.
            if x >= 510, x < 600, y >= 50, y < 80 {
                phase = .screen(MapScreen(assets: assets, mission: mission, renderer: renderer), role: .map, back: phase); return
            }
            if x >= 100, x < 300, y >= 115, y < 135 { startBriefing(mission); return }
            guard let id = buttonID(screen: "MainMenu", script: "b", x: x, y: y) else { return }
            switch id {
            case 2:
                ensureRoster(mission)
                if !hasSoldiers(mission) { phase = .control(mission: mission, notice: assets.textModule("h")[133] ?? ""); return }
                sounds.stopAll(); phase = .loading(mission: mission, step: 0)
            case 0: openUpgrade(mission)
            case 3: openLoadSave(.save, back: phase, mission: mission, screen: nil)
            case 4: sounds.stopAll(); sounds.playMusic(program: Self.menuProgram); phase = .menu
            default: break
            }
        case .upgrade(let screen, let mission):
            if screen.click(x: x, y: y) {
                roster = screen.roster
                if mission.isEmpty { backdrops["upgrade_\(upgradePlace)"] = nil; openMainMap() } else { phase = .control(mission: mission, notice: "") }
            }
            answerUpgradeRequest(of: screen, mission: mission)
        case .screen(let screen, let role, let back):
            handle(screen.click(x: x, y: y), screen: screen, role: role, back: back)
        case .battle(let screen, _):
            screen.click(x: x, y: y, now: now)
        case .end(let won, let mission, let next, let data):
            guard let id = buttonID(screen: "MainMenu", script: "c", x: x, y: y, skipping: ScreenPainter.hiddenReportButtons(won: won, instant: data.instant != nil)) else { return }
            switch id {
            case 3: openLoadSave(.load, back: phase, mission: nil, screen: nil)
            case 0: sounds.playMusic(program: Self.menuProgram); phase = .menu
            default:
                if won, instant == nil, roster?.campaign ?? 0 > 0 {
                    // The campaign map decides what comes next: the battle's place is done and the step moves on (CreateLocationMap), or the campaign is over.
                    let finished = currentLocation.map { roster?.completeBattle(at: $0, nextMission: { [data = assets.data] in (try? data.loadMissionScript(forMap: "Missions/\($0).lev"))?.nextMission }) ?? false } ?? false
                    currentLocation = nil
                    if finished { startSequence("Extro", then: .slideShow) } else { openMainMap() }
                } else if won, let next { startBriefing(next) } else if won { phase = .menu; sounds.playMusic(program: Self.menuProgram) } else { startBriefing(mission) }
            }
        case .loading: break
        case .supplyFlight(_, let place, _): endSupplyFlight(place: place)   // a mouse button breaks the cut-scene off: its picture stays
        case .sequence(_, _, let after): if sequenceHoldUntil == nil { endSequence(after) }
        }
    }

    // MARK: Windows

    /// Whether the mission is fought with the map's own soldiers and not with a squad. The one rule for deploying the squad and for taking the results into it.
    ///
    /// In a campaign (both of them) the pool deploys and takes the results, whatever the map holds: its soldier records of 0 hit points are free records in the executable (`GameState.init`).
    private func ownSoldiers(_ mission: String) -> Bool {
        if instant == nil, roster != nil { return false }
        guard let rules = try? data.loadRules(), let map = try? data.loadLevelMap("Missions/\(mission).lev") else { return false }
        return GameState.defaultSquad(for: map, rules: rules).isEmpty
    }

    /// Whether anybody is there to fight the mission (`Roster.canStart`).
    private func hasSoldiers(_ mission: String) -> Bool {
        if (roster?.count ?? 0) > 0 || ownSoldiers(mission) { return true }
        guard instant == nil, let roster, let map = try? data.loadLevelMap("Missions/\(mission).lev") else { return false }
        return roster.canStart(map)
    }

    /// The squad of a campaign starts as the executable's pool does: Bratt, West and Maxon (their names are `Txtmod_h` 60-62).
    private func ensureRoster(_ mission: String) {
        guard roster == nil, let rules = try? data.loadRules(), let map = try? data.loadLevelMap("Missions/\(mission).lev") else { return }
        let texts = assets.textModule("h")
        roster = Roster.campaignStart(rules: rules, names: [texts[60] ?? "Bratt", texts[61] ?? "West", texts[62] ?? "Maxon"], places: map.deploymentCells.count)
    }

    private func openMainMap() {
        guard let roster, roster.campaign > 0 else { phase = .menu; return }
        do {
            let screen = try MainMapScreen(assets: assets, renderer: renderer, campaign: roster.campaign, step: roster.step, done: roster.done, current: lastLocation)
            phase = .screen(screen, role: .mainMap, back: .menu)
            sounds.playMusic(program: [5, 3, 4, 2])   // the map's script: CDTrackProgram ("5.3.4.2")
        } catch {
            notice = "could not open the map: \(error)"
            phase = .menu
        }
        dirty = true
    }

    /// Goes to a place of the main map: a battle starts its briefing, a dialogue plays its cut-scene, an upgrade place opens the squad's equipment.
    /// The place the squad entered last (its marker on the main map keeps the full ring until another place is clicked).
    private var lastLocation: Int?

    private func enter(location: Int, from map: Phase) {
        lastLocation = location
        switch CampaignTable.standard.kind(of: location) {
        case .battle(let mission):
            currentLocation = location
            sounds.stopAll()
            startBriefing(mission)
        case .dialogue(let sequence):
            let folders = CutScene.folders(forSequence: sequence)
            // The place stays on the map: `LocationHandling` only plays the sequence (`0x456fc0`) and marks nothing done, so it can be watched again; the next step of the campaign replaces the places.
            sounds.stopAll()
            startSequence(folders, then: .mainMap)
        case .upgrade(let place):
            upgradePlace = place
            roster?.visitUpgradePlace(number: place)
            guard roster != nil else { return }
            backdrops["upgrade_\(place)"] = nil   // every visit plays the flight again (the picture stays only while the squad is at the place)
            if let scene = BackdropScene(mission: "upgrade_\(place)", data: data, renderer: renderer) {
                flightPicture = nil
                phase = .supplyFlight(scene, place: place, started: CACurrentMediaTime())
            } else { openUnitMenu() }
        case .unused: break
        }
    }

    /// The picture of the supply flight that is on the screen (what stays behind the menus when it ends or is broken off).
    private var flightPicture: BriefingBackdrop.Picture?
    private var flightDraw = -1

    /// The flight's picture for the draw that `now` falls in (20 draws a second, `0x40b6f0`'s limiter), rendered when it changes.
    private func flightFrame(_ scene: BackdropScene, started: Double, now: Double) -> (picture: BriefingBackdrop.Picture?, finished: Bool) {
        let draw = min(max(Int((now - started) * FigureStage.drawsPerSecond), 0), scene.frameCount - 1)
        let size = pictureSize(backdropWindow)
        if draw != flightDraw || flightPicture?.width != size.width || flightPicture?.height != size.height { flightPicture = scene.render(draw: draw, size: size); flightDraw = draw }
        return (flightPicture, draw >= scene.frameCount - 1)
    }

    /// Ends the cut-scene of a supply place: the picture on the screen now becomes the backdrop of its menus, dimmed (`0x463f00`), and the menus open.
    private func endSupplyFlight(place: Int) {
        if let picture = flightPicture { backdrops["upgrade_\(place)"] = BriefingBackdrop.dimmed(picture) }
        flightPicture = nil; flightDraw = -1
        openUnitMenu()
    }

    /// The Unit Menu of a supply place: what the place opens (`0x45c0c0` sets the game state to 4, whose window is the Unit Menu, `0x4595f0`), not the upgrade menu; a click on a soldier goes to the upgrade menu for him, Back to the main map.
    private func openUnitMenu() {
        guard let roster, let rules = try? data.loadRules() else { return }
        phase = .screen(UnitMenuScreen(assets: assets, rules: rules, roster: roster, selected: 0, backdrop: itemBackdrop(), canRecruit: recruitShown(roster, mission: ""), canSell: instant != nil, gridPositions: gridPositions("")), role: .unitMenu, back: .menu)   // Back never uses this: it leads to the main map
        dirty = true
    }

    /// Whether the Unit Menu has "Recruit unit" (`0x459b60`...`0x459bc4`): not when the pool has no free record; in a campaign only at the places that allow it; in other games not when the squad fills the map's grid positions.
    private func recruitShown(_ roster: Roster, mission: String) -> Bool {
        guard roster.count < Roster.poolSize else { return false }
        guard let places = gridPositions(mission) else { return roster.recruitAllowed }
        return roster.count < places
    }

    /// The grid positions of the map an instant-action game plays on (`0x42fe30`); nil in a campaign.
    private func gridPositions(_ mission: String) -> Int? {
        guard let instant else { return nil }
        let map = mission.isEmpty ? instant.map : mission
        return (try? data.loadLevelMap("Missions/\(map).lev"))?.deploymentCells.count ?? 4
    }

    /// The upgrade place the squad is at: `PlayLocationAnimation_Upgrade` loads the map `upgrade_<n>` (`"upgrade_%d"` at `0x4c1710`) of the place's own number, and the item list and the Unit Menu show its still.
    private var upgradePlace = 1

    /// The dim picture of the upgrade place behind the item list and the Unit Menu.
    private func itemBackdrop() -> BriefingBackdrop.Picture? {
        let map = "upgrade_\(upgradePlace)"
        if backdrops[map] == nil { backdrops[map] = BriefingBackdrop.make(mission: map, data: data, renderer: renderer, size: pictureSize(backdropWindow)) ?? .missing }
        return backdrops[map].flatMap { $0.bytes.isEmpty ? nil : $0 }
    }

    private func nextBattle() -> String? {
        guard let roster else { return nil }
        return (CampaignTable.standard.steps[roster.step] ?? []).first { CampaignTable.standard.mission(of: $0) != nil && !roster.done.contains($0) }
            .flatMap { CampaignTable.standard.mission(of: $0) }
    }

    private func openRecruit(_ mission: String) {
        guard let roster, let rules = try? data.loadRules() else { return }
        // At the main map there is no battle yet: the places are those of the next battle (4 if there is none).
        let places = (try? data.loadLevelMap("Missions/\(mission.isEmpty ? (nextBattle() ?? "_C_100") : mission).lev"))?.deploymentCells.count ?? 4
        let screen = RecruitScreen(assets: assets, roster: roster, rules: rules, places: places)
        phase = .screen(screen, role: .recruit(mission: mission), back: .control(mission: mission, notice: ""))
    }

    private func openLoadSave(_ mode: LoadSaveScreen.Mode, back: Phase, mission: String?, screen: BattleScreen?, mapSave: Bool = false) {
        var current: SaveGame?
        if mapSave, let roster {
            current = SaveGame(title: "", mission: "", roster: roster, instant: nil)   // the name is typed in the window (`0x449153`): the executable offers none
        }
        if let mission {
            ensureRoster(mission)
            if let roster {
                current = SaveGame(title: "", mission: mission, roster: roster, instant: instant, battle: screen?.session.state.snapshot)
            }
        }
        let window = LoadSaveScreen(assets: assets, mode: mode, store: saves, current: current)
        window.backdrop = canvas.snapshot   // the window is drawn over the screen that was there
        phase = .screen(window, role: .loadSave, back: back)
    }

    /// What a window's result means.
    private func handle(_ action: MenuAction, screen: MenuScreen, role: ScreenRole, back: Phase) {
        dirty = true
        switch (role, action) {
        case (_, .none): break
        case (.campaign, .back), (.arena, .back), (.credits, .back): sounds.playMusic(program: Self.menuProgram); phase = .menu
        case (.campaign, .custom(let mission)):
            // The first campaign has the three soldiers of the executable's pool, the second none (0x450950, argument 2); both have 100 equipment points (`0x43ae96`).
            campaign = mission == "_C_140" ? 2 : 1
            instant = nil
            if let rules = try? data.loadRules() {
                let texts = assets.textModule("h")
                var fresh = campaign == 2 ? Roster(squad: []) : Roster.campaignStart(rules: rules, names: [texts[60] ?? "Bratt", texts[61] ?? "West", texts[62] ?? "Maxon"], places: 3)
                fresh.begin(campaign: campaign)
                roster = fresh
            }
            if campaign == 1 { startSequence(CutScene.folders(forSequence: 0), then: .mainMap) } else { openMainMap() }
        case (.arena, .ok):
            var options = InstantAction(map: "")
            if let arena = screen as? ArenaScreen { options.playerName = arena.names[0] }
            // With one human player the arena window switches mercenary mode off on Continue (`0x44fac1`...`0x44facd`).
            options.mercenaryMode = false
            phase = .screen(LevelOptionsScreen(assets: assets, options: options), role: .levelOptions, back: .menu)
        case (.levelOptions, .back): phase = .screen(ArenaScreen(assets: assets), role: .arena, back: .menu)
        case (.levelOptions, .ok):
            guard let screen = screen as? LevelOptionsScreen else { return }
            instant = screen.options
            roster = Roster(squad: [], points: screen.options.equipmentPoints)
            startBriefing(screen.options.map)
        case (.mainMap, .custom(let command)):
            if command == "end" { phase = .screen(ConfirmScreen(assets: assets), role: .confirmExit, back: phase) }
            else if command == "save" { openLoadSave(.save, back: phase, mission: nil, screen: nil, mapSave: true) }
            else if command.hasPrefix("enter:"), let location = Int(command.dropFirst(6)) { enter(location: location, from: phase) }
        case (.commendation, .ok): phase = back
        case (.confirmExit, .ok): sounds.stopAll(); sounds.playMusic(program: Self.menuProgram); phase = .menu
        case (.slideShow, .ok): sounds.stopSlideShow(); sounds.playMusic(program: [8]); phase = .screen(CreditsScreen(assets: assets, now: CACurrentMediaTime()), role: .credits, back: .menu)
        case (.credits, .custom("exit")): onQuit?()
        case (.recruit(let mission), .back):
            if let screen = screen as? RecruitScreen { roster = screen.roster }
            if mission.isEmpty { openUnitMenu() } else { openUpgrade(mission) }
        case (.unitMenu, .custom("recruit")):
            // `0x45b7f8`: in a campaign, or with mercenary mode off, the button makes a basic soldier at once (`0x45b81f`); only a game with mercenary mode on opens the Recruit window (`0x456640`).
            if let instant, instant.mercenaryMode { openRecruit(""); return }
            guard var updated = roster, let rules = try? data.loadRules() else { return }
            if updated.recruitBasic(rules: rules, levels: instant?.skillPoints ?? 0) {
                roster = updated
                var mission = ""
                if case .upgrade(_, let name) = back { mission = name }
                if case .control(let name, _) = back { mission = name }
                phase = .screen(UnitMenuScreen(assets: assets, rules: rules, roster: updated, selected: 0, backdrop: itemBackdrop(), canRecruit: recruitShown(updated, mission: mission), canSell: instant != nil, gridPositions: gridPositions(mission)), role: .unitMenu, back: back)
            }
        case (.unitMenu, .custom("sold")):
            guard let menu = screen as? UnitMenuScreen else { return }
            roster = menu.roster
            var mission = ""
            if case .upgrade(_, let name) = back { mission = name }
            if case .control(let name, _) = back { mission = name }
            menu.canRecruit = recruitShown(menu.roster, mission: mission)
            dirty = true
        case (.unitMenu, .custom("soldier")):
            // A click on a soldier: the upgrade menu for him (`0x45b6f0` stores the row and calls `0x45bf20`).
            guard let menu = screen as? UnitMenuScreen, let rules = try? data.loadRules(), let roster else { return }
            // A new window each time: the squad may have changed here (a recruit, a sale).
            var mission = ""
            if case .upgrade(_, let name) = back { mission = name }
            let upgrade = UpgradeScreen(roster: roster, rules: rules, assets: assets, renderer: renderer, tech: currentTech(roster))
            upgrade.select(slot: menu.selected)
            phase = .upgrade(upgrade, mission: mission)
        case (.unitMenu, .back):
            // Back: in the campaign the main map (`0x45b919`, `0x457590`); in a mission's own menus the upgrade menu it came from.
            if case .upgrade(_, let mission) = back, !mission.isEmpty {
                openUpgrade(mission)
                if case .upgrade(let upgrade, _) = phase, let menu = screen as? UnitMenuScreen { upgrade.select(slot: menu.selected) }
                return
            }
            if case .control = back { phase = back; return }
            backdrops["upgrade_\(upgradePlace)"] = nil
            openMainMap()
        case (.loadSave, .custom(let command)):
            guard command.hasPrefix("load:"), let slot = Int(command.dropFirst(5)), let game = (screen as? LoadSaveScreen)?.game(slot: slot) else { return }
            roster = game.roster; instant = game.instant
            campaign = game.roster.campaign == 2 ? 2 : 1
            sounds.stopAll()
            if game.mission.isEmpty { openMainMap() }
            else if let battle = game.battle { savedBattle = battle; phase = .loading(mission: game.mission, step: 0) }   // back into the battle that was saved
            else { startBriefing(game.mission) }
        case (_, .back), (_, .ok): phase = back
        default: break
        }
    }

    /// The squad of a mission (made on first use from the map's default squad) and the screen to change what it carries.
    private func openUpgrade(_ mission: String) {
        guard let rules = try? data.loadRules(), let map = try? data.loadLevelMap("Missions/\(mission).lev") else { return }
        _ = map
        ensureRoster(mission)
        guard let roster else { return }
        if roster.types.isEmpty {
            // Nobody to upgrade yet: with mercenary mode on the Recruit window, else the Unit Menu, whose "Recruit unit" makes a basic soldier.
            if instant?.mercenaryMode == true || instant == nil { openRecruit(mission); return }
            phase = .screen(UnitMenuScreen(assets: assets, rules: rules, roster: roster, selected: 0, backdrop: itemBackdrop(), canRecruit: recruitShown(roster, mission: mission), canSell: instant != nil, gridPositions: gridPositions(mission)), role: .unitMenu, back: .control(mission: mission, notice: ""))
            dirty = true
            return
        }
        phase = .upgrade(UpgradeScreen(roster: roster, rules: rules, assets: assets, renderer: renderer, tech: currentTech(roster)), mission: mission)
    }

    private func startBriefing(_ mission: String) {
        enterBriefing(mission, page: .full)
        sounds.playBriefing(mission: mission)
    }

    /// A briefing page begins: its text is typed from now on (`ScreenPainter.briefing(words:)`).
    private func enterBriefing(_ mission: String, page: ScreenPainter.BriefingPage) {
        phase = .briefing(mission: mission, page: page)
        briefingTypedFrom = CACurrentMediaTime(); briefingWordsHeard = 0; briefingBeepUntil = 0
    }
    private var briefingTypedFrom = 0.0, briefingWordsHeard = 0, briefingBeepUntil = 0.0
    /// 30 draws a second at most, one more word each (`0x47f2e0(10, 30)`, `0x43f0c8`); the first draw shows one.
    private func briefingWords(now: Double) -> Int { Int(max(0, now - briefingTypedFrom) * 30) + 1 }

    /// The script button of the current window under (x, y).
    private func buttonUnder(x: Int, y: Int) -> Int? {
        switch phase {
        case .menu: buttonID(screen: "MainMenu", script: "a", x: x, y: y)
        case .briefing(_, let page): buttonID(screen: "Briefing", script: "b", x: x, y: y, skipping: page == .tips ? [2] : [3])
        case .control: buttonID(screen: "MainMenu", script: "b", x: x, y: y)
        case .end(let won, _, _, let data): buttonID(screen: "MainMenu", script: "c", x: x, y: y, skipping: ScreenPainter.hiddenReportButtons(won: won, instant: data.instant != nil))
        case .upgrade(let screen, _): screen.buttonID(atX: x, y: y)
        case .screen(let screen, _, _): screen.buttonID(atX: x, y: y)
        default: nil
        }
    }

    private func clickHitsControl(x: Int, y: Int) -> Bool {
        if case .screen(let screen, _, _) = phase { return screen.hitsControl(x: x, y: y) }
        if case .upgrade(let screen, _) = phase, screen.hitsControl(x: x, y: y) { return true }
        return buttonUnder(x: x, y: y) != nil
    }

    /// The mouse moved: the button under it lights up (with the tick of `click_1.wav`, PlayGUIClickSound(0), as the pointer enters it) and windows with places to point at show them.
    func hover(x: Int, y: Int) -> Bool {
        pointer = (x, y)
        ScreenPainter.pointer = (x, y)
        if OptionsBar.button(atX: x, y: y) != nil { dirty = true; return true }
        if case .upgrade(let screen, _) = phase { screen.hover(x: x, y: y) }
        let id = buttonUnder(x: x, y: y)
        if id != ScreenPainter.hoveredButton {
            ScreenPainter.hoveredButton = id
            if id != nil { sounds.playInterface("click_1", pointerX: x) }
            dirty = true
        }
        // On the briefing pages the pointer is the hand everywhere, not only over a button (screenshots of the real game).
        var hand = id != nil
        if case .briefing = phase { hand = true }
        if case .screen(_, .briefingView, _) = phase { hand = true }
        if case .battle(let screen, _) = phase {
            let before = screen.hoveredButton
            screen.hover(x: x, y: y)
            if screen.hoveredButton != nil, screen.hoveredButton != before { sounds.playInterface("click_1", pointerX: x) }
            if screen.isDeploying { hand = true }
        }
        if case .screen(let screen, _, _) = phase {
            let before = (screen as? MainMapScreen)?.hovered, row = (screen as? LoadSaveScreen)?.hoveredRow
            hand = screen.hover(x: x, y: y) || hand
            if let window = screen as? LoadSaveScreen, window.hoveredRow != nil, window.hoveredRow != row { sounds.playInterface("click_3", pointerX: x) }
            if let map = screen as? MainMapScreen, map.hovered != nil, map.hovered != before { sounds.playInterface("click_1", pointerX: x) }
        }
        dirty = true
        return hand
    }

    /// The sprites the window makes its pointer from.
    var pointerAssets: GameAssets { assets }

    /// The battle draws the pointer itself while the magnifier is on.
    var pointerMode: GameView.PointerMode {
        switch phase {
        case .battle(let screen, _): return screen.magnifier ? .magnifier : .hand
        // Nothing to click: the logos, the cut-scenes and the loading screens (the executable hides the pointer around them, `0x45f270`).
        case .splash, .sequence, .loading, .supplyFlight: return .blank
        default: return .hand
        }
    }

    func release(x: Int, y: Int) {
        if case .screen(let screen, _, _) = phase { screen.pointerHeld = false }
        if case .battle(let screen, _) = phase { screen.release(x: x, y: y); dirty = true }
    }

    func scroll(_ amount: Float, precise: Bool) {
        if case .screen(let screen, _, _) = phase, let window = screen as? LoadSaveScreen { window.wheel(amount, precise: precise); dirty = true; return }
        if case .battle(let screen, _) = phase { screen.scroll(amount, precise: precise); dirty = true }
    }
    /// A sideways swipe turns the battle's view as a right click on that half of the screen does.
    func swipe(left: Bool) {
        if case .battle(let screen, _) = phase { screen.rightClickTurn(x: left ? 0 : Canvas.width - 1, y: 0, now: CACurrentMediaTime()); dirty = true }
    }
    func drag(dx: Float, dy: Float) { if case .battle(let screen, _) = phase { screen.drag(dx: dx, dy: dy); dirty = true } }
    func pan(x: Int, y: Int, pixelsX: Float, pixelsY: Float, turnX: Float, turnY: Float, both: Bool = false) {
        if case .screen(let screen, _, _) = phase, let map = screen as? MainMapScreen { map.rightDrag(dx: pixelsX, dy: pixelsY); dirty = true; return }
        guard case .battle(let screen, _) = phase else { return }
        screen.rightDrag(x: x, y: y, pixelsX: pixelsX, pixelsY: pixelsY, turnX: turnX, turnY: turnY, both: both)
        dirty = true
    }

    /// A Cmd+key (Windows' Ctrl+key); true when the game used it.
    func command(_ characters: String) -> Bool {
        guard case .battle(let screen, _) = phase else { return false }
        dirty = true
        return screen.command(characters)
    }

    func key(_ characters: String, code: UInt16 = 0) {
        dirty = true
        switch phase {
        case .title: phase = .menu
        case .sequence, .supplyFlight: click(x: 0, y: 0)
        case .screen(let screen, let role, let back): handle(screen.key(characters, code: code), screen: screen, role: role, back: back)
        case .upgrade(let screen, _): screen.key(characters, code: code)
        case .battle(let screen, _): screen.key(characters)
        default: break
        }
    }
}


/// The window around the flow.
@MainActor
final class GameController: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let view = GameView()
    private let flow: GameFlow
    private var timer: Timer?

    init(data: GameData) throws {
        flow = try GameFlow(data: data, intro: true)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = "Incubation"
        window.contentView = view
        window.contentAspectRatio = NSSize(width: 4, height: 3)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.tabbingMode = .disallowed      // one window, no tabs: AppKit adds "Show Tab Bar" to the View menu otherwise
        window.delegate = self
        window.center()
        view.onClick = { [weak self] x, y in self?.flow.click(x: x, y: y) }
        view.onRightClick = { [weak self] x, y in self?.flow.rightClick(x: x, y: y) }
        view.onRightRelease = { [weak self] x, y in self?.flow.rightRelease(x: x, y: y) }
        view.pointer = PointerSprites(assets: flow.pointerAssets)
        view.pointerMode = { [weak self] in self?.flow.pointerMode ?? .hand }
        view.onMove = { [weak self] x, y in self?.flow.hover(x: x, y: y) ?? false }
        view.onRelease = { [weak self] x, y in self?.flow.release(x: x, y: y) }
        view.onScroll = { [weak self] amount, precise in self?.flow.scroll(amount, precise: precise) }
        view.onDrag = { [weak self] dx, dy in self?.flow.drag(dx: dx, dy: dy) }
        view.onSwipe = { [weak self] left in self?.flow.swipe(left: left) }
        view.onPan = { [weak self] x, y, px, py, tx, ty, both in self?.flow.pan(x: x, y: y, pixelsX: px, pixelsY: py, turnX: tx, turnY: ty, both: both) }
        view.onCommand = { [weak self] keys in self?.flow.command(keys) ?? false }
        view.onKey = { [weak self] event in self?.flow.key(event.charactersIgnoringModifiers ?? "", code: event.keyCode) }
        flow.onFrame = { [weak self] image in self?.view.show(image) }
        flow.onQuit = { NSApp.terminate(nil) }
        window.makeFirstResponder(view)
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated {
            guard let self else { return }
            self.flow.pictureScale = GraphicsSettings.fullResolution ? self.view.pictureScale : CanvasScale()
            self.flow.tick()
        } }
    }

    /// Full screen (Cmd+F, the View menu or the green button): the screen is rarely 4:3, so the fixed window ratio is lifted meanwhile; `GameView` draws the 640 x 480 picture as large as fits, centred on black, and
    /// maps the pointer through the same rectangle, so the bars are dead space.
    func windowWillEnterFullScreen(_ notification: Notification) { window.resizeIncrements = NSSize(width: 1, height: 1) }   // (setting the increments replaces the ratio)
    func windowDidExitFullScreen(_ notification: Notification) { window.contentAspectRatio = NSSize(width: 4, height: 3) }
}

@MainActor
final class GameAppDelegate: NSObject, NSApplicationDelegate {
    private let data: GameData
    private var game: GameController?

    init(data: GameData) { self.data = data }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        let about = NSMenuItem(title: "About Incubation", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        appMenu.addItem(about)
        let update = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        update.target = self
        appMenu.addItem(update)
        appMenu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Incubation", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        NSWindow.allowsAutomaticWindowTabbing = false
        // A bare binary (no bundle, so no icon file) gets the app's icon drawn: the Dock and the About panel would show a generic one.
        if Bundle.main.infoDictionary?["CFBundleIconFile"] == nil, let png = AppIcon.png(size: 512), let icon = NSImage(data: png) { NSApp.applicationIconImage = icon }
        let viewItem = NSMenuItem()
        mainMenu.addItem(viewItem)
        let viewMenu = NSMenu(title: "View")
        // The game has no use for Cmd+F (its Cmd keys are the original's Ctrl keys: Ctrl+E, Ctrl+Enter), so the menu keeps it.
        viewMenu.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        viewItem.submenu = viewMenu
        NSApp.mainMenu = mainMenu
        do {
            let game = try GameController(data: data)
            self.game = game
            game.window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            UpdateChecker.checkAtLaunch()
        } catch {
            FileHandle.standardError.write(Data("incubation: \(error)\n".utf8))
            NSApp.terminate(nil)
        }
    }

    @objc private func showSettings() { SettingsWindow.show(runningFolder: data.root) }

    /// The standard About panel with the app's own icon, "Incubation" and the bundle's version as its name, and the licence notice as its credits.
    @objc private func showAbout() {
        var options: [NSApplication.AboutPanelOptionKey: Any] = [.credits: UpdateChecker.credits, .applicationName: "Incubation", .applicationVersion: "", .version: ""]
        if let version = UpdateChecker.currentVersion { options[.applicationName] = "Incubation \(version)" }
        NSApp.orderFrontStandardAboutPanel(options: options)
    }

    @objc private func checkForUpdates() { UpdateChecker.checkForUpdates() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
