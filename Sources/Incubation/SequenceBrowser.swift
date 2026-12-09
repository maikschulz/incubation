import AppKit
import IncubationKit

/// The viewer's cut-scene section: plays a folder of `Video/` the way the game does (the shots in order, 30 frames a second, the lens carried from shot to shot), can be paused and stepped, and says on the picture which
/// scene, which shot and which frame it shows, so a screenshot of something that looks wrong can be matched to its place in the data.
///
///     Space  pause / play         , .  one frame back / forward (pauses)       [ ]  previous / next shot (pauses)
///     ← →    previous / next scene    ↑ ↓  one second back / forward               0    restart the scene
///     i      show or hide the text on the picture
///
/// The soundtrack of the scene (the CD track the game plays with it, music and speech on one) plays from where the picture is while it plays; it stops when the picture is paused or stepped.
@MainActor
final class SequenceBrowser {
    let names: [String]
    let imageView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let data: GameData
    private let renderer: SceneRenderer
    private let audio: AudioEngine?
    /// The soundtrack of the scene on the screen (music and speech on one CD track, `GameSounds.sequenceTracks`) and how far into it the scene's first frame lies (a part without a track of its own, `Seq_5`, goes on with the one before).
    private var track: URL?
    private var trackNumber = 0
    private var trackOffset: Double = 0
    private var player: SequencePlayer?
    private(set) var index = 0
    private var time: Double = 0
    private(set) var paused = false
    private var lastTick: CFTimeInterval?
    private var showsInfo = true
    private var failure: String?
    /// The pixels of the picture on the screen (BGRA, 640 x 480), for the headless picture.
    private(set) var frameBytes: [UInt8] = []

    static let width = 640, height = 480

    init(data: GameData, renderer: SceneRenderer, audio: AudioEngine? = nil) {
        self.data = data
        self.renderer = renderer
        self.audio = audio
        let paths = (try? data.files(under: "Video", extensions: ["cho"])) ?? []
        let folders = Set(paths.compactMap { path -> String? in
            let parts = path.split(separator: "/")
            return parts.count >= 3 ? String(parts[1]) : nil
        })
        // The opening's parts come first, in the order the game plays them, then the dialogues and the closing sequence.
        let ordered = (0...15).flatMap { CutScene.folders(forSequence: $0) }
        let known = ordered.reduce(into: [String]()) { if folders.contains($1), !$0.contains($1) { $0.append($1) } }
        names = known + folders.subtracting(known).sorted()
    }

    var isEmpty: Bool { names.isEmpty }
    var isPlaying: Bool { !paused && player != nil }

    // MARK: Views

    func attach(to parent: NSView) {
        imageView.frame = parent.bounds
        imageView.autoresizingMask = [.width, .height]
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.backgroundColor = NSColor.black.cgColor
        imageView.isHidden = true
        label.frame = NSRect(x: 8, y: 8, width: 760, height: 38)
        label.autoresizingMask = [.maxXMargin, .maxYMargin]
        label.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        label.textColor = .white
        label.drawsBackground = true
        label.backgroundColor = NSColor.black.withAlphaComponent(0.65)
        label.maximumNumberOfLines = 2
        label.isHidden = true
        parent.addSubview(imageView)
        parent.addSubview(label)
    }

    func show(_ visible: Bool) {
        imageView.isHidden = !visible
        label.isHidden = !visible || !showsInfo
        if !visible { lastTick = nil; audio?.stopMusic() }
    }

    // MARK: Scenes

    /// The parts of the sequence a folder belongs to, in the order the game plays them (`CutScene.folders(forSequence:)`).
    private func chain(of name: String) -> [String] {
        (0...15).map { CutScene.folders(forSequence: $0) }.first { $0.contains(name) } ?? [name]
    }

    func load(_ newIndex: Int, restartAudio: Bool = true) {
        guard !names.isEmpty else { return }
        index = (newIndex + names.count) % names.count
        let name = names[index]
        time = 0
        lastTick = nil
        failure = nil
        // The lens is kept from part to part of a sequence, so a part is loaded with what the parts before it leave.
        var lens: Float?
        let parts = chain(of: name)
        var earlierDurations: [Double] = []
        if let at = parts.firstIndex(of: name) {
            for earlier in parts[..<at] {
                let scene = try? data.loadCutScene(earlier, lensBefore: lens)
                lens = scene?.lensAfter ?? lens
                earlierDurations.append(scene.map { Double($0.totalFrames / CutScene.framesPerSecond) } ?? 0)
            }
        }
        // The track: the part's own, or the nearest earlier part's, started that many seconds of picture before this part's first frame.
        track = nil
        trackOffset = 0
        for back in 0...earlierDurations.count {
            let owner = parts.firstIndex(of: name).map { parts[$0 - back] } ?? name
            if let number = GameSounds.sequenceTracks[owner], let url = try? data.url(for: String(format: "music/Track%02d.ogg", number)) {
                track = url
                trackNumber = number
                trackOffset = earlierDurations.suffix(back).reduce(0, +)
                break
            }
        }
        do {
            player = SequencePlayer(scene: try data.loadCutScene(name, lensBefore: lens), renderer: renderer)
        } catch {
            player = nil
            failure = "cannot load \(name): \(error)"
        }
        redraw()
        if restartAudio { startAudio() } else if track == nil { audio?.stopMusic() }
    }

    /// Starts the soundtrack where the picture is (while the scene plays); a scene paused or without a track is silent.
    private func startAudio() {
        guard isPlaying, let track, let audio else { audio?.stopMusic(); return }
        audio.playMusic(track: track, from: trackOffset + time)
    }

