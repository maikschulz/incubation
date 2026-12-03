import AppKit
import IncubationKit
import MetalKit

/// MTKView that takes keyboard focus and forwards key presses.
final class ViewerView: MTKView {
    var onKeyDown: (@MainActor (NSEvent) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        if let onKeyDown { onKeyDown(event) } else { super.keyDown(with: event) }
    }
}

/// The first milestone: a window that shows the game's bitmaps and plays its sounds and music.
///
///     ← →   previous / next bitmap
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

    private let imagePaths: [String]
    private let soundPaths: [String]
    private let musicPaths: [String]
    private var imageIndex = 0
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

        imagePaths = try data.files(under: "Graphics", extensions: ["bmp"])
        soundPaths = try data.files(under: ".", extensions: ["wav"])
        musicPaths = try data.files(under: "music", extensions: ["ogg"])
        guard !imagePaths.isEmpty else { throw GameDataError.fileNotFound("Graphics/*.bmp") }

        view = ViewerView(frame: NSRect(x: 0, y: 0, width: 960, height: 720), device: renderer.device)
        window = NSWindow(contentRect: view.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()

        view.colorPixelFormat = PaletteRenderer.pixelFormat
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.delegate = self
        view.onKeyDown = { [weak self] event in self?.handle(event) }

        window.contentView = view
        window.center()
        window.makeFirstResponder(view)

        imageIndex = imagePaths.firstIndex { $0.lowercased() == "graphics/title.bmp" } ?? 0
        showImage()
    }

    // MARK: Keys

    private func handle(_ event: NSEvent) {
        switch event.keyCode {
        case 123: step(by: -1)   // left arrow
        case 124: step(by: 1)    // right arrow
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "s": playRandomSound()
            case "m": playNextMusic()
            case ".": audio?.stopAll(); status = ""; updateTitle()
            default: break
            }
        }
    }

    private func step(by delta: Int) {
        imageIndex = (imageIndex + delta + imagePaths.count) % imagePaths.count
        showImage()
    }

    private func showImage() {
        let path = imagePaths[imageIndex]
        do {
            current = try renderer.upload(try data.loadImage(path))
            status = ""
        } catch {
            current = nil
            status = "cannot load: \(error)"
        }
        updateTitle()
        view.setNeedsDisplay(view.bounds)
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
        let path = imagePaths[imageIndex]
        var title = "Incubation – \(path)"
        if let current { title += " (\(current.width)×\(current.height))" }
        title += "  [\(imageIndex + 1)/\(imagePaths.count)]"
        if !status.isEmpty { title += "  ♪ \(status)" }
        window.title = title
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        view.setNeedsDisplay(view.bounds)
    }

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable else { return }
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
