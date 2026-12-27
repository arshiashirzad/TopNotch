import ServiceManagement
import SwiftUI

// MARK: - Redesigned Active Island Theme & Shapes

/// Theme colors for the redesigned island
extension Color {
    static let islandBackground = Color(red: 0.05, green: 0.05, blue: 0.08)
    static let islandSurface = Color(red: 0.10, green: 0.10, blue: 0.14)
    static let islandAccent = Color(red: 0.35, green: 1.0, blue: 0.55)
    static let islandAccentHot = Color(red: 1.0, green: 0.32, blue: 0.56)
    static let islandAccentAmber = Color(red: 1.0, green: 0.73, blue: 0.30)
    static let islandAccentIce = Color(red: 0.38, green: 0.84, blue: 1.0)
    static let islandAccentViolet = Color(red: 0.68, green: 0.58, blue: 1.0)
    static let islandFG = Color.white.opacity(0.95)
    static let islandFG2 = Color.white.opacity(0.55)
    static let islandFG3 = Color.white.opacity(0.35)
    static let islandPanel = Color(red: 0.04, green: 0.045, blue: 0.07)
}

/// Refined notch shape with smoother corners
struct IslandNotchShape: Shape {
    var top: CGFloat
    var bottom: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(top, bottom) }
        set { (top, bottom) = (newValue.first, newValue.second) }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + top, y: r.minY + top), control: CGPoint(x: r.minX + top, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + top, y: r.maxY - bottom))
        p.addQuadCurve(to: CGPoint(x: r.minX + top + bottom, y: r.maxY), control: CGPoint(x: r.minX + top, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - top - bottom, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - top, y: r.maxY - bottom), control: CGPoint(x: r.maxX - top, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - top, y: r.minY + top))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - top, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// Island background glow effect
struct IslandGlow: View {
    var intensity: Double
    var tint: Color = .islandAccent
    var body: some View {
        RadialGradient(colors: [
            tint.opacity(0.18 * intensity),
            .clear
        ], center: UnitPoint(x: 0.5, y: 1.5), startRadius: 0, endRadius: 500)
    }
}

/// Island card base style with modern rounding and shadows
struct IslandCard: ViewModifier {
    var tint: Color = .islandSurface
    var hover: Bool = false
    var glowing: Bool = false

    func body(content: Content) -> some View {
        content
            .background(tint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(
                tint.opacity(hover && glowing ? 0.4 : 0.12), lineWidth: 1))
            .shadow(color: tint.opacity(glowing ? 0.3 : 0.15), radius: glowing ? 30 : 20, y: glowing ? 12 : 8)
            .shadow(color: .black.opacity(glowing ? 0.4 : 0.3), radius: 14, y: 6)
    }
}

extension View {
    func islandCard(tint: Color = .islandSurface, hover: Bool = false, glowing: Bool = false) -> some View {
        modifier(IslandCard(tint: tint, hover: hover, glowing: glowing))
    }
}

// MARK: - Redesigned Collapsed State

