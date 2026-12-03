//
//  SilenceCache.swift
//  ToneZero
//
//  A per-device cache of the silence this app already produced.
//
//  Why this exists: every device operation is a fresh lockdown session, and a
//  read is worse than a write because it moves the tone out of its folder and
//  has to put it back. A full silence run is therefore seven round trips
//  (probe + three reads + one write + three read-back reads), which is long
//  enough that the app had to run in the foreground — and a locked device
//  refuses to bring an app to the foreground.
//
//  The bytes do not change between runs. This cache keeps the exact three
//  files that made *this* device silent, so a later run can write them in one
//  round trip without reading anything. That is the only way the silence
//  action can finish inside a background budget.
//
//  It is deliberately not the fixed bundled file that tools of this kind used
//  to ship: silence has to match the original's codec, sample rate, channels
//  and duration, and a mismatched file can disable call recording. The cache
//  is per device and is invalidated whenever the device could have rebuilt its
//  tones underneath us.
//

import Foundation

/// One tone in the cache.
struct SilenceCacheEntry: Codable, Equatable {
    let name: String
    let silenceHash: String
    let silenceBytes: Int
    /// Hash of the original this silence replaced. Empty when the slot was
    /// already silent before the cache was written — then these bytes are
    /// simply "what works on this device", with no original to compare to.
    let sourceHash: String
}

/// The manifest written next to the cached files.
struct SilenceCacheManifest: Codable, Equatable {
    let format: Int
    let createdAt: Date
    let osBuild: String
    let language: String
    let generatorVersion: Int
    let entries: [SilenceCacheEntry]
}

/// A validated cache, ready to write.
struct SilenceCacheSnapshot {
    let tones: [AirliftToneFile]
    let createdAt: Date
}

/// Why the cache cannot be used. Every case maps to one sentence the Shortcut
/// result can carry, so a failed background run explains itself instead of
/// just saying "failed".
enum SilenceCacheFailure: Equatable {
    /// The app has never completed a silence run on this device.
    case missing
    /// iOS may have rebuilt the tones since the cache was written.
    case environmentChanged(String)
    /// A required tone has no cached file.
    case incomplete(String)
    /// The manifest or a cached file does not match its recorded hash.
    case damaged(String)

    var message: String {
        switch self {
        case .missing:
            return String(localized: "not generated yet")
        case .environmentChanged(let detail):
            return detail
        case .incomplete(let name):
            return String(format: String(localized: "missing %@"), name)
        case .damaged(let name):
            return String(format: String(localized: "damaged: %@"), name)
        }
    }
}

enum SilenceCacheState {
    case ready(SilenceCacheSnapshot)
    case unusable(SilenceCacheFailure)
}

/// What the app shows about the cache.
///
/// The UI needs a one-line answer to "can a locked-screen run work right now",
/// and until this existed the only way to find out was to run the action and
/// read the log — which is exactly what a user cannot do on a phone.
enum SilenceCacheSummary: Equatable {
    /// No run has ever completed on this device.
    case missing
    /// Usable, with the age of the bytes that would be written.
    case ready(files: Int, createdAt: Date)
    /// Present but unusable, with the reason in user-facing words.
    case stale(String)

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

/// Files live in Application Support rather than Documents: they are derived
/// data, they must not show up next to the user's backups, and they must not
/// be mistaken for one.
enum SilenceCache {

    /// Bump when the generator's output for the same input changes. It is part
    /// of the validity key, so an old cache is never written by new code.
    static let generatorVersion = 1

    private static let formatVersion = 1
    private static let manifestName = "manifest.json"

