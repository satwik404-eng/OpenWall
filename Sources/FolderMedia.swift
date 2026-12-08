import AppKit
import ImageIO
import UniformTypeIdentifiers

struct FolderMedia {
    let url: URL
    let stamp: String

    static let photoExtensions = ["jpg", "jpeg", "png", "bmp", "heic", "heif", "tiff", "tif", "webp"]
    static let photoTypes = photoExtensions.compactMap { UTType(filenameExtension: $0) }
    private static let values: Set<URLResourceKey> = [
        .isRegularFileKey, .isSymbolicLinkKey, .isAliasFileKey, .fileSizeKey, .contentModificationDateKey
    ]

    static var suggestedFolder: URL {
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures", isDirectory: true)
        return pictures.appendingPathComponent("OpenWall", isDirectory: true)
    }

    static func isPhoto(_ url: URL) -> Bool { photoExtensions.contains(url.pathExtension.lowercased()) }

    init?(_ url: URL) throws {
        let isMovie = UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
        guard !url.lastPathComponent.hasPrefix("."), Self.isPhoto(url) || isMovie else { return nil }
        let values = try url.resourceValues(forKeys: Self.values)
        guard values.isRegularFile == true, values.isSymbolicLink != true, values.isAliasFile != true,
              let bytes = values.fileSize, let modified = values.contentModificationDate, bytes > 0 else { return nil }
        self.url = url
        stamp = "\(bytes):\(modified.timeIntervalSince1970)"
    }

    static func folder(_ url: URL) throws -> URL {
        let canonical = url.resolvingSymlinksInPath().standardizedFileURL
        let root = Storage.root.resolvingSymlinksInPath().standardizedFileURL
        guard canonical.path != root.path, !canonical.path.hasPrefix(root.path + "/") else {
            throw error("Choose a folder outside OpenWall’s internal library.")
        }
        guard try canonical.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw error("The wallpaper folder is unavailable.")
        }
        return canonical
    }

    static func list(_ url: URL) throws -> [FolderMedia] {
        let folder = try folder(url)
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(values), options: [.skipsHiddenFiles])
            .compactMap { try? FolderMedia($0) }
            .sorted { $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending }
    }

    static func stage(_ source: URL, in directory: URL) throws -> FolderMedia {
        guard let candidate = try FolderMedia(source) else { throw error("Choose a supported photo or video.") }
        let directory = try folder(directory)
        if source.deletingLastPathComponent().resolvingSymlinksInPath().path == directory.path {
            return candidate
        }
        let base = source.deletingPathExtension().lastPathComponent
        let ext = source.pathExtension
        let temporary = directory.appendingPathComponent(".openwall-\(UUID().uuidString)")
        let files = FileManager.default
        defer { try? files.removeItem(at: temporary) }
        try files.copyItem(at: source, to: temporary)
        for number in 1...1000 {
            let name = number == 1 ? base : "\(base) (\(number))"
            let destination = directory.appendingPathComponent(name).appendingPathExtension(ext)
            do {
                try files.moveItem(at: temporary, to: destination)
                guard let media = try FolderMedia(destination) else { break }
                return media
            } catch CocoaError.fileWriteFileExists { continue }
        }
        throw error("Could not save a unique file in the wallpaper folder.")
    }

    static func photo(_ url: URL, maxSize: Int) throws -> CGImage {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSize
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            throw error("This photo could not be decoded.")
        }
        return image
    }

    static func jpeg(_ image: CGImage) throws -> Data {
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.9]) else {
            throw error("This photo could not be saved.")
        }
        return data
    }

    static func error(_ message: String) -> NSError {
        NSError(domain: "OpenWall", code: 2, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
