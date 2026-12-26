import Foundation
import IncubationKit

/// Sound effects and music for the game screens. Effects are files of `Waves/` (by name, any case); music is `music/Track<NN>.ogg`, the CD
/// track numbers of a mission's `CDTrackProgram`.
@MainActor
final class GameSounds {
    private let data: GameData
    private let audio: AudioEngine?
    private var waves: [String: String] = [:]
    /// The soldiers' voices by path under `Waves/` in lower case (`speech/1/mano0101.wav`): the speakers share file names between directories.
    private var speech: [String: String] = [:]
    /// The speech volume's steps (the options bar: -10000, -1024, -512, 0 in hundredths of a decibel of DirectSound: silent, 0.30, 0.55, 1).
    private var speechScale: Float = 0
    private var speechVoice: Int?
    /// The options bar's speaker position, 1 or -1 (`[0x5129d8]`): the stereo side of the interface sounds follows the pointer, mirrored when it is -1.
    var speaker = 1
    var isMuted = false

    init(data: GameData, enabled: Bool = true) {
        self.data = data
        let engine = AudioEngine()
        audio = enabled && (try? engine.start()) != nil ? engine : nil
        setLevels(music: 2, effects: 2, speech: 0)   // the options bar's first steps
        for path in (try? data.files(under: "Waves", extensions: ["wav"])) ?? [] {
            waves[URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent.lowercased()] = path
            let lower = path.lowercased()
            if let range = lower.range(of: "waves/speech/") { speech[String(lower[lower.index(range.lowerBound, offsetBy: 6)...])] = path }
        }
    }

    /// The voice the jump sound plays on: the flight releases its buffer when it lands (`0x417750` -> `0x4370d0`, `IUnknown::Release`), which cuts the sound off before `drop.wav` plays.
    private var jumpVoice: Int?
    /// A walk's step file is loaded into three buffers, played in turn like the bombs' (`0x40e980`), and released when the walk ends.
    private var walkVoices: [(voice: Int, end: Double)?] = [nil, nil, nil]
    private var walkNext = 0

    /// The DirectSound pan (hundredths of a decibel; positive moves the sound to the right) of an interface sound for a pointer at `x`: `(320 - x) * speaker * 10` (`0x43c5c0` and the like, `SetPan`).
    private var platformVoice: Int?
    private var doorVoice: Int?
    private var bridgeVoice: Int?
    private var pushVoice: Int?
    /// `ParaBombs` loads `crush.wav` into three DirectSound buffers (`0x416270`) and plays them in turn, one per landing (`0x416364`: `0x417710(buffer[i], 0)`, `i` stepping 0, 1, 2, 0 ...). `Play` on a buffer that is still playing
    /// does nothing, so a landing whose buffer is still sounding is silent; the three are stopped when the sequence ends (`0x4163bb`, `0x417750`).
    private var crushVoices: [Int?] = [nil, nil, nil]
    private var crushNext = 0
    func pan(pointerX x: Int) -> Int { (320 - x) * speaker * 10 }

    /// Plays an interface sound (the tick and the click of the buttons) panned by the pointer's place, as the executable does before it plays them; `pan` overrides (the speaker button's own click is
    /// heard 10 decibels to the side it now stands for, `0x460990`: `speaker * 1000`).
    func playInterface(_ name: String, pointerX: Int? = nil, pan override: Int? = nil) {
        playing(name, pan: override ?? pointerX.map { pan(pointerX: $0) })
    }

    func play(_ name: String) { playing(name, pan: nil) }

