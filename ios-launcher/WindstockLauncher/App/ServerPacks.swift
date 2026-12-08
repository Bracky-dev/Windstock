import Compression
import CryptoKit
import Foundation
import UIKit

// The full launcher carries both game clients (0.35 and the 0.67 client that
// 0.71 uses) but NO Python servers: each server is a zip on GitHub that the
// Server tab downloads, verifies and unpacks into
// Documents/Windstock/servers/<id>/ -- WSPaths.pythonServerDir then points
// there. The lite launcher never touches any of this.
//
// Updates ride the same path: the manifest (servers.json) says which version
// each pack is on, and a pack whose sha256 differs from the installed one is
// "update available". Only the servers can be updated in place; the app's own
// binary (the Swift UI, the games, the tweaks) is code iOS will only load from
// a fresh install or a SideStore refresh, so for that the manifest carries a
// build number and the launcher shows a banner pointing at the download.

struct ServerPackEntry: Codable, Identifiable, Hashable {
    let id: String              // "035" | "071"
    let name: String
    let blurb: String?
    let version: String
    /// Relative to the manifest's own URL.
    let file: String
    let bytes: Int64
    let sha256: String
}

private struct ServerManifest: Codable {
    struct Launcher: Codable { let build: String; let url: String }
    let format: Int
    let servers: [ServerPackEntry]
    let launcher: Launcher?
}

struct InstalledServerPack: Codable, Equatable {
    let id: String
    let version: String
    let sha256: String
}

/// A just-enough ZIP reader (stored + deflate, no zip64, no encryption): the
/// packs are made by tools/make_server_packs.sh and no entry is anywhere near 4 GB.
enum MiniZip {
    struct ZipError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private static func u16(_ d: Data, _ o: Int) -> Int {
        Int(d[d.startIndex + o]) | Int(d[d.startIndex + o + 1]) << 8
    }
    private static func u32(_ d: Data, _ o: Int) -> Int {
        u16(d, o) | u16(d, o + 2) << 16
    }

    static func extract(_ zip: URL, to dest: URL, progress: (Double) -> Void) throws {
        let data = try Data(contentsOf: zip, options: .alwaysMapped)
        guard data.count > 22 else { throw ZipError(message: "The download is truncated.") }

        // End of central directory: scan back for its signature.
        var eocd = -1
        var i = data.count - 22
        let stop = max(0, data.count - 22 - 65_535)
        while i >= stop {
            if u32(data, i) == 0x0605_4b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError(message: "Not a zip file.") }
        let count = u16(data, eocd + 10)
        var cd = u32(data, eocd + 16)

        let fm = FileManager.default
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)

        for n in 0..<count {
            guard cd + 46 <= data.count, u32(data, cd) == 0x0201_4b50 else {
                throw ZipError(message: "Damaged zip directory.")
            }
            let method = u16(data, cd + 10)
            let csize = u32(data, cd + 20)
            let usize = u32(data, cd + 24)
            let nameLen = u16(data, cd + 28)
            let extraLen = u16(data, cd + 30)
            let commentLen = u16(data, cd + 32)
            let local = u32(data, cd + 42)
            let nameData = data.subdata(in: (data.startIndex + cd + 46)..<(data.startIndex + cd + 46 + nameLen))
            let name = String(decoding: nameData, as: UTF8.self)
            cd += 46 + nameLen + extraLen + commentLen

            // Never write outside the destination.
            guard !name.hasPrefix("/"), !name.split(separator: "/").contains("..") else {
                throw ZipError(message: "Unsafe path in the zip: \(name)")
            }
            let target = dest.appendingPathComponent(name)
            if name.hasSuffix("/") {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }

            guard local + 30 <= data.count, u32(data, local) == 0x0403_4b50 else {
                throw ZipError(message: "Damaged zip entry: \(name)")
            }
            let start = local + 30 + u16(data, local + 26) + u16(data, local + 28)
            guard start + csize <= data.count else { throw ZipError(message: "Truncated entry: \(name)") }
            let packed = data.subdata(in: (data.startIndex + start)..<(data.startIndex + start + csize))

            let out: Data
            switch method {
            case 0:
                out = packed
            case 8:
                if usize == 0 {
                    out = Data()
                } else {
                    var buffer = Data(count: usize)
                    let written = buffer.withUnsafeMutableBytes { dst in
                        packed.withUnsafeBytes { src in
                            compression_decode_buffer(
                                dst.bindMemory(to: UInt8.self).baseAddress!, usize,
                                src.bindMemory(to: UInt8.self).baseAddress!, csize,
                                nil, COMPRESSION_ZLIB)
                        }
                    }
                    guard written == usize else { throw ZipError(message: "Could not unpack \(name).") }
                    out = buffer
                }
            default:
                throw ZipError(message: "Unsupported compression in \(name).")
            }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try out.write(to: target, options: .atomic)
            if n % 40 == 0 { progress(Double(n) / Double(max(count, 1))) }
        }
        progress(1)
    }
}