struct RedesignedCollapsed: View {
    let s: NotchState, music: Music, agents: Agents, notifs: Notifs, stats: Stats, bridge: Bridge, lyric: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                left.frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: s.notch.width + 8)
                right.frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: s.notch.height)

            if let f = s.flash {
                ToastRedesigned(f: f).id(f.id)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: -12)).animation(.spring(response: 0.3, dampingFraction: 0.7)),
                                            removal: .opacity.animation(.easeOut(duration: 0.15))))
            } else if lyric {
                LyricsNowRedesigned(m: music, size: 28).frame(height: 52).padding(.bottom, 6)
                    .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .top)))
            }
        }
    }

    @ViewBuilder var left: some View {
        HStack(spacing: 7) {
            let yours = agents.live.filter { $0.state == .wait }.count
            if !bridge.asks.isEmpty {
                HStack(spacing: 3) {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 9, weight: .bold))
                        .symbolEffect(.pulse, isActive: true)
                        .foregroundStyle(Color.amber)
                    Text("\(bridge.asks.count)").fixedSize().font(.system(size: 10, weight: .bold)).foregroundStyle(Color.amber)
                        .shadow(color: .amber.opacity(0.6), radius: 3)
                }
            }
            let pin = Prefs.shared
            if pin[.notchAI], agents.live.count > yours {
                HStack(spacing: 3) {
                    Image(systemName: "sparkle")
                        .font(.system(size: 9, weight: .bold))
                        .symbolEffect(.pulse, isActive: true)
                        .foregroundStyle(Color.neon)
                    Text("\(agents.live.count - yours)").fixedSize().font(.system(size: 10, weight: .bold)).foregroundStyle(Color.neon)
                        .shadow(color: .neon.opacity(0.6), radius: 3)
                }
            }
            if pin[.notchAI], yours > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "hand.wave.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.amber)
                    Text("\(yours)").fixedSize().font(.system(size: 10, weight: .bold)).foregroundStyle(Color.amber)
                        .shadow(color: .amber.opacity(0.6), radius: 3)
                }
            }
            if FocusTimer.shared.running {
                TimelineView(.periodic(from: .now, by: 0.5)) { tl in
                    Text(clock(FocusTimer.shared.left(tl.date).rounded(.up))).font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(Color.hot).fixedSize()
                }
            } else if pin[.notchMusic], music.playing, bridge.asks.isEmpty {  // a waiting question takes the room
                HStack(spacing: 4) {
                    if let a = music.art {
                        Image(nsImage: a).resizable().frame(width: 14, height: 14).clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                    BarsRedesigned(on: true, color: music.tint).frame(width: 16, height: 8)
                }
            }
        }
    }

    @ViewBuilder var right: some View {
        HStack(spacing: 7) {
            if stats.thermal.rawValue >= ProcessInfo.ThermalState.serious.rawValue {
                Image(systemName: "flame.fill")
                    .font(.system(size: 9, weight: .bold)).foregroundStyle(Color.hot)
                    .symbolEffect(.pulse).shadow(color: Color.hot.opacity(0.6), radius: 3)
            } else if stats.cpu > 0.85 {
                HStack(spacing: 3) {
                    Image(systemName: "cpu").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.hot)
                    Text("\(Int(stats.cpu * 100))%").fixedSize().font(.system(size: 10, weight: .bold)).foregroundStyle(Color.hot)
                        .shadow(color: .hot.opacity(0.6), radius: 3)
                }
            }
            if Prefs.shared[.notchBadges] {
            MsgBadge(icon: "paperplane.fill", color: .tg, count: notifs.badges["Telegram"])
            MsgBadge(icon: "phone.bubble.fill", color: .wa, count: notifs.badges["WhatsApp"])
            MsgBadge(icon: "number", color: .slack, count: notifs.badges["Slack"])
            }
        }
    }
}

// MARK: - Redesigned Expanded State