    private func playing(_ name: String, pan: Int?) {
        guard !isMuted, let audio else { return }
        if name == "drop" || name == "jump-stop", let voice = jumpVoice { audio.stopVoice(voice); jumpVoice = nil }
        if name == "jump-stop" { return }
        // `jump:<file>`: a computer unit's take-off, on the jump's voice.
        if name.hasPrefix("jump:") {
            if let path = waves[String(name.dropFirst(5))], let url = try? data.url(for: path) { jumpVoice = (try? audio.playSound(at: url)) ?? nil }
            return
        }
        // `walk:<file>:<percent>`: a footstep at the effects level, 20 decibels less for every 100 percent missing (`0x437480`).
        if name.hasPrefix("walk:") {
            let parts = name.split(separator: ":")
            guard parts.count == 3, let percent = Int(parts[2]), let path = waves[String(parts[1])], let url = try? data.url(for: path) else { return }
            let slot = walkNext
            walkNext = (walkNext + 1) % 3
            if let step = walkVoices[slot], audio.isBusy(step.voice), audio.end(of: step.voice) == step.end { return }   // `Play` on a buffer still sounding does nothing
            walkVoices[slot] = nil
            if let voice = (try? audio.playSound(at: url, volume: audio.effectsScale * Float(pow(10.0, Double(percent - 100) / 100)))) ?? nil { walkVoices[slot] = (voice, audio.end(of: voice)) }
            return
        }
        if name == "walk-stop" {
            for step in walkVoices { if let step, audio.end(of: step.voice) == step.end { audio.stopVoice(step.voice) } }
            walkVoices = [nil, nil, nil]; walkNext = 0
            return
        }
        // `MoveWorld` (`0x40f230`): `platform.wav` is played with DirectSound's looping flag (`0x417710(handle, 1)`) for the slide and stopped after it (`0x417750`).
        if name == "platform-stop" || name == "elevator-stop" { if let voice = platformVoice { audio.stopVoice(voice) }; platformVoice = nil; return }
        if name == "drawbridge-stop" { if let voice = bridgeVoice { audio.stopVoice(voice) }; bridgeVoice = nil; return }
        if name == "door-stop" { if let voice = doorVoice { audio.stopVoice(voice) }; doorVoice = nil; return }
        // The bomber's loop is louder or fainter with the plane's distance (`0x436fd0`): `push-volume:<hundredths of a decibel>`, at most the effects level it started at (`min (volume, effects level)`).
        if name.hasPrefix("push-volume:") {
            if let voice = pushVoice, let value = Int(name.dropFirst("push-volume:".count)) {
                let master = audio.effectsScale > 0 ? Int(2000 * log10(Double(audio.effectsScale))) : -10000
                audio.setVoiceVolume(voice, gain: Float(pow(10.0, Double(min(0, value - master)) / 2000)))
            }
            return
        }
        if name == "crush-voice" {
            let slot = crushNext
            crushNext = (crushNext + 1) % 3
            if let voice = crushVoices[slot], audio.isBusy(voice) { return }
            if let path = waves["crush"], let url = try? data.url(for: path) { crushVoices[slot] = (try? audio.playSound(at: url)) ?? nil }
            return
        }
        if name == "crush-stop" {
            for voice in crushVoices { if let voice, audio.isBusy(voice) { audio.stopVoice(voice) } }
            crushVoices = [nil, nil, nil]; crushNext = 0
            return
        }
        if name == "push-stop" { if let voice = pushVoice { audio.stopVoice(voice) }; pushVoice = nil; return }
        let pushLoop = name == "push-loop"
        let doorLoop = name == "door-loop"
        let bridgeLoop = name == "drawbridge-loop"
        let looped = name == "platform-loop" || name == "elevator-loop" || doorLoop || pushLoop || bridgeLoop   // `door.wav` too is played with the looping flag, and stopped after the slide (`0x410a20`)
        guard let path = waves[(name == "platform-loop" ? "platform" : name == "elevator-loop" ? "elevator" : doorLoop ? "door" : bridgeLoop ? "drawbridge" : pushLoop ? "bomber" : name).lowercased()], let url = try? data.url(for: path) else { return }
        let voice = try? audio.playSound(at: url, pan: pan.map(Self.pan(fromDirectSound:)) ?? 0, loops: looped)
        if name == "jump" { jumpVoice = voice ?? nil }
        if pushLoop { pushVoice = voice ?? nil } else if doorLoop { doorVoice = voice ?? nil } else if bridgeLoop { bridgeVoice = voice ?? nil } else if looped { platformVoice = voice ?? nil }
    }