@MainActor
final class ServerPackStore: ObservableObject {
    static let shared = ServerPackStore()

    enum Phase: Equatable {
        case downloading(Double)
        case installing(Double)
        case failed(String)
    }

    /// What the Server tab lists even before the manifest has loaded.
    static let known: [ServerPackEntry] = [
        ServerPackEntry(id: "035", name: "Pokémon GO 0.35",
                        blurb: "The classic Windstock game.", version: "", file: "",
                        bytes: 0, sha256: ""),
        ServerPackEntry(id: "071", name: "Pokémon GO 0.71",
                        blurb: "New gym system and raids, on the 0.67 client.", version: "", file: "",
                        bytes: 0, sha256: ""),
    ]

    @Published private(set) var entries: [ServerPackEntry] = ServerPackStore.known
    @Published private(set) var installed: [String: InstalledServerPack] = [:]
    @Published private(set) var phases: [String: Phase] = [:]
    @Published private(set) var checkError: String?
    @Published private(set) var checking = false
    /// A newer launcher build exists than the one running (manifest.launcher.build).
    @Published private(set) var newerLauncher: URL?
    /// A pack for the game that is running was replaced on disk; its code is
    /// only picked up when the app starts again.
    @Published private(set) var needsRestart = false

    private var observations: [String: NSKeyValueObservation] = [:]
    private var tasks: [String: URLSessionDownloadTask] = [:]
    private var pendingActivate: String?

    private nonisolated static var root: URL { URL(fileURLWithPath: WSPaths.serversDir, isDirectory: true) }
    private nonisolated static func dir(_ id: String) -> URL { root.appendingPathComponent(id, isDirectory: true) }
    private nonisolated static func newDir(_ id: String) -> URL { root.appendingPathComponent("\(id).new", isDirectory: true) }
    private nonisolated static var manifestCache: URL { root.appendingPathComponent("manifest.json") }

    init() {
        // 0.35's server is built into the launcher now: drop a copy downloaded by an
        // older launcher (its players' data lives in serverDataDir, not here).
        if WSPaths.bundledServerDir != nil {
            for name in ["035", "035.new"] { try? FileManager.default.removeItem(at: Self.root.appendingPathComponent(name)) }
        }
        Self.applyPendingSwaps()
        if let data = try? Data(contentsOf: Self.manifestCache),
           let manifest = try? JSONDecoder().decode(ServerManifest.self, from: data) {
            entries = Self.merged(manifest.servers)
        }
        rescan()
    }

    // MARK: - state

    private static func merged(_ listed: [ServerPackEntry]) -> [ServerPackEntry] {
        known.map { k in listed.first { $0.id == k.id } ?? k }
    }

