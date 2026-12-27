import AppKit
import ServiceManagement
import SwiftUI

// The control window: opens with the app. Tiles are arranged on the left, with the real island previewed live beside
// them; the other sections switch background features and general behavior.

enum ControlSection: String, CaseIterable {
    case tiles = "Tiles", features = "Features", general = "General"
    var icon: String { switch self { case .tiles: "square.grid.2x2.fill"; case .features: "switch.2"; case .general: "gearshape.fill" } }
    var tint: Color { switch self { case .tiles: .ice; case .features: .neon; case .general: .volt } }
}

struct ControlView: View {
    let music: Music, clip: Clip, agents: Agents, notifs: Notifs, stats: Stats, bridge: Bridge, updater: AppUpdater, mixer: Mixer
    let showIsland: () -> Void, featuresChanged: () -> Void
    @State var section = ControlSection.tiles
    @State private var preview = NotchState()
    @Namespace private var ns

    static let size = CGSize(width: 860, height: 640)

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                tabs
                Group {
                    switch section {
                    case .tiles: TilesEditor(page: Binding(get: { preview.page }, set: { p in withAnimation(spring) { preview.page = p } }))
                    case .features: FeaturesEditor(music: music, clip: clip, agents: agents, bridge: bridge, changed: featuresChanged)
                    case .general: GeneralEditor(notifs: notifs)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .padding(.horizontal, 22).padding(.top, 40).padding(.bottom, 18)
            .frame(maxWidth: .infinity)

            VStack(spacing: 14) {
                BentoNotchView(s: preview, music: music, clip: clip, agents: agents, notifs: notifs, stats: stats, bridge: bridge, updater: updater, mixer: mixer)
                    .frame(width: 400, height: NotchState.chrome + Board.tallest + 40, alignment: .top)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                Button(action: showIsland) {
                    Text("Open the island").font(sans(12, .semibold)).foregroundStyle(Color.fg)
                        .padding(.horizontal, 14).frame(height: 28).background(Color.white.opacity(0.12), in: Capsule())
                }
                .buttonStyle(Press(depth: 0.95))
            }
            .frame(width: 400).frame(maxHeight: .infinity, alignment: .top)
            .background(LinearGradient(colors: [Color(white: 0.20), Color(white: 0.13)], startPoint: .top, endPoint: .bottom))
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(white: 0.085))
        .foregroundStyle(Color.fg)
        .environment(\.colorScheme, .dark)
        .onAppear { preview.open = true; preview.notch = CGSize(width: 180, height: 32) }
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(ControlSection.allCases, id: \.self) { x in
                let on = section == x
                Button { withAnimation(spring) { section = x } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: x.icon).font(.system(size: 11, weight: .semibold))
                        Text(x.rawValue).font(sans(13, .semibold))
                    }
                    .foregroundStyle(on ? Color.black : Color.ink2)
                    .padding(.horizontal, 13).frame(height: 30)
                    .background { if on { Capsule().fill(x.tint).matchedGeometryEffect(id: "section", in: ns) } }
                }
                .buttonStyle(Press(depth: 0.95))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

// MARK: - Tiles

private struct TilesEditor: View {
    @Binding var page: Page
    @State private var board = Board.shared
    @State private var weather = Weather.shared
    @State private var apps = Launcher.shared
    @State private var city = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Page", selection: $page) { ForEach(Page.allCases, id: \.self) { Text($0.label).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden()
                VStack(spacing: 6) {
                    if board[page].isEmpty {
                        Text("No tiles on this page yet. Add one below.").font(sans(12)).foregroundStyle(Color.ink2).frame(maxWidth: .infinity).padding(.vertical, 18)
                    }
                    ForEach(board[page]) { placed($0) }
                }
                if Board.height(board[page]) > Board.tallest {
                    Text("This page is taller than the island, so it will scroll.").font(sans(11)).foregroundStyle(Color.ink2)
                }
                if !board.unused.isEmpty {
                    Text("Add to \(page.label)").font(sans(14, .bold)).padding(.top, 6)
                    VStack(spacing: 6) { ForEach(board.unused) { unused($0) } }
                }
                Button("Reset all pages") { withAnimation(spring) { board.reset() } }
                    .buttonStyle(.plain).font(sans(12, .medium)).foregroundStyle(Color.ink2).padding(.top, 2)
            }
        }
        .scrollIndicators(.never)
    }

    private func placed(_ w: Widget) -> some View {
        let list = board[page]
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                name(w)
                Spacer(minLength: 4)
                small("chevron.up", "Move \(w.title) up") { board.shift(w, by: -1) }.disabled(list.first == w)
                small("chevron.down", "Move \(w.title) down") { board.shift(w, by: 1) }.disabled(list.last == w)
                Menu {
                    ForEach(Page.allCases.filter { $0 != page }, id: \.self) { p in
                        Button("Move to \(p.label)") { withAnimation(spring) { board.place(w, on: p) } }
                    }
                } label: { glyph("arrow.left.arrow.right") }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .help("move to another page").accessibilityLabel("Move \(w.title) to another page")
                small("xmark", "Remove \(w.title)") { board.place(w, on: nil) }
            }
            if w == .weather { cityField }
            if w == .apps { appPicker }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .tile(w.tint)
    }

    private func unused(_ w: Widget) -> some View {
        Button { withAnimation(spring) { board.place(w, on: page) } } label: {
            HStack(spacing: 10) {
                name(w)
                Spacer(minLength: 4)
                Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 24, height: 24).background(w.tint, in: Circle())
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(Press(depth: 0.98))
        .accessibilityLabel("Add \(w.title) to \(page.label)")
    }

    private func name(_ w: Widget) -> some View {
        HStack(spacing: 10) {
            Image(systemName: w.icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(w.tint).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(w.title).font(sans(13, .semibold))
                Text(w.about).font(sans(11)).foregroundStyle(Color.ink2)
            }
            .lineLimit(1)
        }
    }

    private var cityField: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                TextField("", text: $city, prompt: Text(weather.place?.name ?? "City, for example Tehran").foregroundStyle(Color.ink2))
                    .textFieldStyle(.plain).font(sans(12)).padding(.horizontal, 9).frame(height: 26)
                    .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onSubmit(setCity)
                Button("Set city", action: setCity).disabled(city.isEmpty || weather.busy)
            }
            Text(weather.problem ?? "Sends the city name to open-meteo.com. Your location is never read.")
                .font(sans(11)).foregroundStyle(weather.problem == nil ? Color.ink2 : .amber)
        }
    }
    private func setCity() { Task { await weather.setCity(city); if weather.problem == nil { city = "" } } }

    private var appPicker: some View {
        HStack(spacing: 6) {
            ForEach(apps.paths, id: \.self) { p in
                Button { apps.remove(p) } label: { Image(nsImage: NSWorkspace.shared.icon(forFile: p)).resizable().frame(width: 28, height: 28) }
                    .buttonStyle(Press()).help("remove \(Launcher.name(p))").accessibilityLabel("Remove \(Launcher.name(p))")
            }
            if apps.paths.count < Launcher.most { Button("Add apps…") { apps.pick() } }
            if !apps.paths.isEmpty { Text("Click one to remove it").font(sans(11)).foregroundStyle(Color.ink2) }
        }
    }

    private func small(_ icon: String, _ name: String, _ act: @escaping () -> Void) -> some View {
        Button { withAnimation(spring) { act() } } label: { glyph(icon) }.buttonStyle(Press()).help(name.lowercased()).accessibilityLabel(name)
    }
    private func glyph(_ icon: String) -> some View { Glyph(icon: icon) }
}