struct RedesignedExpanded: View {
    let s: NotchState, music: Music, clip: Clip, agents: Agents, notifs: Notifs, stats: Stats, bridge: Bridge, updater: AppUpdater, mixer: Mixer
    @Namespace private var ns

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // two equal halves around a hole the notch's width, so nothing slides under it
            HStack(spacing: 0) {
                HStack(spacing: 2) {
                    Button { withAnimation(spring) { s.detail = false } } label: {
                        Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.fg)
                            .frame(width: 24, height: 24).background(Color.white.opacity(0.13), in: Circle())
                    }
                    .padding(.trailing, 4)
                    .help("back to the panel")
                    .accessibilityLabel("Back")
                    ForEach(Tab.allCases, id: \.self) { t in
                        TabButtonRedesigned(tab: t, isSelected: s.tab == t, unseen: t == .msgs ? notifs.unseen : 0, tint: t == .music ? music.tint : t.accent, ns: ns) {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { s.tab = t }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
                Color.clear.frame(width: s.notch.width + 16)
                IslandControls(s: s).frame(maxWidth: .infinity)
            }
            .lineLimit(1)
            .buttonStyle(Press())
            .frame(height: NotchState.header(s.notch.height))

            Group {
                switch s.tab {
                case .agents: AgentsPaneRedesigned(agents: agents, bridge: bridge)
                case .music: MusicPane(m: music, mixer: mixer)
                case .tv: TVPane(tv: s.tv)
                case .clip: ClipPane(clip: clip)
                case .notes: NotesPane()
                case .cal: CalPane()
                case .github: GitHubCalendarPane()
                case .msgs: MsgsPane(n: notifs)
                case .sys: SysPane(st: stats, updater: updater)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
            .id(s.tab)
            .transition(.opacity.combined(with: .offset(y: 4)))
        }
        .padding(.bottom, 16)
        .foregroundStyle(Color.islandFG)
    }
}

struct TabButtonRedesigned: View {
    let tab: Tab, isSelected: Bool, unseen: Int, tint: Color
    let ns: Namespace.ID  // shared by all the tabs, so the capsule slides from one to the next
    let select: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: select) {
            Image(systemName: tab.icon).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isSelected ? Color.black : isHovered ? Color.islandFG : Color.islandFG2)
                .frame(maxWidth: 32).frame(height: 22)
                .background {
                    if isSelected {
                        Capsule().fill(tint).matchedGeometryEffect(id: "tab", in: ns)
                    } else if isHovered {
                        Capsule().fill(Color.white.opacity(0.15))
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if unseen > 0, !isSelected {
                        Text("\(min(unseen, 99))").font(.system(size: 8, weight: .heavy)).foregroundStyle(.white)
                            .padding(.horizontal, 2).frame(minWidth: 11, minHeight: 11)
                            .background(Color.islandAccentHot, in: Capsule())
                            .offset(x: 1, y: -2)
                    }
                }
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { isHovered = h } }
        .help(tab.label)
        .accessibilityLabel(tab.label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Redesigned Pane Components

struct AgentsPaneRedesigned: View {
    let agents: Agents, bridge: Bridge
    @State private var showUsage = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header with accent
            HStack {
                Text("AI Agents").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.islandFG)
                Spacer()
                if !bridge.connected {
                    Button { bridge.connect(true) } label: { PillRedesigned(icon: "link", text: "connect", color: .islandAccentAmber) }
                        .help(bridge.setupError ?? "approve, deny and answer Claude from the notch (adds hooks to ~/.claude/settings.json)")
                } else {
                    Button { bridge.connect(false) } label: {
                        Image(systemName: "link").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.neon)
                    }
                    .help("stop answering prompts from the notch and return them to Claude Code")
                }
                Button { agents.soundsEnabled.toggle() } label: {
                    Image(systemName: agents.soundsEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(agents.soundsEnabled ? Color.neon : Color.islandFG3)
                }
                .help(agents.soundsEnabled ? "Mute AI reaction sounds" : "Enable AI reaction sounds")
                .accessibilityLabel(agents.soundsEnabled ? "Mute AI reaction sounds" : "Enable AI reaction sounds")
            }

            if !bridge.asks.isEmpty {
                ScrollView { askList }
                    .scrollIndicators(.never)
            } else if showUsage {
                usageSheet
            } else {
                agentList
            }
        }
        .buttonStyle(Press())
    }

