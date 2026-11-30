import Foundation
import AudioToolbox
import AVFoundation
import CryptoKit

// MARK: - Errors

enum SilenceGenerationError: LocalizedError {
    case unreadableOriginal(String)
    case unsupportedFormat(String)
    case probeFailed(String)
    case generationFailed(String)
    case zeroDuration(String)

    var errorDescription: String? {
        switch self {
        case .unreadableOriginal(let n): return "Cannot read original tone: \(n)"
        case .unsupportedFormat(let f): return "Unsupported tone format: \(f)"
        case .probeFailed(let m): return "Tone probe failed: \(m)"
        case .generationFailed(let m): return "Silence generation failed: \(m)"
        case .zeroDuration(let n): return "Zero duration in original tone: \(n)"
        }
    }
}

// MARK: - Spec

struct ToneSpec {
    var formatID: UInt32 = 0
    var sampleRate: Double = 0
    var channels: UInt32 = 1
    var framesPerPacket: UInt32 = 0
    var packetCount: Int = 0
    var duration: Double = 0
    var fileType: AudioFileTypeID = 0

    var formatName: String {
        let c = [
            UInt8((formatID >> 24) & 0xff), UInt8((formatID >> 16) & 0xff),
            UInt8((formatID >> 8) & 0xff), UInt8(formatID & 0xff)
        ]
        return String(bytes: c, encoding: .ascii) ?? "0x\(String(format: "%08x", formatID))"
    }

    /// Fields that decide whether silence built from one tone can stand in for
    /// another. Duration is deliberately excluded: encoder priming makes it
    /// vary by milliseconds between otherwise identical renders, and treating
    /// that as a format change would recreate the false alarm this comparison
    /// exists to remove. It is still measured and shown, just not gated on.
    static func differences(_ lhs: ToneSpec, _ rhs: ToneSpec) -> [String] {
        var out: [String] = []
        if lhs.formatID != rhs.formatID {
            out.append(String(format: String(localized: "format (%@ → %@)"), lhs.formatName, rhs.formatName))
        }
        if lhs.sampleRate != rhs.sampleRate {
            out.append(String(format: String(localized: "sample rate (%d → %d Hz)"), Int(lhs.sampleRate), Int(rhs.sampleRate)))
        }
        if lhs.channels != rhs.channels {
            out.append(String(format: String(localized: "channels (%d → %d)"), lhs.channels, rhs.channels))
        }
        if lhs.framesPerPacket != rhs.framesPerPacket {
            out.append(String(format: String(localized: "frames per packet (%d → %d)"), lhs.framesPerPacket, rhs.framesPerPacket))
        }
        return out
    }
}

// MARK: - Converter callback context

private final class SilenceContext {
    var pcm: [Int16]
    var offset = 0
    init(frames: Int) { pcm = [Int16](repeating: 0, count: frames) }
}

