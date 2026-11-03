import AppKit
import Foundation
import Observation
import Network
import SwiftUI

private final class DownloadMonitor: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let changed: @Sendable (Double) -> Void
    init(changed: @escaping @Sendable (Double) -> Void) { self.changed = changed }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 { changed(min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))) }
    }
}

@MainActor @Observable final class UpdateManager {
    static let shared = UpdateManager()
    static var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0.0" }
    #if arch(arm64)
    static let architecture = "arm64"
    #else
    static let architecture = "x64"
    #endif
    static var cacheRoot: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("org.openwall.desktop") }
    static var updates: URL { cacheRoot.appendingPathComponent("Updates") }
    var status = "Updates refresh automatically every 5 hours and when you reconnect."
    var hasChecked = false
    var busy = false
    var progress: Double = 0
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var automaticStarted = false
    @ObservationIgnored private var cadence = UpdateCadence()
    var release: ReleaseManifest?
    var downloaded: URL?
    var canDownload: Bool { release != nil && downloaded == nil }
    var buttonTitle: String { busy ? (progress > 0 ? "Downloading…" : "Checking…") : canDownload ? "Update Available" : readyToInstall ? "Downloaded" : hasChecked ? "Up to date" : "Updates" }

    func startAutomaticChecks() {
        guard !automaticStarted else { return }
        automaticStarted = true
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let shouldCheck = self.cadence.connectivityChanged(online)
                if !online { self.refreshTask?.cancel() }
                if shouldCheck { await self.check(silent: true) }
            }
        }
        Task {
            await restoreDownloaded()
            monitor.start(queue: DispatchQueue(label: "org.openwall.update-connectivity"))
        }
    }
    private func restoreDownloaded() async {
        let saved = Self.updates.appendingPathComponent("downloaded-release.json")
        guard let data = try? Data(contentsOf: saved), let manifest = try? JSONDecoder().decode(ReleaseManifest.self, from: data),
              UpdatePolicy.isNewer(manifest.version, than: Self.currentVersion),
              let asset = try? UpdatePolicy.validate(manifest, platform: "macos", arch: Self.architecture) else { return }
        busy = true
        defer { busy = false }
        let path = Self.updates.appendingPathComponent(asset.name)
        do {
            try await Task.detached { try UpdatePolicy.verify(path, asset: asset) }.value
            release = manifest; downloaded = path; status = "OpenWall \(manifest.version) is downloaded. Restart to install."
        } catch { /* An invalid staged file is never offered for installation. */ }
    }
    private func scheduleNextCheck() {
        refreshTask?.cancel()
        cadence.completed(at: Date().timeIntervalSince1970)
        guard cadence.online else { return }
        refreshTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(UpdateCadence.interval)) } catch { return }
            guard !Task.isCancelled else { return }
            await self?.check(silent: true)
        }
    }
    private static func offline(_ error: Error) -> Bool {
        guard let error = error as? URLError else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .timedOut, .dataNotAllowed].contains(error.code)
    }
    var readyToInstall: Bool { downloaded != nil }

    static func prepareForLaunch() {
        let marker = Storage.root.appendingPathComponent("app-version.txt")
        let old = try? String(contentsOf: marker, encoding: .utf8)
        if old != currentVersion {
            do {
                try UpdatePolicy.clearCaches(in: Storage.root)
                try Storage.prepare()
                try currentVersion.write(to: marker, atomically: true, encoding: .utf8)
            } catch { /* Retry cache cleanup next launch; user media is never a cleanup target. */ }
        }
        try? FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
    }
    static func acknowledgeLaunch() {
        try? currentVersion.write(to: cacheRoot.appendingPathComponent("launched-version.txt"), atomically: true, encoding: .utf8)
        // A successful installer removes staging. Stale failed downloads expire after a day.
        if let values = try? updates.resourceValues(forKeys: [.contentModificationDateKey]),
           let date = values.contentModificationDate, Date().timeIntervalSince(date) > 86400 {
            try? FileManager.default.removeItem(at: updates)
        }
    }
    func check(silent: Bool = false) async {
        guard !busy else { return }
        let priorStatus = status
        busy = true; progress = 0
        if !silent { status = "Checking for updates…" }
        defer { busy = false; scheduleNextCheck() }
        do {
            var request = URLRequest(url: UpdatePolicy.manifestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            request.setValue("OpenWall/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 1_048_576 else { throw UpdateFailure("The update service is unavailable. Try again later.") }
            let manifest = try JSONDecoder().decode(ReleaseManifest.self, from: data)
            _ = try UpdatePolicy.validate(manifest, platform: "macos", arch: Self.architecture)
            hasChecked = true
            if UpdatePolicy.isNewer(manifest.version, than: Self.currentVersion) {
                if let existing = release, UpdatePolicy.isNewer(existing.version, than: manifest.version) { status = priorStatus; return }
                if release?.version != manifest.version {
                    if let obsolete = downloaded { try? FileManager.default.removeItem(at: obsolete) }
                    downloaded = nil
                }
                release = manifest
                status = downloaded != nil ? "OpenWall \(manifest.version) is downloaded. Restart to install."
                    : "OpenWall \(manifest.version) is available. Would you like to download it?"
            } else if downloaded == nil { release = nil; status = "You’re up to date. OpenWall \(Self.currentVersion)." }
            else { status = priorStatus }
        } catch {
            // Offline checks never produce an alert or an error in the UI.
            status = silent || Self.offline(error) ? priorStatus : "Could not verify the update information. Try again later."
        }
    }
    func download() async {
        guard !busy, let release else { return }
        busy = true; progress = 0; status = "Downloading OpenWall \(release.version)…"
        do {
            let asset = try UpdatePolicy.validate(release, platform: "macos", arch: Self.architecture)
            try? FileManager.default.removeItem(at: Self.updates)
            try FileManager.default.createDirectory(at: Self.updates, withIntermediateDirectories: true)
            let observer = DownloadMonitor { [weak self] value in Task { @MainActor in self?.progress = value } }
            let session = URLSession(configuration: .ephemeral, delegate: observer, delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            let (temporary, response) = try await session.download(for: URLRequest(url: URL(string: asset.url)!, timeoutInterval: 600))
            defer { try? FileManager.default.removeItem(at: temporary) }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateFailure("The installer could not be downloaded.") }
            try await Task.detached { try UpdatePolicy.verify(temporary, asset: asset) }.value
            let target = Self.updates.appendingPathComponent(asset.name)
            try FileManager.default.moveItem(at: temporary, to: target)
            try JSONEncoder().encode(release).write(to: Self.updates.appendingPathComponent("downloaded-release.json"), options: .atomic)
            downloaded = target; progress = 1; status = "OpenWall \(release.version) is ready. Restart to install; your videos and playlists stay in place."
        } catch {
            downloaded = nil; try? FileManager.default.removeItem(at: Self.updates)
            status = Self.offline(error) ? "OpenWall \(release.version) is available. Download it when you’re back online." : "Download failed: \(error.localizedDescription)"
        }
        busy = false
        // Refresh immediately after completion, then restart the five-hour cycle.
        if downloaded != nil { await check(silent: true) } else { scheduleNextCheck() }
    }
    func install() async {
        guard !busy, let downloaded, let release else { return }
        let app = Bundle.main.bundleURL.standardizedFileURL
        let allowed = [URL(fileURLWithPath: "/Applications/OpenWall.app"), FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/OpenWall.app")]
        guard allowed.contains(app), FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            status = "Move OpenWall to a writable Applications folder before using in-app installation. Your verified DMG is ready to install manually."
            NSWorkspace.shared.activateFileViewerSelecting([downloaded]); return
        }
        busy = true; status = "Preparing the update. OpenWall will restart…"
        do {
            let asset = try UpdatePolicy.validate(release, platform: "macos", arch: Self.architecture)
            let stagingTarget = Self.updates.appendingPathComponent("OpenWall.app")
            let staged = try await Task.detached {
                try UpdatePolicy.verify(downloaded, asset: asset)
                let mounted = try UpdateProcess.run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-plist", downloaded.path])
                guard let plist = try PropertyListSerialization.propertyList(from: mounted, format: nil) as? [String: Any],
                      let entities = plist["system-entities"] as? [[String: Any]],
                      let mount = entities.compactMap({ $0["mount-point"] as? String }).first else { throw UpdateFailure("The disk image could not be mounted.") }
                defer { _ = try? UpdateProcess.run("/usr/bin/hdiutil", ["detach", mount]) }
                let source = URL(fileURLWithPath: mount).appendingPathComponent("OpenWall.app")
                guard let bundle = Bundle(url: source), bundle.bundleIdentifier == "org.openwall.desktop",
                      bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == release.version else { throw UpdateFailure("The downloaded app has an unexpected identity or version.") }
                _ = try UpdateProcess.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", source.path])
                let staged = stagingTarget
                _ = try UpdateProcess.run("/usr/bin/ditto", ["--norsrc", source.path, staged.path])
                return staged
            }.value
            guard let script = Bundle.main.url(forResource: "install-update", withExtension: "sh") else { throw UpdateFailure("The update helper is missing.") }
            let helper = Self.updates.appendingPathComponent("install-update.sh")
            try FileManager.default.copyItem(at: script, to: helper)
            let process = Process(); process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [helper.path, String(ProcessInfo.processInfo.processIdentifier), staged.path, app.path, release.version, Self.cacheRoot.path]
            try process.run()
            NSApp.terminate(nil)
        } catch { busy = false; status = "Could not install the update: \(error.localizedDescription)" }
    }
}

enum UpdateProcess {
    static func run(_ executable: String, _ arguments: [String]) throws -> Data {
        let process = Process(), output = Pipe(), error = Pipe()
        process.executableURL = URL(fileURLWithPath: executable); process.arguments = arguments
        process.standardOutput = output; process.standardError = error
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let detail = error.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateFailure(String(data: detail, encoding: .utf8) ?? "Update helper failed.") }
        return data
    }
}

struct UpdatePanel: View {
    @Bindable var updater: UpdateManager
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("OpenWall \(UpdateManager.currentVersion)").font(.headline); Spacer(); Text("macOS").foregroundStyle(.secondary) }
            Text(updater.status).font(.callout).textSelection(.enabled)
            if updater.busy { ProgressView(value: updater.progress > 0 ? updater.progress : nil) }
            HStack {
                Button(updater.buttonTitle) { Task { await updater.download() } }.disabled(!updater.canDownload || updater.busy)
                if updater.readyToInstall { Button("Restart and install") { Task { await updater.install() } }.disabled(updater.busy) }
            }
            Text("Updates refresh every 5 hours and once when you reconnect. Offline checks stay quiet.").font(.caption).foregroundStyle(.secondary)
            Text("Your imported videos, playlists and settings stay in place. The old app and temporary update download are removed after a successful restart.").font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical, 8)
    }
}