    func rescan() {
        var found: [String: InstalledServerPack] = [:]
        for entry in Self.known {
            // A deferred update waits in <id>.new until the next start: it counts as installed,
            // otherwise the pack keeps reading "update available" (and auto-update re-downloads it).
            let staged = Self.newDir(entry.id).appendingPathComponent(".pack.json")
            let meta = FileManager.default.fileExists(atPath: staged.path)
                ? staged : Self.dir(entry.id).appendingPathComponent(".pack.json")
            if entry.id == "035", WSPaths.bundledServerDir != nil {
                found[entry.id] = InstalledServerPack(id: entry.id, version: "built in", sha256: "")
                continue
            }
            if WSPaths.packInstalled(forGame: entry.id),
               let data = try? Data(contentsOf: meta),
               let info = try? JSONDecoder().decode(InstalledServerPack.self, from: data) {
                found[entry.id] = info
            } else if WSPaths.packInstalled(forGame: entry.id) {
                found[entry.id] = InstalledServerPack(id: entry.id, version: "?", sha256: "")
            }
        }
        installed = found
    }

    enum Status: Equatable { case notInstalled, upToDate, updateAvailable }

    func status(of entry: ServerPackEntry) -> Status {
        if entry.id == "035", WSPaths.bundledServerDir != nil { return .upToDate }
        guard let have = installed[entry.id] else { return .notInstalled }
        if entry.sha256.isEmpty { return .upToDate }       // manifest not loaded yet
        return have.sha256 == entry.sha256 ? .upToDate : .updateAvailable
    }

    var updatesAvailable: [ServerPackEntry] {
        // Neither game downloads a server any more: 0.35's is built in, 0.71 runs on a PC.
        entries.filter { $0.id != "071" && $0.id != "035" && status(of: $0) == .updateAvailable }
    }

    // MARK: - manifest

    /// Where servers.json and the zips live, most reliable first. The GitHub
    /// release is the source of truth; the website is the same files mirrored.
    private var manifestURLs: [URL] {
        Distribution.serverPackBases.compactMap { URL(string: $0 + "servers.json") }
    }