private struct Glyph: View {
    let icon: String
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(enabled ? Color.fg : Color.white.opacity(0.22))
            .frame(width: 24, height: 24).background(Color.white.opacity(enabled ? 0.12 : 0.04), in: Circle()).contentShape(Circle())
    }
}

// MARK: - Features

private struct FeaturesEditor: View {
    let music: Music, clip: Clip, agents: Agents, bridge: Bridge, changed: () -> Void
    @State private var prefs = Prefs.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                group("Cards under the notch", .violet) {
                    pref("Messages", "When WhatsApp, Telegram or Slack gets something new", .messageCards)
                    pref("AI sessions", "When Claude Code finishes a turn", .aiCards)
                    pref("Power and heat", "Charger, low battery and running hot", .systemCards)
                }
                group("AI", .neon) {
                    row("Answer Claude Code from the notch", bridge.setupError ?? "Adds hooks to ~/.claude/settings.json",
                        Binding(get: { bridge.connected }, set: { bridge.connect($0) }))
                    row("Sounds", "Play a sound when a session needs you or finishes", Binding(get: { agents.soundsEnabled }, set: { agents.soundsEnabled = $0 }))
                }
                group("Music", .hot) {
                    row("Lyrics", "Look up synced lyrics on lrclib.net", Binding(get: { music.lyricsOn }, set: { music.lyricsOn = $0 }))
                    row("Lyrics under the notch", "Show the current line while a song plays", Binding(get: { music.island }, set: { music.island = $0 }))
                        .disabled(!music.lyricsOn)
                }
                group("Closed notch", .ice) {
                    pref("Now playing", "Cover and moving bars", .notchMusic)
                    pref("AI sessions", "How many are running or waiting", .notchAI)
                    pref("Message badges", "Telegram, WhatsApp and Slack", .notchBadges)
                }
                group("In the background", .amber) {
                    pref("Clipboard history", "Remember what you copy until you quit", .clipHistory)
                    pref("Drop shelf", "The tab on the right screen edge", .shelf)
                }
            }
        }
        .scrollIndicators(.never)
    }

    private func pref(_ title: String, _ sub: String, _ k: Prefs.Key) -> some View {
        row(title, sub, Binding(get: { prefs[k] }, set: { prefs[k] = $0; changed() }))
    }
}

