import Foundation
import CryptoKit

@main struct UpdateTests {
    static func main() throws {
        func check(_ value: @autoclosure () -> Bool, _ label: String) { precondition(value(), label); print("PASS: \(label)") }
        check(UpdatePolicy.isNewer("2.0.0", than: "1.4.0"), "major update is newer")
        check(UpdatePolicy.isNewer("2.10.0", than: "2.9.0"), "version comparison is numeric")
        check(!UpdatePolicy.isNewer("2.0.0", than: "2.0.0"), "same version is not offered again")
        check(!UpdatePolicy.isNewer("1.4.0", than: "2.0.0"), "downgrades are rejected")
        for bad in ["../2.0.0", "2.0", "2.0.0-beta", "2..0", "999999999999999999999999.0.0"] { check(UpdatePolicy.parts(bad) == nil, "invalid version rejected: \(bad)") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("openwall-update-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let payload = Data(repeating: 87, count: 4096), file = root.appendingPathComponent("fixture.dmg")
        try payload.write(to: file)
        let hash = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        let asset = ReleaseAsset(name: "OpenWall-macOS-arm64.dmg", platform: "macos", arch: "arm64", url: "https://github.com/satwik404-eng/OpenWall/releases/download/v2.0.0/OpenWall-macOS-arm64.dmg", sha256: hash, size: 4096)
        let manifest = ReleaseManifest(version: "2.0.0", notes: nil, assets: [asset])
        _ = try UpdatePolicy.validate(manifest, platform: "macos", arch: "arm64")
        try UpdatePolicy.verify(file, asset: asset)
        for bad in [asset.url.replacingOccurrences(of: "https://", with: "http://"), asset.url + "?redirect=evil", asset.url.replacingOccurrences(of: "satwik404-eng", with: "other"), "file:///tmp/installer"] {
            let altered = ReleaseAsset(name: asset.name, platform: asset.platform, arch: asset.arch, url: bad, sha256: hash, size: 4096)
            do { _ = try UpdatePolicy.validate(ReleaseManifest(version: "2.0.0", notes: nil, assets: [altered]), platform: "macos", arch: "arm64"); fatalError("Untrusted URL accepted") } catch { }
        }
        print("PASS: exact trusted release, platform, filename, size and checksum validation")
        try Data(repeating: 88, count: 4096).write(to: file)
        do { try UpdatePolicy.verify(file, asset: asset); fatalError("Corrupted download accepted") } catch { }
        try Data([1]).write(to: file)
        do { try UpdatePolicy.verify(file, asset: asset); fatalError("Truncated download accepted") } catch { }
        print("PASS: corrupt and interrupted downloads cannot install")
        let media = root.appendingPathComponent("Media")
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        try payload.write(to: media.appendingPathComponent("imported-video.mp4"))
        let library = Data("{\"videos\":[\"imported-video.mp4\"],\"playlist\":[\"saved\"]}".utf8)
        try library.write(to: root.appendingPathComponent("library.json"))
        for name in UpdatePolicy.disposableCaches {
            let folder = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try payload.write(to: folder.appendingPathComponent("old-cache"))
        }
        try UpdatePolicy.clearCaches(in: root)
        let keptMedia = try Data(contentsOf: media.appendingPathComponent("imported-video.mp4"))
        check(keptMedia == payload, "imported video stays at the same path with identical bytes")
        let keptLibrary = try Data(contentsOf: root.appendingPathComponent("library.json"))
        check(keptLibrary == library, "saved videos/playlists/settings are preserved byte for byte")
        check(UpdatePolicy.disposableCaches.allSatisfy { !FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path) }, "only named disposable caches are removed")
        var schedule = UpdateCadence()
        check(!schedule.connectivityChanged(false), "offline launch does not check")
        check(schedule.connectivityChanged(true), "reconnect checks once")
        check(!schedule.connectivityChanged(true), "duplicate online event does not check again")
        schedule.completed(at: 100)
        check(!schedule.due(at: 18099) && schedule.due(at: 18100), "next check occurs at exactly five hours")
        schedule.completed(at: 200)
        check(schedule.nextCheckAt == 18200, "post-download immediate check resets the five-hour cycle")
        _ = schedule.connectivityChanged(false)
        check(schedule.nextCheckAt == nil && !schedule.due(at: 99999), "offline cancels pending checks")
        check(schedule.connectivityChanged(true), "returning online checks once again")
        var order = PlaybackOrder()
        let ids = ["a", "b", "c", "d", "e"]
        var current = "a", visited = Set([current])
        for _ in 1..<ids.count { let next = order.next(current: current, candidates: ids, shuffled: true)!; check(next != current, "shuffle avoids immediate repetition"); visited.insert(next); current = next }
        check(visited.count == ids.count, "shuffle plays the full collection without repeats")
        let prior = current
        let next = order.next(current: current, candidates: ids, shuffled: true)!
        check(order.previous(current: next, candidates: ids) == prior, "Previous returns to the actual previously played wallpaper")
        check(order.next(current: prior, candidates: ids, shuffled: true) == next, "Next retraces forward history after Previous")
        check(order.next(current: "a", candidates: ["a"], shuffled: true) == "a", "single wallpaper safely loops")
        print("All updater, five-hour schedule, media-preservation and navigation checks passed.")
    }
}
