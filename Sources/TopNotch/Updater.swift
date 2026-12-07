import AppKit
import SwiftUI

@MainActor @Observable final class AppUpdater {
    enum State: Equatable {
        case idle, checking, current, available(String), downloading, installing, failed(String)
    }

    var state: State = .idle
    private let owner = "arshiashirzad"
    private let repo = "TopNotch"
    private var update: (url: URL, version: String)?

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    func check() {
        guard state != .checking && state != .downloading && state != .installing else { return }
        state = .checking
        Task {
            do {
                var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest")!)
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.setValue("TopNotch updater", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.releaseUnavailable }
                let release = try JSONDecoder().decode(Release.self, from: data)
                let latest = release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "v"))
                guard Self.isNewer(latest, than: currentVersion) else { state = .current; return }
                guard let asset = release.assets.first(where: { $0.name == "TopNotch-macOS.zip" }),
                      let url = URL(string: asset.url) else { throw UpdateError.assetMissing }
                update = (url, latest)
                state = .available(latest)
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    func installAvailable() {
        guard let update, case .available = state else { return }
        Task {
            do { try await downloadAndInstall(update.url, version: update.version) }
            catch { state = .failed(error.localizedDescription) }
        }
    }

    private func downloadAndInstall(_ url: URL, version: String) async throws {
        state = .downloading
        var request = URLRequest(url: url)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        request.setValue("TopNotch updater", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count > 1_000_000 else { throw UpdateError.downloadFailed }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("TopNotch-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let archive = root.appendingPathComponent("update.zip")
        try data.write(to: archive, options: .atomic)
        let unpack = Process()
        unpack.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unpack.arguments = ["-x", "-k", archive.path, root.path]
        try unpack.run(); unpack.waitUntilExit()
        guard unpack.terminationStatus == 0 else { throw UpdateError.archiveInvalid }

        let appURL = root.appendingPathComponent("TopNotch.app", isDirectory: true)
        guard FileManager.default.fileExists(atPath: appURL.appendingPathComponent("Contents/MacOS/TopNotch").path),
              Bundle(url: appURL)?.bundleIdentifier == "dev.arshia.topnotch",
              Bundle(url: appURL)?.infoDictionary?["CFBundleShortVersionString"] as? String == version else {
            throw UpdateError.archiveInvalid
        }
        let destination = Bundle.main.bundleURL
        let helper = root.appendingPathComponent("apply-update.sh")
        let script = """
        #!/bin/sh
        pid=$1; source=$2; destination=$3; root=$4
        while kill -0 "$pid" 2>/dev/null; do sleep 1; done
        backup="${destination}.old"
        rm -rf "$backup"
        mv "$destination" "$backup" || exit 1
        if mv "$source" "$destination"; then
          rm -rf "$backup" "$root"
          open -a "$destination"
        else
          mv "$backup" "$destination"
          open -a "$destination"
          exit 1
        fi
        """
        try script.write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
        state = .installing
        let launch = Process()
        launch.executableURL = URL(fileURLWithPath: "/bin/sh")
        launch.arguments = [helper.path, "\(ProcessInfo.processInfo.processIdentifier)", appURL.path, destination.path, root.path]
        try launch.run()
        NSApp.terminate(nil)
    }

    private static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ value: String) -> [Int] { value.split(separator: ".").map { Int($0) ?? 0 } }
        let a = parts(candidate), b = parts(current)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0, y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    private struct Release: Decodable {
        let tagName: String
        let assets: [Asset]
        enum CodingKeys: String, CodingKey { case tagName = "tag_name", assets }
    }
    private struct Asset: Decodable { let name: String; let url: String; enum CodingKeys: String, CodingKey { case name, url = "url" } }
    private enum UpdateError: LocalizedError {
        case releaseUnavailable, assetMissing, downloadFailed, archiveInvalid
        var errorDescription: String? {
            switch self {
            case .releaseUnavailable: "Could not read the latest GitHub release."
            case .assetMissing: "The release does not include its update archive."
            case .downloadFailed: "The update download was incomplete."
            case .archiveInvalid: "The downloaded update did not pass validation."
            }
        }
    }
}

struct UpdateControl: View {
    let updater: AppUpdater
    /// One line under the process list: the System tab has no room for a card.
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "arrow.down.circle").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.neon)
            Caps(text: "v\(updater.currentVersion) · " + description)
                .help(description)
            Spacer(minLength: 4)
            Button(action: {
                if case .available = updater.state { updater.installAvailable() }
                else { updater.check() }
            }) {
                Text(buttonTitle.uppercased()).font(mono(9, .bold)).foregroundStyle(Color.neon)
            }
            .buttonStyle(.plain)
            .disabled(updater.state == .checking || updater.state == .downloading || updater.state == .installing)
        }
        .frame(height: 16)
        .onAppear { if updater.state == .idle { updater.check() } }
    }

    private var buttonTitle: String {
        switch updater.state {
        case .checking: "checking…"
        case .downloading: "downloading…"
        case .installing: "restarting…"
        case .available: "install"
        default: "check"
        }
    }
    private var description: String {
        switch updater.state {
        case .idle: "check for updates"
        case .checking: "checking GitHub releases…"
        case .current: "you’re up to date"
        case .available(let version): "v\(version) available · tap install"
        case .downloading: "downloading latest release…"
        case .installing: "restarting with the update…"
        case .failed(let message): message
        }
    }
}
