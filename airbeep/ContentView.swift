import SwiftUI
import AudioToolbox
import AVFoundation
import UIKit

// MARK: - App entry (spike build)

@main
struct ToneFitApp: App {
    var body: some Scene {
        WindowGroup { SpikeView() }
    }
}

// MARK: - AudioConverter callback context

final class SpikeContext {
    var pcm: [Int16]
    var offset = 0
    init(frames: Int) { pcm = [Int16](repeating: 0, count: frames) }
}

private func toneFitInputProc(
    _ converter: AudioConverterRef,
    _ ioNumberDataPackets: UnsafeMutablePointer<UInt32>,
    _ ioData: UnsafeMutablePointer<AudioBufferList>,
    _ outDataPacketDescription: UnsafeMutablePointer<UnsafeMutablePointer<AudioStreamPacketDescription>?>?,
    _ inUserData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let raw = inUserData else { return OSStatus(-1) }
    let ctx = Unmanaged<SpikeContext>.fromOpaque(raw).takeUnretainedValue()
    let give = min(Int(ioNumberDataPackets.pointee), ctx.pcm.count - ctx.offset)
    ioData.pointee.mNumberBuffers = 1
    ioData.pointee.mBuffers.mNumberChannels = 1
    ioData.pointee.mBuffers.mDataByteSize = UInt32(give * 2)
    ioData.pointee.mBuffers.mData = ctx.pcm.withUnsafeMutableBufferPointer { b in
        UnsafeMutableRawPointer(b.baseAddress!.advanced(by: ctx.offset))
    }
    ioNumberDataPackets.pointee = UInt32(give)
    ctx.offset += give
    return noErr
}

// MARK: - Error type

enum SpikeError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let m): return m }
    }
}

// MARK: - Tone info

struct ToneInfo {
    var formatID: UInt32 = 0
    var sampleRate: Double = 0
    var framesPerPacket: UInt32 = 0
    var channels: UInt32 = 0
    var packets: Int = 0
    var duration: Double = 0

    var formatName: String {
        let c = [
            UInt8((formatID >> 24) & 0xff), UInt8((formatID >> 16) & 0xff),
            UInt8((formatID >> 8) & 0xff), UInt8(formatID & 0xff)
        ]
        return String(bytes: c, encoding: .ascii) ?? "0x\(String(format: "%08x", formatID))"
    }
}

// MARK: - Spike audio engine

enum SpikeAudio {

