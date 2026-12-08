import SwiftUI

let accent = Color(red: 0.94, green: 0.72, blue: 0.45)
private let studioPanel = Color(red: 0.045, green: 0.046, blue: 0.049)

struct LibraryView: View {
    @Bindable var library: Library
    var body: some View {
        ZStack {
            Color(red: 0.10, green: 0.075, blue: 0.062)
            GeometryReader { geometry in
                Ellipse().fill(Color.orange.opacity(0.24)).blur(radius: 100)
                    .frame(width: geometry.size.width * 0.7, height: 400).offset(x: geometry.size.width * 0.45, y: -190)
                Ellipse().fill(Color(red: 0.23, green: 0.16, blue: 0.10)).blur(radius: 75)
                    .frame(width: 460, height: 360).offset(x: -180, y: geometry.size.height - 250)
            }.allowsHitTesting(false)
            VStack(spacing: 16) {
                StudioNavigation(library: library)
                if UpdateManager.shared.canDownload && !UpdateManager.shared.busy {
                    HStack {
                        Image(systemName: "arrow.down.circle").foregroundStyle(accent)
                        Text("OpenWall \(UpdateManager.shared.release?.version ?? "") is available. Download the update?").font(.system(size: 11))
                        Spacer()
                        Button("Update Available") { Task { await UpdateManager.shared.download() } }.buttonStyle(.bordered)
                    }.padding(12).background(.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
                }
                VStack(spacing: 0) {
                    StudioSearch(library: library)
                    Group {
                        if library.section == "Settings" { LibrarySettings(library: library) }
                        else if library.section == "Playlist" { PlaylistView(library: library).padding(24) }
                        else { StudioDiscovery(library: library) }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(studioPanel, in: RoundedRectangle(cornerRadius: 26))
                .overlay { RoundedRectangle(cornerRadius: 26).stroke(.white.opacity(0.08)) }
                .overlay(alignment: .bottom) {
                    StudioTransport(library: library).padding(.horizontal, 40).offset(y: 32)
                }
                .padding(.bottom, 40)
            }.padding(.horizontal, 24).padding(.top, 30).padding(.bottom, 10)
        }
        .frame(minWidth: 940, minHeight: 720)
        .preferredColorScheme(.dark).environment(\.colorScheme, .dark).foregroundStyle(.white).tint(accent)
        .task { if library.state.mediaFolder == nil { library.showFolderSetup = true } }
        .sheet(isPresented: $library.showFolderSetup) { folderSetup }
        .alert("OpenWall", isPresented: Binding(get: { library.notice != nil }, set: { if !$0 { library.notice = nil } })) {
            Button("OK") { library.notice = nil }
        } message: { Text(library.notice ?? "") }
    }

    private var folderSetup: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Choose your wallpaper folder").font(.title2.bold())
            Text("OpenWall automatically imports supported photos and videos from this folder.")
            Text(FolderMedia.suggestedFolder.path).font(.callout.monospaced()).foregroundStyle(.secondary)
                .textSelection(.enabled)
            if let issue = library.folderIssue { Text(issue).font(.callout).foregroundStyle(.secondary) }
            HStack {
                Button("Later") { library.showFolderSetup = false }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Choose Another Folder…") { library.chooseFolder() }
                Button("Use Default Folder") { library.useFolder(FolderMedia.suggestedFolder, create: true) }
                    .keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 510)
    }
}

private struct StudioNavigation: View {
    @Bindable var library: Library
    private let tabs = [("Discover", "All wallpapers"), ("Motion", "Motion collection"), ("My media", "My media"), ("Playlist", "Playlist"), ("Settings", "Settings")]
    var body: some View {
        HStack(spacing: 18) {
            HStack(spacing: 8) { Image(systemName: "mountain.2.fill").foregroundStyle(accent); Text("OpenWall").fontWeight(.semibold) }
                .font(.system(size: 16, design: .rounded)).frame(width: 135, alignment: .leading)
            Spacer(minLength: 0)
            HStack(spacing: 5) {
                ForEach(tabs, id: \.1) { label, section in
                    Button { library.section = section; library.search = "" } label: {
                        Text(label).font(.system(size: 12, weight: library.section == section ? .semibold : .regular))
                            .foregroundStyle(library.section == section ? .white : .white.opacity(0.5))
                            .padding(.horizontal, 18).padding(.vertical, 13)
                            .background(library.section == section ? .white.opacity(0.075) : .clear, in: Capsule())
                    }.buttonStyle(.plain)
                }
            }.padding(5).background(.black.opacity(0.30), in: Capsule())
                .overlay { Capsule().stroke(.white.opacity(0.15)) }
            Spacer(minLength: 0)
            Button { library.chooseMedia() } label: {
                Label(library.importing ? "Importing…" : "Import media", systemImage: "plus")
                    .font(.system(size: 11, weight: .medium)).padding(.horizontal, 14).padding(.vertical, 11)
                    .background(.white.opacity(0.06), in: Capsule()).overlay { Capsule().stroke(.white.opacity(0.12)) }
            }.buttonStyle(.plain).disabled(library.importing)
        }
    }
}

private struct StudioSearch: View {
    @Bindable var library: Library
    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search wallpapers, moods, photos and videos…", text: $library.search).textFieldStyle(.plain)
            }.font(.system(size: 11)).padding(11).frame(width: 275)
                .background(.white.opacity(0.025), in: Capsule()).overlay { Capsule().stroke(.white.opacity(0.13)) }
            Spacer()
            Circle().fill(library.paused ? .gray : accent).frame(width: 5, height: 5)
            Text(library.status).font(.system(size: 10)).foregroundStyle(.secondary)
            Text("LOCAL LIBRARY").font(.system(size: 8, weight: .semibold)).tracking(1.6).foregroundStyle(accent)
                .padding(10).background(accent.opacity(0.07), in: Capsule())
        }.padding(.horizontal, 24).padding(.vertical, 18)
    }
}

