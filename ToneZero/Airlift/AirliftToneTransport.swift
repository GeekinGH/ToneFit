import AirliftFFI
import Darwin
import Foundation

/// `RTLD_DEFAULT` is a C macro (`((void *) -2)`) that Swift cannot import from
/// the iOS SDK (`dlfcn.h` reports it as "structure not supported"). The value is
/// platform-stable and well documented, so produce the Swift equivalent on
/// demand. A plain global constant would be flagged as non-Sendable by strict
/// concurrency, so this is a small factory function instead.
private func rtlDefaultHandle() -> UnsafeMutableRawPointer? {
    UnsafeMutableRawPointer(bitPattern: -2)
}

struct AirliftToneFile: Sendable {
    let name: String
    let data: Data
}

/// Serializes the blocking AirLift calls and keeps the file-protocol details
/// out of the SwiftUI layer. The native library still does the sandbox escape;
/// this type only supplies the two disclosure files and moves the bytes across
/// the C boundary.
actor AirliftToneTransport {
    static let shared = AirliftToneTransport()

    private static let targetDirectory = "/var/mobile/Library/CallServices/Greetings/default"

    private typealias ExploitReadFileFn = @convention(c) (
        UnsafePointer<CChar>?,
        UnsafePointer<CChar>?,
        (@convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?) -> Void)?,
        UnsafeMutableRawPointer?,
        UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
        UnsafeMutablePointer<Int>?,
        UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
    ) -> Int32

    private typealias BytesFreeFn = @convention(c) (UnsafeMutablePointer<UInt8>?, Int) -> Void

    /// `al_exploit_read_files` returns a JSON array, one entry per requested
    /// path: `{"ok":"<base64>"}` or `{"error":"<reason>"}`. It is loaded by
    /// `dlsym` so an older native library (one without batch read) can be
    /// detected and the caller can fall back to one-at-a-time reads.
    private typealias ReadFilesFn = @convention(c) (
        UnsafePointer<CChar>?,
        UnsafePointer<CChar>?,
        (@convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?) -> Void)?,
        UnsafeMutableRawPointer?,
        UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?,
        UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
    ) -> Int32

    enum BatchReadResult {
        case data(Data)
        case failure(String)
    }

    /// Whether this build's native library supports reading several files in
    /// one AirTraffic session. Checked on demand so an old library is never
    /// assumed to have the symbol.
    static var supportsBatchRead: Bool {
        dlsym(rtlDefaultHandle(), "al_exploit_read_files") != nil
    }

    func read(path: String, pairingPath: String) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let data = try Self.readSync(path: path, pairingPath: pairingPath)
                    continuation.resume(returning: data)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Reads several paths in one AirTraffic session. Each path gets its own
    /// result: a missing optional file does not fail the others. Throws only
    /// for a batch-level failure or an unavailable symbol.
    func readBatch(paths: [String], pairingPath: String) async throws -> [BatchReadResult] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let results = try Self.readBatchSync(paths: paths, pairingPath: pairingPath)
                    continuation.resume(returning: results)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func write(files: [AirliftToneFile], pairingPath: String) async throws {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try Self.writeSync(files: files, pairingPath: pairingPath)
                    continuation.resume(returning: ())
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func readSync(path: String, pairingPath: String) throws -> Data {
        guard let symbol = dlsym(rtlDefaultHandle(), "al_exploit_read_file") else {
            throw CallRecordingToneError.airliftUnavailable
        }
        let readFile = unsafeBitCast(symbol, to: ExploitReadFileFn.self)

        var output: UnsafeMutablePointer<UInt8>?
        var outputLength = 0
        var outputError: UnsafeMutablePointer<CChar>?
        let result = pairingPath.withCString { pairingCString in
            path.withCString { pathCString in
                readFile(
                    pairingCString,
                    pathCString,
                    ToneZeroLog.ffiCallback,
                    nil,
                    &output,
                    &outputLength,
                    &outputError
                )
            }
        }

        let message = outputError.map { String(cString: $0) }
        if let outputError {
            al_string_free(outputError)
        }

        guard result == 0 else {
            throw CallRecordingToneError.airliftFailed(message ?? "AirLift read failed (\(result)).")
        }
        guard let output else {
            throw CallRecordingToneError.airliftFailed("AirLift returned no data for \(path).")
        }
        defer { freeBytes(output, length: outputLength) }
        return Data(bytes: output, count: outputLength)
    }

    private static func readBatchSync(paths: [String], pairingPath: String) throws -> [BatchReadResult] {
        guard let symbol = dlsym(rtlDefaultHandle(), "al_exploit_read_files") else {
            throw CallRecordingToneError.airliftUnavailable
        }
        let readFiles = unsafeBitCast(symbol, to: ReadFilesFn.self)

        let pathsJSON = try JSONSerialization.data(withJSONObject: paths)
        let pathsString = String(decoding: pathsJSON, as: UTF8.self)

        var outputJSON: UnsafeMutablePointer<CChar>?
        var outputError: UnsafeMutablePointer<CChar>?
        let result = pairingPath.withCString { pairingCString in
            pathsString.withCString { pathsCString in
                readFiles(
                    pairingCString,
                    pathsCString,
                    ToneZeroLog.ffiCallback,
                    nil,
                    &outputJSON,
                    &outputError
                )
            }
        }

        let message = outputError.map { String(cString: $0) }
        if let outputError { al_string_free(outputError) }

        guard result == 0 else {
            throw CallRecordingToneError.airliftFailed(message ?? "AirLift batch read failed (\(result)).")
        }
        guard let outputJSON else {
            throw CallRecordingToneError.airliftFailed("AirLift batch read returned no result.")
        }
        let jsonString = String(cString: outputJSON)
        al_string_free(outputJSON)

        guard let raw = jsonString.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: raw) as? [[String: Any]],
              array.count == paths.count else {
            throw CallRecordingToneError.airliftFailed("AirLift batch read returned a malformed result.")
        }

        return array.map { entry in
            if let reason = entry["error"] as? String {
                return .failure(reason)
            }
            if let encoded = entry["ok"] as? String,
               let data = Data(base64Encoded: encoded) {
                return .data(data)
            }
            return .failure("unknown batch read result")
        }
    }

    private static func writeSync(files: [AirliftToneFile], pairingPath: String) throws {
        let stagingDirectory = FileManager.default.temporaryDirectory
            .appending(path: "ToneZero-Airlift-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stagingDirectory) }

        for file in files {
            try file.data.write(
                to: stagingDirectory.appending(path: file.name),
                options: .atomic
            )
        }

        var outputError: UnsafeMutablePointer<CChar>?
        let result = pairingPath.withCString { pairingCString in
            stagingDirectory.path.withCString { sourceCString in
                targetDirectory.withCString { targetCString in
                    al_exploit_write_dir(
                        pairingCString,
                        sourceCString,
                        targetCString,
                        ToneZeroLog.ffiCallback,
                        nil,
                        &outputError
                    )
                }
            }
        }

        let message = outputError.map { String(cString: $0) }
        if let outputError {
            al_string_free(outputError)
        }

        guard result == 0 else {
            throw CallRecordingToneError.airliftFailed(message ?? "AirLift write failed (\(result)).")
        }
    }

    private static func freeBytes(_ pointer: UnsafeMutablePointer<UInt8>, length: Int) {
        guard let symbol = dlsym(rtlDefaultHandle(), "al_bytes_free") else { return }
        let freeBytes = unsafeBitCast(symbol, to: BytesFreeFn.self)
        freeBytes(pointer, length)
    }
}