    static func pcmASBD(rate: Double = 48000) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2,
            mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
    }

    static func opusASBD(rate: Double = 48000) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatOpus, mFormatFlags: 0,
            mBytesPerPacket: 0, mFramesPerPacket: 960, mBytesPerFrame: 0,
            mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
    }

    static func aacASBD(rate: Double = 44100) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: 0,
            mBytesPerPacket: 0, mFramesPerPacket: 1024, mBytesPerFrame: 0,
            mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
    }

    static func probe(url: URL) -> Result<ToneInfo, SpikeError> {
        var af: AudioFileID?
        let st = AudioFileOpenURL(url as CFURL, .readPermission, 0, &af)
        guard st == noErr, let file = af else { return .failure(.message("AudioFileOpenURL \(st)")) }
        defer { AudioFileClose(file) }
        var asbd = AudioStreamBasicDescription()
        var sz = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let pst = AudioFileGetProperty(file, kAudioFilePropertyDataFormat, &sz, &asbd)
        guard pst == noErr else { return .failure(.message("GetProperty(format) \(pst)")) }
        var packets: UInt64 = 0
        sz = UInt32(MemoryLayout<UInt64>.size)
        _ = AudioFileGetProperty(file, kAudioFilePropertyAudioDataPacketCount, &sz, &packets)
        var info = ToneInfo()
        info.formatID = asbd.mFormatID
        info.sampleRate = asbd.mSampleRate
        info.framesPerPacket = asbd.mFramesPerPacket
        info.channels = asbd.mChannelsPerFrame
        info.packets = Int(packets)
        // 对有 priming 的格式（AAC），packet*fpp 会包含 priming，用 AVAsset 读精确时长
        if asbd.mSampleRate > 0 && asbd.mFramesPerPacket > 0 {
            info.duration = Double(packets) * Double(asbd.mFramesPerPacket) / asbd.mSampleRate
        }
        let avAsset = AVURLAsset(url: url)
        if avAsset.duration.timescale > 0 {
            let d = CMTimeGetSeconds(avAsset.duration)
            if d.isFinite && d > 0 { info.duration = d }
        }
        return .success(info)
    }

    static func encoderStatus(from: AudioStreamBasicDescription,
                              to: AudioStreamBasicDescription) -> OSStatus {
        var pcm = from, out = to
        var conv: AudioConverterRef?
        let st = AudioConverterNew(&pcm, &out, &conv)
        if let c = conv { AudioConverterDispose(c) }
        return st
    }

    /// 只负责写文件，返回写入的 packet 数；函数返回时所有 AudioFile/AudioConverter 已关闭
    static func writeSilenceFile(inputFrames: Int, outputASBD: inout AudioStreamBasicDescription,
                                 fileType: AudioFileTypeID, to url: URL) -> Result<Int, SpikeError> {
        var pcm = pcmASBD(rate: outputASBD.mSampleRate)
        var conv: AudioConverterRef?
        let cst = AudioConverterNew(&pcm, &outputASBD, &conv)
        guard cst == noErr, let c = conv else { return .failure(.message("AudioConverterNew \(cst)")) }
        defer { AudioConverterDispose(c) }

        let ctx = SpikeContext(frames: inputFrames)
        let raw = Unmanaged.passUnretained(ctx).toOpaque()
        try? FileManager.default.removeItem(at: url)
        // 查询编码器实际输出格式
        var actualFmt = AudioStreamBasicDescription()
        var fmtSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let qst = AudioConverterGetProperty(c, kAudioConverterCurrentOutputStreamDescription, &fmtSize, &actualFmt)
        if qst == noErr { outputASBD = actualFmt }

        var af: AudioFileID?
        let fst = AudioFileCreateWithURL(url as CFURL, fileType, &outputASBD, .eraseFile, &af)
        guard fst == noErr, let file = af else { return .failure(.message("AudioFileCreate \(fst)")) }

        // 压缩格式（AAC等）必须写入 magic cookie
        var cookieSize: UInt32 = 0
        if AudioConverterGetPropertyInfo(c, kAudioConverterCompressionMagicCookie, &cookieSize, nil) == noErr && cookieSize > 0 {
            var cookie = [UInt8](repeating: 0, count: Int(cookieSize))
            var cs = cookieSize
            if AudioConverterGetProperty(c, kAudioConverterCompressionMagicCookie, &cs, &cookie) == noErr {
                _ = AudioFileSetProperty(file, kAudioFilePropertyMagicCookieData, cs, &cookie)
            }
        }

        let maxP = 4096
        let descs = UnsafeMutableBufferPointer<AudioStreamPacketDescription>.allocate(capacity: maxP)
        let buf = UnsafeMutableRawPointer.allocate(byteCount: maxP * 16, alignment: 4)
        defer { descs.deallocate(); buf.deallocate() }

        var pos: Int64 = 0
        var total = 0
        var writeError: SpikeError?
        while ctx.offset < inputFrames {
            var np = UInt32(maxP)
            var abl = AudioBufferList(
                mNumberBuffers: 1,
                mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(maxP * 16), mData: buf))
            let est = withUnsafeMutablePointer(to: &np) { n in
                withUnsafeMutablePointer(to: &abl) { a in
                    AudioConverterFillComplexBuffer(c, toneFitInputProc, raw, n, a, descs.baseAddress)
                }
            }
            if est != noErr { writeError = .message("FillComplexBuffer \(est)"); break }
            if np == 0 { break }
            var used = 0
            for i in 0..<Int(np) {
                used = max(used, Int(descs[i].mStartOffset) + Int(descs[i].mDataByteSize))
            }
            let wst = AudioFileWritePackets(file, false, UInt32(used), descs.baseAddress, pos, &np, buf)
            if wst != noErr { writeError = .message("WritePackets \(wst)"); break }
            pos += Int64(np)
            total += Int(np)
        }
        // 必须在 probe 之前关闭文件
        AudioFileClose(file)
        if let e = writeError { return .failure(e) }
        return .success(total)
    }

    static func encodeSilence(inputFrames: Int, outputASBD: inout AudioStreamBasicDescription,
                              fileType: AudioFileTypeID, to url: URL) -> Result<(packets: Int, info: ToneInfo), SpikeError> {
        let total: Int
        switch writeSilenceFile(inputFrames: inputFrames, outputASBD: &outputASBD, fileType: fileType, to: url) {
        case .success(let n): total = n
        case .failure(let e): return .failure(e)
        }
        // 此刻文件已关闭，probe 能读到完整文件
        switch probe(url: url) {
        case .success(let info): return .success((total, info))
        case .failure(let e): return .failure(.message("probe \(e)"))
        }
    }
}

// MARK: - Diagnostic view