private struct StudioDiscovery: View {
    @Bindable var library: Library
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if library.section == "All wallpapers" && library.search.isEmpty {
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 14) {
                            ForEach(Array(library.wallpapers.prefix(12))) { item in
                                StudioFeature(item: item, active: library.state.assignments.values.contains(item.id)) { library.apply(item) }
                            }
                        }.padding(.horizontal, 24)
                    }.scrollIndicators(.hidden)
                    HStack(alignment: .top, spacing: 14) {
                        StudioQueue(library: library).frame(maxWidth: .infinity)
                        StudioCollections(library: library).frame(maxWidth: .infinity)
                    }.padding(.horizontal, 16)
                } else {
                    HStack {
                        Text(library.section).font(.system(size: 19, weight: .semibold))
                        Text("\(library.filtered.count) wallpapers").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                    }
                    if library.filtered.isEmpty {
                        ContentUnavailableView("Your next view starts here", systemImage: "film", description: Text("Import a photo or video, or try another search."))
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), spacing: 16)], spacing: 16) {
                            ForEach(library.filtered) { item in
                                WallpaperCard(item: item, selected: library.selection == item.id,
                                    active: library.state.assignments.values.contains(item.id),
                                    inPlaylist: library.playlistEntry(for: item.id) != nil,
                                    apply: { library.apply(item) }, add: { library.addToPlaylist(item) }, remove: { library.remove(item) })
                            }
                        }
                    }
                }
                if library.selected.isVideo {
                    HStack {
                        Text(library.selected.name).lineLimit(1)
                        Spacer()
                        Picker("Video quality", selection: Binding(get: { library.selectedQuality }, set: { library.setVideoQuality($0) })) {
                            ForEach(library.selectedQualityOptions, id: \.self) { Text(VideoQuality.title($0)).tag($0) }
                        }.frame(width: 210)
                        if library.qualityBusy.contains(library.selected.id) { ProgressView().controlSize(.small) }
                    }.font(.caption).padding(16).background(.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal, 16)
                }
            }.padding(.horizontal, library.section == "All wallpapers" && library.search.isEmpty ? 0 : 24).padding(.bottom, 58)
        }.scrollIndicators(.hidden)
    }
}

