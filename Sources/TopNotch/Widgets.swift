import AppKit
import SwiftUI

// What the island shows and does, all of it chosen in the control window (Control.swift): which tiles sit on which
// page, which background features run, and the tiles that aren't on by default (focus timer, weather, apps).

enum Widget: String, CaseIterable, Codable, Identifiable {
    case music, switches, days, clipboard, timer, weather, apps, sessions, messages, tasks, gauges, procs, github
    var id: Self { self }

    var title: String {
        switch self {
        case .music: "Music"; case .switches: "Quick buttons"; case .days: "Date and clock"; case .clipboard: "Clipboard"
        case .timer: "Focus timer"; case .weather: "Weather"; case .apps: "Apps"; case .sessions: "AI sessions"
        case .messages: "Messages"; case .tasks: "Tasks"; case .gauges: "Mac gauges"; case .procs: "Busiest apps"; case .github: "GitHub"
        }
    }
    var about: String {
        switch self {
        case .music: "Apple Music or Spotify controls"
        case .switches: "Keep awake, mute, screenshot"
        case .days: "Persian date and the time"
        case .clipboard: "The last few things you copied"
        case .timer: "Count down a work session"
        case .weather: "Now, high and low for your city"
        case .apps: "Open your favorite apps in one click"
        case .sessions: "Claude Code and Codex at a glance"
        case .messages: "WhatsApp, Telegram and Slack"
        case .tasks: "Add a task or tick one off"
        case .gauges: "CPU, memory, battery and disk"
        case .procs: "What is using the CPU"
        case .github: "Your contribution calendar"
        }
    }
    var icon: String {
        switch self {
        case .music: "waveform"; case .switches: "switch.2"; case .days: "calendar"; case .clipboard: "doc.on.clipboard.fill"
        case .timer: "timer"; case .weather: "cloud.sun.fill"; case .apps: "square.grid.2x2.fill"; case .sessions: "sparkles"
        case .messages: "bubble.left.and.bubble.right.fill"; case .tasks: "checklist"; case .gauges: "cpu"
        case .procs: "chart.bar.fill"; case .github: "chevron.left.forwardslash.chevron.right"
        }
    }
    var tint: Color {
        switch self {
        case .music, .timer: .hot
        case .switches, .tasks: .amber
        case .days: .jade
        case .clipboard, .weather: .ice
        case .apps, .messages: .violet
        case .sessions, .github: .neon
        case .gauges, .procs: .volt
        }
    }
    var height: CGFloat {
        switch self {
        case .music, .sessions: 148; case .switches: 64; case .days: 72; case .clipboard: 162; case .timer, .weather: 84
        case .apps: 72; case .messages: 134; case .tasks: 150; case .gauges: 184; case .procs: 158; case .github: 46
        }
    }
    /// Takes whatever room is left on a page.
    var grows: Bool { self == .clipboard || self == .tasks || self == .procs }
}

/// Which tiles are on which page, in order. Saved on every change.
@Observable final class Board {
    static let shared = Board()
    static let standard: [Page: [Widget]] = [.home: [.music, .switches, .days, .clipboard], .work: [.sessions, .messages, .tasks],
                                             .mac: [.gauges, .procs, .github]]
    static let gap: CGFloat = 8, tallest: CGFloat = 470  // taller pages scroll

    private(set) var pages: [Page: [Widget]] { didSet { save() } }

    init(saved: [String: [String]]? = UserDefaults.standard.dictionary(forKey: "board") as? [String: [String]]) {
        pages = saved.map(Self.read) ?? Self.standard
    }

    /// Unknown names are dropped, and a tile listed twice keeps its first place.
    static func read(_ raw: [String: [String]]) -> [Page: [Widget]] {
        var seen = Set<Widget>(), out: [Page: [Widget]] = [:]
        for p in Page.allCases { out[p] = (raw[p.rawValue] ?? []).compactMap(Widget.init).filter { seen.insert($0).inserted } }
        return out
    }
    private func save() {
        guard self === Self.shared else { return }
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: pages.map { ($0.key.rawValue, $0.value.map(\.rawValue)) }), forKey: "board")
    }

    subscript(p: Page) -> [Widget] { pages[p] ?? [] }
    var unused: [Widget] { Widget.allCases.filter { page(of: $0) == nil } }
    func page(of w: Widget) -> Page? { Page.allCases.first { self[$0].contains(w) } }

    /// Put a tile on a page (moving it there if it's elsewhere); nil takes it off the island.
    func place(_ w: Widget, on p: Page?) {
        var all = pages
        for q in Page.allCases { all[q]?.removeAll { $0 == w } }
        if let p { all[p, default: []].append(w) }
        pages = all
    }
    func shift(_ w: Widget, by d: Int) {
        guard let p = page(of: w), let i = self[p].firstIndex(of: w), self[p].indices.contains(i + d) else { return }
        pages[p]?.swapAt(i, i + d)
    }
    func reset() { pages = Self.standard }

    static func height(_ ws: [Widget]) -> CGFloat { ws.map(\.height).reduce(0, +) + gap * CGFloat(max(0, ws.count - 1)) }
    /// One height for all pages, so the dock never moves under the pointer when you switch.
    var height: CGFloat { min(Self.tallest, max(150, Page.allCases.map { Self.height(self[$0]) }.max() ?? 0)) }
}

