import AppKit

enum FolderMediaTests {
    @MainActor static func run() async throws {
        guard ProcessInfo.processInfo.environment["OPENWALL_DATA_DIR"] != nil,
              Storage.root.lastPathComponent.hasPrefix("openwall-test.") else {
            throw FolderMedia.error("Run the folder tests through test.command to isolate the library.")
        }
        let files = FileManager.default
        let base = Storage.root.deletingLastPathComponent().appendingPathComponent("openwall-folder-test-" + UUID().uuidString)
        defer {
            try? files.removeItem(at: base)
            try? files.removeItem(at: Storage.root)
        }
        let inbox = base.appendingPathComponent("Custom Wallpapers")
        let second = base.appendingPathComponent("Second Wallpapers")
        let nested = inbox.appendingPathComponent("Nested")
        try files.createDirectory(at: nested, withIntermediateDirectories: true)
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 80, pixelsHigh: 50,
            bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        memset(image.bitmapData!, 92, image.bytesPerRow * image.pixelsHigh)
        let bytes = image.representation(using: .png, properties: [:])!
        let original = inbox.appendingPathComponent("Mountain.PNG")
        try bytes.write(to: original)
        try bytes.write(to: nested.appendingPathComponent("Nested.png"))
        try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -10)], ofItemAtPath: original.path)
        try files.createSymbolicLink(at: inbox.appendingPathComponent("Linked.png"), withDestinationURL: original)
        try Data("unrelated".utf8).write(to: inbox.appendingPathComponent("readme.txt"))
        try Data("bad image".utf8).write(to: inbox.appendingPathComponent("Corrupt.png"))

        let legacy = try JSONDecoder().decode(LibraryState.self, from: Data(
            #"{"videos":[{"id":"old","name":"Old video","filename":"legacy.mov"}],"assignments":{"display":"old"}}"#.utf8))
        precondition(legacy.mediaFolder == nil && legacy.videos.first?.isVideo == true && legacy.assignments["display"] == "old")
        try Storage.save(legacy)

        let library = Library()
        library.useFolder(inbox)
        try await wait(library)
        precondition(library.state.videos.count == 2)
        precondition(library.state.assignments["display"] == "old")
        let item = library.state.videos.last!
        precondition(item.isPhoto && !item.isVideo && item.pixelWidth == 80 && item.pixelHeight == 50)
        let thumbnail = Storage.thumbnails.appendingPathComponent(item.id + ".jpg")
        precondition(NSImage(contentsOf: thumbnail) != nil)
        let poster = try await LockScreenRenderer.poster(for: item)
        precondition(NSImage(contentsOf: poster)?.size == NSSize(width: 80, height: 50))
        let persisted = try Storage.load()
        precondition(persisted.mediaFolder == inbox.resolvingSymlinksInPath().path && persisted.videos.last == item)
        library.addToPlaylist(item)
        precondition(library.playlistEntry(for: item.id) != nil)

        if let screen = NSScreen.screens.first {
            let engine = WallpaperEngine()
            engine.apply(item, to: screen, paused: false, speed: 1)
            precondition(engine.count == 1 && engine.activePlayer == nil)
            let frames = await engine.captureStillFrames(in: base.appendingPathComponent("Stills"), currentImage: { _ in nil })
            precondition(frames[screen.wallpaperID].flatMap(NSImage.init(contentsOf:))?.size == NSSize(width: 80, height: 50))
            engine.closeAll()
        }

        library.refreshFolder()
        try await wait(library)
        precondition(library.state.videos.count == 2)
        library.remove(item)
        library.refreshFolder()
        try await wait(library)
        precondition(library.state.videos.count == 1 && files.fileExists(atPath: original.path))
        let unchanged = try Data(contentsOf: original)
        precondition(unchanged == bytes)

        library.useFolder(second, create: true)
        try await wait(library)
        library.refreshFolder(selected: [original])
        try await wait(library)
        precondition(library.state.videos.count == 2 && library.state.mediaFolder == second.resolvingSymlinksInPath().path)
        let staged = try Data(contentsOf: second.appendingPathComponent("Mountain.PNG"))
        precondition(staged == bytes)

        try files.moveItem(at: second, to: base.appendingPathComponent("Disconnected"))
        library.refreshFolder()
        try await wait(library)
        precondition(library.folderIssue != nil && library.state.videos.last?.isPhoto == true)
        print("PASS: library migration, folder choice and change, automatic photo import, preview, still capture, deduplication, playlist, original preservation and missing-folder recovery")
    }

    @MainActor private static func wait(_ library: Library) async throws {
        for _ in 0..<100 where library.importing { try await Task.sleep(for: .milliseconds(20)) }
        precondition(!library.importing, "Wallpaper folder import timed out")
    }
}
