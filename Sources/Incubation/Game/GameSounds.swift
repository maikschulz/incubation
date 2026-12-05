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

    func play(_ name: String) {
        guard !isMuted, let audio else { return }
        if name == "drop", let voice = jumpVoice { audio.stopVoice(voice); jumpVoice = nil }
        guard let path = waves[name.lowercased()], let url = try? data.url(for: path) else { return }
        let voice = try? audio.playSound(at: url)
        if name == "jump" { jumpVoice = voice ?? nil }
    }

    /// A soldier's line (`Speech`): it cuts off the one before (`0x47bb72` stops the buffer in `0x518350` first), at the speech volume; a file that does not exist is silent.
    func playSpeech(_ file: String) {
        guard !isMuted, let audio, speechScale > 0, let path = speech[file.lowercased()], let url = try? data.url(for: path) else { return }
        if let previous = speechVoice { audio.stopVoice(previous) }
        speechVoice = try? audio.playSound(at: url, volume: speechScale) ?? nil
    }

    /// Plays a briefing's voice (`Briefing/MB100AIF.WAV`), if there is one.
    func playBriefing(mission: String) {
        guard let number = mission.split(separator: "_").last, let audio else { return }
        let candidates = ["Briefing/MB\(number)AIF.WAV", "Briefing/MB\(number)aif.wav", "Briefing/Mb\(number)aif.wav"]
        for path in candidates { if let url = try? data.url(for: path) { try? audio.playSound(at: url); return } }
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
