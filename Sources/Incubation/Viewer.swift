import AppKit
import IncubationKit
import MetalKit

/// MTKView that takes keyboard focus and forwards key presses.
final class ViewerView: MTKView {
    var onKeyDown: (@MainActor (NSEvent) -> Void)?
    var onDrag: (@MainActor (_ dx: CGFloat, _ dy: CGFloat) -> Void)?
    var onZoom: (@MainActor (_ amount: CGFloat) -> Void)?

    /// A click (press and release without dragging), with the position in the view's own points, y up.
    var onClick: (@MainActor (_ point: CGPoint) -> Void)?
    private var dragDistance: CGFloat = 0

    override func mouseDown(with event: NSEvent) { dragDistance = 0 }
    override func mouseUp(with event: NSEvent) {
        if dragDistance < 4 { onClick?(convert(event.locationInWindow, from: nil)) }
    }
    override func mouseDragged(with event: NSEvent) {
        dragDistance += abs(event.deltaX) + abs(event.deltaY)
        onDrag?(event.deltaX, event.deltaY)
    }
    override func scrollWheel(with event: NSEvent) { onZoom?(event.scrollingDeltaY) }
    override func magnify(with event: NSEvent) { onZoom?(event.magnification * 40) }

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        if let onKeyDown { onKeyDown(event) } else { super.keyDown(with: event) }
    }
}

/// The first milestone: a window that shows the game's bitmaps and plays its sounds and music.
///
///     ← →   previous / next item
///     Tab   cycle through bitmaps (Graphics/), sprite libraries (Libs/), mission maps (Missions/)
///           3D scenes (WorldSet/) and the 3D battlefield of each mission map; in 3D, drag to orbit and
///           scroll or pinch to zoom
///     S     play a random sound effect
///     M     play the next music track
///     .     stop all audio
@MainActor
final class ViewerController: NSObject, MTKViewDelegate {
    private let data: GameData
    private let renderer: PaletteRenderer
    private let audio: AudioEngine?
    private let view: ViewerView
    let window: NSWindow

    private enum Section: CaseIterable { case bitmaps, libraries, maps, scenes, battlefields, play, characters, sequences }

    private let bitmapPaths: [String]
    private let libraryPaths: [String]
    private let mapPaths: [String]
    private let scenePaths: [String]
    private let sceneRenderer: SceneRenderer
    private var sceneMesh: GPUMesh?
    private var session: PlaySession?
    /// The character being shown: its model, the animations of its family (the first entry is the bind pose),
    /// and what is needed to rebuild its mesh every frame.
    private struct CharacterShow {
        let model: CharacterModel
        let objects: ObjectLibrary
        let names: [String]
        var animations: [CharacterAnimation?]
        var index: Int
        var textures: MTLTexture?
        let started: CFTimeInterval
    }
    private var character: CharacterShow?
    private let characterNames: [String]
    private let characterCatalogue: CharacterCatalogue
    private static let animationRate: Double = 20
    private var camera = OrbitCamera()
    private let sequences: SequenceBrowser
    private var depthTexture: MTLTexture?
    private var section = Section.bitmaps
    private var positions: [Section: Int] = [.bitmaps: 0, .libraries: 0, .maps: 0, .scenes: 0, .battlefields: 0, .play: 0, .characters: 0, .sequences: 0]
    private let soundPaths: [String]
    private let musicPaths: [String]
    private var detail: String?
    private var musicIndex = 0
    private var current: GPUImage?
    private var status = ""