/// On/off switches for what runs in the background. Everything starts on.
@Observable final class Prefs {
    enum Key: String, CaseIterable { case messageCards, aiCards, systemCards, clipHistory, shelf, notchMusic, notchAI, notchBadges }
    static let shared = Prefs()
    private var off = Set(UserDefaults.standard.stringArray(forKey: "featuresOff") ?? [])
    /// How long the pointer rests on the notch before it opens.
    var dwell = UserDefaults.standard.object(forKey: "dwell") as? Double ?? 0.12 { didSet { UserDefaults.standard.set(dwell, forKey: "dwell") } }

    subscript(k: Key) -> Bool {
        get { !off.contains(k.rawValue) }
        set {
            if newValue { off.remove(k.rawValue) } else { off.insert(k.rawValue) }
            UserDefaults.standard.set(Array(off), forKey: "featuresOff")
        }
    }
}

// MARK: - Focus timer

@Observable final class FocusTimer {
    static let shared = FocusTimer()
    static let presets = [5, 15, 25, 50]
    private(set) var minutes = UserDefaults.standard.object(forKey: "focusMinutes") as? Int ?? 25
    private(set) var end: Date?          // running until
    private var paused: Double?          // seconds left while paused
    @ObservationIgnored var onDone: ((Int) -> Void)?
    @ObservationIgnored private var bell: Timer?

    var running: Bool { end != nil }
    func left(_ now: Date = Date()) -> Double { max(0, end?.timeIntervalSince(now) ?? paused ?? Double(minutes * 60)) }

    func toggle() {
        bell?.invalidate(); bell = nil
        if end != nil { paused = left(); end = nil; return }
        let secs = left()
        end = Date().addingTimeInterval(secs); paused = nil
        bell = Timer.scheduledTimer(withTimeInterval: secs, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.reset(); self.onDone?(self.minutes)
        }
    }
    func reset() { bell?.invalidate(); bell = nil; end = nil; paused = nil }
    func set(_ m: Int) { reset(); minutes = m; UserDefaults.standard.set(m, forKey: "focusMinutes") }
}

struct TimerTile: View {
    @State private var t = FocusTimer.shared

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                TileHead(icon: "timer", title: "Focus timer", tint: .hot) {}
                Spacer(minLength: 0)
                TimelineView(.periodic(from: .now, by: 0.5)) { tl in
                    Text(clock(t.left(tl.date).rounded(.up))).font(sans(24, .bold)).monospacedDigit().lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 6) {
                    round("arrow.counterclockwise", "Reset", Color.white.opacity(0.13), .fg) { t.reset() }
                    round(t.running ? "pause.fill" : "play.fill", t.running ? "Pause timer" : "Start timer", .hot, .black) { t.toggle() }
                }
                HStack(spacing: 2) {
                    ForEach(FocusTimer.presets, id: \.self) { m in
                        Button { t.set(m) } label: {
                            Text("\(m)m").font(sans(11, .semibold)).foregroundStyle(t.minutes == m ? Color.fg : Color.ink2)
                                .frame(width: 34, height: 22)
                                .background(t.minutes == m ? Color.white.opacity(0.16) : .clear, in: Capsule())
                        }
                        .help("\(m) minutes")
                    }
                }
            }
            .buttonStyle(Press())
        }
        .padding(12)
        .tile(.hot)
    }

    private func round(_ icon: String, _ name: String, _ bg: Color, _ fg: Color, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: 12, weight: .bold)).foregroundStyle(fg).frame(width: 30, height: 30).background(bg, in: Circle())
        }
        .help(name)
        .accessibilityLabel(name)
    }
}

// MARK: - Weather (open-meteo.com, no account; only the city you typed is sent, never your location)

@Observable final class Weather {
    static let shared = Weather()
    struct Place: Codable { let name: String, latitude: Double, longitude: Double }
    struct Now: Equatable { let temp: Int, high: Int, low: Int, code: Int }

    private(set) var place = UserDefaults.standard.data(forKey: "weatherPlace").flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
    private(set) var now: Now?
    private(set) var problem: String?
    private(set) var busy = false
    @ObservationIgnored private var fetched = Date.distantPast