private func silenceInputProc(
    _ converter: AudioConverterRef,
    _ ioNumberDataPackets: UnsafeMutablePointer<UInt32>,
    _ ioData: UnsafeMutablePointer<AudioBufferList>,
    _ outDataPacketDescription: UnsafeMutablePointer<UnsafeMutablePointer<AudioStreamPacketDescription>?>?,
    _ inUserData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let raw = inUserData else { return OSStatus(-1) }
    let ctx = Unmanaged<SilenceContext>.fromOpaque(raw).takeUnretainedValue()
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

// MARK: - Generator

enum SilenceGenerator {

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func pcmASBD(rate: Double) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2,
            mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
    }

    private static func targetASBD(for spec: ToneSpec) -> AudioStreamBasicDescription {
        switch spec.formatID {
        case kAudioFormatOpus:
            return AudioStreamBasicDescription(
                mSampleRate: spec.sampleRate, mFormatID: kAudioFormatOpus, mFormatFlags: 0,
                mBytesPerPacket: 0, mFramesPerPacket: 960, mBytesPerFrame: 0,
                mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
        case kAudioFormatMPEG4AAC:
            return AudioStreamBasicDescription(
                mSampleRate: spec.sampleRate, mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: 0,
                mBytesPerPacket: 0, mFramesPerPacket: 1024, mBytesPerFrame: 0,
                mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
        default:
            return pcmASBD(rate: spec.sampleRate)
        }
    }

    /// Probe a tone file on disk.
    static func probe(url: URL) -> Result<ToneSpec, SilenceGenerationError> {
        var af: AudioFileID?
        let st = AudioFileOpenURL(url as CFURL, .readPermission, 0, &af)
        guard st == noErr, let file = af else {
            return .failure(.probeFailed("AudioFileOpenURL \(st)"))
        }
        defer { AudioFileClose(file) }
        var asbd = AudioStreamBasicDescription()
        var sz = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let pst = AudioFileGetProperty(file, kAudioFilePropertyDataFormat, &sz, &asbd)
        guard pst == noErr else { return .failure(.probeFailed("GetProperty(format) \(pst)")) }
        var packets: UInt64 = 0
        sz = UInt32(MemoryLayout<UInt64>.size)
        _ = AudioFileGetProperty(file, kAudioFilePropertyAudioDataPacketCount, &sz, &packets)
        var spec = ToneSpec()
        spec.formatID = asbd.mFormatID
        spec.sampleRate = asbd.mSampleRate
        spec.channels = asbd.mChannelsPerFrame
        spec.framesPerPacket = asbd.mFramesPerPacket
        spec.packetCount = Int(packets)
        if asbd.mSampleRate > 0 && asbd.mFramesPerPacket > 0 {
            spec.duration = Double(packets) * Double(asbd.mFramesPerPacket) / asbd.mSampleRate
        }
        let asset = AVURLAsset(url: url)
        if asset.duration.timescale > 0 {
            let d = CMTimeGetSeconds(asset.duration)
            if d.isFinite && d > 0 { spec.duration = d }
        }
        return .success(spec)
    }

    /// Probe a tone held in memory. Used by the safety gate, which compares
    /// the current original with its backup without a second device read.
    static func probe(_ data: Data, pathExtension: String) -> Result<ToneSpec, SilenceGenerationError> {
        guard data.count > 32 else { return .failure(.probeFailed("tone too short")) }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("tonezero-probe-\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else {
            return .failure(.probeFailed("cannot create temp folder"))
        }
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("tone.\(pathExtension.isEmpty ? "caf" : pathExtension)")
        guard (try? data.write(to: url)) != nil else {
            return .failure(.probeFailed("cannot write temp tone"))
        }
        return probe(url: url)
    }

    /// Write a silence file; returns packet count. All AudioFile/Converter handles closed on return.
    private static func writeSilenceFile(
        inputFrames: Int,
        outputASBD: inout AudioStreamBasicDescription,
        fileType: AudioFileTypeID,
        to url: URL
    ) -> Result<Int, SilenceGenerationError> {
        var pcm = pcmASBD(rate: outputASBD.mSampleRate)
        var conv: AudioConverterRef?
        let cst = AudioConverterNew(&pcm, &outputASBD, &conv)
        guard cst == noErr, let c = conv else {
            return .failure(.generationFailed("AudioConverterNew \(cst)"))
        }
        defer { AudioConverterDispose(c) }

        let ctx = SilenceContext(frames: inputFrames)
        let raw = Unmanaged.passUnretained(ctx).toOpaque()
        try? FileManager.default.removeItem(at: url)
        var actualFmt = AudioStreamBasicDescription()
        var fmtSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        if AudioConverterGetProperty(c, kAudioConverterCurrentOutputStreamDescription, &fmtSize, &actualFmt) == noErr {
            outputASBD = actualFmt
        }
        var af: AudioFileID?
        let fst = AudioFileCreateWithURL(url as CFURL, fileType, &outputASBD, .eraseFile, &af)
        guard fst == noErr, let file = af else {
            return .failure(.generationFailed("AudioFileCreate \(fst)"))
        }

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
        var writeError: SilenceGenerationError?
        while ctx.offset < inputFrames {
            var np = UInt32(maxP)
            var abl = AudioBufferList(
                mNumberBuffers: 1,
                mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(maxP * 16), mData: buf))
            let est = withUnsafeMutablePointer(to: &np) { n in
                withUnsafeMutablePointer(to: &abl) { a in
                    AudioConverterFillComplexBuffer(c, silenceInputProc, raw, n, a, descs.baseAddress)
                }
            }
            if est != noErr { writeError = .generationFailed("FillComplexBuffer \(est)"); break }
            if np == 0 { break }
            var used = 0
            for i in 0..<Int(np) {
                used = max(used, Int(descs[i].mStartOffset) + Int(descs[i].mDataByteSize))
            }
            let wst = AudioFileWritePackets(file, false, UInt32(used), descs.baseAddress, pos, &np, buf)
            if wst != noErr { writeError = .generationFailed("WritePackets \(wst)"); break }
            pos += Int64(np)
            total += Int(np)
        }
        AudioFileClose(file)
        if let e = writeError { return .failure(e) }
        return .success(total)
    }

    /// Generate silence data matching the original tone's exact format and duration.
    /// - Parameters:
    ///   - original: raw bytes of the original tone read from the device
    ///   - pathExtension: original file extension ("m4a" or "caf"), used as a file-type hint
    static func generateSilence(matching original: Data, pathExtension: String) throws -> Data {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("tonezero-gen-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let originalURL = tmp.appendingPathComponent("original.\(pathExtension)")
        try original.write(to: originalURL)
        guard FileManager.default.fileExists(atPath: originalURL.path) else {
            throw SilenceGenerationError.unreadableOriginal(pathExtension)
        }

        var spec: ToneSpec
        switch probe(url: originalURL) {
        case .success(let s): spec = s
        case .failure(let e): throw e
        }

        guard spec.formatID == kAudioFormatOpus || spec.formatID == kAudioFormatMPEG4AAC else {
            throw SilenceGenerationError.unsupportedFormat(spec.formatName)
        }
        guard spec.duration > 0, spec.sampleRate > 0 else {
            throw SilenceGenerationError.zeroDuration(spec.formatName)
        }

        let inputFrames = Int((spec.duration * spec.sampleRate).rounded())
        var outASBD = targetASBD(for: spec)
        let fileType: AudioFileTypeID = spec.formatID == kAudioFormatOpus
            ? kAudioFileCAFType : kAudioFileM4AType
        let outURL = tmp.appendingPathComponent(
            spec.formatID == kAudioFormatOpus ? "silence.caf" : "silence.m4a")

        switch writeSilenceFile(inputFrames: inputFrames, outputASBD: &outASBD,
                                fileType: fileType, to: outURL) {
        case .failure(let e): throw e
        case .success: break
        }
        guard let data = try? Data(contentsOf: outURL) else {
            throw SilenceGenerationError.generationFailed("read back generated file")
        }
        return data
    }
}
