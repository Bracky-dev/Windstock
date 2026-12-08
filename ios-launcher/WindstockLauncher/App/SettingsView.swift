import SwiftUI
import UIKit

/// One effect fired by tapping Version. Drawn by FXLayer over the whole list
/// so nothing gets clipped by the row.
private struct FXEvent: Identifiable {
    let id = UUID()
    let origin: CGPoint
    let level: Int          // tap 1...7; 7 = the big one
    let banner: String?
}

/// Version row. Each tap is stronger than the last: pop, tilt, shake, colour
/// shift, glow, ripple rings, flying emoji and harder haptics. The 10th tap
/// goes all out and flips the hidden Windstock profile flag.
private struct VersionRow: View {
    let value: String
    let openDev: () -> Void
    let fire: (Int, CGPoint, String?) -> Void

    @State private var taps = 0
    @State private var pop: CGFloat = 1
    @State private var tilt: Double = 0
    @State private var spin: Double = 0
    @State private var shakeX: CGFloat = 0
    @State private var hueRot: Double = 0
    @State private var glow: Double = 0
    @State private var comboID = 0
    @State private var resetWork: DispatchWorkItem?

    var body: some View {
        GeometryReader { g in
            HStack {
                Text("Version")
                Spacer()
                Text(value)
                    .font(.body.monospacedDigit())
                    .foregroundColor(taps > 0 ? Color.orange : Color.secondary)
                    .hueRotation(.degrees(hueRot))
                    .scaleEffect(pop)
                    .rotationEffect(.degrees(tilt))
                    .rotation3DEffect(.degrees(spin), axis: (x: 0, y: 1, z: 0))
                    .shadow(color: Color.orange.opacity(glow), radius: 14)
                    .wsOverlay(alignment: .top) {
                        if comboID > 0 && taps > 1 {
                            ComboLabel(n: taps).id(comboID)
                        }
                    }
            }
            .frame(width: g.size.width, height: g.size.height)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.orange.opacity(glow * 0.35))
                    .hueRotation(.degrees(hueRot))
                    .padding(.horizontal, -6)
            )
            .offset(x: shakeX)
            .contentShape(Rectangle())
            .onTapGesture {
                let f = g.frame(in: .named("ws-fx"))
                tap(origin: CGPoint(x: f.maxX - 70, y: f.midY))
            }
        }
        .frame(height: 28)
    }

    private func tap(origin: CGPoint) {
        taps += 1
        comboID += 1
        let level = taps >= 10 ? 7 : min(taps, 6)
        let l = Double(level)

        // Haptics get harder every tap.
        let style: UIImpactFeedbackGenerator.FeedbackStyle =
            level < 3 ? .light : (level < 6 ? .medium : .heavy)
        UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: min(1, 0.35 + l * 0.1))

        // Pop, tilt, colour and glow.
        withAnimation(.spring(response: 0.16, dampingFraction: 0.3)) {
            pop = 1 + 0.1 * l
            tilt = Double.random(in: -1...1) * (4 + l * 3)
            hueRot += 55
            glow = min(1, l / 6)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.4)) {
                pop = 1 + 0.02 * l
                tilt = 0
            }
        }

        // Shake the row, harder as the count climbs.
        if level >= 2 { shake(amount: CGFloat(level) * 1.6) }

        if taps < 10 {
            fire(level, origin, nil)
        }

        resetWork?.cancel()
        let work = DispatchWorkItem {
            withAnimation(.easeOut(duration: 0.4)) {
                taps = 0
                glow = 0
                pop = 1
            }
        }
        resetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)

        if taps >= 10 { finale(origin: origin) }
    }

    private func shake(amount: CGFloat) {
        let steps: [CGFloat] = [1, -1, 0.8, -0.8, 0.5, -0.5, 0]
        for (i, s) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04 * Double(i)) {
                withAnimation(.linear(duration: 0.04)) { shakeX = s * amount }
            }
        }
    }

    private func finale(origin: CGPoint) {
        resetWork?.cancel()
        fire(7, origin, nil)

        // Machine-gun haptics, then a success buzz.
        for i in 0..<8 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06 * Double(i)) {
                UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 1)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }

        // Double barrel roll, rainbow cycle, mega shake.
        withAnimation(.easeInOut(duration: 1.1)) {
            spin += 720
            hueRot += 720
            glow = 1
        }
        shake(amount: 14)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { shake(amount: 10) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { shake(amount: 6) }

        // Then the dev menu.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { openDev() }

        // Settle.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            withAnimation(.easeOut(duration: 0.6)) {
                taps = 0
                glow = 0
                pop = 1
            }
        }
    }
}

