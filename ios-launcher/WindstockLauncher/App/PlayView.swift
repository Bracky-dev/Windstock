import SwiftUI

/// Greeting for the phone's local hour (0-23): 5:00-11:59 morning, 12:00-16:59
/// afternoon, otherwise evening. Pure, so it can be checked on its own.
func timeGreeting(hour: Int) -> String {
    switch hour {
    case 5..<12: return "Good morning"
    case 12..<17: return "Good afternoon"
    default: return "Good evening"
    }
}

/// The funny headlines allowed at a local hour (0-23). Pure.
func funnyLines(hour: Int) -> [String] {
    var lines = ["Ready to play?", "Hows it going?"]
    if (5..<9).contains(hour) { lines += ["Early bird gets the worm!", "Early!", "First"] }
    if (5..<12).contains(hour) { lines.append("Coffee and Windstock?") }
    if hour >= 17 || hour < 5 { lines.append("Better late than never!") }
    if hour >= 22 || hour < 5 { lines.append("Nightowl, huh?") }
    return lines
}

/// About half the time nil (the normal time-of-day greeting), else a funny line
/// allowed at `hour`; never the same as `previous`. (The normal greeting may repeat.)
func pickGreeting(hour: Int, previous: String?) -> String? {
    let options = funnyLines(hour: hour).filter { $0 != previous }
    if Bool.random() { return nil }
    return options.randomElement()
}

private func currentHour() -> Int { Calendar.autoupdatingCurrent.component(.hour, from: Date()) }

/// Greeting headline, plus the small lines under it. The pick is made when the
/// screen is created and on each return to the foreground; the once-a-minute
/// tick only re-picks when the current funny line is no longer allowed.
private struct HeroGreeting: View {
    let trainer: String?
    let rank: Int?
    let profile: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var funny: String?
    @State private var wasInBackground = false
    /// The last funny line shown, kept across launches so it isn't repeated.
    @WSAppStorage("WSLastGreeting") private var lastLine = ""

    private func pick(hour: Int) {
        funny = pickGreeting(hour: hour, previous: lastLine)
        if let funny { lastLine = funny }
    }

    init(trainer: String?, rank: Int?, profile: String) {
        self.trainer = trainer; self.rank = rank; self.profile = profile
    }

    private var name: String { trainer?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }

    var body: some View {
        WSEveryMinute { date in
            let hour = Calendar.autoupdatingCurrent.component(.hour, from: date)
            let line = funny.flatMap { funnyLines(hour: hour).contains($0) ? $0 : nil }
            let headline = line ?? "\(timeGreeting(hour: hour)), \(name.isEmpty ? "Trainer" : name)"
            VStack(spacing: 4) {
                Text(headline)
                    .font(.system(.title, design: .rounded).bold())
                    .foregroundColor(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .id(headline)
                    .transition(.opacity)
                Text("Windstock, 2016 Pokémon GO")
                    .font(.footnote.weight(.medium))
                    .foregroundColor(.white.opacity(0.9))
                Text(subtitle(funnyShown: line != nil))
                    .font(.footnote)
                    .foregroundColor(.white.opacity(0.8))
            }
            .multilineTextAlignment(.center)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: headline)
            .wsOnChange(of: hour) { newHour in
                if let f = funny, !funnyLines(hour: newHour).contains(f) {
                    pick(hour: newHour)
                }
            }
        }
        // Only a real return: Control Center and alerts go inactive, not background.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            wasInBackground = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            if wasInBackground {
                wasInBackground = false
                pick(hour: currentHour())
            }
        }
        .onAppear { pick(hour: currentHour()) }
    }

    private func subtitle(funnyShown: Bool) -> String {
        let base = rank.map { "Rank \($0)" }
        if funnyShown {
            return [name.isEmpty ? nil : name, base].compactMap { $0 }.joined(separator: " · ")
                .nonEmpty ?? "Profile: \(profile)"
        }
        return base ?? "Profile: \(profile)"
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// A rectangle with only the bottom corners rounded (the hero).
private struct BottomRounded: Shape {
    var radius: CGFloat
    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect, byRoundingCorners: [.bottomLeft, .bottomRight],
                          cornerRadii: CGSize(width: radius, height: radius)).cgPath)
    }
}

