import AppKit
import SwiftUI

// The Music tab: a record sleeve on a table. The sleeve sets the color of everything around it, the type is the same
// heavy condensed cut as the lyrics, and the control deck stays put whichever view (player, lyrics, mixer) is above it.

/// The Music tab's display voice, shared by titles and lyrics.
func poster(_ s: CGFloat) -> Font { .system(size: s, weight: .black).width(.condensed) }

/// 83 → "1:23", 3661 → "1:01:01"
func clock(_ secs: Double) -> String {
    let s = max(0, Int(secs))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

extension NSImage {
    /// The cover's strongest hue, lifted until it reads on black. Black-and-white covers give a plain off-white.
    var sleeveTint: Color {
        let n = 24
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return .hot }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        draw(in: NSRect(x: 0, y: 0, width: n, height: n))
        NSGraphicsContext.restoreGraphicsState()

        var bins = [(w: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 12)
        for x in 0..<n {
            for y in 0..<n {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let w = Double(c.saturationComponent * c.brightnessComponent)
                guard c.saturationComponent > 0.2, w > 0.08 else { continue }
                let i = min(11, Int(c.hueComponent * 12))
                bins[i].w += w
                bins[i].r += w * c.redComponent; bins[i].g += w * c.greenComponent; bins[i].b += w * c.blueComponent
            }
        }
        guard let top = bins.max(by: { $0.w < $1.w }), top.w > Double(n * n) * 0.015 else { return Color(white: 0.88) }
        var (r, g, b) = (top.r / top.w, top.g / top.w, top.b / top.w)
        let peak = max(r, g, b)
        (r, g, b) = (r / peak, g / peak, b / peak)
        // blues and purples stay dark even at full brightness: mix in white until the color carries text
        while 0.2126 * pow(r, 2.2) + 0.7152 * pow(g, 2.2) + 0.0722 * pow(b, 2.2) < 0.36 {
            (r, g, b) = (r + (1 - r) * 0.08, g + (1 - g) * 0.08, b + (1 - b) * 0.08)
        }
        return Color(red: r, green: g, blue: b)
    }
}

// MARK: - Pane

struct MusicPane: View {
    let m: Music, mixer: Mixer
    private enum Mode { case player, lyrics, mixer }
    private var mode: Mode { mixer.shown ? .mixer : m.lyrics.isEmpty ? .player : .lyrics }

    var body: some View {
        if m.app == nil { idle } else { deckAndSleeve }
    }

    @ViewBuilder private var idle: some View {
        if mixer.apps.isEmpty {
            HStack(spacing: 22) {
                Disc(art: nil, tint: m.tint, spinning: false).frame(width: 118, height: 118)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nothing playing").font(poster(30))
                    Text("Start a song in Apple Music or Spotify.").font(sans(13)).foregroundStyle(Color.sleeve2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("App volume").font(poster(22))
                MixerList(mixer: mixer, tint: m.tint)
            }
        }
    }

    private var deckAndSleeve: some View {
        let big = mode == .player
        return VStack(spacing: 0) {
            HStack(spacing: big ? 22 : 12) {
                Sleeve(art: m.art, tint: m.tint, side: big ? 146 : 44, out: big && m.playing)
                VStack(alignment: .leading, spacing: big ? 4 : 0) {
                    Text(m.title).font(poster(big ? 36 : 20)).lineLimit(big ? 2 : 1).minimumScaleFactor(big ? 0.7 : 1)
                    Text(m.artist).font(sans(big ? 15 : 12, .semibold)).foregroundStyle(m.tint).lineLimit(1)
                    if big, !m.album.isEmpty {
                        Text(m.album).font(sans(12)).foregroundStyle(Color.sleeve2).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(height: big ? 146 : 44)
            Group {
                switch mode {
                case .player: Color.clear
                case .lyrics: LyricsNow(m: m, size: 46, next: true)
                case .mixer: MixerList(mixer: mixer, tint: m.tint).padding(.vertical, 10)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)
            deck
        }
        .animation(spring, value: mode)
        .animation(spring, value: m.playing)
    }

    // MARK: deck

    private var deck: some View {
        VStack(spacing: 6) {
            TimelineView(.animation(paused: !m.playing)) { tl in
                let now = m.now(tl.date)
                HStack(spacing: 10) {
                    Text(clock(now)).frame(minWidth: 34, alignment: .leading)
                    Scrub(value: now / m.dur, color: m.tint, name: "Position") { m.seek($0 * m.dur) }
                    Text("-" + clock(m.dur - now)).frame(minWidth: 34, alignment: .trailing)
                }
                .font(sans(11, .medium)).monospacedDigit().foregroundStyle(Color.sleeve2)
            }
            HStack(spacing: 0) {
                HStack(spacing: 4) {
                    toggle("Mixer", "slider.vertical.3", on: mixer.shown,
                           help: mixer.shown ? "hide the per-app volume mixer" : "set the volume of each app playing sound") {
                        withAnimation(spring) { mixer.shown.toggle() }
                    }
                    toggle("Lyrics", "music.note.list", on: m.lyricsOn,
                           help: m.lyricsOn ? "lyrics on: click to turn them off" : "lyrics off: click to turn them on") {
                        withAnimation(spring) { m.lyricsOn.toggle() }
                    }
                    if m.lyricsOn {
                        toggle("Island", "captions.bubble.fill", on: m.island,
                               help: "show the live lyric line under the notch while music plays") { m.island.toggle() }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                transport
                HStack(spacing: 8) {
                    Image(systemName: m.volume < 1 ? "speaker.slash.fill" : m.volume < 50 ? "speaker.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.sleeve2).frame(width: 18, alignment: .trailing)
                    Scrub(value: m.volume / 100, color: .white.opacity(0.85), name: "Volume") { m.setVolume($0 * 100) }.frame(width: 112)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .buttonStyle(Press())
        }
    }

    private var transport: some View {
        HStack(spacing: 10) {
            skip("backward.fill", "Previous track", "previous track")
            Button { m.toggle() } label: {
                Image(systemName: m.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 16, weight: .bold)).foregroundStyle(.black)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 38, height: 38)
                    .background(m.tint, in: Circle())
            }
            .accessibilityLabel(m.playing ? "Pause" : "Play")
            skip("forward.fill", "Next track", "next track")
        }
    }

    private func skip(_ icon: String, _ name: String, _ cmd: String) -> some View {
        Button { m.send(cmd) } label: {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.fg).frame(width: 34, height: 34)
        }
        .accessibilityLabel(name)
    }

    private func toggle(_ name: String, _ icon: String, on: Bool, help: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10, weight: .bold))
                Text(name).font(sans(11, .semibold))
            }
            .foregroundStyle(on ? m.tint : Color.sleeve2)
            .padding(.horizontal, 9).frame(height: 24)
            .background(on ? m.tint.opacity(0.18) : .clear, in: Capsule())
        }
        .help(help)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension Color {
    /// Supporting text over the sleeve's ambient light, which is brighter than the other tabs' near-black.
    static let sleeve2 = Color.white.opacity(0.72)
}

// MARK: - Sleeve and record

/// The cover, with its record sliding out to the right while the song plays.
struct Sleeve: View {
    let art: NSImage?, tint: Color, side: CGFloat, out: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: side > 80 ? 8 : 6, style: .continuous)
        ZStack(alignment: .leading) {
            if side > 80 {
                Disc(art: art, tint: tint, spinning: out)
                    .frame(width: side - 8, height: side - 8)
                    .offset(x: out ? side / 2 : 4)
                    .transition(.opacity)
            }
            Group {
                if let art { Image(nsImage: art).resizable().aspectRatio(contentMode: .fill) }
                else {
                    ZStack {
                        Color(white: 0.16)
                        Image(systemName: "music.note").font(.system(size: side / 3, weight: .semibold)).foregroundStyle(tint)
                    }
                }
            }
            .frame(width: side, height: side)
            .clipShape(shape)
            .overlay(shape.stroke(Color.white.opacity(0.14), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.45), radius: side / 14, x: side / 40, y: side / 40)
        }
        .frame(width: out ? side * 1.5 - 4 : side, height: side, alignment: .leading)
        .accessibilityHidden(true)
    }
}

/// A 33 rpm record. Only the label turns; the grooves and the light on them stay still, as they do on a real one.
struct Disc: View {
    let art: NSImage?, tint: Color, spinning: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        GeometryReader { g in
            let d = g.size.width
            ZStack {
                Circle().fill(Color(white: 0.055))
                ForEach(0..<9) { i in
                    Circle().stroke(Color.white.opacity(i % 3 == 0 ? 0.10 : 0.05), lineWidth: 0.6)
                        .frame(width: d * (0.46 + 0.058 * Double(i)))
                }
                Circle().fill(AngularGradient(stops: [
                    .init(color: .clear, location: 0.00), .init(color: .white.opacity(0.20), location: 0.09), .init(color: .clear, location: 0.18),
                    .init(color: .clear, location: 0.50), .init(color: .white.opacity(0.13), location: 0.59), .init(color: .clear, location: 0.68),
                    .init(color: .clear, location: 1.00),
                ], center: .center, angle: .degrees(-75)))
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !spinning || still)) { tl in
                    label.frame(width: d * 0.38, height: d * 0.38).clipShape(Circle())
                        .rotationEffect(.degrees(still ? 0 : (tl.date.timeIntervalSinceReferenceDate * 200).truncatingRemainder(dividingBy: 360)))
                }
                Circle().fill(.black).frame(width: d * 0.045)
                Circle().stroke(Color.white.opacity(0.16), lineWidth: 0.6)
            }
        }
    }

    @ViewBuilder private var label: some View {
        if let art { Image(nsImage: art).resizable().aspectRatio(contentMode: .fill) } else { tint }
    }
}

// MARK: - Mixer

/// Per-app volume: one slider for every app that is (or just was) playing sound.
struct MixerList: View {
    let mixer: Mixer, tint: Color

    var body: some View {
        if !Mixer.supported {
            note("Per-app volume needs macOS 14.2", "Update macOS to use the mixer.")
        } else if mixer.apps.isEmpty {
            note("No app is playing sound", "Apps show up here as they play.")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if let e = mixer.error { Text(e).font(sans(11, .medium)).foregroundStyle(Color.amber).lineLimit(1) }
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 28), GridItem(.flexible())], spacing: 4) {
                        ForEach(mixer.apps) { row($0) }
                    }
                }
                .scrollIndicators(.never)
            }
        }
    }

    private func note(_ title: String, _ sub: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(poster(20))
            Text(sub).font(sans(12)).foregroundStyle(Color.sleeve2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(_ a: Mixer.App) -> some View {
        let muted = mixer.isMuted(a.id)
        let v = muted ? 0 : mixer.level(a.id)
        return HStack(spacing: 9) {
            Group {
                if let i = a.icon { Image(nsImage: i).resizable() }
                else { Image(systemName: "app.dashed").foregroundStyle(Color.sleeve2) }
            }
            .frame(width: 22, height: 22)
            .opacity(a.playing ? 1 : 0.5)
            Text(a.name).font(sans(12, .semibold)).foregroundStyle(a.playing ? Color.fg : Color.sleeve2).lineLimit(1)
                .frame(width: 84, alignment: .leading)
                .onTapGesture(count: 2) { mixer.reset(a.id) }
                .help("double-click to reset to 100%")
            Scrub(value: v, color: tint, live: true, name: "\(a.name) volume") { mixer.setLevel(a.id, $0) }
            Text("\(Int((v * 100).rounded()))").font(sans(11, .medium)).monospacedDigit().foregroundStyle(Color.sleeve2)
                .frame(width: 24, alignment: .trailing)
            Button { mixer.toggleMute(a.id) } label: {
                Image(systemName: muted ? "speaker.slash.fill" : v < 0.5 ? "speaker.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(muted ? tint : Color.sleeve2)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(Press())
            .help(muted ? "unmute \(a.name)" : "mute \(a.name)")
            .accessibilityLabel(muted ? "Unmute \(a.name)" : "Mute \(a.name)")
        }
        .frame(height: 30)
    }
}

// MARK: - Lyrics

/// The line being sung right now, filling as it's sung. `next` adds the coming line underneath.
struct LyricsNow: View {
    let m: Music, size: CGFloat
    var next = false

    var body: some View {
        TimelineView(.animation(paused: !m.playing)) { tl in
            let cur = m.line(at: m.now(tl.date))
            let after = (cur?.i ?? -1) + 1
            VStack(spacing: 2) {
                ZStack {
                    if let c = cur, !c.text.isEmpty {
                        LyricLine(text: c.text, p: c.p, size: size, tint: m.tint).id(c.i).transition(lyricSwap)
                    } else {
                        Bars(on: m.playing, color: m.tint).scaleEffect(size / 18).frame(height: size)
                            .id(cur?.i ?? -1).transition(lyricSwap)  // instrumental
                    }
                }
                if next {
                    Text(after < m.lyrics.count ? m.lyrics[after].text : " ")
                        .font(sans(14, .semibold)).foregroundStyle(Color.sleeve2).lineLimit(1)
                        .id(after).transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.spring(response: 0.45, dampingFraction: 0.8), value: cur?.i)
        }
    }
}

struct LyricLine: View {
    let text: String, p: Double, size: CGFloat, tint: Color

    /// Persian/Arabic/Hebrew lines are sung right to left: the fill starts from the right.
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
        let soft = 0.06, edge = p * (1 + soft)  // the fill's leading edge is feathered, and fully past the end at p = 1
        Text(text).font(poster(size)).foregroundStyle(Color.white.opacity(0.34))
            .overlay {
                Text(text).font(poster(size)).foregroundStyle(tint)
                    .mask {
                        LinearGradient(stops: [.init(color: .black, location: edge - soft), .init(color: .clear, location: edge)],
                                       startPoint: rtl ? .trailing : .leading, endPoint: rtl ? .leading : .trailing)
                    }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .padding(.horizontal, 8)
    }
}

struct Blur: ViewModifier {
    let r: CGFloat
    func body(content: Content) -> some View { content.blur(radius: r) }
}

let lyricSwap = AnyTransition.asymmetric(
    insertion: .opacity.combined(with: .offset(y: 16)).combined(with: .scale(scale: 0.92))
        .combined(with: .modifier(active: Blur(r: 10), identity: Blur(r: 0))),
    removal: .opacity.combined(with: .offset(y: -16)).combined(with: .modifier(active: Blur(r: 10), identity: Blur(r: 0))))

// MARK: - Scrub

/// Drag/click-to-set bar. Shows the drag live, commits on release.
struct Scrub: View {
    let value: Double, color: Color
    /// Report every drag step, not just the release (volume should follow the finger).
    var live = false
    let name: String
    let set: (Double) -> Void
    @State private var drag: Double?
    @State private var hover = false

    var body: some View {
        GeometryReader { g in
            let v = min(1, max(0, drag ?? value)), active = hover || drag != nil
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18)).frame(height: 5)
                Capsule().fill(color).frame(width: v > 0 ? max(5, g.size.width * v) : 0, height: 5)
                Circle().fill(.white).frame(width: 13, height: 13)
                    .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                    .scaleEffect(active ? 1 : 0.3).opacity(active ? 1 : 0)
                    .offset(x: (g.size.width - 13) * v)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag = $0.location.x / g.size.width; if live { set(min(1, max(0, drag!))) } }
                .onEnded { set(min(1, max(0, $0.location.x / g.size.width))); drag = nil })
            .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        }
        .frame(height: 16)
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityValue("\(Int((min(1, max(0, value)) * 100).rounded())) percent")
        .accessibilityAdjustableAction { set(min(1, max(0, value + ($0 == .increment ? 0.05 : -0.05)))) }
    }
}
