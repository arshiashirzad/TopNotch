import SwiftUI
import WebKit

struct TVTab: Identifiable, Equatable {
    let id: String
    let title: String
    let url: URL
    enum Source: String { case youtube = "YouTube", kick = "Kick", twitch = "Twitch", media = "Media", page = "Web" }
    let source: Source
    let playerURL: URL
    var isStream: Bool { source != .page }

    init?(id: String, title: String, address: String) {
        guard let url = URL(string: address), let host = url.host?.lowercased(),
              ["https", "http"].contains(url.scheme?.lowercased()) else { return nil }
        let parts = Array(url.pathComponents.dropFirst())
        let first = parts.first ?? ""
        self.id = id
        self.url = url
        self.title = title.isEmpty ? host + url.path : title
        var source = Source.page
        var playerURL = url
        if host == "youtu.be" || host == "youtube.com" || host.hasSuffix(".youtube.com") {
            let video: String?
            if host == "youtu.be" { video = parts.first }
            else if first == "watch" {
                video = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "v" }?.value
            } else if ["shorts", "live", "embed"].contains(first) {
                video = parts.dropFirst().first
            } else { video = nil }
            if let video, video.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil {
                source = .youtube
                playerURL = URL(string: "https://www.youtube.com/embed/\(video)?autoplay=1&playsinline=1")!
            }
        } else if ["kick.com", "www.kick.com"].contains(host) {
            let reserved = ["browse", "categories", "category", "following", "search", "settings", "dashboard", "terms", "privacy", "login", "signup"]
            if parts.count == 1, !reserved.contains(first.lowercased()),
               first.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil {
                source = .kick
                playerURL = URL(string: "https://player.kick.com/\(first)?autoplay=true")!
            } else if parts.count >= 3, ["videos", "clips"].contains(parts[1]) {
                source = .kick
            }
        } else if ["twitch.tv", "www.twitch.tv", "m.twitch.tv"].contains(host) {
            let reserved = ["directory", "downloads", "settings", "subscriptions", "wallet", "inventory", "videos", "search", "jobs", "turbo", "drops", "friends", "login", "signup", "prime"]
            if parts.count == 1, !reserved.contains(first.lowercased()),
               first.range(of: #"^[A-Za-z0-9_]+$"#, options: .regularExpression) != nil {
                source = .twitch
                playerURL = URL(string: "https://www.twitch.tv/popout/\(first)/player")!
            } else if (parts.count == 2 && first == "videos") || (parts.count == 3 && parts[1] == "clip") {
                source = .twitch
            }
        } else if host == "clips.twitch.tv", !first.isEmpty {
            source = .twitch
        }
        if source == .page, ["mp4", "m4v", "mov", "webm", "m3u8"].contains(url.pathExtension.lowercased()) {
            source = .media
        }
        self.source = source
        self.playerURL = playerURL
    }
}

private enum ChromeVideos {
    static func read() -> ([TVTab], String?) {
        let script = """
        if application id "com.google.Chrome" is not running then return {}
        set rows to {}
        tell application id "com.google.Chrome"
            repeat with w in windows
                repeat with t in tabs of w
                    set u to URL of t
                    set end of rows to {id of t as text, title of t, u}
                end repeat
            end repeat
        end tell
        return rows
        """
        var error: NSDictionary?
        guard let rows = NSAppleScript(source: script)?.executeAndReturnError(&error), error == nil else {
            if error?[NSAppleScript.errorNumber] as? Int == -1743 {
                return ([], "Allow TopNotch to access Chrome in System Settings → Privacy & Security → Automation.")
            }
            return ([], "Couldn’t read Chrome tabs. Open Google Chrome and refresh.")
        }
        var tabs = [TVTab]()
        for index in 0..<rows.numberOfItems {
            guard let row = rows.atIndex(index + 1), let id = row.atIndex(1)?.stringValue,
                  let title = row.atIndex(2)?.stringValue, let address = row.atIndex(3)?.stringValue,
                  let tab = TVTab(id: id, title: title, address: address) else { continue }
            tabs.append(tab)
        }
        return (tabs, nil)
    }
}

enum TVSize: String, CaseIterable {
    case small, medium, wide