/// Secret menu behind 10 taps on Version.
private struct DevMenuView: View {
    @EnvironmentObject private var model: LauncherModel
    @Environment(\.presentationMode) private var wsPresentation
    private var dismiss: WSDismiss { WSDismiss(presentation: wsPresentation) }
    var body: some View {
        WSNavStack {
            List {
                Section(header: Text("Build")) {
                    WSLabeledContent("Version", value: SettingsView.versionString)
                    WSLabeledContent("Profile", value: model.prefs.profile)
                    WSLabeledContent("Server", value: "\(model.serverState)")
                }
                Section(header: Text("Flags")) {
                    Toggle("Windstock profile section", isOn: $model.prefs.profileUnlocked)
                    Toggle("Free Camera (iOS)", isOn: Binding(
                        get: { model.mods.mods[ModsCatalog.freeCamera] ?? false },
                        set: { model.mods.mods[ModsCatalog.freeCamera] = $0 }))
                }
                Section(header: Text("Fun")) {
                    Button("Chaos mode (until restart)") {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { ChaosMode.start() }
                    }
                }
                Section(header: Text("Paths")) {
                    Text(WSPaths.launcherRoot).font(.system(size: 10, design: .monospaced)).wsTextSelectable()
                    Text(WSPaths.serverDataDir).font(.system(size: 10, design: .monospaced)).wsTextSelectable()
                }
            }
            .wsTitle("Dev menu")
            .wsNavButtons(trailing: { Button("Done") { dismiss() } })
        }
    }
}

/// "×4" floats up off the number and fades.
private struct ComboLabel: View {
    let n: Int
    @State private var up = false

    var body: some View {
        Text("×\(n)")
            .font(.system(size: 14, weight: .black, design: .rounded))
            .foregroundColor(Color.yellow)
            .shadow(color: .orange, radius: 3)
            .offset(y: up ? -34 : -6)
            .scaleEffect(up ? 1.5 : 0.7)
            .opacity(up ? 0 : 1)
            .onAppear { withAnimation(.easeOut(duration: 0.7)) { up = true } }
            .allowsHitTesting(false)
    }
}

/// Draws every live effect over the list.
private struct FXLayer: View {
    let events: [FXEvent]

