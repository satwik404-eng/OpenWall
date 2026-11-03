import SwiftUI
import AppKit

@main struct StudioSnapshot {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let library = Library(fullScreenProbe: { false })
        library.state.assignments = ["preview": "aurora"]
        let view = LibraryView(library: library).frame(width: 1180, height: 850)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 1180, height: 850), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: 1180, height: 850)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw NSError(domain: "Snapshot", code: 1) }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw NSError(domain: "Snapshot", code: 2) }
        try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        print("Rendered the actual native SwiftUI library view.")
    }
}
