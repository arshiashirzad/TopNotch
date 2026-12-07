import AppKit
import CoreAudio
import Observation

/// Per-app volume mixer built on Core Audio process taps (macOS 14.2+).
///
/// An app at 100% is left alone. Anything else gets a tap that mutes the app's own output while TopNotch reads it,
/// and a private aggregate device (the current output device + that tap) whose IO block plays the tapped audio back
/// at the chosen gain. Back at 100%, the tap is destroyed and the app plays directly again.
@Observable final class Mixer {
    struct App: Identifiable, Equatable {
        let id: String          // bundle ID of the user-facing app
        let name: String
        let icon: NSImage?
        var procs: [AudioObjectID]
        var playing: Bool
    }

    private(set) var apps: [App] = []
    /// The mixer list replaces the art/lyrics area of the Music tab while this is on.
    var shown = UserDefaults.standard.bool(forKey: "mixerShown") {
        didSet { UserDefaults.standard.set(shown, forKey: "mixerShown") }
    }
    private(set) var error: String?

    /// 0…1 per bundle ID; remembered, so an app comes back at the volume you left it.
    private var levels: [String: Double] = UserDefaults.standard.dictionary(forKey: "mixerLevels") as? [String: Double] ?? [:]
    private var muted: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "mixerMuted") ?? [])

    @ObservationIgnored private var taps: [String: MixerTap] = [:]  // AppTap, kept behind a protocol for the 14.0 build
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastSeen: [String: Date] = [:]
    @ObservationIgnored private let me = ProcessInfo.processInfo.processIdentifier

    static var supported: Bool {
        if #available(macOS 14.2, *) { return true } else { return false }
    }

    init() {
        guard Self.supported else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.refresh() }
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { [weak self] _, _ in
            self?.rebuildAll()  // AirPods connected, speakers picked…: re-route every tap to the new device
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.taps.values.forEach { $0.stop() }  // hand every app its own output back
        }
    }

    func level(_ id: String) -> Double { levels[id] ?? 1 }
    func isMuted(_ id: String) -> Bool { muted.contains(id) }

    func setLevel(_ id: String, _ v: Double) {
        levels[id] = min(1, max(0, v))
        if v > 0.001 { muted.remove(id) }
        save(); apply(id)
    }

    func toggleMute(_ id: String) {
        if muted.contains(id) { muted.remove(id) } else { muted.insert(id) }
        save(); apply(id)
    }

    func reset(_ id: String) {
        levels[id] = nil; muted.remove(id)
        save(); apply(id)
    }

    private func save() {
        UserDefaults.standard.set(levels, forKey: "mixerLevels")
        UserDefaults.standard.set(Array(muted), forKey: "mixerMuted")
    }

    private func gain(_ id: String) -> Float { muted.contains(id) ? 0 : Float(levels[id] ?? 1) }

    // MARK: discovery

    /// Audio process objects grouped by the app they belong to (Chrome/Safari helpers fold into Chrome/Safari).
    func refresh() {
        let running = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier != nil && $0.activationPolicy == .regular }
        var found: [String: App] = [:]
        for obj in Self.processObjects() {
            let pid: pid_t = Self.prop(obj, kAudioProcessPropertyPID) ?? -1
            guard pid != me, pid > 0 else { continue }
            let bid = Self.string(obj, kAudioProcessPropertyBundleID) ?? NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
            let out: UInt32 = Self.prop(obj, kAudioProcessPropertyIsRunningOutput) ?? 0
            let owner = running.first { $0.processIdentifier == pid }
                ?? running.filter { !bid.isEmpty && bid.hasPrefix($0.bundleIdentifier!) }.max { $0.bundleIdentifier!.count < $1.bundleIdentifier!.count }
            guard let app = owner, let key = app.bundleIdentifier else { continue }
            var a = found[key] ?? App(id: key, name: app.localizedName ?? key, icon: app.icon, procs: [], playing: false)
            a.procs.append(obj)
            a.playing = a.playing || out != 0
            found[key] = a
        }
        let now = Date()
        for a in found.values where a.playing { lastSeen[a.id] = now }
        // show what is playing, what just played (so the row doesn't flicker between songs), and what you've adjusted
        let list = found.values
            .filter { a in a.playing || now.timeIntervalSince(lastSeen[a.id] ?? .distantPast) < 20 || taps[a.id] != nil }
            .sorted { ($0.playing ? 0 : 1, $0.name.lowercased()) < ($1.playing ? 0 : 1, $1.name.lowercased()) }
        if list != apps { apps = list }
        for a in found.values { apply(a.id, procs: a.procs) }
        for id in taps.keys where found[id] == nil { taps.removeValue(forKey: id)?.stop() }  // app quit
    }

    // MARK: taps

    private func apply(_ id: String, procs: [AudioObjectID]? = nil) {
        guard #available(macOS 14.2, *) else { return }
        let g = gain(id)
        let procs = procs ?? apps.first { $0.id == id }?.procs ?? []
        if g >= 0.999 || procs.isEmpty {  // full volume: get out of the way
            taps.removeValue(forKey: id)?.stop(); return
        }
        if let t = taps[id], t.procs == procs.sorted() { t.gain.value = g; return }
        taps.removeValue(forKey: id)?.stop()  // new helper process appeared: retap the whole app
        do {
            taps[id] = try AppTap(procs: procs.sorted(), gain: g)
            error = nil
        } catch {
            self.error = "\(error)"
        }
    }

    private func rebuildAll() {
        guard #available(macOS 14.2, *) else { return }
        let old = taps; taps = [:]
        old.values.forEach { $0.stop() }
        for (id, t) in old { taps[id] = try? AppTap(procs: t.procs, gain: t.gain.value) }
    }

    // MARK: HAL helpers

    static func processObjects() -> [AudioObjectID] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    static func prop<T>(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector) -> T? {
        var addr = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        let p = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<T>.alignment)
        defer { p.deallocate() }
        guard AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, p) == noErr else { return nil }
        return p.load(as: T.self)
    }

    static func string(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String? {
        var addr = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<CFString?>.size)
        var s: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, &s) == noErr, let v = s?.takeRetainedValue() else { return nil }
        let str = v as String
        return str.isEmpty ? nil : str
    }
}