    func step(by delta: Int) { load(index + delta) }

    // MARK: Control

    func togglePause() { paused.toggle(); lastTick = nil; if paused { audio?.stopMusic() } else { startAudio() }; announce() }
    func toggleInfo() { showsInfo.toggle(); label.isHidden = !showsInfo || imageView.isHidden }
    func restart() { time = 0; lastTick = nil; redraw(); startAudio() }

    func seek(by seconds: Double) { move(to: time + seconds); startAudio() }
    func stepFrame(by frames: Int) { paused = true; audio?.stopMusic(); move(to: time + Double(frames) / Double(CutScene.framesPerSecond)); announce() }

    /// Jumps to the start of the previous or next shot (to the start of the current one when it has gone on for more than a frame).
    func stepShot(by delta: Int) {
        guard let player else { return }
        paused = true
        audio?.stopMusic()
        var starts: [Double] = []
        var at = 0.0
        for shot in player.scene.shots { starts.append(at); at += Double(shot.duration) / Double(CutScene.framesPerSecond) }
        let current = starts.lastIndex { $0 <= time + 1e-6 } ?? 0
        let atStart = time - starts[current] < 1.5 / Double(CutScene.framesPerSecond)
        let target = delta < 0 ? (atStart ? current - 1 : current) : current + 1
        move(to: starts[min(max(target, 0), starts.count - 1)])
        announce()
    }

    private func move(to seconds: Double) {
        guard let player else { return }
        time = min(max(seconds, 0), max(player.duration - 1e-3, 0))
        lastTick = nil
        redraw()
    }

    /// One step of the display clock: while playing the scene advances by the time that passed; at its end the next part of the sequence starts, or the last picture stays.
    func tick(now: CFTimeInterval) {
        guard isPlaying, let player else { return }
        defer { lastTick = now }
        guard let last = lastTick else { redraw(); return }
        time += min(now - last, 0.25)
        if time >= player.duration {
            let parts = chain(of: names[index])
            if let at = parts.firstIndex(of: names[index]), at + 1 < parts.count, let next = names.firstIndex(of: parts[at + 1]) {
                // A part without a soundtrack of its own goes on with the running one.
                load(next, restartAudio: GameSounds.sequenceTracks[parts[at + 1]] != nil)
                return
            }
            time = max(player.duration - 1e-3, 0)
            paused = true
            audio?.stopMusic()
            announce()
        }
        redraw()
    }

    // MARK: Picture and text

    private func redraw() {
        guard let player else {
            imageView.image = nil
            label.stringValue = failure ?? "no cut-scenes in Video/"
            return
        }
        if let (shot, frame) = player.position(at: time), let bytes = player.render(shot: shot, frame: frame, width: Self.width, height: Self.height) {
            frameBytes = bytes
        } else {
            frameBytes = [UInt8](repeating: 0, count: Self.width * Self.height * 4)
        }
        imageView.image = Self.image(bgra: frameBytes)
        label.stringValue = info
    }

    /// What the picture is, for the text on it and the title: the folder, the shot (its place in the folder and the number in its files' names), the frame inside the shot and the time in the scene.
    var info: String {
        guard let player else { return failure ?? "" }
        let scene = player.scene
        let fps = Double(CutScene.framesPerSecond)
        guard let (shot, frame) = player.position(at: time) else { return "\(scene.name): past the end" }
        let lens = shot.lens(at: frame) ?? shot.lensBefore ?? CutScene.startLens(aspect: Float(Self.width) / Float(Self.height))
        let events = shot.animation.events.filter { $0.frame <= frame }.suffix(1).map { "\($0.name.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: ", "))@\(Int($0.frame))" }.joined()
        return String(format: "%@  shot %d of %d (Model_%@_%d, Animation_%@_%d)  frame %.1f of %.0f  lens %.0f%@\nscene time %.2f s of %.2f s (frame %.0f of %.0f)  [%d/%d]  %@  %@",
                      scene.name, shot.index + 1, scene.shots.count, Self.suffix(of: scene.name), shot.fileNumber, Self.suffix(of: scene.name), shot.fileNumber,
                      frame, Double(shot.duration), Double(lens), events.isEmpty ? "" : "  last event \(events)",
                      time, Double(player.duration), time * fps, Double(scene.totalFrames), index + 1, names.count, paused ? "PAUSED" : "playing",
                      track == nil ? "no soundtrack" : String(format: "Track%02d at %.2f s", trackNumber, trackOffset + time))
    }

    /// The folder's number in its files' names: `Seq_4` -> `4`, `Dialog_02` -> `02` (`Extro` has none).
    private static func suffix(of name: String) -> String { name.split(separator: "_").last.map(String.init) ?? name }

    /// The same text on the terminal whenever the picture is stopped or stepped, to be copied with a screenshot.
    private func announce() {
        redraw()
        print(info.replacingOccurrences(of: "\n", with: "  "))
    }

    private static func image(bgra: [UInt8]) -> NSImage? {
        guard let provider = CGDataProvider(data: Data(bgra) as CFData),
              let cg = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: width, height: height))
    }

    var title: String {
        "Incubation – \(names.isEmpty ? "" : names[index])  [\(names.isEmpty ? 0 : index + 1)/\(names.count)]  space pause · ← → scene · , . frame · [ ] shot · ↑ ↓ 1 s · 0 restart · i text"
    }
}