    private static var directory: URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        )[0]
        return base.appendingPathComponent("ToneZeroSilenceCache", isDirectory: true)
    }

    /// The two values that decide whether iOS could have rebuilt the tones
    /// since the cache was written: an OS update and a system language change
    /// both make iOS regenerate them. The app's own version is not part of the
    /// key — `generatorVersion` covers the code instead, so an ordinary app
    /// update does not force a foreground run.
    private static var currentEnvironment: (build: String, language: String) {
        let build = SystemCompatibility.currentBuild
            ?? SystemCompatibility.currentVersionDescription
        // `preferredLanguages` follows a per-app language override as well as
        // the system one. That can invalidate the cache without a rebuild;
        // the cost is one foreground run, so it errs on the safe side.
        let language = Locale.preferredLanguages.first ?? "en"
        return (build, language)
    }

    // MARK: - Writing

    /// Saves the silence that was just written to the device.
    ///
    /// `tones` is `(name, silence, sourceHash)`; `sourceHash` is empty when the
    /// slot was already silent, because there is no original to compare
    /// against. The caller in `CallRecordingToneService` saves every slot or
    /// none, so a gap should never be written here — `load` still reports one
    /// as incomplete, because a cache left by an older build may have it.
    static func save(tones: [(name: String, silence: Data, sourceHash: String?)]) throws {
        guard !tones.isEmpty else { return }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        let environment = currentEnvironment
        var entries: [SilenceCacheEntry] = []
        for tone in tones {
            let url = directory.appendingPathComponent(tone.name)
            try tone.silence.write(to: url, options: .atomic)
            entries.append(
                SilenceCacheEntry(
                    name: tone.name,
                    silenceHash: SilenceGenerator.sha256(tone.silence),
                    silenceBytes: tone.silence.count,
                    sourceHash: tone.sourceHash ?? ""
                )
            )
        }

        let manifest = SilenceCacheManifest(
            format: formatVersion,
            createdAt: Date(),
            osBuild: environment.build,
            language: environment.language,
            generatorVersion: generatorVersion,
            entries: entries
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(manifest)
            .write(to: directory.appendingPathComponent(manifestName), options: .atomic)

        prune(keeping: Set(entries.map(\.name)))
    }

    /// Drops cached files the manifest no longer mentions, so a tone that
    /// stopped existing on a new iOS release cannot leave a stale file behind.
    private static func prune(keeping names: Set<String>) {
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(atPath: directory.path) else { return }
        for name in contents where name != manifestName && !names.contains(name) {
            try? fm.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    // MARK: - Reading

    /// Loads and validates the cache.
    ///
    /// `requiredNames` are the tones without which a write must not happen;
    /// an optional tone may be absent. `allowedNames` keeps a manifest written
    /// by an older build from pushing a file name this build no longer manages
    /// into the system folder. The check is entirely local — three small files,
    /// three hashes — so it costs no device round trip.
    static func load(requiredNames: [String], allowedNames: Set<String>) -> SilenceCacheState {
        let fm = FileManager.default
        let manifestURL = directory.appendingPathComponent(manifestName)
        guard fm.fileExists(atPath: manifestURL.path) else {
            return .unusable(.missing)
        }

        let manifest: SilenceCacheManifest
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            manifest = try decoder.decode(
                SilenceCacheManifest.self, from: Data(contentsOf: manifestURL)
            )
        } catch {
            return .unusable(.damaged(manifestName))
        }

        guard manifest.format == formatVersion,
              manifest.generatorVersion == generatorVersion else {
            return .unusable(.environmentChanged(String(localized: "the app's silence generator changed")))
        }

        let environment = currentEnvironment
        if manifest.osBuild != environment.build {
            return .unusable(.environmentChanged(String(localized: "the system was updated")))
        }
        if manifest.language != environment.language {
            return .unusable(.environmentChanged(String(localized: "the system language changed")))
        }

        var byName: [String: SilenceCacheEntry] = [:]
        for entry in manifest.entries {
            byName[entry.name] = entry
        }

        // Every tone the manifest knows about is written, not just the required
        // ones: the full run wrote all of them, and a leftover audible tone is
        // exactly what this action exists to remove. A file that no longer
        // matches its hash is dropped when it is optional and fatal when it is
        // not — a partial silence reported as success would be a lie.
        var tones: [AirliftToneFile] = []
        for entry in manifest.entries {
            guard allowedNames.contains(entry.name) else { continue }
            guard let data = try? Data(contentsOf: directory.appendingPathComponent(entry.name)) else {
                if requiredNames.contains(entry.name) {
                    return .unusable(.incomplete(entry.name))
                }
                continue
            }
            guard data.count == entry.silenceBytes,
                  SilenceGenerator.sha256(data) == entry.silenceHash else {
                if requiredNames.contains(entry.name) {
                    return .unusable(.damaged(entry.name))
                }
                continue
            }
            tones.append(AirliftToneFile(name: entry.name, data: data))
        }
        for name in requiredNames where byName[name] == nil {
            return .unusable(.incomplete(name))
        }
        guard !tones.isEmpty else { return .unusable(.incomplete(requiredNames.first ?? "tones")) }

        return .ready(SilenceCacheSnapshot(tones: tones, createdAt: manifest.createdAt))
    }

    static func clear() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Exposed so the diagnostics screen can say where the bytes are. The
    /// folder is deliberately outside Documents: it is rebuilt data, not a
    /// user file, and it must never be mistaken for the original backup.
    static var directoryPath: String { directory.path }

    // MARK: - Status

    /// A display-only view of the cache.
    ///
    /// It reads the manifest and recomputes the environment key, but does not
    /// hash the tone files: the main screen calls this on every refresh, and
    /// hashing three files to draw one line would be wasteful. `load` remains
    /// the authority at write time, so this can only ever under-promise.
    static func summary() -> SilenceCacheSummary {
        let manifestURL = directory.appendingPathComponent(manifestName)
        guard let data = try? Data(contentsOf: manifestURL) else {
            return .missing
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let manifest = try? decoder.decode(SilenceCacheManifest.self, from: data) else {
            return .stale(String(localized: "unreadable"))
        }
        guard manifest.format == formatVersion,
              manifest.generatorVersion == generatorVersion else {
            return .stale(String(localized: "the app's silence generator changed"))
        }
        let environment = currentEnvironment
        if manifest.osBuild != environment.build {
            return .stale(String(localized: "the system was updated"))
        }
        if manifest.language != environment.language {
            return .stale(String(localized: "the system language changed"))
        }
        return .ready(files: manifest.entries.count, createdAt: manifest.createdAt)
    }

    // MARK: - Journal

    /// One log line with the cache's age and key, written on launch so an
    /// exported log explains why a background run did or did not use it.
    static func describe() -> String {
        let manifestURL = directory.appendingPathComponent(manifestName)
        guard let data = try? Data(contentsOf: manifestURL) else {
            return "silence cache: none"
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let manifest = try? decoder.decode(SilenceCacheManifest.self, from: data) else {
            return "silence cache: unreadable"
        }
        let age = Int(Date().timeIntervalSince(manifest.createdAt) / 60)
        return "silence cache: \(manifest.entries.count) tones, \(age) min old, "
            + "os=\(manifest.osBuild), lang=\(manifest.language), gen=\(manifest.generatorVersion)"
    }
}