    init(data: GameData) throws {
        self.data = data
        renderer = try PaletteRenderer()

        let engine = AudioEngine()
        do {
            try engine.start()
            audio = engine
        } catch {
            FileHandle.standardError.write(Data("incubation: audio disabled: \(error)\n".utf8))
            audio = nil
        }

        bitmapPaths = try data.files(under: "Graphics", extensions: ["bmp"])
        libraryPaths = try data.spriteLibraryPaths()
        mapPaths = try data.missionPaths()
        scenePaths = Self.distinctScenes(try data.scenePaths(), in: data)
        sceneRenderer = try SceneRenderer(device: renderer.device, colorFormat: PaletteRenderer.pixelFormat)
        characterNames = try data.characterModelNames()
        sequences = SequenceBrowser(data: data, renderer: sceneRenderer, audio: audio)
        characterCatalogue = try data.loadCharacterCatalogue()
        soundPaths = try data.files(under: ".", extensions: ["wav"])
        musicPaths = try data.files(under: "music", extensions: ["ogg"])
        guard !bitmapPaths.isEmpty, !libraryPaths.isEmpty, !mapPaths.isEmpty, !scenePaths.isEmpty else {
            throw GameDataError.fileNotFound("Graphics/*.bmp, Libs/*.LIB, Missions/*.lev or WorldSet/*.3DW")
        }

        view = ViewerView(frame: NSRect(x: 0, y: 0, width: 960, height: 720), device: renderer.device)
        window = NSWindow(contentRect: view.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()

        view.colorPixelFormat = PaletteRenderer.pixelFormat
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.delegate = self
        view.onKeyDown = { [weak self] event in self?.handle(event) }
        view.onDrag = { [weak self] dx, dy in
            guard let self, self.is3D else { return }
            self.camera.orbit(dx: Float(dx), dy: Float(dy))
            self.view.setNeedsDisplay(self.view.bounds)
        }
        view.onClick = { [weak self] point in self?.handleClick(at: point) }
        view.onZoom = { [weak self] amount in
            guard let self, self.is3D else { return }
            self.camera.zoom(by: Float(exp(-amount * 0.02)))
            self.view.setNeedsDisplay(self.view.bounds)
        }

        window.contentView = view
        sequences.attach(to: view)
        window.center()
        window.makeFirstResponder(view)

        positions[.bitmaps] = bitmapPaths.firstIndex { $0.lowercased() == "graphics/title.bmp" } ?? 0
        // INCUBATION_VIEWER_SEQUENCE=<folder> opens the viewer on that cut-scene (for a scripted look at one).
        if let folder = ProcessInfo.processInfo.environment["INCUBATION_VIEWER_SEQUENCE"], let at = sequences.names.firstIndex(of: folder) {
            section = .sequences
            positions[.sequences] = at
        }
        showImage()
        updateRunLoop()
    }

    /// Some worlds ship byte-identical copies of a scene (E00 and F00 share their four levels); showing
    /// each once keeps cycling from looking like it repeats.
    private static func distinctScenes(_ paths: [String], in data: GameData) -> [String] {
        var seen: Set<Data> = []
        return paths.filter { path in
            guard let bytes = try? data.data(for: path) else { return true }
            return seen.insert(bytes).inserted
        }
    }

    // MARK: Keys

    private func handle(_ event: NSEvent) {
        switch event.keyCode {
        case 49 where section == .sequences: sequences.togglePause(); updateRunLoop(); updateTitle()   // space
        case 126 where section == .sequences: sequences.seek(by: -1)   // up arrow
        case 125 where section == .sequences: sequences.seek(by: 1)    // down arrow
        case 123: step(by: -1)   // left arrow
        case 124: step(by: 1)    // right arrow
        case 126 where section == .characters: stepAnimation(by: -1)   // up arrow
        case 125 where section == .characters: stepAnimation(by: 1)    // down arrow
        case 48:                 // tab
            // Tab goes on, Shift-Tab back; a section with nothing in it (no cut-scenes in the data) is skipped.
            let all = Section.allCases
            let direction = event.modifierFlags.contains(.shift) ? -1 : 1
            var next = section
            repeat { next = all[(all.firstIndex(of: next)! + direction + all.count) % all.count] } while next != section && next == .sequences && sequences.isEmpty
            section = next
            updateRunLoop()
            showImage()
        case 36 where section == .play:   // return
            session?.confirm()
            refreshPlay()
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "," where section == .sequences: sequences.stepFrame(by: -1); updateRunLoop(); updateTitle()
            case "." where section == .sequences: sequences.stepFrame(by: 1); updateRunLoop(); updateTitle()
            case "[" where section == .sequences: sequences.stepShot(by: -1); updateRunLoop(); updateTitle()
            case "]" where section == .sequences: sequences.stepShot(by: 1); updateRunLoop(); updateTitle()
            case "0" where section == .sequences: sequences.restart()
            case "i" where section == .sequences: sequences.toggleInfo()
            case "n" where section == .play: session?.nextUnit(); refreshPlay()
            case "u" where section == .play: session?.use(); refreshPlay()
            case "d" where section == .play: session?.defend(); refreshPlay()
            case "r" where section == .play: session?.rest(); refreshPlay()
            case "p" where section == .play: session?.stimulant(); refreshPlay()
            case "h" where section == .play: session?.heal(); refreshPlay()
            case "q" where section == .play: session?.rotate(by: -1); refreshPlay()
            case "e" where section == .play: session?.rotate(by: 1); refreshPlay()
            case "s": playRandomSound()
            case "m": playNextMusic()
            case ".": audio?.stopAll(); status = ""; updateTitle()
            default: break
            }
        }
    }

    private var is3D: Bool { section == .scenes || section == .battlefields || section == .play || section == .characters }

    private var paths: [String] {
        switch section {
        case .bitmaps: bitmapPaths
        case .libraries: libraryPaths
        case .maps: mapPaths
        case .scenes: scenePaths
        case .battlefields, .play: mapPaths
        case .characters: characterNames
        case .sequences: sequences.names
        }
    }
    private var position: Int {
        get { positions[section] ?? 0 }
        set { positions[section] = newValue }
    }