    @MainActor func setCity(_ city: String) async {
        let city = city.trimmingCharacters(in: .whitespaces)
        guard !city.isEmpty, !busy else { return }
        busy = true; problem = nil
        defer { busy = false }
        struct Hits: Decodable { let results: [Place]? }
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: city), .init(name: "count", value: "1")]
        do {
            let (d, _) = try await URLSession.shared.data(from: c.url!)
            guard let hit = try JSONDecoder().decode(Hits.self, from: d).results?.first else { problem = "No city called “\(city)”. Check the spelling."; return }
            place = hit; now = nil; fetched = .distantPast
            UserDefaults.standard.set(try? JSONEncoder().encode(hit), forKey: "weatherPlace")
        } catch { problem = "Couldn't reach the weather service. Try again."; return }
        await refresh()
    }

    /// At most every 20 minutes, and only while a weather tile is on screen.
    @MainActor func refresh() async {
        guard let place, Date().timeIntervalSince(fetched) > 1200 else { return }
        fetched = Date()
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [.init(name: "latitude", value: "\(place.latitude)"), .init(name: "longitude", value: "\(place.longitude)"),
                        .init(name: "current", value: "temperature_2m,weather_code"), .init(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
                        .init(name: "timezone", value: "auto"), .init(name: "forecast_days", value: "1")]
        guard let (d, _) = try? await URLSession.shared.data(from: c.url!), let n = Self.parse(d) else {
            fetched = .distantPast; problem = "Weather is unavailable right now."; return
        }
        now = n; problem = nil
    }

    static func parse(_ d: Data) -> Now? {
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let cur = j["current"] as? [String: Any],
              let t = cur["temperature_2m"] as? Double, let code = cur["weather_code"] as? Int, let day = j["daily"] as? [String: Any],
              let hi = (day["temperature_2m_max"] as? [Double])?.first, let lo = (day["temperature_2m_min"] as? [Double])?.first else { return nil }
        return Now(temp: Int(t.rounded()), high: Int(hi.rounded()), low: Int(lo.rounded()), code: code)
    }

    /// WMO weather codes
    static func look(_ code: Int) -> (icon: String, name: String) {
        switch code {
        case 0: ("sun.max.fill", "Clear")
        case 1, 2: ("cloud.sun.fill", "Partly cloudy")
        case 3: ("cloud.fill", "Cloudy")
        case 45, 48: ("cloud.fog.fill", "Fog")
        case 51...57: ("cloud.drizzle.fill", "Drizzle")
        case 71...77, 85, 86: ("cloud.snow.fill", "Snow")
        case 95...99: ("cloud.bolt.rain.fill", "Storm")
        default: ("cloud.rain.fill", "Rain")
        }
    }
}

struct WeatherTile: View {
    @State private var w = Weather.shared

    var body: some View {
        let look = w.now.map { Weather.look($0.code) }
        VStack(alignment: .leading, spacing: 0) {
            TileHead(icon: look?.icon ?? "cloud.sun.fill", title: w.place?.name ?? "Weather", tint: .ice) {
                if let look { Text(look.name).font(sans(11)).foregroundStyle(Color.ink2) }
            }
            Spacer(minLength: 0)
            if let n = w.now {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(n.temp)°C").font(sans(24, .bold)).monospacedDigit()
                    Spacer()
                    Text("High \(n.high)°  Low \(n.low)°").font(sans(12, .medium)).monospacedDigit().foregroundStyle(Color.ink2)
                }
            } else if w.place == nil {
                Button { Main.delegate.openControl() } label: { Text("Choose your city").font(sans(12, .semibold)).foregroundStyle(Color.ice) }
                    .buttonStyle(Press())
            } else {
                Text(w.problem ?? "Loading…").font(sans(12)).foregroundStyle(Color.ink2)
            }
        }
        .padding(12)
        .tile(.ice)
        .task(id: w.place?.name) {
            while !Task.isCancelled { await w.refresh(); try? await Task.sleep(for: .seconds(60)) }
        }
    }
}

// MARK: - Apps

@Observable final class Launcher {
    static let shared = Launcher()
    static let most = 6
    private(set) var paths = UserDefaults.standard.stringArray(forKey: "launcherApps") ?? [] {
        didSet { UserDefaults.standard.set(paths, forKey: "launcherApps") }
    }
    func remove(_ p: String) { paths.removeAll { $0 == p } }
    func add(_ new: [String]) { paths = Array((paths + new.filter { !paths.contains($0) }).prefix(Self.most)) }

    static func name(_ p: String) -> String { FileManager.default.displayName(atPath: p).replacingOccurrences(of: ".app", with: "") }

    @MainActor func pick() {
        let o = NSOpenPanel()
        o.allowedContentTypes = [.application]
        o.allowsMultipleSelection = true
        o.directoryURL = URL(fileURLWithPath: "/Applications")
        o.prompt = "Add"
        if o.runModal() == .OK { add(o.urls.map(\.path)) }
    }
}

struct AppsTile: View {
    @State private var l = Launcher.shared

    var body: some View {
        HStack(spacing: 0) {
            if l.paths.isEmpty {
                Button { Main.delegate.openControl() } label: { Text("Choose your apps").font(sans(12, .semibold)).foregroundStyle(Color.violet) }
                    .frame(maxWidth: .infinity)
            }
            ForEach(l.paths, id: \.self) { p in
                Button { NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: p), configuration: .init()) } label: {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: p)).resizable().frame(width: 40, height: 40)
                }
                .help("open \(Launcher.name(p))")
                .accessibilityLabel("Open \(Launcher.name(p))")
                .frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(Press())
        .padding(.horizontal, 10)
        .frame(maxHeight: .infinity)
        .tile(.violet)
    }
}