    /// A DirectSound pan as AVAudio's -1...1: the other channel is attenuated by `|pan|` hundredths of a decibel, which an equal-power pan reproduces by `a = 4 atan(1 / r) / pi - 1` for the ratio `r` of the two gains.
    static func pan(fromDirectSound value: Int) -> Float {
        let ratio = pow(10.0, -Double(abs(value)) / 2000)
        let magnitude = Float(4 * atan(1 / ratio) / .pi - 1)
        return value >= 0 ? magnitude : -magnitude
    }

    /// A soldier's line (`Speech`): it cuts off the one before (`0x47bb72` stops the buffer in `0x518350` first), at the speech volume; a file that does not exist is silent.
    func playSpeech(_ file: String) {
        guard !isMuted, let audio, speechScale > 0, let path = speech[file.lowercased()], let url = try? data.url(for: path) else { return }
        if let previous = speechVoice { audio.stopVoice(previous) }
        speechVoice = try? audio.playSound(at: url, volume: speechScale) ?? nil
    }

    /// Plays a briefing's voice (`Briefing/MB100AIF.WAV`), if there is one. Which file: `BriefingVoice` (the executable numbers them by the campaign place, not by the mission).
    func playBriefing(mission: String) {
        guard let number = BriefingVoice.number(mission: mission), let audio else { return }
        let candidates = ["Briefing/MB\(number)AIF.WAV", "Briefing/MB\(number)aif.wav", "Briefing/Mb\(number)aif.wav"]
        for path in candidates { if let url = try? data.url(for: path) { _ = try? audio.playSound(at: url); return } }
    }

    private var slideShowVoice: Int?

    /// The sound of the slide show after the closing cut-scene (`Briefing/extro.wav`): played once at the effects volume (`0x4574c7`-`0x45750e`) and released when the slide show is left (`0x45bd4a`).
    func playSlideShow() {
        guard !isMuted, let audio, let url = try? data.url(for: "Briefing/extro.wav") else { return }
        slideShowVoice = (try? audio.playSound(at: url)) ?? nil
    }

    func stopSlideShow() {
        if let voice = slideShowVoice { audio?.stopVoice(voice) }
        slideShowVoice = nil
    }

    func playMusic(program: [Int]) {
        guard !isMuted, let audio else { return }
        let urls = program.compactMap { try? data.url(for: String(format: "music/Track%02d.ogg", $0)) }
        audio.playMusic(playlist: urls)
    }

    /// The CD track each cut-scene is played with (the executable's programs `9,30`, `10,30`... beside each folder's file names, `0x4cb770`-`0x4cbfb8`): `Seq_5` has none and goes on with `Seq_4`'s.
    static let sequenceTracks: [String: Int] = ["Seq_1": 9, "Seq_3": 10, "Seq_4": 11, "Dialog_02": 12, "Dialog_03": 13, "Dialog_07": 14, "Dialog_09": 15,
                                                "Dialog_14": 16, "Dialog_15": 17, "Dialog_16": 18, "Extro": 19]

    /// Starts the soundtrack of a cut-scene (music and the dialogue on one track), once and at full level; a scene without a track leaves what plays.
    func playSequence(_ name: String) {
        guard !isMuted, let audio, let track = Self.sequenceTracks[name], let url = try? data.url(for: String(format: "music/Track%02d.ogg", track)) else { return }
        audio.playMusic(playlist: [url], loops: false, volume: 1.0)
    }

    /// The options bar's volume steps. The effects and the speech are DirectSound volumes in hundredths of a decibel (-10000 is silent, -1024, -512, 0: the gains 0, 0.31, 0.55, 1 of the file); the music
    /// is 0, 10000, 25000 or 50000 of the player's volume, so against the default step (25000) 0, 0.4, 1 and 2 times as loud (the player is not asked for more than its full volume).
    func setLevels(music: Int, effects: Int, speech: Int) {
        let decibel: [Float] = [0, 0.307, 0.554, 1.0]
        speechScale = decibel[max(0, min(3, speech))]
        audio?.musicScale = [0, 0.4, 1, 2][max(0, min(3, music))]
        audio?.effectsScale = decibel[max(0, min(3, effects))]
    }

    func stopMusic() { audio?.stopMusic() }
    func stopAll() { audio?.stopAll() }
}
