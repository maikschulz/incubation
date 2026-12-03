import AVFoundation
import Foundation
import IncubationKit

/// `incubation --check-audio`: decodes every shipped sound and music file through the same code
/// paths the game uses, and reports anything that fails or comes out silent or one-sided.
enum AudioCheck {
    /// Frames (about 90 ms) a track may be short before it counts as a real decoding problem.
    private static let tolerableTail: AVAudioFramePosition = 4_096

    @MainActor
    static func run(data: GameData) throws -> Bool {
        var problems: [String] = []
        var notes: [String] = []
        var formats: [String: Int] = [:]

        let sounds = try data.files(under: ".", extensions: ["wav"])
        var soundSeconds = 0.0
        for path in sounds {
            do {
                try autoreleasepool {
                    let url = try data.url(for: path)
                    let file = try AVAudioFile(forReading: url)
                    let source = file.processingFormat
                    formats["wav \(Int(source.sampleRate)) Hz \(source.channelCount) ch", default: 0] += 1

                    let buffer = try AudioEngine.decode(url)
                    soundSeconds += Double(buffer.frameLength) / buffer.format.sampleRate
                    let (left, right) = peaks(of: buffer)
                    if buffer.frameLength == 0 { problems.append("\(path): decoded to zero frames") }
                    else if left == 0 && right == 0 { problems.append("\(path): silent") }
                    else if abs(left - right) > 0.001 { problems.append("\(path): channels differ (L \(left), R \(right))") }
                }
            } catch {
                problems.append("\(path): \(error)")
            }
        }

        let tracks = try data.files(under: ".", extensions: ["ogg"])
        var musicSeconds = 0.0
        for path in tracks {
            do {
                try autoreleasepool {
                    let file = try AVAudioFile(forReading: try data.url(for: path))
                    let format = file.processingFormat
                    formats["ogg \(Int(format.sampleRate)) Hz \(format.channelCount) ch", default: 0] += 1
                    guard format.sampleRate == 44_100, format.channelCount == 2 else {
                        problems.append("\(path): expected 44.1 kHz stereo, got \(format)")
                        return
                    }
                    guard let chunk = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 65_536) else { return }
                    var decoded: AVAudioFramePosition = 0
                    while file.framePosition < file.length {
                        do {
                            try file.read(into: chunk)
                        } catch {
                            // CoreAudio's Ogg reader is strict about the final page: a few tracks fail
                            // their last read a couple of milliseconds early (the error type varies
                            // between builds, so judge by how much is left, not by the code).
                            let missing = file.length - decoded
                            if missing > tolerableTail { throw error }
                            notes.append("\(path): last \(missing) frames (\(Int(Double(missing) / 44.1)) ms) unreadable")
                            break
                        }
                        if chunk.frameLength == 0 { break }
                        decoded += AVAudioFramePosition(chunk.frameLength)
                    }
                    if decoded != file.length && !notes.contains(where: { $0.hasPrefix(path) }) {
                        problems.append("\(path): decoded \(decoded) of \(file.length) frames")
                    }
                    musicSeconds += Double(file.length) / format.sampleRate
                }
            } catch {
                problems.append("\(path): \(error)")
            }
        }

        print("sounds: \(sounds.count) files, \(Int(soundSeconds)) s")
        print("music:  \(tracks.count) files, \(Int(musicSeconds)) s")
        for (format, count) in formats.sorted(by: { $0.key < $1.key }) { print("  \(format): \(count)") }
        notes.forEach { print("  note: \($0)") }
        if problems.isEmpty {
            print("no problems found")
        } else {
            print("\(problems.count) problem(s):")
            problems.forEach { print("  \($0)") }
        }
        return problems.isEmpty
    }

    private static func peaks(of buffer: AVAudioPCMBuffer) -> (left: Float, right: Float) {
        guard let channels = buffer.floatChannelData, buffer.format.channelCount >= 2 else { return (0, 0) }
        var left: Float = 0
        var right: Float = 0
        for frame in 0..<Int(buffer.frameLength) {
            left = max(left, abs(channels[0][frame]))
            right = max(right, abs(channels[1][frame]))
        }
        return (left, right)
    }
}