    var body: some View {
        ZStack {
            ForEach(events) { e in
                FXBurst(event: e)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct FXBurst: View {
    let event: FXEvent
    @State private var go = false
    @State private var bannerIn = false
    @State private var ps: [Particle]

    struct Particle: Identifiable {
        let id: Int
        let angle: Double
        let dist: Double
        let spin: Double
        let size: Double
        let delay: Double
        let glyph: String?
        let hue: Double
    }

    init(event: FXEvent) {
        self.event = event
        let big = event.level >= 7
        let n = big ? 110 : 8 + event.level * 6
        let maxDist: Double = big ? 300 : 80 + Double(event.level) * 20
        let glyphs = ["⭐️", "✨", "💥", "🔥", "⚡️", "🎉", "💫", "🌈", "👾", "🍀", "💎", "🪩"]
        var list: [Particle] = []
        for i in 0..<n {
            list.append(Particle(
                id: i,
                angle: Double.random(in: 0..<(2 * Double.pi)),
                dist: Double.random(in: 40...maxDist),
                spin: Double.random(in: -900...900),
                size: Double.random(in: 5...(big ? 16 : 11)),
                delay: Double.random(in: 0...0.1),
                glyph: i % 4 == 0 ? glyphs.randomElement() : nil,
                hue: Double.random(in: 0...1)))
        }
        _ps = State(initialValue: list)
    }

    var body: some View {
        let big = event.level >= 7
        ZStack {
            // Shockwave rings.
            ForEach(0..<(big ? 4 : 1), id: \.self) { r in
                Circle()
                    .stroke(Color(hue: 0.08 + 0.17 * Double(r), saturation: 0.9, brightness: 1),
                            lineWidth: go ? 0.5 : 7)
                    .frame(width: 24, height: 24)
                    .scaleEffect(go ? (big ? 16 : 3.5 + CGFloat(event.level)) : 0.2)
                    .opacity(go ? 0 : 0.95)
                    .animation(.easeOut(duration: 0.75).delay(Double(r) * 0.12), value: go)
            }
            // Flash.
            Circle()
                .fill(Color.white)
                .frame(width: 40, height: 40)
                .scaleEffect(go ? (big ? 7 : 2.5) : 0.1)
                .opacity(go ? 0 : 0.8)
                .animation(.easeOut(duration: 0.35), value: go)
            // Confetti and emoji.
            ForEach(ps) { p in
                particle(p)
            }
        }
        .position(event.origin)
        .wsOverlay {
            if let text = event.banner {
                Text(text)
                    .font(.system(size: 30, weight: .black, design: .rounded))
                    .foregroundColor(Color.white)
                    .shadow(color: .orange, radius: 10)
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(Capsule().fill(Color.orange))
                    .scaleEffect(bannerIn ? 1 : 0.1)
                    .rotationEffect(.degrees(bannerIn ? -4 : -40))
                    .opacity(bannerIn ? 1 : 0)
                    .position(x: event.origin.x - 70, y: event.origin.y - 90)
            }
        }
        .onAppear {
            go = true
            withAnimation(.spring(response: 0.45, dampingFraction: 0.45)) { bannerIn = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                withAnimation(.easeIn(duration: 0.3)) { bannerIn = false }
            }
        }
    }

    @ViewBuilder
    private func particle(_ p: Particle) -> some View {
        let fall: Double = event.level >= 7 ? 140 : 70
        let dx = cos(p.angle) * p.dist
        let dy = sin(p.angle) * p.dist + fall
        Group {
            if let g = p.glyph {
                Text(g).font(.system(size: p.size * 2))
            } else {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color(hue: p.hue, saturation: 0.85, brightness: 1))
                    .frame(width: p.size, height: p.size * 0.6)
            }
        }
        .rotationEffect(.degrees(go ? p.spin : 0))
        .scaleEffect(go ? 0.5 : 1.2)
        .offset(x: go ? dx : 0, y: go ? dy : 0)
        .opacity(go ? 0 : 1)
        .animation(.easeOut(duration: 1.2).delay(p.delay), value: go)
    }
}

/// Easter egg from the dev menu: takes over the whole launcher until
/// the app is restarted. Deliberately kept in memory only, never saved.
enum ChaosMode {
    private static var window: UIWindow?

    static func start() {
        guard window == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        else { return }

        // Everything underneath wobbles, pulses and flips, forever.
        for w in scene.windows { wobble(w.layer) }

        // A window above everything, sheets and alerts included, eats all touches.
        let w = UIWindow(windowScene: scene)
        w.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 100)
        w.backgroundColor = .clear
        let root: AnyView
        if #available(iOS 15, *) { root = AnyView(ChaosView()) } else { root = AnyView(ChaosLiteView()) }
        let host = UIHostingController(rootView: root)
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.makeKeyAndVisible()
        window = w
    }

    private static func wobble(_ layer: CALayer) {
        let rot = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        rot.values = [-0.06, 0.06, -0.04, 0.05, -0.06]
        rot.duration = 1.1
        rot.autoreverses = true
        rot.repeatCount = .infinity
        rot.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(rot, forKey: "chaos.rot")

        let pulse = CABasicAnimation(keyPath: "transform.scale")
        pulse.fromValue = 0.9
        pulse.toValue = 1.1
        pulse.duration = 0.55
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(pulse, forKey: "chaos.pulse")

        // A full barrel roll every few seconds.
        let flip = CAKeyframeAnimation(keyPath: "transform.rotation.y")
        flip.values = [0, Double.pi * 2, Double.pi * 2]
        flip.keyTimes = [0, 0.18, 1]
        flip.duration = 7
        flip.repeatCount = .infinity
        layer.add(flip, forKey: "chaos.flip")
    }
}

private struct ChaosTap {
    let time: Date
    let origin: CGPoint
    let seed: Double
}

@available(iOS 15, *)
private struct ChaosView: View {
    @State private var t0 = Date()
    @State private var taps: [ChaosTap] = []
    private let buzz = Timer.publish(every: 0.45, on: .main, in: .common).autoconnect()
    private static let glyphs = ["⭐️", "✨", "💥", "🔥", "⚡️", "🎉", "💫", "🌈", "👾", "🍀", "💎", "🪩", "🦄", "Made by:", "Chucny", "Bracky"]

    var body: some View {
        ZStack {
            TimelineView(.animation) { tl in
                let t = tl.date.timeIntervalSince(t0)
                let hue = (t * 0.25).truncatingRemainder(dividingBy: 1)
                ZStack {
                    Color(hue: hue, saturation: 0.85, brightness: 1)
                        .opacity(0.28)
                        .edgesIgnoringSafeArea(.all)
                    Canvas { ctx, size in
                        draw(ctx, size: size, t: t, now: tl.date)
                    }
                    .edgesIgnoringSafeArea(.all)
                    VStack(spacing: 6) {
                        Text("WINDSTOCK")
                            .font(.system(size: 46, weight: .black, design: .rounded))
                            .foregroundColor(Color(hue: (hue + 0.5).truncatingRemainder(dividingBy: 1),
                                                   saturation: 0.9, brightness: 1))
                            .shadow(color: .black.opacity(0.6), radius: 6)
                            .scaleEffect(1 + 0.18 * sin(t * 7))
                            .rotationEffect(.degrees(sin(t * 2.3) * 14))
                        Text("BOOM!")
                            .font(.system(size: 18, weight: .heavy, design: .rounded))
                            .foregroundColor(.white)
                            .shadow(color: .black, radius: 3)
                    }
                    VStack {
                        Spacer()
                        Text("Fun crazy mode, right? Tell me if ya found this.")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().fill(Color.black.opacity(0.55)))
                            .padding(.bottom, 40)
                    }
                }
            }
            Color.black.opacity(0.001)
                .edgesIgnoringSafeArea(.all)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in addTap(v.location) }
                )
        }
        .onReceive(buzz) { _ in
            UIImpactFeedbackGenerator(style: .rigid)
                .impactOccurred(intensity: CGFloat.random(in: 0.3...1))
        }
    }

    private func addTap(_ p: CGPoint) {
        let now = Date()
        taps = taps.filter { now.timeIntervalSince($0.time) < 1.6 }
        taps.append(ChaosTap(time: now, origin: p, seed: Double.random(in: 0..<6.28)))
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
    }

    private func tri(_ x: Double) -> Double {
        let m = (x.truncatingRemainder(dividingBy: 2) + 2).truncatingRemainder(dividingBy: 2)
        return abs(m - 1)
    }

    private func draw(_ ctx: GraphicsContext, size: CGSize, t: Double, now: Date) {
        let sprites = Self.glyphs.map { ctx.resolve(Text($0).font(.system(size: 40))) }
        let n = sprites.count

        func put(_ s: GraphicsContext.ResolvedText, x: Double, y: Double,
                 rot: Double, scale: Double, alpha: Double = 1) {
            var c = ctx
            c.opacity = alpha
            c.translateBy(x: x, y: y)
            c.rotate(by: .radians(rot))
            c.scaleBy(x: scale, y: scale)
            c.draw(s, at: .zero)
        }

        // Emoji rain.
        for i in 0..<80 {
            let f = Double(i)
            let speed = 90 + (f * 37).truncatingRemainder(dividingBy: 160)
            let phase = (f * 53).truncatingRemainder(dividingBy: 1000)
            let sway = sin(t * (1 + f.truncatingRemainder(dividingBy: 3)) + f) * 30
            let x = (f * 97).truncatingRemainder(dividingBy: Double(size.width)) + sway
            let y = (phase + t * speed).truncatingRemainder(dividingBy: Double(size.height) + 120) - 60
            let s = 0.5 + (f * 13).truncatingRemainder(dividingBy: 10) / 8
            let dir: Double = i % 2 == 0 ? 1 : -1
            put(sprites[i % n], x: x, y: y,
                rot: t * (1 + f.truncatingRemainder(dividingBy: 4)) * dir, scale: s)
        }

        // Giant bouncers ricocheting around.
        for i in 0..<14 {
            let f = Double(i)
            let x = tri(t * 0.13 * (1 + f * 0.17) + f * 0.31) * Double(size.width)
            let y = tri(t * 0.11 * (1 + f * 0.13) + f * 0.57) * Double(size.height)
            put(sprites[(i * 5) % n], x: x, y: y,
                rot: t * (i % 2 == 0 ? 2 : -2), scale: 2.2 + sin(t * 3 + f))
        }

        // Tap bursts.
        for tap in taps {
            let age = now.timeIntervalSince(tap.time)
            let alpha = max(0, 1 - age / 1.5)
            for k in 0..<28 {
                let a = Double(k) / 28 * 2 * Double.pi + tap.seed
                let d = age * (220 + Double(k % 5) * 60)
                let x = Double(tap.origin.x) + cos(a) * d
                let y = Double(tap.origin.y) + sin(a) * d + 300 * age * age
                put(sprites[k % n], x: x, y: y, rot: age * 8 + Double(k), scale: 0.9, alpha: alpha)
            }
        }
    }
}