@ViewBuilder private func group<C: View>(_ title: String, _ tint: Color, @ViewBuilder _ content: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 7) {
        Text(title).font(sans(14, .bold))
        VStack(spacing: 10) { content() }.padding(12).tile(tint).tint(tint)
    }
}

private func row(_ title: String, _ sub: String, _ on: Binding<Bool>) -> some View {
    Toggle(isOn: on) {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(sans(13, .semibold))
            Text(sub).font(sans(11)).foregroundStyle(Color.ink2)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .toggleStyle(.switch).controlSize(.small)
}

// MARK: - General

private struct GeneralEditor: View {
    let notifs: Notifs
    @State private var prefs = Prefs.shared
    @State private var boot = SMAppService.mainApp.status == .enabled
    @State private var trusted = AXIsProcessTrusted()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            group("Behavior", .volt) {
                row("Launch at login", "Starts quietly, without this window", Binding(get: { boot }, set: { on in
                    try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    boot = SMAppService.mainApp.status == .enabled
                }))
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Open on hover").font(sans(13, .semibold))
                        Text("How long to rest on the notch").font(sans(11)).foregroundStyle(Color.ink2)
                    }
                    Spacer()
                    Picker("Hover delay", selection: Binding(get: { prefs.dwell }, set: { prefs.dwell = $0 })) {
                        Text("Right away").tag(0.03); Text("Quick").tag(0.12); Text("Relaxed").tag(0.35); Text("Slow").tag(0.7)
                    }
                    .labelsHidden().fixedSize()
                }
            }
            group("Permissions", .jade) {
                permission("Accessibility", "Instant message cards", trusted, "Privacy_Accessibility")
                permission("Full Disk Access", "Message history", !notifs.denied, "Privacy_AllFiles")
                permission("Automation", "Apple Music, Spotify and Chrome tabs", nil, "Privacy_Automation")
            }
            Button("Quit TopNotch") { NSApp.terminate(nil) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in trusted = AXIsProcessTrusted() }
    }

    /// `ok` is nil when macOS won't say without asking the user.
    private func permission(_ title: String, _ sub: String, _ ok: Bool?, _ pane: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: ok == true ? "checkmark.circle.fill" : ok == false ? "exclamationmark.triangle.fill" : "questionmark.circle.fill")
                .foregroundStyle(ok == true ? Color.neon : ok == false ? .amber : .ink2)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(sans(13, .semibold))
                Text(ok == true ? sub + ": allowed" : ok == false ? sub + ": not allowed yet" : sub).font(sans(11)).foregroundStyle(Color.ink2)
            }
            Spacer()
            Button("Open Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!) }
        }
    }
}