    var askList: some View {
        VStack(spacing: 6) {
            ForEach(bridge.asks) { a in
                AskCard(a: a, bridge: bridge, agent: agents.live.first { $0.id == a.session })
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    /// Real account limits when Anthropic answers, otherwise the local token estimate.
    var limits: some View {
        let real = agents.accountSession
        let frac = real.map { min(1, max(0, $0.percent / 100)) } ?? min(1, Double(agents.block) / Double(max(1, agents.peak)))
        return HStack(spacing: 14) {
            meter(real == nil ? "5h window" : "5h limit", "\(Int((frac * 100).rounded()))%", frac)
            if let w = agents.accountWeek { meter("7 days", "\(Int(w.percent.rounded()))%", min(1, max(0, w.percent / 100))) }
            if let reset = real?.resetsAt ?? agents.blockEnd {
                TimelineView(.periodic(from: .now, by: 1)) { tl in
                    Text("resets " + hhmm(reset.timeIntervalSince(tl.date))).monospacedDigit()
                }
            }
            Button { withAnimation(spring) { showUsage = true } } label: { PillRedesigned(icon: "chart.bar.fill", text: "usage", color: .claude) }
                .help("model limits, credits and activity")
        }
        .font(.system(size: 10, weight: .medium)).foregroundStyle(Color.islandFG2)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(Color.islandSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    func meter(_ name: String, _ value: String, _ frac: Double) -> some View {
        VStack(spacing: 4) {
            HStack { Text(name); Spacer(); Text(value).foregroundStyle(Color.islandFG).monospacedDigit() }
            MeterRedesigned(frac: frac)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder var agentList: some View {
        VStack(alignment: .leading, spacing: 6) {
            limits
            if agents.live.isEmpty {
                EmptyStateRedesigned(icon: "moon.zzz", title: "No agents running", sub: "Start a conversation")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        agentSection("Live", agents.live.filter { $0.state != .wait }, .neon)
                        agentSection("Your turn", agents.live.filter { $0.state == .wait }, .amber)
                    }
                }
                .scrollIndicators(.never)
            }
        }
    }

    @ViewBuilder func agentSection(_ title: String, _ list: [Agent], _ color: Color) -> some View {
        if !list.isEmpty {
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 4, height: 4).shadow(color: color, radius: 2)
                Text("\(title) · \(list.count)").font(.system(size: 10, weight: .medium)).foregroundStyle(color)
                Spacer()
                Button("Clear") { withAnimation { agents.dismiss(list.map(\.id)) } }
                    .font(.system(size: 9, weight: .medium)).foregroundStyle(color)
                    .help("hide these until they do something new")
            }
            .padding(.top, 2).padding(.horizontal, 4)
            ForEach(list) { a in
                AgentRowRedesigned(a: a, tok: agents.tokens[a.id] ?? 0, bridge: bridge) { withAnimation(spring) { agents.dismiss([a.id]) } }
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
            }
        }
    }

    var usageSheet: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "chart.bar.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.claude)
                Text("Claude usage").font(.system(size: 12, weight: .semibold))
                Spacer()
                Button { withAnimation(spring) { showUsage = false } } label: { PillRedesigned(icon: "list.bullet", text: "sessions", color: .neon) }
            }
            HStack(alignment: .top, spacing: 8) {
                ScrollView { UsageOverview(agents: agents) }.scrollIndicators(.never)
                ActivityHeatmap(days: agents.activity).fixedSize()
            }
        }
        .padding(12).background(Color.islandSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct AgentRowRedesigned: View {
    let a: Agent, tok: Int, bridge: Bridge
    let dismiss: () -> Void
    @State private var hover = false

    var color: Color {
        switch a.state { case .run: .neon; case .hold: .hot; case .think: .ice; case .wait: .amber }
    }
    var stateIcon: String {
        switch a.state { case .run: "bolt.fill"; case .hold: "hand.raised.fill"; case .think: "brain"; case .wait: "bell.fill" }
    }
    var stateLabel: String {
        switch a.state { case .run: "running"; case .hold: "hold"; case .think: "thinking"; case .wait: "your turn" }
    }

    var body: some View {
        let host = bridge.host(for: a), tool = Row(a: a, tok: tok).tool
        HStack(spacing: 8) {
            Image(systemName: stateIcon).font(.system(size: 9, weight: .bold)).foregroundStyle(color)
                .frame(width: 18, height: 18)
                .background(color.opacity(0.12), in: Circle())
            Text(a.project).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.islandFG).lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: 110, alignment: .leading)
            AgentTagRedesigned(ai: a.ai, model: a.model, host: host?.name)
            Image(systemName: tool.icon).font(.system(size: 9)).foregroundStyle(Color.islandFG3)
            Text(tool.text).font(mono(10)).foregroundStyle(Color.islandFG2).lineLimit(1)
            Spacer(minLength: 4)
            Text(fmtTok(tok)).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.islandFG2)
            if hover {
                if let host { action("arrow.up.forward.app", "jump to this session in \(host.name)") { bridge.jump(host, cwd: a.cwd) } }
                action("xmark", "remove from list (comes back if it does something new)", dismiss)
            } else {
                Text(ago(a.updated)).font(.system(size: 9)).foregroundStyle(Color.islandFG3).frame(width: 26, alignment: .trailing)
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .background(Color.islandSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(color.opacity(hover ? 0.3 : 0.1), lineWidth: hover ? 1 : 0))
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .help("\(stateLabel): \(a.detail)\(a.branch.map { "\nbranch: " + $0 } ?? "")")
    }

    func action(_ icon: String, _ help: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: 9, weight: .bold)).foregroundStyle(Color.islandFG2)
                .frame(width: 26, height: 16).background(Color.white.opacity(0.08), in: Capsule())
        }
        .help(help)
        .accessibilityLabel(help)
    }
}

struct AgentTagRedesigned: View {
    let ai: String, model: String?, host: String?
    var tint: Color { ai == "Codex" ? .ice : .claude }

