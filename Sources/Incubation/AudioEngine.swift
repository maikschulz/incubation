import AVFoundation
import Foundation

/// Plays the game's sound effects and music through one AVAudioEngine.
///
/// Everything is mixed at 44.1 kHz stereo float. The originals are mostly 8-bit 22 kHz mono, so
/// sound effects are converted once when they are loaded; music is Ogg Vorbis at 44.1 kHz stereo
/// and streams from disk.
@MainActor
final class AudioEngine {
    enum Failure: Error, CustomStringConvertible {
        case unsupportedMusicFormat(String)
        case conversion(String)

        var description: String {
            switch self {
            case .unsupportedMusicFormat(let detail): "unsupported music format: \(detail)"
            case .conversion(let detail): "audio conversion failed: \(detail)"
            }
        }
    }

    /// Immutable, so safe to read from any thread (decoding runs off the main actor).
    nonisolated static let mixFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!

    private let engine = AVAudioEngine()
    private let musicNode = AVAudioPlayerNode()
    private var voices: [AVAudioPlayerNode] = []
    private var nextVoice = 0
    /// When each voice's sound ends (`.infinity` for a loop): a new sound takes a free voice first, so a long one (a briefing's voice) is not cut off by the short ones that follow (the typing beep), as every DirectSound buffer of the original has its own.
    private var busyUntil: [Double] = []
    private var buffers: [URL: AVAudioPCMBuffer] = [:]
    private var scaledBuffers: [String: AVAudioPCMBuffer] = [:]
    private var musicPlaylist: [URL] = []
    private var musicPosition = 0
    private var musicGeneration = 0
    /// The volume steps of the options bar: the music and the effects are scaled by these (1 leaves them as they are).
    var musicScale: Float = 1 { didSet { musicNode.volume = min(1, musicBase * musicScale) } }
    /// The effects level. It is applied to the samples of each sound as it starts (`scaled(_:by:)`), not to the voice: a voice that has not played yet takes a volume set while it is idle as a ramp from full volume, so the first
    /// sound on each of the 16 voices came out at the old level after the options bar had turned the effects down. A sound already playing (a loop) keeps the level it started with.
    var effectsScale: Float = 1
    private var musicBase: Float = 0.55

    init(voiceCount: Int = 16) {
        engine.attach(musicNode)
        engine.connect(musicNode, to: engine.mainMixerNode, format: Self.mixFormat)
        for _ in 0..<voiceCount {
            let voice = AVAudioPlayerNode()
            engine.attach(voice)
            engine.connect(voice, to: engine.mainMixerNode, format: Self.mixFormat)
            voices.append(voice)
            busyUntil.append(0)
        }
    }

    func start() throws {
        try engine.start()
    }

    /// Plays a sound effect on the next free voice, cutting off the oldest one if all are busy.
    @discardableResult
    func playSound(at url: URL, volume: Float? = nil, pan: Float = 0, loops: Bool = false) throws -> Int? {
        guard engine.isRunning else { return nil }
        let buffer: AVAudioPCMBuffer
        if let cached = buffers[url] { buffer = cached } else { buffer = try Self.decode(url); buffers[url] = buffer }
        let gain = max(0, min(1, volume ?? effectsScale))
        guard gain > 0 else { return nil }   // silent: nothing to play (the callers take nil for "no voice")
        let played = gain == 1 ? buffer : scaled(buffer, key: url.path, by: gain)
        let now = Date.timeIntervalSinceReferenceDate
        let index = (0..<voices.count).map { (nextVoice + $0) % voices.count }.first { busyUntil[$0] <= now } ?? nextVoice
        let voice = voices[index]
        nextVoice = (index + 1) % voices.count
        busyUntil[index] = loops ? .infinity : now + Double(played.frameLength) / played.format.sampleRate
        voice.stop()
        voice.volume = 1
        voice.pan = max(-1, min(1, pan))
        voice.scheduleBuffer(played, at: nil, options: loops ? .loops : [], completionHandler: nil)
        voice.play()
        return index
    }