    /// Fetches the manifest. With `autoUpdate`, installed packs that are behind
    /// are downloaded right away (the Server tab's "Update servers
    /// automatically" switch).
    func refresh(autoUpdate: Bool = false) async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        var lastError = "No connection."
        for url in manifestURLs {
            do {
                var request = URLRequest(url: url, timeoutInterval: 20)
                request.cachePolicy = .reloadIgnoringLocalCacheData
                let (data, response) = try await URLSession.shared.wsData(for: request)
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    lastError = "\(url.host ?? "server") answered \(http.statusCode)."
                    continue
                }
                let manifest = try JSONDecoder().decode(ServerManifest.self, from: data)
                entries = Self.merged(manifest.servers)
                packBase = url.deletingLastPathComponent()
                checkError = nil
                try? FileManager.default.createDirectory(at: Self.root, withIntermediateDirectories: true)
                try? data.write(to: Self.manifestCache, options: .atomic)
                if let launcher = manifest.launcher,
                   launcher.build > Self.runningBuild, let link = URL(string: launcher.url) {
                    newerLauncher = link
                } else {
                    newerLauncher = nil
                }
                WSLog("servers", "manifest from \(url.host ?? "?"): "
                      + entries.map { "\($0.id)=\($0.version)" }.joined(separator: " "))
                if autoUpdate {
                    for entry in updatesAvailable { download(entry) }
                }
                return
            } catch {
                lastError = error.localizedDescription
            }
        }
        checkError = lastError
    }

    private var packBase: URL?

    /// "20261104.0632"-style build of the running launcher (CFBundleVersion).
    static var runningBuild: String {
        Bundle(path: WSPaths.hostBundlePath)?.infoDictionary?["CFBundleVersion"] as? String ?? "0"
    }

    // MARK: - download

    func isBusy(_ id: String) -> Bool {
        if tasks[id] != nil { return true }
        if case .installing = phases[id] { return true }
        return false
    }

    /// `activateWhenDone`: switch the launcher to this game once it is installed.
    func download(_ entry: ServerPackEntry, activateWhenDone: Bool = false) {
        guard tasks[entry.id] == nil, !entry.file.isEmpty else {
            if entry.file.isEmpty { phases[entry.id] = .failed("Check for updates first (no connection to the server list).") }
            return
        }
        if activateWhenDone { pendingActivate = entry.id }
        let bases = packBase.map { [$0] } ?? Distribution.serverPackBases.compactMap { URL(string: $0) }
        startDownload(entry, bases: bases)
    }

    private func startDownload(_ entry: ServerPackEntry, bases: [URL]) {
        guard let base = bases.first, let url = URL(string: entry.file, relativeTo: base)?.absoluteURL else {
            phases[entry.id] = .failed("Could not reach the server list.")
            return
        }
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.root, withIntermediateDirectories: true)
        let part = Self.root.appendingPathComponent("\(entry.id).zip.part")
        phases[entry.id] = .downloading(0)
        WSLog("servers", "downloading \(entry.name) \(entry.version) from \(url.host ?? "?")")

        let task = URLSession.shared.downloadTask(with: url) { [weak self] temp, response, error in
            var moveError: Error?
            if let temp, error == nil {
                try? FileManager.default.removeItem(at: part)
                do { try FileManager.default.moveItem(at: temp, to: part) } catch { moveError = error }
            }
            let status = (response as? HTTPURLResponse)?.statusCode
            Task { @MainActor in
                guard let self else { return }
                self.tasks[entry.id] = nil
                self.observations[entry.id] = nil
                let failure = error ?? moveError
                if (failure as NSError?)?.code == NSURLErrorCancelled {
                    self.phases[entry.id] = nil
                    return
                }
                if failure != nil || (status != nil && status != 200) {
                    try? FileManager.default.removeItem(at: part)
                    // GitHub unreachable or asset missing: try the mirror before giving up.
                    if bases.count > 1 {
                        self.startDownload(entry, bases: Array(bases.dropFirst()))
                    } else {
                        self.phases[entry.id] = .failed(failure?.localizedDescription
                                                        ?? "The server answered \(status ?? 0).")
                    }
                    return
                }
                self.install(entry, zip: part)
            }
        }
        observations[entry.id] = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            let fraction = progress.fractionCompleted
            Task { @MainActor in
                if case .downloading = self?.phases[entry.id] { self?.phases[entry.id] = .downloading(fraction) }
            }
        }
        tasks[entry.id] = task
        task.resume()
    }

    func cancel(_ id: String) {
        tasks[id]?.cancel()
    }

    private func install(_ entry: ServerPackEntry, zip: URL) {
        phases[entry.id] = .installing(0)
        // The interpreter keeps what it imported: replacing the files under a
        // running game server is deferred to the next start.
        let deferSwap = entry.id == WSPaths.activeGame() && WSPythonServer.shared.isInterpreterReady
        Task.detached(priority: .userInitiated) {
            let result = Self.verifyAndUnpack(entry, zip: zip, deferSwap: deferSwap) { fraction in
                Task { @MainActor in
                    if case .installing = ServerPackStore.shared.phases[entry.id] {
                        ServerPackStore.shared.phases[entry.id] = .installing(fraction)
                    }
                }
            }
            await MainActor.run {
                switch result {
                case .success:
                    self.phases[entry.id] = nil
                    if deferSwap { self.needsRestart = true }
                    self.rescan()
                    WSLog("servers", "\(entry.name) \(entry.version) installed"
                          + (deferSwap ? " (applies on next start)" : ""))
                    if self.pendingActivate == entry.id {
                        self.pendingActivate = nil
                        NotificationCenter.default.post(name: .WSServerPackInstalled, object: entry.id)
                    }
                case .failure(let error):
                    self.phases[entry.id] = .failed(error.localizedDescription)
                    WSLog("servers", "install of \(entry.name) failed: \(error.localizedDescription)")
                }
            }
        }
    }

    private nonisolated static func verifyAndUnpack(_ entry: ServerPackEntry, zip: URL, deferSwap: Bool,
                                                    progress: @escaping (Double) -> Void) -> Result<Void, Error> {
        let fm = FileManager.default
        defer { try? fm.removeItem(at: zip) }
        do {
            // Hash in chunks: the 0.35 pack is 250 MB.
            let handle = try FileHandle(forReadingFrom: zip)
            defer { try? handle.close() }
            var hasher = SHA256()
            while let chunk = handle.wsRead(upToCount: 4 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
            let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
            guard digest == entry.sha256 else {
                throw MiniZip.ZipError(message: "The download is corrupt (checksum mismatch). Try again.")
            }
            let staging = newDir(entry.id)
            try? fm.removeItem(at: staging)
            try MiniZip.extract(zip, to: staging, progress: progress)
            guard fm.fileExists(atPath: staging.appendingPathComponent("ws_boot.py").path) else {
                throw MiniZip.ZipError(message: "That isn't a Windstock server pack.")
            }
            let meta = InstalledServerPack(id: entry.id, version: entry.version, sha256: entry.sha256)
            try JSONEncoder().encode(meta).write(to: staging.appendingPathComponent(".pack.json"))
            if !deferSwap { try swap(entry.id) }
            return .success(())
        } catch {
            try? fm.removeItem(at: newDir(entry.id))
            return .failure(error)
        }
    }

    private nonisolated static func swap(_ id: String) throws {
        let fm = FileManager.default
        let old = dir(id), fresh = newDir(id)
        guard fm.fileExists(atPath: fresh.path) else { return }
        if fm.fileExists(atPath: old.path) { try fm.removeItem(at: old) }
        try fm.moveItem(at: fresh, to: old)
    }

    /// Run before anything starts Python: finishes updates that were deferred
    /// because the old files were in use.
    nonisolated static func applyPendingSwaps() {
        for id in ["035", "071"] where FileManager.default.fileExists(atPath: newDir(id).path) {
            try? swap(id)
        }
    }

    /// 0.71 keeps its own data folder (it is a different fork), but downloaded country
    /// packs are the same files for both: link its world/ to 0.35's so a country is
    /// downloaded once.
    nonisolated static func linkSharedWorld() {
        let fm = FileManager.default
        let shared = URL(fileURLWithPath: WSPaths.launcherRoot).appendingPathComponent("server/data/world")
        let data = URL(fileURLWithPath: WSPaths.launcherRoot).appendingPathComponent("server071/data")
        let link = data.appendingPathComponent("world")
        try? fm.createDirectory(at: shared, withIntermediateDirectories: true)
        try? fm.createDirectory(at: data, withIntermediateDirectories: true)
        if (try? fm.destinationOfSymbolicLink(atPath: link.path)) == nil, !fm.fileExists(atPath: link.path) {
            try? fm.createSymbolicLink(at: link, withDestinationURL: shared)
        }
    }

    func remove(_ id: String) {
        guard id != WSPaths.activeGame() || !WSPythonServer.shared.isInterpreterReady else { return }
        try? FileManager.default.removeItem(at: Self.dir(id))
        try? FileManager.default.removeItem(at: Self.newDir(id))
        rescan()
    }

    var downloadedBytes: Int64 {
        Self.known.reduce(0) { total, e in
            total + Self.folderSize(Self.dir(e.id))
        }
    }

    private nonisolated static func folderSize(_ url: URL) -> Int64 {
        guard let it = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in it {
            total += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }
}

extension Notification.Name {
    /// object: the game id ("035"/"071") whose pack just finished installing for a
    /// "download and switch" request.
    static let WSServerPackInstalled = Notification.Name("WSServerPackInstalled")
}