struct SpikeView: View {
    @State private var lines: [String] = [
        "ToneFit Spike v0.3 — 等待运行",
        "点右上角 Run 开始诊断，然后截图发回。",
        ""
    ]
    @State private var running = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(lines.indices, id: \.self) { i in
                        Text(lines[i])
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(color(for: lines[i]))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding()
            }
            .navigationTitle("ToneFit Spike")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Run") { run() }.disabled(running)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Copy") {
                        UIPasteboard.general.string = lines.joined(separator: "\n")
                    }
                }
            }
        }
    }

    private func color(for line: String) -> Color {
        if line.hasPrefix("PASS") || line.hasPrefix("OK") { return .green }
        if line.hasPrefix("FAIL") || line.hasPrefix("ERROR") { return .red }
        if line.hasPrefix("===") { return .blue }
        return .primary
    }

    private func log(_ s: String) {
        DispatchQueue.main.async { lines.append(s) }
    }

    private func run() {
        running = true
        lines = []
        DispatchQueue.global(qos: .userInitiated).async {
            let os = UIDevice.current.systemVersion
            let model = UIDevice.current.model
            log("=== DEVICE ===")
            log("iOS \(os) | \(model)")
            log("kAudioFormatOpus = \(kAudioFormatOpus)")
            log("")

            // Test 1: encoder availability
            log("=== TEST 1: Encoder availability ===")
            let pcm = SpikeAudio.pcmASBD()
            var opus = SpikeAudio.opusASBD()
            var aac = SpikeAudio.aacASBD()
            let opusSt = SpikeAudio.encoderStatus(from: pcm, to: opus)
            log(opusSt == noErr ? "PASS  AudioConverterNew PCM->Opus = noErr (0)"
                                : "FAIL  AudioConverterNew PCM->Opus = \(opusSt)")
            let aacSt = SpikeAudio.encoderStatus(from: SpikeAudio.pcmASBD(rate: 44100), to: aac)
            log(aacSt == noErr ? "PASS  AudioConverterNew PCM->AAC = noErr (0)"
                               : "FAIL  AudioConverterNew PCM->AAC = \(aacSt)")
            log("")

            // Test 2: generate Opus silence at several input lengths
            log("=== TEST 2: Opus silence generation ===")
            let dir = FileManager.default.temporaryDirectory
            for frames in [72000, 72960] {
                let url = dir.appendingPathComponent("tonefit-\(frames).caf")
                let r = SpikeAudio.encodeSilence(inputFrames: frames, outputASBD: &opus,
                                                 fileType: kAudioFileCAFType, to: url)
                switch r {
                case .success(let (packets, info)):
                    log("PASS  in=\(frames)f (\(String(format: "%.3f", Double(frames)/48000))s) -> \(packets) pkts, \(info.formatName) \(Int(info.sampleRate))Hz, \(String(format: "%.3f", info.duration))s, \(info.framesPerPacket)f/pkt")
                case .failure(let e):
                    log("FAIL  in=\(frames)f -> \(e.localizedDescription)")
                }
            }
            log("")

            // Test 3: generate AAC silence (Start tone format) — with magic cookie fix
            log("=== TEST 3: AAC silence generation (cookie fix) ===")
            for frames in [70000, 71382, 72960] {
                let aacURL = dir.appendingPathComponent("tonefit-start-\(frames).m4a")
                let ar = SpikeAudio.encodeSilence(inputFrames: frames, outputASBD: &aac,
                                                  fileType: kAudioFileM4AType, to: aacURL)
                switch ar {
                case .success(let (packets, info)):
                    log("PASS  in=\(frames)f (\(String(format: "%.3f", Double(frames)/44100))s) -> \(packets) pkts, \(info.formatName) \(Int(info.sampleRate))Hz, AV=\(String(format: "%.4f", info.duration))s")
                case .failure(let e):
                    log("FAIL  in=\(frames)f -> \(e.localizedDescription)")
                }
            }
            log("")

            // Test 4: probe embedded reference sample if present
            log("=== TEST 4: Reference sample probe ===")
            if let ref = Bundle.main.url(forResource: "ref-stop", withExtension: "caf") {
                switch SpikeAudio.probe(url: ref) {
                case .success(let info):
                    log("PASS  ref-stop: \(info.formatName) \(Int(info.sampleRate))Hz, \(info.packets) pkts, \(String(format: "%.3f", info.duration))s, \(info.framesPerPacket)f/pkt")
                case .failure(let e):
                    log("FAIL  ref-stop: \(e.localizedDescription)")
                }
            } else {
                log("SKIP  ref-stop.caf not bundled")
            }
            log("")
            log("=== DONE — 截图发回 ===")

            DispatchQueue.main.async { running = false }
        }
    }
}
