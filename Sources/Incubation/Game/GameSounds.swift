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

    func play(_ name: String) {
        guard !isMuted, let audio, let path = waves[name.lowercased()], let url = try? data.url(for: path) else { return }
        try? audio.playSound(at: url)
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

    func stopMusic() { audio?.stopMusic() }
    func stopAll() { audio?.stopAll() }
}