    var body: some View {
        HStack(spacing: 3) {
            Circle().fill(tint).frame(width: 3, height: 3)
            Text(ai.uppercased()).foregroundStyle(tint)
            if let model { Text(prettyModel(model).uppercased()).foregroundStyle(Color.islandFG2) }
            if let host { Text("· \(host.uppercased())").foregroundStyle(Color.islandFG3) }
        }
        .font(.system(size: 7, weight: .bold)).kerning(0.4).lineLimit(1)
        .padding(.horizontal, 4).frame(height: 14)
        .background(tint.opacity(0.06), in: Capsule())
        .overlay(Capsule().stroke(tint.opacity(0.2), lineWidth: 0.3))
        .fixedSize()
    }
}

struct EmptyStateRedesigned: View {
    let icon: String, title: String, sub: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 20, weight: .light)).foregroundStyle(Color.islandFG3)
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.islandFG2)
            Text(sub).font(.system(size: 9)).foregroundStyle(Color.islandFG3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct PillRedesigned: View {
    let icon: String, text: String, color: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 9, weight: .bold))
            if !text.isEmpty { Text(text.uppercased()).font(.system(size: 9, weight: .bold)).kerning(1) }
        }
        .foregroundStyle(color)
        .padding(.horizontal, 6).frame(height: 18)
        .background(color.opacity(0.1), in: Capsule())
        .overlay(Capsule().stroke(color.opacity(0.2), lineWidth: 0.3))
    }
}

// MARK: - Toast & Utility Views

struct ToastRedesigned: View {
    let f: Flash
    @State private var drain = false

    var body: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            ZStack {
                Circle().stroke(f.color, lineWidth: 1.5)
                    .phaseAnimator([false, true]) { v, on in v.scaleEffect(on ? 2.0 : 1.2).opacity(on ? 0 : 0.6) }
                        animation: { on in on ? .easeOut(duration: 1.0) : .linear(duration: 0.01) }
                Circle().fill(LinearGradient(colors: [f.color, f.color.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                Image(systemName: f.icon).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
            }
            .frame(width: 22, height: 22)
            .shadow(color: f.color.opacity(0.7), radius: 6)
            Text(f.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
            Caps(text: f.body, color: f.color)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .frame(height: 28)
        .overlay(alignment: .bottom) {
            Capsule().fill(f.color.opacity(0.5)).frame(height: 1)
                .scaleEffect(x: drain ? 0 : 1, anchor: .leading)
                .padding(.horizontal, 20)
        }
        .padding(.bottom, 4)
        .onAppear { withAnimation(.linear(duration: f.secs)) { drain = true } }
    }
}

struct BarsRedesigned: View {
    let on: Bool
    var color: Color = .hot
    var body: some View {
        TimelineView(.animation(paused: !on)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 1) {
                ForEach(0..<6) { i in
                    let h = on ? 2 + 5 * abs(sin(t * (2.8 + Double(i) * 1.5) + Double(i))) : 2
                    RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 2, height: h)
                }
            }
            .frame(height: 10, alignment: .bottom)
        }
    }
}

struct LyricsNowRedesigned: View {
    let m: Music, size: CGFloat

    var body: some View {
        TimelineView(.animation(paused: !m.playing)) { tl in
            let cur = m.line(at: m.now(tl.date)), after = (cur?.i ?? -1) + 1
            VStack(spacing: 2) {
                ZStack {
                    if let c = cur, !c.text.isEmpty {
                        LyricLineRedesigned(text: c.text, p: c.p, size: size, tint: m.tint).id(c.i)
                    } else {
                        BarsRedesigned(on: m.playing, color: m.tint).scaleEffect(size / 18).frame(height: size).id(cur?.i ?? -1)
                    }
                }
                if after < m.lyrics.count {
                    Text(m.lyrics[after].text)
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.islandFG2).lineLimit(1)
                        .id(after).transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.spring(response: 0.45, dampingFraction: 0.8), value: cur?.i)
        }
    }
}

struct LyricLineRedesigned: View {
    let text: String, p: Double, size: CGFloat, tint: Color

    static func isRTL(_ s: String) -> Bool {
        var rtl = 0, ltr = 0
        for u in s.unicodeScalars where u.properties.isAlphabetic {
            let v = u.value
            if (0x0590...0x08FF).contains(v) || (0xFB1D...0xFDFF).contains(v) || (0xFE70...0xFEFF).contains(v) { rtl += 1 } else { ltr += 1 }
        }
        return rtl > ltr
    }

