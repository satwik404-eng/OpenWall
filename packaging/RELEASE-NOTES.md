A major update for OpenWall on Mac and Windows.

- A new dark studio: floating navigation, cinematic wallpaper cards, Next up, collections, search, and a compact floating player.
- Previous/next change wallpapers. Shuffle plays a random, non-repeating cycle; Previous returns to playback history.
- The installed version is shown in the player and Settings.
- Automatic update checks on launch, every five hours, and once after reconnecting. Offline checks stay silent.
- **Update Available** downloads the compatible installer. The button becomes grey when downloaded; **Restart and install** applies it.
- An immediate check after download restarts the five-hour cycle.
- Downloads are verified against release SHA-256 and size before installation. The Mac package identity/version is checked; installation rolls back if the new app does not acknowledge launch.
- Managed app files are replaced, old app bundles and staged downloads are removed, and disposable runtime/preview/transcode caches are regenerated. Imported videos, original source files, playlists, and settings keep their existing paths.
- Normal per-user Windows Setup.exe installers for x64 and ARM64 replace portable ZIPs. Users upgrading from 1.4 install 2.0 once manually; future updates run inside the app. The old manually extracted 1.4 folder is not guessed at or broadly deleted.
- GitHub Releases now serves as a latest-only release index. Old stable release records/assets are pruned only after all new platform downloads and the public manifest pass verification. Source history/tags remain.

Mac: Apple Silicon, macOS 14+. Drag OpenWall into Applications for the first installation. Windows: Windows 10 2004+ or Windows 11 with Microsoft WebView2 Runtime. Installers are not backed by a paid Apple notarization/Windows code-signing identity; OS installation prompts may appear.

See VALIDATION.md for the exact verification boundary. Native desktop playback, actual reconnect behavior and end-user upgrade/relaunch behavior depend on the target OS; unit tests and cross-compilation are not a physical Windows session.
