import AppKit
import CoreAudio
import ServiceManagement
import SwiftUI

// The open island: a tall panel of dark tiles that drops out of the notch, three pages switched from the dock at the
// bottom. A tile shows the gist of a feature; opening it springs the island wide into that feature's full view.

enum Page: String, CaseIterable {
    case home, work, mac
    var icon: String { switch self { case .home: "house.fill"; case .work: "briefcase.fill"; case .mac: "cpu" } }
    var label: String { switch self { case .home: "Home"; case .work: "Work"; case .mac: "This Mac" } }
    var tint: Color { switch self { case .home: .ice; case .work: .neon; case .mac: .volt } }
}

extension NotchState {
    /// The full view's top bar. Its content starts `gap` below it and stops `foot` above the edge.
    static func header(_ notch: CGFloat) -> CGFloat { max(36, notch) }
    static let gap: CGFloat = 10, foot: CGFloat = 16, openFlare: CGFloat = 12
    /// Everything under the notch, page area and dock included.
    static let bentoWidth: CGFloat = 372, chrome: CGFloat = 66  // chrome: the gap under the notch, the dock and its margins
    var openSize: CGSize { detail ? expandedSize : CGSize(width: Self.bentoWidth, height: notch.height + Self.chrome + Board.shared.height) }

    func show(_ t: Tab) { withAnimation(spring) { tab = t; detail = true } }
}

extension Color {
    static let ink2 = Color.white.opacity(0.68)
}

// MARK: - Root

struct BentoNotchView: View {
    let s: NotchState, music: Music, clip: Clip, agents: Agents, notifs: Notifs, stats: Stats, bridge: Bridge, updater: AppUpdater, mixer: Mixer

    var flare: CGFloat { s.open ? NotchState.openFlare : NotchState.collapsedFlare }
    /// The TV playing under the closed notch.
    var miniTV: Bool { !s.open && toast == nil && s.tv.pinned && s.tv.selection != nil }
    var toast: Flash? { s.open ? nil : s.flash }
    var lyricIsland: Bool { !s.open && toast == nil && !miniTV && music.island && music.playing && !music.lyrics.isEmpty }

    var size: CGSize {
        if s.open { return s.openSize }
        let w = s.notch.width + 2 * (NotchState.wing + flare)
        if toast != nil { return CGSize(width: max(w, AppDelegate.toast.width), height: s.notch.height + AppDelegate.toast.height) }
        if miniTV { return s.pinnedTVSize }
        return lyricIsland ? CGSize(width: max(w, 620), height: s.notch.height + 58) : CGSize(width: w, height: s.notch.height)
    }

    var body: some View {
        let shape = IslandNotchShape(top: flare, bottom: s.open ? 30 : toast != nil || miniTV ? 18 : lyricIsland ? 24 : 10)
        let glass = s.open && !s.detail
        ZStack(alignment: .top) {
            ZStack {
                if glass { Frost().transition(.opacity) }
                // solid at the notch, so the two read as one piece; glass only where the dock is
                LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.55),
                                       .init(color: .black.opacity(glass ? 0.6 : 1), location: 1)], startPoint: .top, endPoint: .bottom)
                if s.open, s.detail {
                    RadialGradient(colors: [(s.tab == .music ? music.tint : s.tab.accent).opacity(0.24), .clear],
                                   center: UnitPoint(x: 0.5, y: 1.25), startRadius: 0, endRadius: 420)
                }
                if s.open, s.detail, s.tab == .music, let art = music.art {
                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fill).blur(radius: 60).opacity(0.35)
                    LinearGradient(colors: [.black.opacity(0.7), .black.opacity(0.15)], startPoint: .top, endPoint: .bottom)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(shape)
            .shadow(color: .black.opacity(size.height > s.notch.height ? 0.5 : 0), radius: 18, y: 8)

