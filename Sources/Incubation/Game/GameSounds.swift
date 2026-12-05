import Foundation
import IncubationKit

/// Sound effects and music for the game screens. Effects are files of `Waves/` (by name, any case); music is `music/Track<NN>.ogg`, the CD
/// track numbers of a mission's `CDTrackProgram`.
@MainActor
final class GameSounds {
    private let data: GameData
    private let audio: AudioEngine?
    private var waves: [String: String] = [:]
    var isMuted = false

    init(data: GameData, enabled: Bool = true) {
        self.data = data
        let engine = AudioEngine()
        audio = enabled && (try? engine.start()) != nil ? engine : nil
        for path in (try? data.files(under: "Waves", extensions: ["wav"])) ?? [] {
            waves[URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent.lowercased()] = path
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

    /// The options bar's volume steps (0...3: off, half, as is, half as loud again).
    func setLevels(music: Int, effects: Int) {
        let scale: [Float] = [0, 0.5, 1, 1.5]
        audio?.musicScale = scale[max(0, min(3, music))]
        audio?.effectsScale = scale[max(0, min(3, effects))]
    }

    func stopMusic() { audio?.stopMusic() }
    func stopAll() { audio?.stopAll() }
}
