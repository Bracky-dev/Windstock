import SwiftUI
import UniformTypeIdentifiers

/// Settings › Leaderboard: who is playing on this phone and a link to the board. No
/// sign-in -- logging in to the game on Windstock is the sign-in.
struct ProfileSection: View {
    @EnvironmentObject private var model: LauncherModel

    private var profile: WindstockProfile { model.profile }

    var body: some View {
        Section {
            if profile.isAvailable {
                WSLabeledContent("Trainer", value: profile.trainer ?? "—")
                if let note = profile.note {
                    Text(note).font(.footnote).foregroundColor(.secondary)
                }
                WSLink(destination: profile.siteURL.appendingPathComponent("leaderboard.html")) {
                    WSLabel("Open the leaderboard", systemImage: "trophy")
                }
            } else {
                Text("The leaderboard is only on Windstock.")
                    .foregroundColor(.secondary)
            }
        } header: {
            Text("Leaderboard")
        } footer: {
            Text("Your Windstock login is your place on the board: play on Windstock "
                 + "and your catches, spins and distance count automatically. Games on this "
                 + "phone's own server don't count.")
        }
        .onAppear { profile.refresh() }
    }
}

// MARK: - Trainer backup (export / import)

/// A backup of this phone's trainers: their saves on the built-in 0.35 server
/// (bag, Pokémon, Pokédex, login), research progress and friends. One JSON file
/// (`.wsbackup`) holding the files base64-encoded, so it can go anywhere Files can.
///
/// Restoring never writes under a running server -- the server keeps trainers in
/// memory and would write them back over the restored files. The backup is staged
/// in `pending-restore.wsbackup` and applied at the next start, before Python runs.
enum ProfileBackup {
    static let format = "windstock-backup"
    /// What a backup holds, relative to the server's data folder.
    static let dirs = ["saves", "research_progress"]
    static let files = ["friends.json", "trades.json", "trade_chats.json"]

    static var dataDir: URL {
        URL(fileURLWithPath: WSPaths.serverDataDir).appendingPathComponent("data", isDirectory: true)
    }
    static var pendingURL: URL {
        URL(fileURLWithPath: WSPaths.launcherRoot).appendingPathComponent("pending-restore.wsbackup")
    }

    struct Failure: LocalizedError { let errorDescription: String? }

    /// Writes a backup into tmp and returns its URL, plus how many trainers it holds.
    static func export() throws -> (URL, Int) {
        let fm = FileManager.default
        var out: [String: String] = [:]
        for d in dirs {
            let dir = dataDir.appendingPathComponent(d)
            for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where name.hasSuffix(".json") {
                if let data = try? Data(contentsOf: dir.appendingPathComponent(name)) {
                    out["\(d)/\(name)"] = data.base64EncodedString()
                }
            }
        }
        for f in files {
            if let data = try? Data(contentsOf: dataDir.appendingPathComponent(f)) {
                out[f] = data.base64EncodedString()
            }
        }
        let trainers = out.keys.filter { $0.hasPrefix("saves/") }.count
        guard trainers > 0 else {
            throw Failure(errorDescription: "No trainers on this phone's server yet — play once first.")
        }
        let stamp: String = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyyMMdd-HHmm"
            return f.string(from: Date())
        }()
        let body: [String: Any] = ["format": format, "version": 1, "game": WSPaths.activeGame(),
                                   "created": stamp, "files": out]
        let data = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        let url = fm.temporaryDirectory.appendingPathComponent("Windstock-backup-\(stamp).wsbackup")
        try data.write(to: url, options: .atomic)
        WSLog("backup", "exported \(trainers) trainer(s), \(out.count) file(s)")
        return (url, trainers)
    }

    /// Checks a picked backup and stages it for the next start. Returns the trainer names.
    static func stage(_ picked: URL) throws -> [String] {
        let scoped = picked.startAccessingSecurityScopedResource()
        defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: picked)
        let files = try check(data)
        try? FileManager.default.createDirectory(at: pendingURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try data.write(to: pendingURL, options: .atomic)
        let names = files.keys.filter { $0.hasPrefix("saves/") }
            .map { String($0.dropFirst(6).dropLast(5)) }.sorted()
        WSLog("backup", "staged a restore of \(names.count) trainer(s); applies at next start")
        return names
    }

    private static func check(_ data: Data) throws -> [String: String] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              obj["format"] as? String == format,
              let files = obj["files"] as? [String: String] else {
            throw Failure(errorDescription: "That isn't a Windstock backup.")
        }
        for path in files.keys {
            let ok = (dirs.contains { path.hasPrefix($0 + "/") } || Self.files.contains(path))
                && !path.contains("..") && path.split(separator: "/").count <= 2
            guard ok else { throw Failure(errorDescription: "The backup has an unexpected file: \(path)") }
        }
        guard files.keys.contains(where: { $0.hasPrefix("saves/") }) else {
            throw Failure(errorDescription: "The backup has no trainers in it.")
        }
        return files
    }

    /// At start, before the server: restore a staged backup. The trainers it
    /// replaces are kept in data/saves-before-restore-<time>/.
    static func applyPending() {
        let fm = FileManager.default
        guard let data = try? Data(contentsOf: pendingURL) else { return }
        defer { try? fm.removeItem(at: pendingURL) }
        guard let files = try? check(data) else {
            WSLog("backup", "staged restore is damaged; skipped")
            return
        }
        let keep = dataDir.appendingPathComponent("saves-before-restore-\(Int(Date().timeIntervalSince1970))")
        var restored = 0
        for (path, b64) in files {
            guard let bytes = Data(base64Encoded: b64) else { continue }
            let dest = dataDir.appendingPathComponent(path)
            try? fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: dest.path) {
                let old = keep.appendingPathComponent(path)
                try? fm.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? fm.copyItem(at: dest, to: old)
            }
            if (try? bytes.write(to: dest, options: .atomic)) != nil, path.hasPrefix("saves/") { restored += 1 }
        }
        WSLog("backup", "restored \(restored) trainer(s) from a backup")
    }
}