private struct StudioFeature: View {
    let item: Wallpaper
    let active: Bool
    let apply: () -> Void
    var body: some View {
        Button(action: apply) {
            ZStack(alignment: .bottomLeading) {
                WallpaperPreview(item: item)
                LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 7) {
                    Text(item.isPhoto ? "YOUR PHOTO" : item.isVideo ? "YOUR VIDEO" : "ORIGINAL MOTION").font(.system(size: 8, weight: .medium)).tracking(1.4).foregroundStyle(.white.opacity(0.65))
                    Text(item.name).font(.system(size: 17, weight: .medium, design: .rounded)).lineLimit(2)
                    if active { Label("Playing", systemImage: "waveform").font(.system(size: 9)).foregroundStyle(accent) }
                }.padding(18)
            }.frame(width: 200, height: 235).clipShape(RoundedRectangle(cornerRadius: 21))
                .overlay { RoundedRectangle(cornerRadius: 21).stroke(active ? accent.opacity(0.65) : .white.opacity(0.08)) }
        }.buttonStyle(.plain).accessibilityLabel("Apply \(item.name)")
    }
}

private struct StudioQueue: View {
    let library: Library
    private var entries: [Wallpaper] {
        let items = library.state.playlist.compactMap { entry in library.wallpapers.first { $0.id == entry.wallpaperID } }
        return Array((items.isEmpty ? library.wallpapers : items).prefix(5))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Text("Next up").font(.system(size: 18, weight: .semibold)); Spacer(); Button("View queue") { library.section = "Playlist" }.font(.system(size: 10)).foregroundStyle(.secondary).buttonStyle(.plain) }
            ForEach(entries) { item in
                HStack(spacing: 11) {
                    Button { library.apply(item) } label: {
                        HStack(spacing: 11) {
                            WallpaperPreview(item: item).frame(width: 42, height: 42).clipShape(RoundedRectangle(cornerRadius: 11))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name).font(.system(size: 11, weight: .medium)).lineLimit(1)
                                Text(item.isPhoto ? "Imported photo" : item.isVideo ? "Imported video" : "Motion collection").font(.system(size: 9)).foregroundStyle(.secondary)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain)
                    Text(library.playlistEntry(for: item.id)?.duration.title ?? "On demand").font(.system(size: 9)).foregroundStyle(.secondary)
                    Button { library.addToPlaylist(item) } label: { Image(systemName: library.playlistEntry(for: item.id) == nil ? "plus" : "checkmark").frame(width: 24, height: 24) }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("Add \(item.name) to playlist")
                        .disabled(library.playlistEntry(for: item.id) != nil)
                }
            }
        }.padding(20).background(.white.opacity(0.022), in: RoundedRectangle(cornerRadius: 19))
    }
}

private struct StudioCollections: View {
    let library: Library
    private let links = [("Motion collection", "89 original worlds", "sparkles"), ("My media", "Your photos and videos", "photo.on.rectangle"), ("Playlist", "Your personal rotation", "list.bullet"), ("Settings", "Make it yours", "slider.horizontal.3")]
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Your collections").font(.system(size: 18, weight: .semibold))
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 22) {
                ForEach(links, id: \.0) { title, subtitle, icon in
                    Button { library.section = title; library.search = "" } label: {
                        HStack(spacing: 10) {
                            Image(systemName: icon).font(.system(size: 20)).foregroundStyle(accent)
                                .frame(width: 44, height: 48).background(LinearGradient(colors: [accent.opacity(0.20), .purple.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 5) {
                                Text(title).font(.system(size: 11, weight: .medium))
                                Text(subtitle).font(.system(size: 9)).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }.buttonStyle(.plain)
                }
            }
            Divider().overlay(.white.opacity(0.03))
            HStack { Image(systemName: "internaldrive").foregroundStyle(accent); Text("Your media stays on your device.").font(.system(size: 10)).foregroundStyle(.secondary) }
            Button { Task { await UpdateManager.shared.download() } } label: {
                HStack { Text("OpenWall \(UpdateManager.currentVersion)"); Spacer(); Text(UpdateManager.shared.buttonTitle); Image(systemName: "arrow.down.circle") }
                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.65))
            }.buttonStyle(.plain).disabled(!UpdateManager.shared.canDownload || UpdateManager.shared.busy)
        }.padding(20).background(.white.opacity(0.022), in: RoundedRectangle(cornerRadius: 19))
    }
}