    /// A copy of a sound at a gain (cached: the options bar has four levels, the speech four more).
    private func scaled(_ buffer: AVAudioPCMBuffer, key: String, by gain: Float) -> AVAudioPCMBuffer {
        let id = "\(key)@\(gain)"
        if let cached = scaledBuffers[id] { return cached }
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength), let from = buffer.floatChannelData, let to = copy.floatChannelData else { return buffer }
        copy.frameLength = buffer.frameLength
        for channel in 0..<Int(buffer.format.channelCount) {
            for frame in 0..<Int(buffer.frameLength) { to[channel][frame] = from[channel][frame] * gain }
        }
        scaledBuffers[id] = copy
        return copy
    }

    /// Sets the level of a voice that is playing (DirectSound's `SetVolume` on a playing buffer): `gain` 0...1 on top of the level it started at.
    func setVoiceVolume(_ index: Int, gain: Float) {
        guard voices.indices.contains(index) else { return }
        voices[index].volume = max(0, min(1, gain))
    }

    /// Whether a voice is still playing what it was given (its sound has not run out).
    func isBusy(_ index: Int) -> Bool {
        busyUntil.indices.contains(index) && busyUntil[index] > Date.timeIntervalSinceReferenceDate
    }

    /// When a voice's sound ends: tells a sound apart from a later one on the same voice.
    func end(of index: Int) -> Double { busyUntil.indices.contains(index) ? busyUntil[index] : 0 }

    /// Stops one voice (what releasing a DirectSound buffer does to it).
    func stopVoice(_ index: Int) {
        guard voices.indices.contains(index) else { return }
        voices[index].stop()
        busyUntil[index] = 0
    }

    func playMusic(at url: URL) throws {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard format.sampleRate == Self.mixFormat.sampleRate, format.channelCount == Self.mixFormat.channelCount else {
            throw Failure.unsupportedMusicFormat("\(url.lastPathComponent): \(format)")
        }
        musicNode.stop()
        musicNode.scheduleFile(file, at: nil, completionHandler: nil)
        musicNode.play()
    }

    /// Plays the files one after the other, over and over (a mission's `CDTrackProgram`), at a quieter level than the effects.
    func playMusic(playlist: [URL], loops: Bool = true, volume: Float = 0.55) {
        guard engine.isRunning else { return }
        musicGeneration += 1
        musicPlaylist = playlist
        musicLoops = loops
        musicPosition = 0
        musicNode.stop()
        musicBase = volume
        musicNode.volume = min(1, volume * musicScale)
        guard !playlist.isEmpty else { return }
        scheduleNext(generation: musicGeneration)
        musicNode.play()
    }

    private var musicLoops = true

    /// Plays one music file once, from `seconds` into it (the viewer's cut-scenes: the soundtrack of a scene, started where the picture is).
    func playMusic(track url: URL, from seconds: Double, volume: Float = 1.0) {
        guard engine.isRunning else { return }
        musicGeneration += 1
        musicNode.stop()
        musicBase = volume
        musicNode.volume = min(1, volume * musicScale)
        guard let file = try? AVAudioFile(forReading: url), file.processingFormat.sampleRate == Self.mixFormat.sampleRate,
              file.processingFormat.channelCount == Self.mixFormat.channelCount else { return }
        let start = AVAudioFramePosition(max(seconds, 0) * file.processingFormat.sampleRate)
        guard start < file.length else { return }
        musicNode.scheduleSegment(file, startingFrame: start, frameCount: AVAudioFrameCount(file.length - start), at: nil, completionHandler: nil)
        musicNode.play()
    }

    private func scheduleNext(generation: Int) {
        guard generation == musicGeneration, !musicPlaylist.isEmpty else { return }
        if !musicLoops, musicPosition >= musicPlaylist.count { return }
        let url = musicPlaylist[musicPosition % musicPlaylist.count]
        musicPosition += 1
        guard let file = try? AVAudioFile(forReading: url), file.processingFormat.sampleRate == Self.mixFormat.sampleRate,
              file.processingFormat.channelCount == Self.mixFormat.channelCount else { return scheduleNext(generation: generation) }
        musicNode.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.scheduleNext(generation: generation) }
        }
    }

    func stopMusic() {
        musicGeneration += 1
        musicNode.stop()
    }

    func stopAll() {
        musicGeneration += 1
        musicNode.stop()
        voices.forEach { $0.stop() }
    }

    /// Reads a whole file and converts it to the mix format.
    nonisolated static func decode(_ url: URL) throws -> AVAudioPCMBuffer {
        let file = try AVAudioFile(forReading: url)
        let inputFormat = file.processingFormat
        guard let input = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw Failure.conversion("cannot allocate \(file.length) frames")
        }
        try file.read(into: input)
        if inputFormat == mixFormat { return input }

        guard let converter = AVAudioConverter(from: inputFormat, to: mixFormat) else {
            throw Failure.conversion("no converter from \(inputFormat)")
        }
        let ratio = mixFormat.sampleRate / inputFormat.sampleRate
        let capacity = AVAudioFrameCount((Double(input.frameLength) * ratio).rounded(.up)) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: mixFormat, frameCapacity: capacity) else {
            throw Failure.conversion("cannot allocate output buffer")
        }

        nonisolated(unsafe) var supplied = false
        nonisolated(unsafe) let source = input
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if supplied {
                inputStatus.pointee = .endOfStream
                return nil
            }
            supplied = true
            inputStatus.pointee = .haveData
            return source
        }
        if status == .error { throw Failure.conversion(error?.localizedDescription ?? "unknown error") }
        return output
    }
}