/// Settings › Trainer backup.
struct BackupSection: View {
    @State private var exported: URL?
    @State private var picking = false
    @State private var message: String?
    @State private var staged = false

    var body: some View {
        Section {
            Button {
                do {
                    let (url, n) = try ProfileBackup.export()
                    exported = url
                    message = "Backup of \(n) trainer\(n == 1 ? "" : "s") ready — save or send it."
                } catch {
                    message = error.localizedDescription
                }
            } label: { WSLabel("Export backup", systemImage: "square.and.arrow.up.on.square") }
            if let exported {
                WSShareLink(item: exported) { WSLabel("Save or share the backup", systemImage: "square.and.arrow.up") }
            }
            Button { picking = true } label: { WSLabel("Import backup", systemImage: "square.and.arrow.down") }
            if let message {
                Text(message).font(.footnote).foregroundColor(.secondary)
            }
            if staged {
                Button("Quit Windstock to restore", wsRole: .destructive) {
                    WSLog("backup", "quit to apply a restore")
                    exit(0)
                }
            }
        } header: {
            Text("Trainer backup")
        } footer: {
            Text("Your trainers on this phone's server — Pokémon, bag, Pokédex, research and friends — "
                 + "in one file. Importing replaces trainers with the same name the next time "
                 + "Windstock starts; the old saves are kept beside them.")
        }
        .wsOnChange(of: picking) { open in
            guard open else { return }
            picking = false
            // Its own UIKit picker: SwiftUI shows only ONE .fileImporter per list, and the
            // Settings list's other one (the signing certificate) won, offering .p12 files
            // only. asCopy hands us a readable copy; .item lets any file be chosen.
            BackupPicker.present { url in
                do {
                    let names = try ProfileBackup.stage(url)
                    staged = true
                    message = "Ready to restore \(names.joined(separator: ", ")). Quit and reopen Windstock to finish."
                } catch {
                    message = error.localizedDescription
                }
            }
        }
    }
}

/// A plain UIDocumentPickerViewController for the backup import.
final class BackupPicker: NSObject, UIDocumentPickerDelegate {
    private static var current: BackupPicker?
    private let done: (URL) -> Void

    private init(_ done: @escaping (URL) -> Void) { self.done = done }

    static func present(_ done: @escaping (URL) -> Void) {
        let picker = WSDocumentPicker.make(types: ["public.item"])
        let me = BackupPicker(done)
        picker.delegate = me
        picker.allowsMultipleSelection = false
        current = me
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
        while let next = top?.presentedViewController { top = next }
        top?.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let url = urls.first { done(url) }
        Self.current = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Self.current = nil
    }
}
