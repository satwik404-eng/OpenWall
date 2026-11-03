import Foundation
import CryptoKit

struct ReleaseAsset: Codable, Equatable, Sendable {
    let name: String
    let platform: String
    let arch: String
    let url: String
    let sha256: String
    let size: Int64
}
struct ReleaseManifest: Codable, Sendable {
    let version: String
    let notes: String?
    let assets: [ReleaseAsset]
}
enum UpdatePolicy {
    static let manifestURL = URL(string: "https://github.com/satwik404-eng/OpenWall/releases/latest/download/update-manifest.json")!
    static func parts(_ version: String) -> [Int]? {
        let pieces = version.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count == 3, pieces.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        let result = pieces.compactMap { Int($0) }
        return result.count == 3 ? result : nil
    }
    static func isNewer(_ candidate: String, than installed: String) -> Bool {
        guard let a = parts(candidate), let b = parts(installed) else { return false }
        return b.lexicographicallyPrecedes(a)
    }
    static func validate(_ manifest: ReleaseManifest, platform: String, arch: String) throws -> ReleaseAsset {
        guard parts(manifest.version) != nil else { throw UpdateFailure("The release version is invalid.") }
        let matches = manifest.assets.filter { $0.platform == platform && $0.arch == arch }
        guard matches.count == 1, let asset = matches.first else { throw UpdateFailure("This release has no compatible installer for this computer.") }
        let name = platform == "macos" ? "OpenWall-macOS-\(arch).dmg" : "OpenWall-Windows-\(arch)-Setup.exe"
        let expected = "https://github.com/satwik404-eng/OpenWall/releases/download/v\(manifest.version)/\(name)"
        guard asset.name == name, asset.url == expected,
              asset.size > 1024, asset.size <= 2_147_483_648,
              asset.sha256.count == 64, asset.sha256.allSatisfy({ $0.isHexDigit }) else {
            throw UpdateFailure("The release installer information could not be verified.")
        }
        return asset
    }
    static func verify(_ file: URL, asset: ReleaseAsset) throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        var size: Int64 = 0
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty { hash.update(data: chunk); size += Int64(chunk.count) }
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard size == asset.size, digest.caseInsensitiveCompare(asset.sha256) == .orderedSame else {
            throw UpdateFailure("The download is incomplete or its checksum does not match. Your current app is unchanged.")
        }
    }
    // Only disposable, named caches are ever removed. Media/library.json never enter this list.
    static let disposableCaches = ["Browser", "ScreenSaverBrowser", "VideoQuality", "Thumbnails"]
    static func clearCaches(in root: URL) throws {
        for name in disposableCaches {
            let path = root.appendingPathComponent(name, isDirectory: true)
            if FileManager.default.fileExists(atPath: path.path) { try FileManager.default.removeItem(at: path) }
        }
    }
}
struct UpdateFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct UpdateCadence {
    static let interval: TimeInterval = 5 * 60 * 60
    private(set) var online = false
    private(set) var nextCheckAt: TimeInterval?
    mutating func connectivityChanged(_ available: Bool) -> Bool {
        let reconnected = available && !online
        online = available
        if !available { nextCheckAt = nil }
        return reconnected
    }
    mutating func completed(at now: TimeInterval) { nextCheckAt = online ? now + Self.interval : nil }
    func due(at now: TimeInterval) -> Bool { online && nextCheckAt.map { now >= $0 } == true }
}
