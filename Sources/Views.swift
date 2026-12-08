import SwiftUI
import AVKit


struct WallpaperPreview: View {
    let item: Wallpaper
    private var thumbnail = State<NSImage?>(wrappedValue: nil)
    var body: some View {
        Group {
        if item.isImported {
            if let image = thumbnail.wrappedValue {
                GeometryReader { geometry in
                    Image(nsImage: image).resizable().scaledToFill().frame(width: geometry.size.width, height: geometry.size.height).clipped()
                }
            } else {
                ZStack { Color.black; Image(systemName: item.isPhoto ? "photo" : "film").font(.largeTitle).foregroundStyle(.secondary) }
            }
        } else { MotionArtwork(preset: item.id) }
        }
        .task(id: item.id) {
            guard item.isImported, let filename = item.filename else { return }
            let path = Storage.thumbnails.appendingPathComponent(item.id + ".jpg")
            if let saved = NSImage(contentsOf: path) { thumbnail.wrappedValue = saved; return }
            if item.isPhoto {
                thumbnail.wrappedValue = NSImage(contentsOf: Storage.media.appendingPathComponent(filename))
                return
            }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: Storage.media.appendingPathComponent(filename)))
            generator.appliesPreferredTrackTransform = true; generator.maximumSize = CGSize(width: 720, height: 450)
            if let frame = try? await generator.image(at: .zero) {
                let bitmap = NSBitmapImageRep(cgImage: frame.image)
                if let data = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) {
                    try? Storage.prepare(); try? data.write(to: path, options: .atomic)
                    thumbnail.wrappedValue = NSImage(data: data)
                }
            }
        }
    }
}

struct WallpaperCard: View {
    let item: Wallpaper
    let selected: Bool
    let active: Bool
    let inPlaylist: Bool
    let apply: () -> Void
    let add: () -> Void
    let remove: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
          Button(action: apply) {
            VStack(alignment: .leading, spacing: 9) {
                WallpaperPreview(item: item).frame(height: 105).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay(alignment: .topTrailing) {
                        if active { Image(systemName: "checkmark.circle.fill").foregroundStyle(accent).padding(8) }
                    }
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        Text(item.isPhoto ? "LOCAL · PHOTO" : item.isVideo ? "LOCAL · VIDEO" : "ORIGINAL · MOTION").font(.system(size: 8, weight: .medium)).tracking(1).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if selected { Circle().fill(accent).frame(width: 5, height: 5) }
                }
            }
          }.buttonStyle(.plain).accessibilityLabel("Apply \(item.name)")
          Button(action: add) { Label(inPlaylist ? "In playlist" : "Add to playlist", systemImage: inPlaylist ? "checkmark" : "plus")
                  .font(.system(size: 10, weight: .medium)).foregroundStyle(inPlaylist ? .secondary : accent)
          }.buttonStyle(.plain).disabled(inPlaylist).accessibilityLabel("Add \(item.name) to playlist")
        }.padding(8)
        .background(selected ? .white.opacity(0.045) : .clear, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(selected ? accent.opacity(0.7) : .white.opacity(0.07), lineWidth: 1) }
        .contextMenu { if item.isImported { Button("Remove from OpenWall", role: .destructive, action: remove) } }
    }
}

struct StatusMenu: View {
    let library: Library
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Text(library.status)
        Button("Open OpenWall") { openWindow(id: "library"); NSApp.activate(ignoringOtherApps: true) }
        Divider()
        Button(library.state.manualPause ? "Resume wallpapers" : "Pause wallpapers") { library.togglePause() }
        Button("Next in playlist") { library.nextInPlaylist() }.disabled(!library.hasPlaylistPlayback)
        Button("Stop all wallpapers") { library.stop() }.disabled(library.state.assignments.isEmpty)
        Divider()
        Button("Quit OpenWall") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