    var dimensions: CGSize {
        switch self {
        case .small: CGSize(width: 356, height: 200)
        case .medium: CGSize(width: 448, height: 252)
        case .wide: CGSize(width: 560, height: 252)
        }
    }
}

@Observable final class NotchTV {
    var size = TVSize(rawValue: UserDefaults.standard.string(forKey: "tvPlayerSize") ?? "") ?? .small {
        didSet { UserDefaults.standard.set(size.rawValue, forKey: "tvPlayerSize") }
    }
    var dimensions: CGSize { size.dimensions }
    var tabs = [TVTab]()
    var selection: TVTab?
    var player: WKWebView?
    var message: String?
    var refreshing = false
    var pinned = true

    @MainActor func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        let result = await Task.detached(priority: .utility) { ChromeVideos.read() }.value
        tabs = result.0
        message = result.1
        refreshing = false
    }

    @MainActor func play(_ tab: TVTab) {
        if player == nil {
            let config = WKWebViewConfiguration()
            config.mediaTypesRequiringUserActionForPlayback = []
            player = WKWebView(frame: .zero, configuration: config)
        }
        selection = tab
        guard tab.source == .youtube else {
            player?.load(URLRequest(url: tab.playerURL))
            return
        }
        let html = """
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>*{box-sizing:border-box}html,body,iframe{margin:0;width:100%;height:100%;border:0;background:black;display:block}</style>
        <iframe src="\(tab.playerURL.absoluteString.replacingOccurrences(of: "&", with: "&amp;"))" allow="autoplay; encrypted-media; picture-in-picture" allowfullscreen></iframe>
        """
        player?.loadHTMLString(html, baseURL: URL(string: "https://dev.arshia.topnotch/"))
    }

    @MainActor func stop() {
        player?.pauseAllMediaPlayback()
        player?.loadHTMLString("", baseURL: nil)
        player = nil
        selection = nil
    }
}

struct TVPlayer: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ view: WKWebView, context: Context) {}
}

struct TVPane: View {
    @Bindable var tv: NotchTV
    @State private var allTabs = false
    private var visibleTabs: [TVTab] { allTabs ? tv.tabs : tv.tabs.filter(\.isStream) }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                if tv.selection == nil {
                    Label("Choose a stream", systemImage: "tv")
                        .foregroundStyle(Color.fg3)
                }
            }
            .frame(width: tv.dimensions.width, height: tv.dimensions.height)
            .background(.black, in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Picker("Chrome tabs", selection: $allTabs) {
                        Text("Streams").tag(false)
                        Text("All tabs").tag(true)
                    }.pickerStyle(.segmented).labelsHidden()
                    Spacer()
                    Button { Task { await tv.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(tv.refreshing).help("Refresh Chrome tabs")
                }
                Picker("Size", selection: $tv.size) {
                    ForEach(TVSize.allCases, id: \.self) { size in
                        Text(size.rawValue.capitalized).tag(size)
                    }
                }.pickerStyle(.segmented)
                if let message = tv.message {
                    Text(message).font(.caption)
                } else if visibleTabs.isEmpty {
                    Text(tv.refreshing ? "Checking Chrome…" : "Open a stream in Chrome, or choose All tabs for another site.").font(.caption)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(visibleTabs) { tab in
                            Button { tv.play(tab) } label: {
                                HStack {
                                    Image(systemName: tab == tv.selection ? "tv.fill" : "play.circle")
                                    Text(tab.title).lineLimit(1)
                                    Spacer()
                                }.contentShape(Rectangle())
                            }.help("\(tab.url.host ?? tab.source.rawValue) · \(tab.title)")
                        }
                    }
                }
                if let selected = tv.selection {
                    HStack {
                        Button(tv.pinned ? "Auto-hide" : "Pin player") { tv.pinned.toggle() }
                            .help(tv.pinned ? "Show the player only while the notch is open" : "Keep video visible while working")
                        Button("Watch page") { tv.player?.load(URLRequest(url: selected.url)) }
                            .help("Open the original page if embedded playback is unavailable")
                        Spacer()
                        Button("Stop") { tv.stop() }
                    }.font(.caption)
                }
            }
        }
        .buttonStyle(.plain)
        .task {
            while !Task.isCancelled {
                await tv.refresh()
                do { try await Task.sleep(for: .seconds(8)) } catch { return }
            }
        }
    }
}