private struct StudioTransport: View {
    @Bindable var library: Library
    var body: some View {
        HStack(spacing: 17) {
            Button { library.previousWallpaper() } label: { Image(systemName: "backward.end.fill") }.help("Previous wallpaper").accessibilityLabel("Previous wallpaper")
            Button { if library.state.assignments.isEmpty { library.apply(library.selected) } else { library.togglePause() } } label: {
                Image(systemName: library.state.manualPause || library.state.assignments.isEmpty ? "play.fill" : "pause.fill").font(.system(size: 16))
            }.help(library.state.manualPause ? "Resume wallpapers" : "Pause wallpapers").accessibilityLabel("Play or pause wallpapers")
            Button { library.nextInPlaylist() } label: { Image(systemName: "forward.end.fill") }.help("Next wallpaper").accessibilityLabel("Next wallpaper")
            Spacer(minLength: 8)
            WallpaperPreview(item: library.selected).frame(width: 44, height: 44).clipShape(Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(library.selected.name).font(.system(size: 11, weight: .medium)).lineLimit(1)
                Text(library.selected.isImported ? "Your library" : "Original motion").font(.system(size: 9)).foregroundStyle(.secondary)
            }.frame(width: 135, alignment: .leading)
            Spacer(minLength: 8)
            Button { library.setShuffle(!library.state.shuffleEnabled) } label: {
                Image(systemName: "shuffle").foregroundStyle(library.state.shuffleEnabled ? accent : .white.opacity(0.5))
            }.help(library.state.shuffleEnabled ? "Shuffle on" : "Shuffle off").accessibilityLabel("Shuffle wallpapers").accessibilityValue(library.state.shuffleEnabled ? "On" : "Off")
            Menu {
                Picker("Apply to display", selection: $library.target) {
                    Text("All displays").tag("all")
                    ForEach(library.displays) { Text($0.name).tag($0.id) }
                }
            } label: { Image(systemName: "display").frame(width: 22) }.menuStyle(.borderlessButton).fixedSize().help("Choose displays")
            Text("v\(UpdateManager.currentVersion)").font(.system(size: 9)).foregroundStyle(.secondary)
            Button { Task { await UpdateManager.shared.download() } } label: {
                Text(UpdateManager.shared.buttonTitle).font(.system(size: 10)).foregroundStyle(UpdateManager.shared.canDownload ? accent : .gray)
            }.disabled(!UpdateManager.shared.canDownload || UpdateManager.shared.busy).help("Download the available update")
            if UpdateManager.shared.readyToInstall {
                Button("Restart") { Task { await UpdateManager.shared.install() } }.font(.system(size: 10)).help("Restart and install the downloaded update")
            }
            Button { library.stop() } label: { Image(systemName: "stop.fill").font(.system(size: 10)) }.help("Stop wallpapers")
        }.buttonStyle(.plain).font(.system(size: 12)).padding(.horizontal, 24).padding(.vertical, 13)
            .background(Color(red: 0.06, green: 0.055, blue: 0.05).opacity(0.98), in: Capsule())
            .overlay { Capsule().stroke(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom)) }
            .shadow(color: .black.opacity(0.5), radius: 15, y: 8)
    }
}