protocol MixerTap: AnyObject {
    var procs: [AudioObjectID] { get }
    var gain: Gain { get }
    func stop()
}

/// Gain shared with the realtime IO block. A torn read of one Float is harmless here.
final class Gain { var value: Float; init(_ v: Float) { value = v } }

/// One app's tap + the private aggregate device that plays it back at `gain`.
@available(macOS 14.2, *)
final class AppTap: MixerTap {
    struct Failure: Error, CustomStringConvertible {
        let step: String, status: OSStatus
        var description: String {
            "couldn't take over the app's audio (\(step), \(status)) — check Privacy & Security → Screen & System Audio Recording"
        }
    }

    let procs: [AudioObjectID]
    let gain: Gain
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var agg = AudioObjectID(kAudioObjectUnknown)
    private var io: AudioDeviceIOProcID?
    private var last: Float

    init(procs: [AudioObjectID], gain g: Float) throws {
        self.procs = procs
        gain = Gain(g); last = g

        let desc = CATapDescription(stereoMixdownOfProcesses: procs)
        desc.uuid = UUID()
        desc.muteBehavior = .mutedWhenTapped  // if TopNotch stops reading (or dies), the app is audible again
        desc.isPrivate = true
        desc.name = "TopNotch mixer"
        var st = AudioHardwareCreateProcessTap(desc, &tap)
        guard st == noErr else { throw Failure(step: "tap", status: st) }

        guard let outUID = Self.defaultOutputUID() else { stop(); throw Failure(step: "output device", status: -1) }
        let dict: [String: Any] = [
            kAudioAggregateDeviceNameKey: "TopNotch mixer",
            kAudioAggregateDeviceUIDKey: "dev.topnotch.mixer.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        st = AudioHardwareCreateAggregateDevice(dict as CFDictionary, &agg)
        guard st == noErr else { stop(); throw Failure(step: "aggregate device", status: st) }

        let gainBox = gain
        st = AudioDeviceCreateIOProcIDWithBlock(&io, agg, nil) { [unowned self] _, inData, _, outData, _ in
            let target = gainBox.value
            Self.render(UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inData)),
                        UnsafeMutableAudioBufferListPointer(outData), from: self.last, to: target)
            self.last = target
        }
        guard st == noErr else { stop(); throw Failure(step: "io proc", status: st) }
        st = AudioDeviceStart(agg, io)
        guard st == noErr else { stop(); throw Failure(step: "start", status: st) }
    }

    /// Copies the tap (the last input buffer — an output device with a mic lists its mic first) into every
    /// output buffer, ramping the gain across the buffer so volume changes don't click.
    private static func render(_ ins: UnsafeMutableAudioBufferListPointer, _ outs: UnsafeMutableAudioBufferListPointer, from g0: Float, to g1: Float) {
        guard let src = ins.last, let sp = src.mData?.assumingMemoryBound(to: Float.self), src.mNumberChannels > 0 else {
            for o in outs { if let d = o.mData { memset(d, 0, Int(o.mDataByteSize)) } }
            return
        }
        let sch = Int(src.mNumberChannels)
        let sframes = Int(src.mDataByteSize) / (4 * sch)
        for o in outs {
            guard let dp = o.mData?.assumingMemoryBound(to: Float.self), o.mNumberChannels > 0 else { continue }
            let dch = Int(o.mNumberChannels)
            let frames = min(sframes, Int(o.mDataByteSize) / (4 * dch))
            let step = frames > 1 ? (g1 - g0) / Float(frames) : 0
            for f in 0..<frames {
                let g = g0 + step * Float(f)
                for c in 0..<dch { dp[f * dch + c] = sp[f * sch + min(c, sch - 1)] * g }
            }
            let written = frames * dch
            let total = Int(o.mDataByteSize) / 4
            if written < total { (dp + written).update(repeating: 0, count: total - written) }
        }
    }

    func stop() {
        if agg != kAudioObjectUnknown {
            if let io { AudioDeviceStop(agg, io); AudioDeviceDestroyIOProcID(agg, io) }
            AudioHardwareDestroyAggregateDevice(agg)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        io = nil; agg = AudioObjectID(kAudioObjectUnknown); tap = AudioObjectID(kAudioObjectUnknown)
    }

    deinit { stop() }

    static func defaultOutputUID() -> String? {
        guard let dev: AudioObjectID = Mixer.prop(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice),
              dev != kAudioObjectUnknown else { return nil }
        return Mixer.string(dev, kAudioDevicePropertyDeviceUID)
    }
}
