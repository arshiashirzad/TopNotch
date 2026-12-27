import AppKit
import SwiftUI

@main @MainActor enum Main {
    static let delegate = AppDelegate()
    static func main() {
        if CommandLine.arguments.contains("--hook") { Hook.client() }
        if CommandLine.arguments.contains("--selftest") { selftest(); return }
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

enum Tab: String, CaseIterable { case agents = "ai", music, tv, clip, notes, cal, github, msgs, sys }

/// A few seconds of news: the island drops into a card. Hovering it opens `tab`.
struct Flash: Equatable {
    let id = UUID(), icon: String, color: Color, app: String, title: String, body: String, tab: Tab?, secs: Double
}

@Observable final class NotchState {
    var open = false
    var tab: Tab = .agents
    var page: Page = .home
    var detail = false  // false: the tile panel; true: `tab`'s full, wide view
    var notch = CGSize(width: 190, height: 32)
    static let standardSize = CGSize(width: 760, height: 280)
    static func expandedSize(for size: TVSize) -> CGSize {
        let base = TVSize.small.dimensions
        return CGSize(width: standardSize.width + size.dimensions.width - base.width,
                      height: standardSize.height + size.dimensions.height - base.height)
    }
    var expandedSize: CGSize { Self.expandedSize(for: tab == .tv ? tv.size : .small) }
    static let collapsedFlare: CGFloat = 7, wing: CGFloat = 110  // wing: room for the counters beside the closed notch
    var pinnedTVSize: CGSize {
        let bodyWidth = max(notch.width + 2 * Self.wing, tv.dimensions.width)
        return CGSize(width: bodyWidth + 2 * Self.collapsedFlare, height: notch.height + tv.dimensions.height)
    }
    let tv = NotchTV()
    var flash: Flash?
}

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// The panels never activate the app, so the very first click has to land on a button, not just focus the window.
final class FirstClickHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    static let largestPanel = NotchState.expandedSize(for: .wide)
    /// Transparent window; the shape animates inside it. As wide as the largest TV, as tall as the tile panel.
    static let canvas = CGSize(width: largestPanel.width + 100, height: max(620, largestPanel.height + 60))
    static let toast = CGSize(width: 440, height: 40)  // the strip under the notch

    let state = NotchState()
    let music = Music()
    let clip = Clip()
    let agents = Agents()
    let notifs = Notifs()
    let stats = Stats()
    let bridge = Bridge()
    let updater = AppUpdater()
    let mixer = Mixer()
    let shelf = Shelf()
    var shelfWindow: NotchPanel!
    var shelfClose: DispatchWorkItem?
    var dragBase = NSPasteboard(name: .drag).changeCount   // a new drag changes this while the button is down
    var panel: NotchPanel!
    var closeWork: DispatchWorkItem?
    var openWork: DispatchWorkItem?
    var control: NSWindow?
    /// The island just changed size under the pointer: don't close until the pointer has been inside the new shape.
    var grace = false
    var lastSize = CGSize.zero
    var inToast = false  // pointer was already over the toast; only a fresh touch dismisses it

    func applicationDidFinishLaunching(_ n: Notification) {
        panel = NotchPanel(contentRect: .init(origin: .zero, size: Self.canvas),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.becomesKeyOnlyIfNeeded = true  // only text fields grab the keyboard (and pin it open)
        panel.contentView = FirstClickHost(rootView: BentoNotchView(s: state, music: music, clip: clip, agents: agents, notifs: notifs, stats: stats, bridge: bridge, updater: updater, mixer: mixer))

        // the drop shelf: a liquid tab on the right screen edge, above the Dock
        shelfWindow = NotchPanel(contentRect: .init(origin: .zero, size: Shelf.canvas),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        shelfWindow.isOpaque = false
        shelfWindow.backgroundColor = .clear
        shelfWindow.hasShadow = false
        shelfWindow.level = .statusBar
        shelfWindow.collectionBehavior = panel.collectionBehavior
        shelfWindow.ignoresMouseEvents = true
        shelfWindow.becomesKeyOnlyIfNeeded = true
        shelfWindow.contentView = FirstClickHost(rootView: ShelfView(shelf: shelf))
        shelf.onShot = { [weak self] i in self?.showShot(i) }
        Shelf.window = shelfWindow
        // a drag from Finder doesn't always reach global monitors, so poll while a button is held
        Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, NSEvent.pressedMouseButtons != 0 || self.shelf.mode == .drop else { return }
                self.trackShelf(NSEvent.mouseLocation)
            }
        }

        place()
        panel.orderFrontRegardless()
        applyFeatures()
        FocusTimer.shared.onDone = { [weak self] m in
            NSSound(named: "Glass")?.play()
            self?.ping(Flash(icon: "timer", color: .hot, app: "Timer", title: "Time's up", body: "\(m) min", tab: nil, secs: 10))
        }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
        // ponytail: global mouseMoved needs no Accessibility permission; key shortcuts would.
        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            MainActor.assumeIsolated { self?.track() }
        }
        NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] e in
            MainActor.assumeIsolated { self?.track() }
            return e
        }
        // clicking outside closes a pinned (keyboard-focused) notch
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { if self?.state.open == true { self?.setOpen(false) } }
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard e.keyCode == 53, self?.state.open == true else { return e }  // esc
            MainActor.assumeIsolated { self?.setOpen(false) }
            return nil
        }
        // banners are read live through Accessibility; ask once (permission sticks thanks to the stable signature)
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        agents.onDone = { [weak self] name in
            if self?.agents.soundsEnabled == true { NSSound(named: "Glass")?.play() }
            guard Prefs.shared[.aiCards] else { return }
            self?.ping(Flash(icon: "checkmark.seal.fill", color: .neon, app: "Claude Code", title: name,
                             body: "done · your turn", tab: .agents, secs: 5))
        }
        bridge.onAsk = { [weak self] a in
            if self?.agents.soundsEnabled == true { NSSound(named: "Ping")?.play() }
            self?.ping(Flash(icon: "hand.raised.fill", color: .amber, app: "Claude Code", title: a.project,
                             body: a.kind == .question ? "has a question" : "needs your ok", tab: .agents, secs: 10))
        }
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self { self.bridge.discover(self.agents.live) } }
        }
        stats.onEvent = { [weak self] f in if Prefs.shared[.systemCards] { self?.ping(f) } }
        notifs.onNew = { [weak self] n in
            guard Prefs.shared[.messageCards] else { return }
            // who texted, never what: "Mani → arshyrzd" (Telegram multi-account) → "Mani"
            let who = n.title.components(separatedBy: " → ").first ?? n.title
            self?.ping(Flash(icon: n.icon, color: n.brand, app: n.appName, title: who.isEmpty ? "New message" : who,
                             body: n.appName, tab: .msgs, secs: 7))
        }

        let ev = NSAppleEventManager.shared().currentAppleEvent
        if ev?.paramDescriptor(forKeyword: keyAELaunchedAsLogInItem)?.booleanValue != true { openControl() }
    }

    /// Opened from Finder/Launchpad/Spotlight, or clicked again while running.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openControl()
        return false
    }

    /// The control window: choose tiles, features and behavior.
    func openControl() {
        if control == nil {
            let w = NSWindow(contentRect: .init(origin: .zero, size: ControlView.size), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "TopNotch"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            w.center()
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.control?.contentView = nil; self?.control = nil }  // stop the live preview with it
            }
            let host = NSHostingView(rootView: ControlView(music: music, clip: clip, agents: agents, notifs: notifs, stats: stats, bridge: bridge,
                                                                updater: updater, mixer: mixer, showIsland: { [weak self] in self?.pin() },
                                                                featuresChanged: { [weak self] in self?.applyFeatures() }))
            host.safeAreaRegions = []  // draw under the transparent title bar
            w.contentView = host
            control = w
        }
        if state.open { setOpen(false) }
        NSApp.activate(ignoringOtherApps: true)
        control?.makeKeyAndOrderFront(nil)
    }

    func applyFeatures() {
        if Prefs.shared[.shelf] { shelfWindow.orderFrontRegardless() } else { shelf.mode = .idle; shelfWindow.orderOut(nil) }
    }

    /// Open and take keyboard focus; stays open until click-outside or esc.
    func pin() {
        setOpen(true)
        panel.makeKey()
    }

    func place() {
        guard let scr = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else { return }
        let f = scr.frame
        if let l = scr.auxiliaryTopLeftArea, let r = scr.auxiliaryTopRightArea, scr.safeAreaInsets.top > 0 {
            state.notch = CGSize(width: f.width - l.width - r.width, height: scr.safeAreaInsets.top)
        } else {
            state.notch = CGSize(width: 190, height: max(24, f.maxY - scr.visibleFrame.maxY))
        }
        let c = Self.canvas
        panel.setFrame(NSRect(x: f.midX - c.width / 2, y: f.maxY - c.height, width: c.width, height: c.height), display: true)
        let v = scr.visibleFrame, sc = Shelf.canvas  // visibleFrame stops above the Dock
        shelfWindow.setFrame(NSRect(x: f.maxX - sc.width, y: v.minY + 6, width: sc.width, height: sc.height), display: true)
    }

    // MARK: drop shelf

    /// The shelf's current shape, in screen coordinates (for hover tests).
    var shelfRect: NSRect {
        let f = shelfWindow.frame, g = shelf.geo
        return NSRect(x: f.maxX - g.w - 8, y: f.minY + Shelf.base - 6, width: g.w + 8, height: g.h + 12)
    }

    func showShot(_ i: ShelfItem) {
        guard Prefs.shared[.shelf] else { return }
        NSSound(named: "Pop")?.play()
        withAnimation(spring) { shelf.mode = .shot(i.id) }
        closeShelf(after: 8)
    }

    /// Fold back into the edge, unless the pointer is resting on it (leaving it schedules the close again).
    func closeShelf(after secs: Double) {
        shelfClose?.cancel()
        let w = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.shelfClose = nil
                if self.shelf.sharing || self.shelfRect.insetBy(dx: -14, dy: -14).contains(NSEvent.mouseLocation) { return }
                withAnimation(spring) { self.shelf.mode = .idle }
                self.shelfWindow.ignoresMouseEvents = true
            }
        }
        shelfClose = w
        DispatchQueue.main.asyncAfter(deadline: .now() + secs, execute: w)
    }

    /// Magnet near the edge, swells into a drop target while you drag, pours open on touch.
    func trackShelf(_ p: NSPoint) {
        guard Prefs.shared[.shelf] else { return }
        let f = shelfWindow.frame, pressed = NSEvent.pressedMouseButtons != 0
        let cc = NSPasteboard(name: .drag).changeCount
        if !pressed { dragBase = cc }
        let dragging = pressed && cc != dragBase
        let anchor = NSPoint(x: f.maxX, y: f.minY + Shelf.base + 23)
        let d = hypot(p.x - anchor.x, p.y - anchor.y)
        switch shelf.mode {
        case .idle:
            if dragging, d < 260 {
                shelf.magnet = 0
                withAnimation(spring) { shelf.mode = .drop }
                shelfWindow.ignoresMouseEvents = false   // so the drop can land
                return
            }
            let m = max(0, 1 - d / 170)
            if abs(m - shelf.magnet) > 0.02 || (m == 0) != (shelf.magnet == 0) {
                shelf.magnet = m
                shelf.pullY = min(f.height, max(0, f.maxY - p.y))
            }
            if !pressed, p.x > f.maxX - 30, abs(p.y - anchor.y) < 44 {
                shelf.magnet = 0
                withAnimation(spring) { shelf.mode = .open }
                shelfWindow.ignoresMouseEvents = false
            }
        case .drop:
            if pressed, d > 340 {   // dragged away: let it go back to sleep
                withAnimation(spring) { shelf.mode = .idle }
                shelfWindow.ignoresMouseEvents = true
            } else if !pressed {   // released: the drop handler opens the shelf; otherwise it went elsewhere
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.shelf.mode == .drop else { return }
                        withAnimation(spring) { self.shelf.mode = .idle }
                        self.shelfWindow.ignoresMouseEvents = true
                    }
                }
            }
        case .open, .shot:
            if !pressed { shelfWindow.ignoresMouseEvents = !shelfRect.contains(p) }
            if shelfRect.insetBy(dx: -14, dy: -14).contains(p) {
                shelfClose?.cancel(); shelfClose = nil
            } else if shelfClose == nil, !pressed, !shelf.sharing {   // never fold up mid-drag or under the share menu
                closeShelf(after: shelf.mode == .open ? 0.25 : 1.5)
            }
        }
    }

    var toastRect: NSRect {
        let f = panel.frame, t = Self.toast
        return NSRect(x: f.midX - t.width / 2, y: f.maxY - state.notch.height - t.height, width: t.width, height: t.height)
    }

    func track() {
        let p = NSEvent.mouseLocation, f = panel.frame
        trackShelf(p)
        if state.flash != nil, !state.open {  // touch-and-go: pointer entering the toast clears it
            let inside = toastRect.contains(p)
            if inside && !inToast { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { state.flash = nil } }
            inToast = inside
        }
        let mini = !state.open && state.tv.pinned && state.tv.selection != nil && state.flash == nil
        let collapsedSize = mini ? state.pinnedTVSize : CGSize(width: state.notch.width + 40, height: state.notch.height)
        let size = state.open ? state.openSize : collapsedSize
        let island = NSRect(x: f.midX - size.width / 2, y: f.maxY - size.height, width: size.width, height: size.height)
        if state.open, lastSize != .zero, size != lastSize { grace = true }
        lastSize = state.open ? size : .zero
        let hot = island.insetBy(dx: state.open ? -8 : -2, dy: state.open ? -8 : -2)
        // the window is bigger than the island: only the island itself may swallow clicks, the rest passes through
        if NSEvent.pressedMouseButtons == 0 { panel.ignoresMouseEvents = !(state.open || mini) || !island.contains(p) }
        if hot.contains(p) {
            grace = false
            closeWork?.cancel(); closeWork = nil
            if !state.open, openWork == nil {
                let w = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated {
                        self?.openWork = nil
                        guard let self, !self.state.open else { return }
                        let f = self.panel.frame, n = self.state.notch
                        let zone = NSRect(x: f.midX - n.width / 2 - 22, y: f.maxY - n.height - 2, width: n.width + 44, height: n.height + 4)
                        if zone.contains(NSEvent.mouseLocation) { self.setOpen(true) }
                    }
                }
                openWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + Prefs.shared.dwell, execute: w)
            }
        } else if !state.open {
            openWork?.cancel(); openWork = nil
        } else if state.open, closeWork == nil, !grace, !panel.isKeyWindow || (state.detail && state.tab == .tv) {
            let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.setOpen(false) } }
            closeWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: w)
        }
    }

    func setOpen(_ open: Bool) {
        closeWork = nil
        openWork?.cancel(); openWork = nil
        // a playing TV comes back on hover (that is what Auto-hide relies on); otherwise start at the tiles
        if open { state.detail = state.tab == .tv && state.tv.selection != nil; grace = false; lastSize = .zero }
        if open, !bridge.asks.isEmpty { state.tab = .agents; state.detail = true }  // Claude is waiting: that's why you're here
        if open, let f = state.flash {
            if let t = f.tab { state.tab = t; state.detail = true }
            state.flash = nil
        }  // hovering a toast takes you to it
        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { state.open = open }
        panel.ignoresMouseEvents = !(open && panel.frame.contains(NSEvent.mouseLocation))
        if !open, panel.isKeyWindow {  // hand keyboard back to whatever app you were in
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    func ping(_ f: Flash) {
        inToast = toastRect.contains(NSEvent.mouseLocation)  // don't insta-dismiss if the pointer is already parked there
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { state.flash = f }
        DispatchQueue.main.asyncAfter(deadline: .now() + f.secs) { [weak self] in
            MainActor.assumeIsolated {
                guard self?.state.flash?.id == f.id else { return }  // a newer flash owns the wings now
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { self?.state.flash = nil }
            }
        }
    }
}

/// `TopNotch --selftest`: parser + 5h-window math, then a dry scan of your real logs.
func selftest() {
    let video = "dQw4w9WgXcQ"
    for link in ["https://www.youtube.com/watch?v=\(video)&list=PL", "https://m.youtube.com/shorts/\(video)",
                 "https://youtube.com/live/\(video)", "https://youtu.be/\(video)?t=12"] {
        precondition(TVTab(id: "1", title: "", address: link)?.playerURL.path == "/embed/\(video)")
    }
    for link in ["https://www.youtube.com/feed/subscriptions", "https://notyoutube.com/watch?v=\(video)",
                 "https://www.youtube.com/watch?v=short"] {
        precondition(TVTab(id: "2", title: "", address: link)?.source == .page)
    }
    for (address, target) in [
        ("https://kick.com/example-stream", "https://player.kick.com/example-stream?autoplay=true"),
        ("https://www.twitch.tv/example_stream", "https://www.twitch.tv/popout/example_stream/player"),
        ("https://media.example/live.m3u8?token=test", "https://media.example/live.m3u8?token=test")
    ] {
        let tab = TVTab(id: "3", title: "Stream", address: address)
        precondition(tab?.isStream == true && tab?.playerURL.absoluteString == target)
    }
    precondition(TVTab(id: "4", title: "", address: "https://twitch.tv/directory")?.source == .page)
    precondition(TVTab(id: "5", title: "", address: "chrome://settings") == nil)
    let tool: [String: Any] = ["type": "assistant", "message": ["stop_reason": "tool_use",
        "content": [["type": "tool_use", "name": "Bash", "input": ["command": "ls"]]]]]
    precondition(Agents.status(tool)! == (.run, "Bash › ls"))
    let done: [String: Any] = ["type": "assistant", "message": ["stop_reason": "end_turn", "content": [["type": "text", "text": "ok"]]]]
    precondition(Agents.status(done)!.0 == .wait)
    let result: [String: Any] = ["type": "user", "message": ["content": [["type": "tool_result"]]]]
    precondition(Agents.status(result)!.0 == .think)
    precondition(Agents.status(["type": "attachment"]) == nil)

    let l = Music.lrc("[ti:x]\n[00:13.42] Yeah\n[00:14.81] \n[01:02.50] I've been tryna call")
    precondition(l.count == 3 && l[0].t == 13.42 && l[1].text.isEmpty && l[2].t == 62.5 && l[2].text == "I've been tryna call")
    // lyric matching: never pick a version far off the track's length (the "Savage Mode" remix bug)
    precondition(Music.clean("Savage Mode (feat. X) - Remastered [Explicit]") == "Savage Mode")
    let hits: [[String: Any]] = [
        ["trackName": "Purple Savage Mode II Intro (ChopNotSlop Remix)", "duration": 121.0, "syncedLyrics": "remix"],
        ["trackName": "Savage Mode", "duration": 250.0, "syncedLyrics": "real"],
        ["trackName": "Savage Mode - Live", "duration": 247.0, "syncedLyrics": "live"],
    ]
    precondition(Music.pick(hits, title: "Savage Mode", dur: 169) == nil)
    precondition(Music.pick(hits, title: "Savage Mode", dur: 249.4) == "real")
    precondition(Music.pick(hits, title: "Savage Mode", dur: 247.2) == "live")   // " - Live" cleans to the same title
    precondition(Music.pick(hits, title: "Savage Mode", dur: 121.4) == nil)      // different song, even if length fits

    precondition(LyricLine.isRTL("دلم برات تنگ شده") && LyricLine.isRTL("جانم baby جانم"))
    precondition(!LyricLine.isRTL("I got 10 racks") && !LyricLine.isRTL("love you جان") && !LyricLine.isRTL("♪ ♪"))
    let b1 = Board(saved: ["home": ["music", "nope", "music"], "work": ["music", "tasks"]])
    precondition(b1[.home] == [.music] && b1[.work] == [.tasks] && b1[.mac].isEmpty)  // unknown and repeated tiles are dropped
    b1.place(.tasks, on: .home); b1.shift(.tasks, by: -1); b1.shift(.tasks, by: -1)
    precondition(b1[.home] == [.tasks, .music] && b1[.work].isEmpty && b1.page(of: .timer) == nil && b1.unused.count == Widget.allCases.count - 2)
    precondition(Board.height(Board.standard[.home]!) <= Board.tallest && b1.height == 150 + 148 + 8)
    precondition(Weather.parse(Data(#"{"current":{"temperature_2m":9.7,"weather_code":3},"daily":{"temperature_2m_max":[11.3],"temperature_2m_min":[5.5]}}"#.utf8))
        == .init(temp: 10, high: 11, low: 6, code: 3) && Weather.parse(Data("{}".utf8)) == nil)
    precondition(ClipTile.hex("#E4572E") != nil && ClipTile.hex("#nothex") == nil && ClipTile.hex("E4572E") == nil)
    let one = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 15, minute: 1))!
    precondition(one.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)).hasSuffix(":01"))
    precondition(clock(83.9) == "1:23" && clock(3661) == "1:01:01" && clock(-1) == "0:00")
    let m = Music(); m.lyrics = l
    precondition(m.line(at: 5) == nil && m.line(at: 13.5)!.text == "Yeah" && m.line(at: 70)!.i == 2)

    let blob = try! PropertyListSerialization.data(fromPropertyList: ["date": 0.0, "req": ["titl": "Ali", "subt": "", "body": "yo"]],
                                                  format: .binary, options: 0)
    let n = Notifs.parse(id: 7, bundle: "ru.keepcoder.Telegram", data: blob)!
    precondition(n.tag == "TG" && n.title == "Ali" && n.body == "yo" && n.date == Date(timeIntervalSinceReferenceDate: 0))
    let sl = Notifs.parse(id: 8, bundle: "com.tinyspeck.slackmacgap", data: blob)!
    precondition(sl.tag == "SL" && sl.appName == "Slack" && Notifs.parse(id: 9, bundle: "net.whatsapp.WhatsApp", data: blob)!.tag == "WA")
    precondition(Notifs.parse(id: 1, bundle: "x", data: Data("junk".utf8)) == nil)
    // WhatsApp arrives with no banner (styl 0) and no title; only that case pops from the DB
    func row(_ styl: Int) -> Data {
        try! PropertyListSerialization.data(fromPropertyList: ["styl": styl, "req": ["body": "x"]] as [String: Any], format: .binary, options: 0)
    }
    precondition(Notifs.parse(id: 2, bundle: "net.whatsapp.whatsapp", data: row(0))!.noBanner)
    precondition(!Notifs.parse(id: 3, bundle: "net.whatsapp.whatsapp", data: row(1))!.noBanner)
    precondition(!Notifs.parse(id: 4, bundle: "ru.keepcoder.telegram", data: row(0))!.noBanner)
    precondition(Notifs.focusActive(Data(#"{"data":[{"storeAssertionRecords":[{"a":1}]}]}"#.utf8)))
    precondition(!Notifs.focusActive(Data(#"{"data":[{"storeInvalidationRecords":[]}]}"#.utf8)))
    precondition(!Notifs.focusActive(Data("junk".utf8)))

    // jalali: Nowruz boundaries, Saturday-first padding, fixed holidays and Fridays
    var greg = Calendar(identifier: .gregorian); greg.timeZone = Jalali.cal.timeZone
    let gd = { (y: Int, m: Int, d: Int) in greg.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }
    precondition(Jalali.ymd(gd(2026, 3, 21)) == (1405, 1, 1) && Jalali.ymd(gd(2026, 3, 20)) == (1404, 12, 29))
    precondition(Jalali.ymd(gd(2025, 3, 20)) == (1403, 12, 30) && Jalali.ymd(gd(2026, 10, 21)) == (1405, 7, 29))
    precondition(Jalali.holiday(gd(2026, 3, 21)) == "نوروز" && Jalali.holiday(gd(2026, 4, 2)) == "روز طبیعت")
    precondition(Jalali.off(gd(2026, 10, 23)) && !Jalali.off(gd(2026, 10, 21)))  // a Friday, then a Wednesday
    let mehr = Jalali.grid(Jalali.month(of: gd(2026, 10, 21)))
    precondition(mehr.count == 4 + 30 && mehr[4].map { Jalali.ymd($0) } ?? (0, 0, 0) == (1405, 7, 1))  // 1 Mehr 1405 is a Wednesday
    precondition(Jalali.num(1405) == "۱۴۰۵" && Jalali.year(gd(2026, 3, 20)).nowruz == 1)

    for name in symbols { precondition(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "missing SF Symbol \(name)") }

    // shelf items: images get thumbnails, links show their host
    precondition(ShelfItem(kind: .file, value: "/tmp/Screenshot 1.png").isImage && !ShelfItem(kind: .file, value: "/tmp/a.pdf").isImage)
    precondition(ShelfItem(kind: .link, value: "https://github.com/x").name == "github.com" && !ShelfItem(kind: .link, value: "x").isImage)
    // dragged "text" that is really a file path parks as a file (so it can be sent on); real text stays text
    precondition(Shelf.paths(in: "/Applications") == ["/Applications"] && Shelf.paths(in: "'/Applications'\n/bin/ls") == ["/Applications", "/bin/ls"])
    precondition(Shelf.paths(in: "file:///Applications") == ["/Applications"] && Shelf.paths(in: "hello world").isEmpty)
    precondition(Shelf.paths(in: "/no/such/file").isEmpty && Shelf.paths(in: "/Applications\nnot a path").isEmpty)

    precondition(Stats.parseProc("  412  23.5  81232 Google Chrome Helper") == Proc(id: 412, name: "Google Chrome Helper", cpu: 23.5, mem: 81232 * 1024))
    precondition(Stats.parseProc("PID %CPU") == nil)
    precondition(fmtBytes(512) == "512B" && fmtBytes(1536) == "1.5K" && fmtBytes(250 * 1024 * 1024) == "250M")
    precondition(mins(45) == "45m" && mins(192) == "3h12m")
    precondition(Stats.ticks() != nil && Stats.memUsed()! > 0)
    print("battery:", Stats.battery().map { "\($0)" } ?? "none", "| top:", Stats.topProcs().map(\.name))

    let h = Calendar.current.dateInterval(of: .hour, for: Date())!.start
    let b = Agents.blocks([(h.addingTimeInterval(-10 * 3600), 50), (h.addingTimeInterval(-9 * 3600), 50),
                           (h.addingTimeInterval(60), 10), (h.addingTimeInterval(120), 5)])
    precondition(b.peak == 100 && b.week == 115 && b.current!.1 == 15 && b.current!.0 == h.addingTimeInterval(5 * 3600))

    let recent = FileManager.default.enumerator(at: Agents.root, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
    for u in recent where u.pathExtension == "jsonl" && !u.path.contains("/subagents/") {
        guard let m = try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              Date().timeIntervalSince(m) < 900, let t = Agents.tail(u) else { continue }
        print(t.0.rawValue, t.2.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "?", "|", t.1.prefix(60), "|", fmtTok(Agents.usage(u).reduce(0) { $0 + $1.2 }))
    }
    print("selftest ok")
}
