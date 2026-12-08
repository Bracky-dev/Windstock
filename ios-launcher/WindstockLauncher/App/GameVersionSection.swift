import SwiftUI

/// Server tab, full launcher only: pick 0.35 or 0.71 and download / update the
/// matching server. Undownloaded versions carry a download arrow.
struct GameVersionSection: View {
    @EnvironmentObject private var model: LauncherModel
    @ObservedObject private var packs = ServerPackStore.shared

    var body: some View {
        Section {
            ForEach(packs.entries) { entry in
                row(entry)
            }

            if let link = packs.newerLauncher {
                Button {
                    UIApplication.shared.open(link)
                } label: {
                    WSLabel("A newer Windstock launcher is out", systemImage: "arrow.down.app")
                }
            }

            if let error = packs.checkError, packs.updatesAvailable.isEmpty {
                Text("Couldn't check for updates: \(error)")
                    .font(.footnote).foregroundColor(.secondary)
            }

            if model.gameSwitchPending && model.gameSwitchNeedsRestart || packs.needsRestart {
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.gameSwitchPending
                         ? "Quit and reopen Windstock to switch to \(model.activeGame == "071" ? "0.71" : "0.35")."
                         : "A server update is ready. Quit and reopen Windstock to use it.")
                        .font(.footnote.weight(.semibold))
                    Button("Quit Windstock", wsRole: .destructive) {
                        WSLog("launcher", "quit to apply a game/server change")
                        exit(0)
                    }
                    .wsBordered()
                }
            }
        } header: {
            Text("Game version")
        } footer: {
            Text("Both games are in this app. 0.35's server is built in — nothing to "
                 + "download, and it also plays on the Windstock server. 0.71 plays against a server on your PC.")
        }
    }

    @ViewBuilder
    private func row(_ entry: ServerPackEntry) -> some View {
        let installed = packs.installed[entry.id] != nil
        let active = model.activeGame == entry.id
        HStack(spacing: 12) {
            Image(systemName: active ? "largecircle.fill.circle" : "circle")
                .foregroundColor(active ? Theme.accent : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).font(.body.weight(.semibold))
                Text(subtitle(entry, installed: installed))
                    .font(.footnote).foregroundColor(.secondary)
            }
            Spacer()
            trailing(entry, installed: installed)
        }
        .contentShape(Rectangle())
        .onTapGesture { choose(entry, installed: installed) }
    }

    private func subtitle(_ entry: ServerPackEntry, installed: Bool) -> String {
        if case .failed(let message)? = packs.phases[entry.id] { return message }
        switch packs.phases[entry.id] {
        case .downloading(let f)?: return "Downloading… \(Int(f * 100))%"
        case .installing?: return "Installing…"
        default: break
        }
        if entry.id == "071" { return "Runs on your PC (localhost) · no download" }
        if entry.id == "035" { return "Server built into the launcher" }
        if installed {
            return packs.status(of: entry) == .updateAvailable ? "Update available" : "Downloaded"
        }
        let size = entry.bytes > 0
            ? ByteCountFormatter.string(fromByteCount: entry.bytes, countStyle: .file) : nil
        return size.map { "Not downloaded · \($0)" } ?? "Not downloaded"
    }

    @ViewBuilder
    private func trailing(_ entry: ServerPackEntry, installed: Bool) -> some View {
        switch packs.phases[entry.id] {
        case .downloading(let f)?:
            HStack(spacing: 8) {
                WSProgress(value: f).frame(width: 60)
                Button { packs.cancel(entry.id) } label: { Image(systemName: "xmark.circle") }
                    .buttonStyle(.borderless)
            }
        case .installing(let f)?:
            WSProgress(value: f).frame(width: 60)
        default:
            if entry.id == "071" {
                EmptyView()
            } else if entry.id == "035" {
                Image(systemName: "checkmark.circle.fill").foregroundColor(Theme.accent)
            } else if !installed {
                Button { packs.download(entry) } label: {
                    Image(systemName: "arrow.down.circle").font(.wsTitle3)
                }
                .buttonStyle(.borderless)
            } else if packs.status(of: entry) == .updateAvailable {
                Button("Update") { packs.download(entry) }
                    .wsBordered()
            } else {
                Image(systemName: "checkmark.circle.fill").foregroundColor(Theme.accent)
            }
        }
    }

    private func choose(_ entry: ServerPackEntry, installed: Bool) {
        if installed || entry.id == "035" || entry.id == "071" {
            model.selectGame(entry.id)
        } else {
            // Unreachable: 0.71 runs against the PC and never needs a download.
            packs.download(entry, activateWhenDone: true)
        }
    }
}
