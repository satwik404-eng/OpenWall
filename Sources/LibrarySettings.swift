import SwiftUI

struct LibrarySettings: View {
    @Bindable var library: Library
    var body: some View {
        Form {
            Section("App updates") { UpdatePanel(updater: UpdateManager.shared) }
            Section("Wallpaper folder") {
                if let folder = library.state.mediaFolder {
                    Text(folder).textSelection(.enabled)
                    HStack {
                        Button("Change Folder…") { library.chooseFolder() }.disabled(library.importing)
                        Button("Check for New Media") { library.refreshFolder(retry: true) }.disabled(library.importing)
                    }
                    if let issue = library.folderIssue { Text(issue).font(.caption).foregroundStyle(.secondary) }
                } else {
                    Button("Set Up Wallpaper Folder…") { library.showFolderSetup = true }
                }
                Text("OpenWall scans the top level of this folder and keeps local copies of imported photos and videos.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Playback") {
                Toggle("Pause in full screen", isOn: $library.state.pauseInFullScreen)
                    .onChange(of: library.state.pauseInFullScreen) { library.settingsChanged() }
                Toggle("Pause on battery power", isOn: $library.state.pauseOnBattery)
                    .onChange(of: library.state.pauseOnBattery) { library.settingsChanged() }
                Picker("Motion frame rate", selection: $library.state.motionFPS) {
                    Text("24 fps · Lower power").tag(24)
                    Text("60 fps").tag(60)
                    Text("120 fps").tag(120)
                }.onChange(of: library.state.motionFPS) { library.settingsChanged() }
                Text("120 fps needs a high-refresh display. Actual frame rate depends on the display and system power settings. Higher rates use more power.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Choose video quality on a video's preview. Available resolutions follow its source. Lower-quality playback copies use a cache limited to 2 GB; originals are preserved.")
                    .font(.caption).foregroundStyle(.secondary)
                Picker("Video speed", selection: $library.state.speed) {
                    Text("0.5×").tag(0.5); Text("1×").tag(1.0); Text("1.5×").tag(1.5); Text("2×").tag(2.0)
                }.onChange(of: library.state.speed) { library.settingsChanged() }
                Button("Edit wallpaper playlist") { library.section = "Playlist" }
                Text("Full-screen or display-covering apps pause all wallpapers. Playback resumes when you return, unless another pause setting is active. Videos are muted; display sleep also pauses playback.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Quitting OpenWall leaves a still frame of the current wallpaper on each display. Reopen OpenWall to resume live playback.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Lock screen & screen saver") {
                Toggle("Use live wallpaper on the lock screen", isOn: $library.state.liveLockScreen)
                    .onChange(of: library.state.liveLockScreen) { library.settingsChanged() }
                if library.lockScreen.busy { ProgressView().controlSize(.small) }
                Text(library.lockScreen.status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                Button("Restore previous system wallpaper") { library.restoreSystemWallpaper() }
                Text("On macOS 26+, OpenWall adds your main display’s wallpaper to the native aerial cache for all displays. A thumbnail from that same wallpaper is used while processing, on battery, or if live integration fails. This experimental integration uses private macOS data; the original configuration is backed up in your local library.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Install OpenWall screen saver…") { library.installScreenSaver() }
                Button("Open Screen Saver settings") { library.openScreenSaverSettings() }
                Text("Choose OpenWall in macOS Screen Saver settings once. It reads the current wallpaper from your local OpenWall library, including imported photos and videos. Set Require password to Immediately in Lock Screen settings for a protected screen saver. The sign-in prompt and the screen saver are separate OS views.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Your Mac") {
                Toggle("Open at login", isOn: Binding(get: { library.loginEnabled }, set: { library.setLogin($0) }))
                Text("Move OpenWall to Applications before enabling login startup. macOS may ask you to approve it in Login Items.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Local by design") {
                Text("No account, analytics, subscription, or cloud library. Update checks contact GitHub only when you ask. Imported media is copied into OpenWall’s library; your original files stay where they are.")
                Button("Show local library in Finder") { NSWorkspace.shared.open(Storage.root) }
                Text("OpenWall 2.0.0 · MIT License\nIndependent software. Not affiliated with Wallper.").font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
}