/// The screen the app opens on, and usually the only one anyone sees: it counts
/// down and then hands the process to the game.
struct PlayView: View {
    @EnvironmentObject private var model: LauncherModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingReport = false
    @State private var confirmQuit = false
    /// nil = the default (open when something needs checking, closed when all is well).
    @State private var readyExpanded: Bool?

    private let contentWidth: CGFloat = 520

    var body: some View {
        WSNavStack {
            ScrollView {
                VStack(spacing: 18) {
                    hero
                    VStack(spacing: 18) {
                        if let error = model.launchError {
                            Card(title: "Launch failed") {
                                Text(error).font(.callout)
                                Text("The full cause is in Settings › Log.")
                                    .font(.footnote).foregroundColor(.secondary)
                                Button {
                                    showingReport = true
                                } label: {
                                    WSLabel("Report this problem", systemImage: "exclamationmark.bubble")
                                }
                            }
                        }
                        readyRow
                        NewsCard()
                        InviteCard()
                    }
                    .frame(maxWidth: contentWidth)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
                .frame(maxWidth: .infinity)
            }
            // The hero runs under the status bar; the title bar is hidden on this tab only.
            .wsHideNavBar()
            // Not the grouped one: in light mode that is the cards' own grey.
            .background(Color(UIColor.systemBackground).edgesIgnoringSafeArea(.all))
            // The status bar stays on blue once the hero has scrolled away.
            .wsOverlay(alignment: .top) {
                Theme.heroTop.frame(height: 0).background(Theme.heroTop.edgesIgnoringSafeArea(.top))
            }
            .onAppear {
                model.news.refresh()
                // The app's status bar isn't view-controller based (Info.plist, for the game).
                UIApplication.shared.setStatusBarStyle(.lightContent, animated: false)
            }
            .onDisappear { UIApplication.shared.setStatusBarStyle(.default, animated: false) }
            .sheet(isPresented: $showingReport) {
                ReportProblemView(prefill: model.launchError.map { "The game didn't start: \($0)" } ?? "")
            }
        }
    }

    // MARK: Hero

    private var hero: some View {
        VStack(spacing: 14) {
            Image("SplashLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 130, height: 130)
                .wsA11yLabel("Project Windstock")
            HeroGreeting(trainer: model.profile.trainer, rank: model.profile.rank,
                         profile: model.prefs.profile)

            heroActions
            heroStatus
        }
        .frame(maxWidth: contentWidth)
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
        .wsBackground {
            // Solid colour stacked above the hero too, so overscrolling at the top shows blue.
            // An overlay, so the tall strip doesn't take part in the hero's own size.
            BottomRounded(radius: 24)
                .fill(LinearGradient(colors: [Theme.heroTop, Theme.heroBottom],
                                     startPoint: .top, endPoint: .bottom))
                .wsOverlay {
                    WindsockStripes()
                        .fill(Color.white.opacity(0.06))
                        .clipShape(BottomRounded(radius: 24))
                        // Fade in from the plain blue of the status bar, no hard edge.
                        .mask(LinearGradient(colors: [.clear, .black],
                                             startPoint: .top, endPoint: .init(x: 0.5, y: 0.35)))
                        .wsA11yHidden(true)
                }
                .wsOverlay(alignment: .top) {
                    Theme.heroTop.frame(height: 1200).offset(y: -1200)
                }
            .edgesIgnoringSafeArea(.top)
        }
        // The same look in light and dark mode.
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var heroActions: some View {
        VStack(spacing: 12) {
            if model.gameIsPaused {
                pausedActions
            } else if let countdown = model.countdown {
                countdownActions(countdown)
            } else {
                launchActions
            }
            // Vanilla: the plain 2016 game, every Windstock mod off for this run.
            VStack(spacing: 6) {
                Button {
                    model.launchVanilla()
                } label: {
                    Text("Vanilla")
                }
                .buttonStyle(HeroOutlinedButtonStyle())
                .disabled(!model.guestIsInstalled || WSGuestLoader.hasLaunched)
                Text("Play Pokémon GO like 2016.")
                    .font(.footnote)
                    .foregroundColor(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func countdownActions(_ remaining: Double) -> some View {
        VStack(spacing: 14) {
            Text("Starting in \(String(format: "%.1f", max(0, remaining)))s")
                .font(.wsTitle3.weight(.semibold))
                .foregroundColor(.white)
                .wsMonospacedDigit()
            WSProgress(value: max(0, remaining),
                         total: max(0.1, model.prefs.autoLaunchDelay))
                .wsTint(Theme.accent)
            Button("Stay in the launcher") { model.cancelCountdown() }
                .buttonStyle(HeroOutlinedButtonStyle())
        }
        .frame(maxWidth: .infinity)
    }

    private var pausedActions: some View {
        VStack(spacing: 12) {
            Button {
                model.resumeGame()
            } label: {
                WSLabel("Resume game", systemImage: "play.fill")
            }
            .buttonStyle(HeroFilledButtonStyle())

            Text("The game is paused. Server settings apply right away; "
                 + "mods and profile changes need a restart.")
                .font(.footnote)
                .foregroundColor(.white.opacity(0.85))
                .multilineTextAlignment(.center)

            Button("Quit Windstock", wsRole: .destructive) { confirmQuit = true }
                .font(.footnote.weight(.semibold))
                .foregroundColor(Color(red: 1.0, green: 0.74, blue: 0.74))
                .frame(minHeight: 44)
                .wsConfirm("Quit Windstock?", isPresented: $confirmQuit, button: "Quit", destructive: true,
                           message: "Your progress is saved. Open Windstock again to "
                               + "start fresh with your new mod settings.") {
                    WSLog("launcher", "quit from the launcher")
                    exit(0)
                }
        }
    }

    private var launchActions: some View {
        VStack(spacing: 12) {
            if model.updateURL != nil {
                Text("A new Windstock is out. Update to keep playing on the Windstock server.")
                    .font(.callout.weight(.semibold))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
            }
            Button {
                model.launchGame()
            } label: {
                WSLabel(model.updateURL != nil ? "Update Windstock" : "Play",
                      systemImage: model.updateURL != nil ? "arrow.down.circle.fill" : "play.fill")
            }
            .buttonStyle(HeroFilledButtonStyle(shadow: true))
            .disabled(!model.canPlay && model.updateURL == nil)

            if model.updateURL != nil {
                Button {
                    model.launchGame(ignoringUpdate: true)
                } label: {
                    WSLabel("Play", systemImage: "play.fill")
                }
                .buttonStyle(HeroOutlinedButtonStyle())
                .disabled(!model.canPlay)
                Text("Can't update? You can still play; some features may not work "
                     + "until you do.")
                    .font(.footnote)
                    .foregroundColor(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
            }

            if !model.canPlay {
                Text("Build the launcher with one "
                     + "embedded using tools/embed_guest.sh.")
                    .font(.footnote)
                    .foregroundColor(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var heroStatus: some View {
        let failed = model.prefs.serverMode != .off && model.serverState == .failed
        let color = serverReady ? Theme.accent : (failed ? Theme.bad : Theme.warn)
        let text = serverReady ? "Server ready" : serverDetail
        return HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(WSPaths.tweakPath != nil ? "\(text) · \(enabledModCount) mods on" : text)
                .font(.footnote.weight(.medium))
                .foregroundColor(.white.opacity(0.9))
                .multilineTextAlignment(.center)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Ready row

    private struct Check: Identifiable {
        let id: String
        let ok: Bool
        let detail: String
    }

    private var checks: [Check] {
        [
            Check(id: "Game", ok: model.canPlay,
                  detail: model.activeApp.map { "\($0.name) \($0.version), imported" }
                    ?? (model.guestIsInstalled ? "embedded in this build" : "none")),
            Check(id: "Signing certificate",
                  ok: SigningIdentityStore.hasIdentity || model.activeApp == nil,
                  detail: signingDetail),
            Check(id: "Mods tweak", ok: WSPaths.tweakPath != nil,
                  detail: WSPaths.tweakPath != nil
                    ? "\(enabledModCount) of \(ModsCatalog.all.count) mods on"
                    : "windstock.dylib not embedded"),
            Check(id: "Location spoofing", ok: WSPaths.gpsTweakPath != nil,
                  detail: WSPaths.gpsTweakPath != nil
                    ? (model.prefs.injectGPS
                        ? "joystick panel loaded — spoofing off until you switch it on"
                        : "embedded, not injected")
                    : "windstockgps.dylib not embedded"),
            Check(id: "Server", ok: serverReady, detail: serverDetail),
        ]
    }

    private var readyRow: some View {
        let list = checks
        let problems = list.filter { !$0.ok }.count
        let expanded = readyExpanded ?? (problems > 0)
        let summary = problems == 0 ? "Ready to play"
            : (problems == 1 ? "1 thing to check" : "\(problems) things to check")
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    let toggle = { readyExpanded = !expanded }
                    if reduceMotion { toggle() } else { withAnimation(.spring(response: 0.35, dampingFraction: 0.8), toggle) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: problems == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundColor(problems == 0 ? Theme.accent : Theme.warn)
                        Text(summary)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(problems == 0 ? Color.primary : Theme.warn)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(.secondary)
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .wsA11yLabel("\(summary), \(list.count) checks")
                .wsA11yValue(expanded ? "expanded" : "collapsed")
                .wsA11yHint(expanded ? "Hides the checks" : "Shows the checks")

                if expanded {
                    ForEach(list) { check in
                        readinessRow(ok: check.ok, title: check.id, detail: check.detail)
                    }
                }
            }
        }
    }

    private var signingDetail: String {
        if let identity = try? SigningIdentityStore.current() {
            return "\(identity.commonName ?? "imported") · team \(identity.teamID ?? "?")"
        }
        return model.activeApp == nil
            ? "not needed for the embedded build"
            : "none imported — the game will not load"
    }

    private var enabledModCount: Int {
        ModsCatalog.all.filter { model.mods.isEffectivelyOn($0.key) }.count
    }

    private var serverReady: Bool {
        switch model.prefs.serverMode {
        case .embedded: return model.serverState == .running
        case .remote: return !model.prefs.remoteHost.isEmpty
        case .online: return model.prefs.onlineEndpoint != nil && model.serverState == .running
        case .off: return true
        }
    }

    private var serverDetail: String {
        switch model.prefs.serverMode {
        case .embedded:
            switch model.serverState {
            case .running: return "running on 127.0.0.1:\(model.prefs.serverPort)"
            case .starting: return "starting…"
            case .failed: return model.serverError ?? "failed"
            case .stopped: return "stopped"
            @unknown default: return "unknown"
            }
        case .remote:
            return model.prefs.remoteHost.isEmpty ? "no host set" : model.prefs.remoteHost
        case .online:
            switch model.serverState {
            case .running: return "Windstock, encrypted"
            case .starting: return "connecting to Windstock…"
            case .failed: return model.serverError ?? "failed"
            default: return "Windstock (not started)"
            }
        case .off:
            return "not managed by the launcher"
        }
    }

    private func readinessRow(ok: Bool, title: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundColor(ok ? Theme.accent : Theme.warn)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium))
                Text(detail).font(.footnote).foregroundColor(.secondary)
            }
            Spacer()
        }
    }
}

/// What's new on Windstock: the newest two items from the website; the whole card
/// opens the full list. A post's own link keeps its own tap.
struct NewsCard: View {
    @EnvironmentObject private var model: LauncherModel
    @State private var showingAll = false
    @State private var pressed = false

    private var news: WindstockNews { model.news }

    private func open() {
        pressed = true
        showingAll = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { pressed = false }
    }

    var body: some View {
        if !news.items.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "newspaper.fill").foregroundColor(Theme.accent)
                        Text("WHAT'S NEW")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.secondary)
                        if news.unread > 0 {
                            Text("\(news.unread) NEW")
                                .font(.wsCaption2.weight(.bold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(Theme.accent.opacity(0.2)))
                                .foregroundColor(Theme.accent)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(.secondary)
                    }
                    .frame(minHeight: 28)
                    .accessibilityElement(children: .combine)
                    .wsA11yTraits(.isButton)
                    .wsA11yHint("Opens the full list")
                    .accessibilityAction { open() }

                    ForEach(news.items.prefix(2)) { item in
                        NewsRow(item: item, isNew: news.isNew(item), lines: 3)
                    }
                }
            }
            .opacity(pressed ? 0.6 : 1)
            .contentShape(Rectangle())
            .onTapGesture { open() }
            .sheet(isPresented: $showingAll, onDismiss: { news.markSeen() }) {
                WSNavStack {
                    List(news.items) { item in
                        NewsRow(item: item, isNew: news.isNew(item), lines: nil)
                            .padding(.vertical, 4)
                    }
                    .wsTitle("What's new")
                    .wsNavButtons(trailing: {
                        Button("Done") { showingAll = false }
                    })
                }
            }
        }
    }
}

/// Invite friends: the trainer's own invite link from the website, shared from the
/// launcher. Shown on Windstock only, once the server knows who plays here and that
/// trainer has a website profile.
struct InviteCard: View {
    @EnvironmentObject private var model: LauncherModel

    var body: some View {
        if let invite = model.profile.invite {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "person.2.fill").foregroundColor(Theme.accent)
                        Text("Invite friends").font(.subheadline.weight(.semibold))
                        Spacer()
                        WSShareLink(item: invite.url,
                                  subject: Text("Play Windstock with me"),
                                  message: Text("Catch 'em like it's 2016 -- join me on Windstock:")) {
                            WSLabel("Share", systemImage: "square.and.arrow.up")
                                .frame(minHeight: 44)
                        }
                        .wsBorderedProminent()
                        .wsTint(Theme.accent)
                        .foregroundColor(Theme.onAccent)
                        .wsA11yLabel("Share my invite")
                    }
                    Text("Bring a friend to Windstock. When they reach level \(invite.level), you get "
                         + "\(invite.coins) PokéCoins, and your \(ordinal(invite.masterBallAt)) friend "
                         + "also brings a Master Ball.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    if invite.invited > 0 {
                        Text("\(invite.invited) joined with your link, \(invite.counted) reached level \(invite.level).")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
            }
        }
    }

    private func ordinal(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .ordinal
        return f.string(from: NSNumber(value: n)) ?? "\(n)th"
    }
}

private struct NewsRow: View {
    let item: WindstockNews.Item
    let isNew: Bool
    let lines: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(item.title).font(.subheadline.weight(.semibold))
                if isNew {
                    Text("NEW")
                        .font(.wsCaption2.weight(.bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Theme.accent.opacity(0.2)))
                        .foregroundColor(Theme.accent)
                }
                Spacer()
                Text(WSFormat.dayMonth(item.date))
                    .font(.caption).foregroundColor(.secondary)
            }
            Text(item.body)
                .font(.footnote)
                .foregroundColor(.secondary)
                .lineLimit(lines)
            if let link = item.link.flatMap(URL.init(string:)) {
                WSLink(link.host?.contains("discord") == true ? "Open Discord ↗" : "Open link ↗", destination: link)
                    .font(.footnote.weight(.medium))
            }
        }
    }
}
