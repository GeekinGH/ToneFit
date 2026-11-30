import AVFoundation
import AudioToolbox
import Combine
import Foundation

/// Plays one disclosure tone so the user can hear what a file actually sounds
/// like without placing a call.
///
/// The three tones arrive as LPCM CAF, Opus CAF and AAC M4A. The check already
/// decodes all three through ExtAudioFile, so playback reuses that decoder
/// rather than trusting `AVAudioPlayer` with containers it may refuse: anything
/// that can be measured can also be heard.
///
/// Deliberately not actor-isolated: every entry point is a SwiftUI button, and
/// the only background hop is the completion handler, which comes back to the
/// main queue before touching published state.
final class TonePreviewPlayer: ObservableObject {
    static let shared = TonePreviewPlayer()

    /// Identifier of the file currently playing, so its row can show a stop
    /// control instead of a play control.
    @Published private(set) var playingID: String?
    @Published private(set) var errorMessage: String?

    private var engine: AVAudioEngine?
    private var node: AVAudioPlayerNode?
    private var sessionActivated = false

    private init() {}

    // MARK: - Public

    /// Plays a file that lives in the sandbox (a backup), or stops it when the
    /// same identifier is already playing.
    func toggle(id: String, fileURL: URL) {
        if playingID == id {
            stop()
            return
        }
        errorMessage = nil
        guard let buffer = Self.decode(fileURL) else {
            errorMessage = String(localized: "This file could not be decoded, so it cannot be played.")
            return
        }
        start(id: id, buffer: buffer)
    }

    /// Plays bytes that were just read off the device, or stops them when the
    /// same identifier is already playing.
    func toggle(id: String, data: Data, pathExtension: String) {
        if playingID == id {
            stop()
            return
        }
        errorMessage = nil
        guard let url = Self.stage(data, pathExtension: pathExtension) else {
            errorMessage = String(localized: "This file could not be prepared for playback.")
            return
        }
        defer { try? FileManager.default.removeItem(at: url) }
        guard let buffer = Self.decode(url) else {
            errorMessage = String(localized: "This file could not be decoded, so it cannot be played.")
            return
        }
        start(id: id, buffer: buffer)
    }

    func stop() {
        node?.stop()
        engine?.stop()
        node = nil
        engine = nil
        playingID = nil
        if sessionActivated {
            sessionActivated = false
            try? AVAudioSession.sharedInstance()
                .setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    // MARK: - Playback

    private func start(id: String, buffer: AVAudioPCMBuffer) {
        stop()

        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: buffer.format)

        do {
            // `.playback` so the tone is audible even with the ringer switch
            // silenced — this is content the user asked to hear.
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.duckOthers])
            try session.setActive(true)
            sessionActivated = true
            try engine.start()
        } catch {
            errorMessage = String(localized: "Playback could not start on this device.")
            if sessionActivated {
                sessionActivated = false
                try? AVAudioSession.sharedInstance()
                    .setActive(false, options: .notifyOthersOnDeactivation)
            }
            return
        }

        node.scheduleBuffer(buffer) { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.playingID == id else { return }
                self.stop()
            }
        }
        node.play()

        self.engine = engine
        self.node = node
        playingID = id
    }

    // MARK: - Decoding

    /// Decodes any container ExtAudioFile understands into one float buffer.
    /// The tones are a couple of seconds long, so reading the whole file once
    /// is simpler and steadier than streaming it through the graph.
    private static func decode(_ url: URL) -> AVAudioPCMBuffer? {
        var fileRef: ExtAudioFileRef?
        guard ExtAudioFileOpenURL(url as CFURL, &fileRef) == noErr, let file = fileRef else {
            return nil
        }
        defer { ExtAudioFileDispose(file) }

        var source = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard ExtAudioFileGetProperty(file, kExtAudioFileProperty_FileDataFormat, &size, &source) == noErr,
              source.mSampleRate > 0 else {
            return nil
        }

        // Mono float: the files are mono, and the mixer downmixes anything that
        // is not without needing a channel map here.
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: source.mSampleRate,
            channels: 1,
            interleaved: false
        ) else { return nil }

        var client = format.streamDescription.pointee
        guard ExtAudioFileSetProperty(
            file,
            kExtAudioFileProperty_ClientDataFormat,
            UInt32(MemoryLayout<AudioStreamBasicDescription>.size),
            &client
        ) == noErr else { return nil }

        let chunk: AVAudioFrameCount = 4096
        guard let scratch = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else {
            return nil
        }

        var samples: [Float] = []
        samples.reserveCapacity(Int(source.mSampleRate * 3))

        while true {
            var frames = chunk
            scratch.frameLength = chunk
            guard ExtAudioFileRead(file, &frames, scratch.mutableAudioBufferList) == noErr else {
                return nil
            }
            guard frames > 0 else { break }
            guard let channel = scratch.floatChannelData?[0] else { return nil }
            samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(frames)))
        }

        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(
                pcmFormat: format,
                frameCapacity: AVAudioFrameCount(samples.count)
              ),
              let destination = buffer.floatChannelData?[0] else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { raw in
            guard let base = raw.baseAddress else { return }
            destination.update(from: base, count: samples.count)
        }
        return buffer
    }

    /// Writes bytes to a temporary file with the right extension, because
    /// ExtAudioFile dispatches on the container, not on a hint.
    private static func stage(_ data: Data, pathExtension: String) -> URL? {
        let ext = pathExtension.isEmpty ? "caf" : pathExtension
        let url = FileManager.default.temporaryDirectory
            .appending(path: "tonezero-preview-\(UUID().uuidString).\(ext)")
        do {
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }
}