    private func step(by delta: Int) {
        guard !paths.isEmpty else { return }
        position = (position + delta + paths.count) % paths.count
        showImage()
    }

    private func showImage() {
        sequences.show(section == .sequences)
        if section == .sequences {
            session = nil
            character = nil
            sceneMesh = nil
            current = nil
            sequences.load(position)
            updateRunLoop()
            updateTitle()
            return
        }
        let path = paths[position]
        do {
            session = nil
            character = nil
            if section == .characters {
                try showCharacter(named: path)
                return
            }
            if section == .play {
                let play = try PlaySession(mapPath: path, data: data, renderer: sceneRenderer)
                session = play
                sceneMesh = play.field
                camera = .framing(gridWidth: play.state.width, gridHeight: play.state.height)
                camera.yaw = 0
                camera.pitch = 1.0
                current = nil
                detail = nil
                status = ""
                updateTitle()
                view.setNeedsDisplay(view.bounds)
                return
            }
            if is3D {
                let mesh: GPUMesh
                var gridFrame: (Int, Int)?
                if section == .battlefields {
                    let built = try SceneLoader.battlefield(path, from: data)
                    mesh = try sceneRenderer.upload(built.mesh, textures: built.textures)
                    let stats = built.statistics
                    detail = "\(built.map.width)×\(built.map.height) battlefield, scenery \(stats.sceneryPlaced) placed / \(stats.sceneryMissing + stats.sceneryTooLarge) as markers / \(stats.sceneryAsHeights) as blocks"
                    gridFrame = (built.map.width, built.map.height)
                } else {
                    let loaded = try SceneLoader.load(path, from: data)
                    mesh = try sceneRenderer.upload(loaded.mesh, textures: loaded.textures)
                    detail = "\(loaded.objects) objects, \(loaded.polygons) polygons" + (loaded.skipped.isEmpty ? "" : ", \(loaded.skipped.count) skipped")
                }
                sceneMesh = mesh
                camera = gridFrame.map { .framing(gridWidth: $0.0, gridHeight: $0.1) } ?? .framing(mesh)
                current = nil
                status = ""
                updateTitle()
                view.setNeedsDisplay(view.bounds)
                return
            }
            let viewable = try Viewable.load(path, from: data)
            current = try renderer.upload(viewable.image)
            detail = viewable.detail
            status = ""
        } catch {
            current = nil
            session = nil
            sceneMesh = nil   // never leave the previous scene on screen under a "cannot load" title
            detail = nil
            status = "cannot load: \(error)"
        }
        updateTitle()
        view.setNeedsDisplay(view.bounds)
    }

    // MARK: Characters

    private func showCharacter(named name: String) throws {
        let model = try data.loadCharacterModel(name)
        let objects = try data.loadObjectLibrary(worldSet: "A00")
        let family = String(name.split(separator: "_")[0])
        let animationFamily = ["P1", "P2", "P3"].contains(family) ? "P0" : family
        let names = (try data.characterAnimationNames()).filter { $0.hasPrefix(animationFamily + "_") }.sorted()
        let loaded: [CharacterAnimation?] = [nil] + names.map { try? data.loadCharacterAnimation($0) }
        // The standing animation to start with: the first of the model's candidates that fits its skeleton.
        let standing = characterCatalogue.animationNames(model: name, category: "S0").first { candidate in
            names.firstIndex(of: candidate).flatMap { loaded[$0 + 1] }?.fits(model) ?? false
        }
        let first = (standing.flatMap { names.firstIndex(of: $0) }.map { $0 + 1 }) ?? 0
        // Animations made for another skeleton are listed but marked: they twist this model.
        let labels = zip(names, loaded.dropFirst()).map { name, animation in animation?.fits(model) == false ? "\(name) (other skeleton)" : name }
        let bind = model.mesh(objects: objects, showsBanner: true)
        let textures = SceneLoader.textures(worldSet: "A00", from: data, using: bind)
        let uploaded = try sceneRenderer.upload(bind, textures: textures)
        character = CharacterShow(model: model, objects: objects, names: ["(bind pose)"] + labels, animations: loaded, index: first,
                                  textures: uploaded.textures, started: CACurrentMediaTime())
        sceneMesh = uploaded
        camera = .framing(uploaded)
        camera.yaw = 3.5   // from the front: the models face +z
        camera.pitch = 0.25
        current = nil
        detail = nil
        status = ""
        updateRunLoop()
        updateTitle()
        view.setNeedsDisplay(view.bounds)
    }

    private func stepAnimation(by delta: Int) {
        guard var show = character else { return }
        show.index = (show.index + delta + show.names.count) % show.names.count
        character = CharacterShow(model: show.model, objects: show.objects, names: show.names, animations: show.animations, index: show.index,
                                  textures: show.textures, started: CACurrentMediaTime())
        updateTitle()
    }