struct SettingsView: View {
    @WSAppStorage("WSDuoSplit") private var duoSplit = false
    @EnvironmentObject private var model: LauncherModel
    @State private var showingLog = false
    @State private var showingEditor = false
    @State private var exportedLog: URL?
    @State private var exportFailed = false
    @State private var showingReport = false
    @State private var showingDev = false
    @State private var fx: [FXEvent] = []
    /// Taps on Version; 10 in a row opens the dev menu.

    var body: some View {
        WSNavStack {
            List {
                Section(header: Text("Launching")) {
                    Toggle("Start the game automatically", isOn: $model.prefs.autoLaunch)
                    if model.prefs.autoLaunch {
                        VStack(alignment: .leading) {
                            WSLabeledContent("Wait",
                                value: String(format: "%.1f s", model.prefs.autoLaunchDelay))
                            Slider(value: $model.prefs.autoLaunchDelay, in: LauncherPrefs.minAutoLaunchDelay...10, step: 0.5)
                        }
                    }
                    Toggle("Inject the mods tweak", isOn: $model.prefs.injectTweak)
                }

                ProfileSection()

                Section(header: Text("Notifications")) {
                    Toggle("Enabled", isOn: $model.prefs.notificationsEnabled)
                    if model.prefs.notificationsEnabled {
                        if model.notifier.authorization != .authorized {
                            Button("Allow notifications") {
                                Task { await model.notifier.requestAuthorization() }
                            }
                        }
                        Toggle("Server started / stopped", isOn: $model.prefs.notifyServerState)
                        Toggle("Eggs ready to hatch", isOn: $model.prefs.notifyEggs)
                        Toggle("Lures running out", isOn: $model.prefs.notifyLures)
                        if model.prefs.notifyLures {
                            Stepper("Warn \(model.prefs.lureWarningMinutes) min before",
                                    value: $model.prefs.lureWarningMinutes, in: 1...30)
                        }
                        Button("Send a test notification") {
                            model.notifier.post(title: "Windstock",
                                                body: "Notifications are working.")
                        }
                    }
                }

                Section(header: Text("Profile")) {
                    WSLabeledContent("Active") {
                        TextField("default", text: $model.prefs.profile)
                            .multilineTextAlignment(.trailing)
                            .autocapitalization(.none)
                            .autocorrectionDisabled()
                    }
                    Text("Each profile is a separate save and settings container. "
                         + "Switching takes effect the next time the launcher starts, "
                         + "because the container is chosen before the app's first line runs.")
                        .font(.footnote).foregroundColor(.secondary)
                }

                BackupSection()

                SigningView()

                Section(header: Text("Server certificate")) {
                    if let ca = caCertificateURL {
                        WSShareLink(item: ca) {
                            WSLabel("Share the server's CA", systemImage: "lock.doc")
                        }
                        Text(("Built in and trusted inside the app — you do not "
                             + "need to install it. Share it only for a PC server "
                             + "that uses different certificates, or for tools "
                             + "outside Windstock: install the profile, then switch "
                             + "it on in Settings › General › About › Certificate "
                             + "Trust Settings.") as String)
                            .font(.footnote).foregroundColor(.secondary)
                    } else {
                        Text("No ca.crt in the bundle — run tools/stage_server.sh.")
                            .font(.footnote).foregroundColor(Theme.warn)
                    }
                }

                Section {
                    NavigationLink {
                        WorldDataView()
                    } label: {
                        WSLabel("World Data", systemImage: "globe.americas")
                    }
                } footer: {
                    Text("Download your country's real PokeStops and gyms.")
                }

                Section(header: Text("Game Editor")) {
                    Button {
                        showingEditor = true
                    } label: {
                        WSLabel("Open the editor", systemImage: "slider.horizontal.3")
                    }
                    // The editor belongs to the server on THIS phone; in Windstock
                    // Online the same ports hold a tunnel, and there is nothing to edit.
                    .disabled(model.serverState != .running || model.prefs.serverMode != .embedded)
                    if model.serverState == .running && model.prefs.serverMode == .embedded {
                        Text("Items, candy, stardust, XP and level, PokeStops and "
                             + "gyms, loot tables and accounts. Research and "
                             + "the events calendar unlock at level 5, so that is "
                             + "where to set it.")
                            .font(.footnote).foregroundColor(.secondary)
                    } else if model.prefs.serverMode != .embedded {
                        Text("The editor only works when you play offline. Windstock Online "
                             + "can't be edited from here — set Server to \"On this phone\" "
                             + "to use it.")
                            .font(.footnote).foregroundColor(Theme.warn)
                    } else {
                        Text("Start the server first — the editor runs inside it.")
                            .font(.footnote).foregroundColor(Theme.warn)
                    }
                }

                Section(header: Text("Where things are")) {
                    pathRow("Launcher", WSPaths.launcherRoot)
                    pathRow("Container", WSPaths.container(forProfile: model.prefs.profile))
                    pathRow("Server data", WSPaths.serverDataDir)
                }

                Section {
                    VersionRow(value: Self.versionString, openDev: { showingDev = true }) { level, origin, banner in
                        fireFX(level: level, origin: origin, banner: banner)
                    }
                    Button {
                        showingReport = true
                    } label: {
                        WSLabel("Report a problem", systemImage: "exclamationmark.bubble")
                    }
                    Button {
                        exportedLog = LogExport.make()
                        exportFailed = exportedLog == nil
                    } label: {
                        WSLabel("Send the log to the developer", systemImage: "square.and.arrow.up")
                    }
                    Button("Open the log") { showingLog = true }
                    if exportFailed {
                        Text("There is no log yet — open the game once first.")
                            .font(.footnote).foregroundColor(Theme.warn)
                    }
                } header: {
                    Text("Help")
                } footer: {
                    Text("If something goes wrong, report it right after it happens. "
                         + "Your location is rounded to about 10 km first, and passwords "
                         + "are never in the log.")
                }

                Section {
                    Toggle("Split screen (launcher | game)", isOn: $duoSplit)
                } header: {
                    Text("iPhone Duo")
                } footer: {
                    Text("On a wide window (the unfolded Duo, an iPad, a resized iPhone Mirroring window) "
                         + "the launcher keeps the left half and the game runs in the right half. "
                         + "Start the game after turning it on.")
                }
            }
            .wsTitle("Settings")
            .coordinateSpace(name: "ws-fx")
            .wsOverlay { FXLayer(events: fx) }
            .onAppear { model.profile.refresh() }
            .sheet(isPresented: $showingReport) { ReportProblemView() }
            .sheet(isPresented: $showingDev) { DevMenuView().environmentObject(model) }
            .sheet(item: $exportedLog) { url in
                ShareSheet(url: url)
            }
            .sheet(isPresented: $showingEditor) {
                GameEditorView(port: model.prefs.gameEditorPort)
            }
            .sheet(isPresented: $showingLog) {
                WSNavStack {
                    List { LogList(lines: model.logLines) }
                        .wsTitle("Log")
                        .wsNavButtons(trailing: {
                            Button("Done") { showingLog = false }
                        })
                }
            }
        }
    }

    /// "1.0 (20260921.1830)" -- the build is stamped by make_ipa.sh, so a
    /// tester can tell you exactly which IPA they are on. Read from the HOST
    /// bundle: mainBundle is the game's while it runs.
    private func fireFX(level: Int, origin: CGPoint, banner: String?) {
        let e = FXEvent(origin: origin, level: level, banner: banner)
        fx.append(e)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            fx.removeAll { $0.id == e.id }
        }
    }

    static var versionString: String {
        let info = Bundle(path: WSPaths.hostBundlePath)?.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// The CA the embedded server's leaf certificate is signed by, shipped
    /// read-only inside the bundle.
    private var caCertificateURL: URL? {
        let path = (WSPaths.pythonServerDir as NSString)
            .appendingPathComponent("certs/ca.crt")
        return FileManager.default.fileExists(atPath: path)
            ? URL(fileURLWithPath: path) : nil
    }

    private func pathRow(_ title: String, _ path: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline)
            Text(path)
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.secondary)
                .wsTextSelectable()
        }
    }
}