    var body: some View {
        let rtl = Self.isRTL(text)
        let soft = 0.06, edge = p * (1 + soft)
        Text(text).font(.system(size: size, weight: .black).width(.condensed)).foregroundStyle(.white.opacity(0.32))
            .overlay {
                Text(text).font(.system(size: size, weight: .black).width(.condensed)).foregroundStyle(tint)
                    .mask {
                        LinearGradient(stops: [.init(color: .black, location: edge - soft), .init(color: .clear, location: edge)],
                                       startPoint: rtl ? .trailing : .leading, endPoint: rtl ? .leading : .trailing)
                    }
            }
            .lineLimit(1).minimumScaleFactor(0.4)
            .padding(.horizontal, 6)
    }
}

struct MeterRedesigned: View {
    let frac: Double
    var body: some View {
        let on = Int((frac * 36).rounded(.up))
        HStack(spacing: 1.5) {
            ForEach(0..<36, id: \.self) { i in
                let c: Color = i >= on ? .white.opacity(0.08) : i > 30 ? .hot : i > 21 ? .amber : .neon
                RoundedRectangle(cornerRadius: 1.5).fill(c).frame(maxWidth: .infinity).frame(height: 6)
                    .shadow(color: i < on ? c.opacity(0.5) : .clear, radius: 2)
            }
        }
        .frame(height: 6)
    }
}

// MARK: - Redesigned Notch View (main container)

struct RedesignedNotchView: View {
    let s: NotchState, music: Music, clip: Clip, agents: Agents, notifs: Notifs, stats: Stats, bridge: Bridge, updater: AppUpdater, mixer: Mixer

    var flare: CGFloat { s.open ? 14 : 7 }
    var toast: Flash? { s.open ? nil : s.flash }
    var lyricIsland: Bool { !s.open && toast == nil && music.island && music.playing && !music.lyrics.isEmpty }
    var accent: Color { toast?.color ?? (s.open && s.tab != .music ? s.tab.accent : music.tint) }
    var glow: Double { s.open ? 1 : toast != nil ? 1.8 : lyricIsland ? 0.55 : 0 }

    var size: CGSize {
        if s.open { return s.expandedSize }
        let w = s.notch.width + 2 * (96 + flare)
        if toast != nil { return CGSize(width: max(w, AppDelegate.toast.width), height: s.notch.height + AppDelegate.toast.height) }
        return lyricIsland ? CGSize(width: max(w, 620), height: s.notch.height + 58) : CGSize(width: w, height: s.notch.height)
    }

    var body: some View {
        let shape = IslandNotchShape(top: flare, bottom: s.open ? 28 : toast != nil ? 18 : lyricIsland ? 24 : 10)
        ZStack(alignment: .top) {
            ZStack(alignment: .top) {
                Color.black
                Group {
                    LinearGradient(colors: [.black, .islandPanel], startPoint: .top, endPoint: .bottom)
                    if s.open, s.tab == .music, let art = music.art {
                        Image(nsImage: art).resizable().aspectRatio(contentMode: .fill).blur(radius: 60).opacity(0.35)
                        LinearGradient(colors: [.black.opacity(0.7), .black.opacity(0.15)], startPoint: .top, endPoint: .bottom)
                    }
                    RadialGradient(colors: [accent.opacity(0.22 * glow), .clear], center: UnitPoint(x: 0.5, y: 1.25),
                                   startRadius: 0, endRadius: 420)
                    if !s.open { DotGrid().opacity(0.75) }
                    IslandGlow(intensity: glow > 0 ? 1 : 0, tint: accent)
                }
                .opacity(glow > 0 ? 1 : 0)
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)
            .shadow(color: accent.opacity(0.2 * glow), radius: 24, y: 8)
            .shadow(color: .black.opacity(glow > 0 ? 0.45 : 0), radius: 14, y: 6)

            Group {
                if s.open {
                    RedesignedExpanded(s: s, music: music, clip: clip, agents: agents, notifs: notifs, stats: stats, bridge: bridge, updater: updater, mixer: mixer)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .top)).animation(.spring(response: 0.38, dampingFraction: 0.78).delay(0.06)),
                                                removal: .opacity.animation(.easeOut(duration: 0.12))))
                } else {
                    RedesignedCollapsed(s: s, music: music, agents: agents, notifs: notifs, stats: stats, bridge: bridge, lyric: lyricIsland)
                        .transition(.opacity.animation(.easeInOut(duration: 0.18)))
                }
            }
            .padding(.horizontal, flare + (s.open ? 16 : 2))
        }
        .frame(width: size.width, height: size.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(spring, value: size)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: s.tab)
    }
}