    /// The mesh of the current character animation at the current time.
    private func characterMesh() -> GPUMesh? {
        guard let show = character else { return nil }
        let animation = show.animations[show.index]
        var frame: Float = 0
        if let animation, animation.duration > 0 {
            frame = Float((CACurrentMediaTime() - show.started) * Self.animationRate).truncatingRemainder(dividingBy: animation.duration)
        }
        let mesh = show.model.mesh(objects: show.objects, animation: animation, frame: frame, showsBanner: true)
        return mesh.vertices.isEmpty ? nil : try? sceneRenderer.upload(mesh, sharing: show.textures)
    }

    /// Characters animate, so that section redraws continuously; the others draw on demand.
    private func updateRunLoop() {
        let animating = section == .characters || (section == .sequences && sequences.isPlaying) || (section == .play && session?.isAnimating == true)
        view.isPaused = !animating
        view.enableSetNeedsDisplay = !animating
        view.preferredFramesPerSecond = 30
    }

    private func refreshPlay() {
        updateRunLoop()
        updateTitle()
        view.setNeedsDisplay(view.bounds)
    }

    private func handleClick(at point: CGPoint) {
        guard section == .play, let session, view.bounds.width > 0, view.bounds.height > 0 else { return }
        let ndc = SIMD2(Float(point.x / view.bounds.width) * 2 - 1, Float(point.y / view.bounds.height) * 2 - 1)
        let aspect = Float(view.bounds.width / view.bounds.height)
        session.click(cell: session.pickCell(camera: camera, ndc: ndc, aspect: aspect))
        refreshPlay()
    }

    private func playRandomSound() {
        guard let audio, let path = soundPaths.randomElement() else { return }
        do {
            try audio.playSound(at: try data.url(for: path))
            status = "sound \(path)"
        } catch {
            status = "\(path): \(error)"
        }
        updateTitle()
    }

    private func playNextMusic() {
        guard let audio, !musicPaths.isEmpty else { return }
        let path = musicPaths[musicIndex]
        musicIndex = (musicIndex + 1) % musicPaths.count
        do {
            try audio.playMusic(at: try data.url(for: path))
            status = "music \(path)"
        } catch {
            status = "\(path): \(error)"
        }
        updateTitle()
    }

    private func updateTitle() {
        if section == .sequences {
            window.title = sequences.title + (sequences.paused ? "  [paused]" : "")
            return
        }
        if section == .characters, let show = character {
            let animation = show.animations[show.index]
            window.title = "Incubation – \(paths[position]) · \(show.names[show.index])" + (animation.map { " (\(Int($0.duration)) frames)" } ?? "")
                + "  [\(position + 1)/\(paths.count)]  ← → model · ↑ ↓ animation"
            return
        }
        if section == .play, let session {
            window.title = "Incubation – \(paths[position]) [\(position + 1)/\(paths.count)]  " + session.headline
            return
        }
        var title = "Incubation – \(paths[position])"
        if let current { title += " (\(current.width)×\(current.height))" }
        if let detail { title += ", \(detail)" }
        title += "  [\(position + 1)/\(paths.count)]"
        if !status.isEmpty { title += "  ♪ \(status)" }
        window.title = title
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        view.setNeedsDisplay(view.bounds)
    }

    func draw(in view: MTKView) {
        if section == .sequences {
            sequences.tick(now: CACurrentMediaTime())
            if !sequences.isPlaying { updateRunLoop(); updateTitle() }
            return
        }
        guard let drawable = view.currentDrawable else { return }
        if is3D {
            guard let mesh = sceneMesh else { return }
            if section == .play, let session, session.isAnimating, !session.advance(now: CACurrentMediaTime()) {
                updateRunLoop()   // the animation just ended: back to drawing on demand
                updateTitle()
            }
            let meshes = section == .play ? (session?.meshes ?? [mesh]) : [characterMesh() ?? mesh]
            let texture = drawable.texture
            if depthTexture?.width != texture.width || depthTexture?.height != texture.height {
                depthTexture = sceneRenderer.makeDepthTexture(width: texture.width, height: texture.height)
            }
            if let depthTexture { sceneRenderer.draw(meshes, camera: camera, into: texture, depth: depthTexture, presenting: drawable) }
            return
        }
        if let current {
            renderer.draw(current, into: drawable.texture, presenting: drawable)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let data: GameData
    private var viewer: ViewerController?

    init(data: GameData) {
        self.data = data
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        do {
            let viewer = try ViewerController(data: data)
            self.viewer = viewer
            viewer.window.makeKeyAndOrderFront(nil)
            NSApp.activate()
        } catch {
            FileHandle.standardError.write(Data("incubation: \(error)\n".utf8))
            NSApp.terminate(nil)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func installMenu() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Incubation", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = mainMenu
    }
}