            Group {
                if s.open, s.detail {
                    RedesignedExpanded(s: s, music: music, clip: clip, agents: agents, notifs: notifs, stats: stats, bridge: bridge, updater: updater, mixer: mixer)
                        .padding(.horizontal, flare + 16)
                        .transition(appear)
                } else if s.open {
                    Bento(s: s, music: music, clip: clip, agents: agents, notifs: notifs, stats: stats, bridge: bridge, mixer: mixer)
                        .padding(.horizontal, flare + 10)
                        .transition(appear)
                } else {
                    RedesignedCollapsed(s: s, music: music, agents: agents, notifs: notifs, stats: stats, bridge: bridge, lyric: lyricIsland)
                        .padding(.horizontal, flare + 4)
                        .transition(.opacity.animation(.easeInOut(duration: 0.18)))
                }
            }

            // one web view for both places, so the video keeps playing as the island opens and closes
            if let player = s.tv.player {
                let full = s.open && s.detail && s.tab == .tv, tv = s.tv.dimensions, top = NotchState.header(s.notch.height) + NotchState.gap
                TVPlayer(webView: player)
                    .frame(width: tv.width, height: tv.height)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    // in the full view it sits exactly on TVPane's empty screen
                    .padding(.top, full ? top + (s.expandedSize.height - top - NotchState.foot - tv.height) / 2 : s.notch.height)
                    .offset(x: full ? (tv.width - s.expandedSize.width) / 2 + NotchState.openFlare + 16 : 0)
                    .frame(width: size.width, height: size.height, alignment: .top)
                    .clipShape(shape)
                    .opacity(full || miniTV ? 1 : 0)
                    .allowsHitTesting(full || miniTV)
                    .accessibilityHidden(!(full || miniTV))
            }
        }
        .frame(width: size.width, height: size.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(spring, value: size)
        .environment(\.colorScheme, .dark)
    }

    private var appear: AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .top)).animation(spring.delay(0.06)),
                    removal: .opacity.animation(.easeOut(duration: 0.1)))
    }
}

/// The desktop, blurred, behind the bottom of the panel.
struct Frost: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

// MARK: - Tiles

/// A dark tile lit from its top corner in its feature's color. Each feature keeps one color everywhere it appears;
/// red and amber are left to mean "running hot" and "waiting for you".
struct Tile: ViewModifier {
    var tint: Color, hover = false
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        content
            .background(LinearGradient(colors: [tint.opacity(hover ? 0.34 : 0.24), tint.opacity(hover ? 0.14 : 0.07)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), in: shape)
            .background(Color(white: 0.07), in: shape)
    }
}

extension View {
    func tile(_ tint: Color, hover: Bool = false) -> some View { modifier(Tile(tint: tint, hover: hover)) }
}

/// A tile that is one big button into a feature's full view.
struct OpenTile<Content: View>: View {
    let name: String, tint: Color, open: () -> Void
    @ViewBuilder var content: Content
    @State private var hover = false

    var body: some View {
        Button(action: open) {
            content.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .tile(tint, hover: hover)
        }
        .buttonStyle(Press(depth: 0.97))
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .help("open \(name.lowercased())")
    }
}

struct TileHead<Trailing: View>: View {
    let icon: String, title: String, tint: Color
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint).frame(width: 16)
            Text(title).font(sans(12, .semibold)).lineLimit(1)
            Spacer(minLength: 4)
            trailing
        }
        .foregroundStyle(Color.fg)
        .frame(height: 22)
    }
}

/// The round "more" button in a tile's corner.
struct More: View {
    let name: String, open: () -> Void
    var body: some View {
        Button(action: open) {
            Image(systemName: "ellipsis").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.fg)
                .frame(width: 22, height: 22).background(Color.white.opacity(0.13), in: Circle())
        }
        .buttonStyle(Press())
        .help("open \(name)")
        .accessibilityLabel("Open \(name)")
    }
}

struct Quiet: View {
    let text: String
    var body: some View {
        Text(text).font(sans(12)).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Panel

struct Bento: View {
    let s: NotchState, music: Music, clip: Clip, agents: Agents, notifs: Notifs, stats: Stats, bridge: Bridge, mixer: Mixer
    @Namespace private var ns
    @State private var boot = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(spacing: 0) {
            wings.frame(height: s.notch.height).padding(.bottom, 8)
            Group {
                let ws = Board.shared[s.page]
                if ws.isEmpty {
                    VStack(spacing: 8) {
                        Text("No tiles on this page").font(sans(13, .semibold))
                        Button("Add some") { Main.delegate.openControl() }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if Board.height(ws) > Board.tallest {
                    ScrollView { VStack(spacing: Board.gap) { ForEach(ws) { w in widget(w).frame(height: w.height) } } }
                        .scrollIndicators(.never).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    VStack(spacing: Board.gap) {
                        ForEach(ws) { w in widget(w).frame(minHeight: w.height, maxHeight: w.grows ? .infinity : w.height) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .id(s.page)
            .transition(.opacity)
            dock.padding(.top, 10)
        }
        .padding(.bottom, 12)
        .foregroundStyle(Color.fg)
    }

    @ViewBuilder private func widget(_ w: Widget) -> some View {
        switch w {
        case .music: NowTile(s: s, m: music, mixer: mixer)
        case .switches: Switches()
        case .days: DayTiles(s: s)
        case .clipboard: ClipTile(s: s, clip: clip)
        case .timer: TimerTile()
        case .weather: WeatherTile()
        case .apps: AppsTile()
        case .sessions: SessionsTile(s: s, agents: agents, bridge: bridge)
        case .messages: MessagesTile(s: s, notifs: notifs)
        case .tasks: TodoTile(s: s)
        case .gauges: GaugeTiles(s: s, stats: stats)
        case .procs: ProcsTile(s: s, stats: stats)
        case .github: GitHubTile(s: s)
        }
    }

    /// Either side of the notch: sessions on the left, unread messages on the right.
    private var wings: some View {
        HStack(spacing: 0) {
            HStack(spacing: 4) {
                if !agents.live.isEmpty {
                    Image(systemName: "sparkle").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.neon)
                    Text("\(agents.live.count)").font(sans(11, .semibold)).monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            Color.clear.frame(width: s.notch.width + 8)
            HStack(spacing: 4) {
                Spacer(minLength: 0)
                if notifs.unseen > 0 {
                    Image(systemName: "bubble.left.and.bubble.right.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.violet)
                    Text("\(min(notifs.unseen, 99))").font(sans(11, .semibold)).monospacedDigit()
                }
            }
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Color.ink2)
        .padding(.horizontal, 6)
    }

    private var dock: some View {
        HStack {
            Menu {
                ForEach(Tab.allCases, id: \.self) { t in
                    Button { s.show(t) } label: { Label(t.title, systemImage: t.icon) }
                }
                Divider()
                Button { Main.delegate.openControl() } label: { Label("Customize…", systemImage: "square.grid.2x2.fill") }
                Button("Quit TopNotch") { NSApp.terminate(nil) }
            } label: { knob("ellipsis") }
                .help("all features")
                .accessibilityLabel("All features")
            Spacer()
            HStack(spacing: 2) {
                ForEach(Page.allCases, id: \.self) { p in
                    let on = s.page == p
                    Button { withAnimation(spring) { s.page = p } } label: {
                        Image(systemName: p.icon).font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(on ? Color.black : Color.ink2)
                            .frame(width: 42, height: 32)
                            .background { if on { Capsule().fill(p.tint).matchedGeometryEffect(id: "page", in: ns) } }
                    }
                    .buttonStyle(Press())
                    .help(p.label)
                    .accessibilityLabel(p.label)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(2)
            .background(Color.white.opacity(0.08), in: Capsule())
            Spacer()
            Menu {
                Toggle("Launch at login", isOn: Binding(get: { boot }, set: { _ in
                    try? boot ? SMAppService.mainApp.unregister() : SMAppService.mainApp.register()
                    boot = SMAppService.mainApp.status == .enabled
                }))
                Toggle("Lyrics", isOn: Binding(get: { music.lyricsOn }, set: { music.lyricsOn = $0 }))
                Toggle("Lyrics under the notch", isOn: Binding(get: { music.island }, set: { music.island = $0 })).disabled(!music.lyricsOn)
                Toggle("AI reaction sounds", isOn: Binding(get: { agents.soundsEnabled }, set: { agents.soundsEnabled = $0 }))
            } label: { knob("slider.horizontal.3") }
                .help("settings")
                .accessibilityLabel("Settings")
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .frame(height: 36)
    }

    private func knob(_ icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.fg)
            .frame(width: 36, height: 36).background(Color.white.opacity(0.13), in: Circle()).contentShape(Circle())
    }
}

extension Tab {
    var title: String {
        switch self {
        case .agents: "AI sessions"; case .music: "Music"; case .tv: "TV"; case .clip: "Clipboard"; case .notes: "Scratchpad"
        case .cal: "Calendar"; case .github: "GitHub"; case .msgs: "Messages"; case .sys: "System"
        }
    }
}

// MARK: - Home

struct DayTiles: View {
    let s: NotchState

    var body: some View {
        HStack(spacing: 8) {
            TimelineView(.periodic(from: .now, by: 1)) { tl in today(tl.date) }
            TimelineView(.periodic(from: .now, by: 1)) { tl in now(tl.date) }
        }
    }

    private func today(_ d: Date) -> some View {
        let x = Jalali.ymd(d)
        return OpenTile(name: "Calendar", tint: .jade) { s.show(.cal) } content: {
            VStack(alignment: .leading, spacing: 0) {
                TileHead(icon: "calendar", title: Jalali.dayNames[Jalali.cal.component(.weekday, from: d) - 1], tint: .jade) {}
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(Jalali.num(x.d)) \(Jalali.months[x.m - 1])").font(sans(18, .bold))
                    Spacer(minLength: 0)
                    Text(Jalali.num(x.y)).font(sans(11, .medium)).foregroundStyle(Color.ink2)
                }
                .lineLimit(1)
            }
        }
    }

    private func now(_ d: Date) -> some View {
        OpenTile(name: "Calendar", tint: .amber) { s.show(.cal) } content: {
            VStack(alignment: .leading, spacing: 0) {
                TileHead(icon: "clock.fill", title: d.formatted(.dateTime.weekday(.wide)), tint: .amber) {}
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(d, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)).font(sans(18, .bold)).monospacedDigit()
                    Spacer(minLength: 0)
                    Text(d, format: .dateTime.day().month(.abbreviated)).font(sans(11, .medium)).foregroundStyle(Color.ink2)
                }
                .lineLimit(1)
            }
        }
    }
}

struct NowTile: View {
    let s: NotchState, m: Music, mixer: Mixer

    var body: some View {
        Group {
            if m.app == nil {
                VStack(spacing: 4) {
                    Image(systemName: "music.note").font(.system(size: 20, weight: .medium)).foregroundStyle(Color.ink2)
                    Text("Nothing playing").font(sans(13, .semibold))
                    Text("Start a song in Apple Music or Spotify.").font(sans(11)).foregroundStyle(Color.ink2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                player
            }
        }
        .padding(12)
        .background {
            if m.app != nil, let a = m.art {  // the cover, out of focus, as the tile's own light
                Color.clear.overlay { Image(nsImage: a).resizable().aspectRatio(contentMode: .fill).blur(radius: 34) }
                    .overlay(Color.black.opacity(0.62))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .tile(m.tint)
    }

    private var player: some View {
        VStack(spacing: 0) {
            Button { mixer.shown = false; s.show(.music) } label: {
                HStack(spacing: 11) {
                    Group {
                        if let a = m.art { Image(nsImage: a).resizable().aspectRatio(contentMode: .fill) }
                        else { Color.white.opacity(0.1).overlay(Image(systemName: "music.note").foregroundStyle(Color.ink2)) }
                    }
                    .frame(width: 50, height: 50)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.title).font(sans(14, .bold)).lineLimit(1)
                        Text(m.artist).font(sans(12, .medium)).foregroundStyle(m.tint).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(Press(depth: 0.98))
            .help("open music")
            Spacer(minLength: 0)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !m.playing)) { tl in
                let now = m.now(tl.date)
                HStack(spacing: 9) {
                    Text(clock(now)).frame(minWidth: 28, alignment: .leading)
                    Scrub(value: now / m.dur, color: m.tint, name: "Position") { m.seek($0 * m.dur) }
                    Text("-" + clock(m.dur - now)).frame(minWidth: 32, alignment: .trailing)
                }
                .font(sans(10, .medium)).monospacedDigit().foregroundStyle(Color.ink2)
            }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                key("music.note.list", 14, m.lyricsOn ? "Lyrics on: click to turn off" : "Lyrics off: click to turn on", dim: !m.lyricsOn) { m.lyricsOn.toggle() }
                key("backward.fill", 17, "Previous track") { m.send("previous track") }
                key(m.playing ? "pause.fill" : "play.fill", 25, m.playing ? "Pause" : "Play", tint: m.tint) { m.toggle() }
                key("forward.fill", 17, "Next track") { m.send("next track") }
                key("slider.vertical.3", 14, "Volume of each app") { mixer.shown = true; s.show(.music) }
            }
            .frame(height: 34)
        }
    }

    private func key(_ icon: String, _ size: CGFloat, _ name: String, dim: Bool = false, tint: Color = .fg, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(dim ? Color.fg3 : tint)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(Press())
        .help(name)
        .accessibilityLabel(name)
    }
}

/// Four one-tap Mac controls. None of them needs a permission.
struct Switches: View {
    @State private var awake = Awake.shared
    @State private var muted = SystemMute.get()

    var body: some View {
        HStack(spacing: 8) {
            button("cup.and.saucer.fill", .amber, awake.on ? "Keeping the Mac awake: click to stop" : "Keep the Mac awake", on: awake.on) { awake.toggle() }
            button(muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill", .hot, muted == true ? "Unmute the Mac" : "Mute the Mac", on: muted == true) {
                SystemMute.set(!(muted ?? false)); muted = SystemMute.get()
            }
            .disabled(muted == nil)  // some HDMI and USB outputs have no mute
            button("rectangle.dashed", .ice, "Take a screenshot", on: false) {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app"))
            }
            button("moon.fill", .violet, "Turn the display off", on: false) {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
                p.arguments = ["displaysleepnow"]
                try? p.run()
            }
        }
        .onAppear { muted = SystemMute.get() }
    }

    private func button(_ icon: String, _ tint: Color, _ name: String, on: Bool, _ act: @escaping () -> Void) -> some View {
        SwitchTile(icon: icon, tint: tint, name: name, on: on, act: act)
    }
}

struct SwitchTile: View {
    let icon: String, tint: Color, name: String, on: Bool, act: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button { withAnimation(.easeOut(duration: 0.15)) { act() } } label: {
            Image(systemName: icon).font(.system(size: 18, weight: .medium))
                .foregroundStyle(on ? Color.black : enabled ? tint : Color.fg3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(on ? tint : .clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))  // on: solid color, dark icon
                .tile(tint, hover: hover && enabled)
        }
        .buttonStyle(Press(depth: 0.94))
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Holds off idle sleep while on. Released by macOS if TopNotch quits.
@Observable final class Awake {
    static let shared = Awake()
    private(set) var on = false
    @ObservationIgnored private var token: NSObjectProtocol?

    func toggle() {
        if let token { ProcessInfo.processInfo.endActivity(token); self.token = nil }
        else { token = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: "Keep awake") }
        on = token != nil
    }
}

/// Mute on the current output device. nil when the device can't be muted.
enum SystemMute {
    private static var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput,
                                                            mElement: kAudioObjectPropertyElementMain)
    private static func device() -> AudioObjectID? {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
                                           mElement: kAudioObjectPropertyElementMain)
        var id = AudioObjectID(0), n = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &id) == noErr, id != 0 else { return nil }
        return id
    }
    static func get() -> Bool? {
        guard let d = device() else { return nil }
        var can: DarwinBoolean = false, v: UInt32 = 0, n = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectIsPropertySettable(d, &address, &can) == noErr, can.boolValue,
              AudioObjectGetPropertyData(d, &address, 0, nil, &n, &v) == noErr else { return nil }
        return v != 0
    }
    static func set(_ on: Bool) {
        guard let d = device() else { return }
        var v: UInt32 = on ? 1 : 0
        AudioObjectSetPropertyData(d, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v)
    }
}

struct ClipTile: View {
    let s: NotchState, clip: Clip
    @State private var copied: String?
    @State private var hover: String?

    /// "#E4572E" → its color
    static func hex(_ t: String) -> Color? {
        let t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count == 7, t.hasPrefix("#"), let v = UInt32(t.dropFirst(), radix: 16) else { return nil }
        return Color(red: Double(v >> 16) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TileHead(icon: "doc.on.clipboard.fill", title: "Clipboard", tint: .ice) { More(name: "clipboard") { s.show(.clip) } }
            if clip.items.isEmpty {
                Quiet(text: "Things you copy show up here.")
            } else {
                ForEach(clip.items.prefix(4), id: \.self) { row($0) }
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity)
        .tile(.ice)
    }

    private func row(_ t: String) -> some View {
        let done = copied == t, color = Self.hex(t)
        return Button {
            clip.copy(t)
            withAnimation(spring) { copied = t }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { withAnimation { copied = nil } }
        } label: {
            HStack(spacing: 8) {
                Group {
                    if let color, !done { RoundedRectangle(cornerRadius: 4).fill(color).frame(width: 12, height: 12) }
                    else { Image(systemName: done ? "checkmark" : ClipPane(clip: clip).kind(t).icon).font(.system(size: 10, weight: .medium)) }
                }
                .foregroundStyle(done ? Color.neon : Color.ice).frame(width: 16)
                Text(done ? "Copied" : t.replacingOccurrences(of: "\n", with: " ")).font(sans(12, .medium)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(height: 24)
            .padding(.horizontal, 4)
            .background(hover == t ? Color.white.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .padding(.horizontal, -4)
        }
        .buttonStyle(Press(depth: 0.98))
        .onHover { hover = $0 ? t : hover == t ? nil : hover }
        .help("copy again")
    }
}

// MARK: - Work

struct SessionsTile: View {
    let s: NotchState, agents: Agents, bridge: Bridge

    var body: some View {
        // whoever is waiting for you comes first
        let list = agents.live.filter { $0.state == .wait } + agents.live.filter { $0.state != .wait }
        return VStack(alignment: .leading, spacing: 4) {
            TileHead(icon: "sparkles", title: "AI sessions", tint: .neon) {
                if let u = agents.accountSession {
                    Text("\(Int(u.percent.rounded()))% of 5h limit").font(sans(11)).monospacedDigit().foregroundStyle(Color.ink2)
                }
                More(name: "AI sessions") { s.show(.agents) }
            }
            if !bridge.asks.isEmpty {
                Button { s.show(.agents) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "hand.raised.fill").font(.system(size: 11, weight: .semibold)).frame(width: 16)
                        Text(bridge.asks.count == 1 ? "\(bridge.asks[0].project) needs an answer" : "\(bridge.asks.count) sessions need an answer")
                            .font(sans(12, .semibold)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Color.amber).frame(height: 28).padding(.horizontal, 8)
                    .background(Color.amber.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(Press(depth: 0.98))
            }
            if list.isEmpty {
                Quiet(text: "Claude Code and Codex sessions show up here.")
            } else {
                ForEach(list.prefix(bridge.asks.isEmpty ? 3 : 2)) { a in
                    let host = bridge.host(for: a)
                    Button { if let host { bridge.jump(host, cwd: a.cwd) } else { s.show(.agents) } } label: {
                        HStack(spacing: 8) {
                            Circle().fill(a.state == .wait ? Color.amber : Color.neon).frame(width: 6, height: 6).frame(width: 16)
                            Text(a.project).font(sans(12, .semibold)).lineLimit(1).layoutPriority(1)
                            Text(a.state == .wait ? "your turn" : a.detail).font(sans(11)).foregroundStyle(a.state == .wait ? Color.amber : Color.ink2).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(ago(a.updated)).font(sans(11)).monospacedDigit().foregroundStyle(Color.ink2)
                        }
                        .frame(height: 28)
                    }
                    .buttonStyle(Press(depth: 0.98))
                    .help(host.map { "jump to this session in \($0.name)" } ?? a.detail)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .tile(.neon)
    }

}

struct MessagesTile: View {
    let s: NotchState, notifs: Notifs

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TileHead(icon: "bubble.left.and.bubble.right.fill", title: "Messages", tint: .violet) { More(name: "messages") { s.show(.msgs) } }
            if notifs.denied {
                Quiet(text: "Needs Full Disk Access. Open Messages to set it up.")
            } else if notifs.items.isEmpty {
                Quiet(text: "WhatsApp, Telegram and Slack messages show up here.")
            } else {
                ForEach(notifs.items.prefix(2)) { x in
                    Button { notifs.open(x) } label: {
                        HStack(spacing: 9) {
                            Image(systemName: x.icon).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 26, height: 26).background(x.brand, in: Circle())
                            VStack(alignment: .leading, spacing: 0) {
                                Text(x.title.isEmpty ? x.appName : x.title).font(sans(12, .semibold)).lineLimit(1)
                                Text(x.body).font(sans(11)).foregroundStyle(Color.ink2).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Text(ago(x.date)).font(sans(11)).monospacedDigit().foregroundStyle(Color.ink2)
                        }
                        .frame(height: 36)
                    }
                    .buttonStyle(Press(depth: 0.98))
                    .help("open in \(x.appName)")
                }
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .tile(.violet)
    }
}

/// The scratchpad's open tasks: add one, tick one off.
struct TodoTile: View {
    let s: NotchState
    @AppStorage("todos") private var raw = "[]"
    @State private var draft = ""

    private var todos: [Todo] { (try? JSONDecoder().decode([Todo].self, from: Data(raw.utf8))) ?? [] }
    private func save(_ t: [Todo]) {
        guard let d = try? JSONEncoder().encode(t) else { return }
        withAnimation(spring) { raw = String(decoding: d, as: UTF8.self) }
    }

    var body: some View {
        let open = todos.filter { !$0.done }.sorted { $0.flag && !$1.flag }
        VStack(alignment: .leading, spacing: 4) {
            TileHead(icon: "checklist", title: "Tasks", tint: .amber) {
                if open.count > 2 { Text("\(open.count) open").font(sans(11)).foregroundStyle(Color.ink2) }
                More(name: "scratchpad") { s.show(.notes) }
            }
            TextField("", text: $draft, prompt: Text("Add a task").foregroundStyle(Color.ink2))
                .textFieldStyle(.plain).font(sans(12))
                .onSubmit {
                    let t = draft.trimmingCharacters(in: .whitespaces)
                    if !t.isEmpty { save([Todo(text: t)] + todos); draft = "" }
                }
                .padding(.horizontal, 9).frame(height: 28)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            if open.isEmpty {
                Quiet(text: "All clear.")
            } else {
                ForEach(open.prefix(2)) { t in
                    Button {
                        var all = todos
                        if let i = all.firstIndex(where: { $0.id == t.id }) { all[i].done = true; save(all) }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "circle").font(.system(size: 13)).foregroundStyle(Color.amber).frame(width: 16)
                            Text(t.text).font(sans(12, .medium)).lineLimit(1)
                            Spacer(minLength: 0)
                            if t.flag { Image(systemName: "flag.fill").font(.system(size: 10)).foregroundStyle(Color.ink2) }
                        }
                        .frame(height: 26)
                    }
                    .buttonStyle(Press(depth: 0.98))
                    .help("mark as done")
                }
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .tile(.amber)
    }
}

// MARK: - This Mac

struct GaugeTiles: View {
    let s: NotchState, stats: Stats

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                gauge("cpu", .volt, "CPU", "\(Int(stats.cpu * 100))%", "\(stats.cores) cores", stats.cpu)
                gauge("memorychip", .violet, "Memory", "\(Int(stats.mem * 100))%", "of \(fmtBytes(Double(stats.memTotal)))", stats.mem)
            }
            .frame(height: 88)
            HStack(spacing: 8) {
                if let b = stats.battery {
                    gauge(b.plugged ? "bolt.fill" : "battery.75percent", .neon, "Battery", "\(b.pct)%",
                          b.charging ? "charging" : b.plugged ? "plugged in" : b.mins.map { mins($0) + " left" } ?? "on battery",
                          Double(b.pct) / 100, alert: !b.plugged && b.pct <= 20)
                }
                let used = 1 - Double(stats.diskFree) / Double(max(1, stats.diskTotal))
                gauge("internaldrive", .ice, "Disk", fmtBytes(Double(stats.diskFree)), "free", used, alert: used > 0.95)
            }
            .frame(height: 88)
        }
    }

    private func gauge(_ icon: String, _ tint: Color, _ title: String, _ value: String, _ sub: String, _ frac: Double, alert: Bool? = nil) -> some View {
        OpenTile(name: "System", tint: tint) { s.show(.sys) } content: {
            VStack(alignment: .leading, spacing: 0) {
                TileHead(icon: icon, title: title, tint: tint) {}
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(value).font(sans(18, .bold)).monospacedDigit().contentTransition(.numericText())
                    Spacer(minLength: 0)
                    Text(sub).font(sans(11)).foregroundStyle(Color.ink2)
                }
                .lineLimit(1)
                Capsule().fill(Color.white.opacity(0.15)).frame(height: 4)
                    .overlay(alignment: .leading) {
                        GeometryReader { g in
                            Capsule().fill(alert ?? (frac > 0.9) ? Color.hot : tint).frame(width: max(4, g.size.width * min(1, max(0, frac))))
                        }
                    }
                    .padding(.top, 6)
            }
        }
    }
}

struct GitHubTile: View {
    let s: NotchState
    @AppStorage("githubUsername") private var github = ""

    var body: some View {
        OpenTile(name: "GitHub", tint: .neon) { s.show(.github) } content: {
            TileHead(icon: "chevron.left.forwardslash.chevron.right", title: "GitHub", tint: .neon) {
                Text(github.isEmpty ? "Add your username" : github).font(sans(11)).foregroundStyle(Color.ink2).lineLimit(1)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.ink2)
            }
        }
    }
}

struct ProcsTile: View {
    let s: NotchState, stats: Stats

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TileHead(icon: "chart.bar.fill", title: "Busiest apps", tint: .volt) { More(name: "system") { s.show(.sys) } }
            if stats.top.isEmpty {
                Quiet(text: "Measuring…")
            } else {
                ForEach(stats.top.prefix(5)) { p in
                    HStack(spacing: 8) {
                        Text(p.name).font(sans(12, .medium)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 8)
                        Text("\(Int(p.cpu))%").foregroundStyle(p.cpu > 80 ? Color.hot : Color.volt).frame(width: 44, alignment: .trailing)
                        Text(fmtBytes(Double(p.mem))).foregroundStyle(Color.ink2).frame(width: 44, alignment: .trailing)
                    }
                    .font(sans(12)).monospacedDigit().frame(height: 21)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity)
        .tile(.volt)
        .onAppear { stats.watch(true) }
        .onDisappear { stats.watch(false) }
    }
}
