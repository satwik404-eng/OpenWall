# 2.0.0 — Studio UI & In-app Updater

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

---

# Changelog

## 2.0.1 — Photo wallpapers and a dedicated media folder

- Use local photos as still wallpapers on macOS and Windows, with thumbnails,
  per-display assignment, playlists and bundled screen-saver rendering.
- Choose `Pictures/OpenWall` or a folder of your own on first launch after updating.
  OpenWall checks it automatically for new photos and videos.
- Change the folder or request an immediate scan in Settings. Existing imports,
  playlists and assignments carry over. The original files stay in place.

## 1.4.0 — Frame rate and video quality

- Choose 60 or 120 fps for the Motion collection; retain 24 fps as a lower-power option. Screen savers read the same preference.
- Choose a video’s playback resolution from its preview: 4K sources offer 1080p, 1440p and 4K; 1440p offers 1080p and 1440p. Lower-resolution videos retain their original maximum resolution.
- Prepare real lower-resolution playback copies on demand, without modifying source videos or creating artificial video frames.
- Encode one quality copy at a time, limit each to 512 MiB and completed copies to 2 GiB, preserve active files, remove copies with their imports, and clean unfinished work after restart.
- Preserve motion timing when changing frame rate; actual refresh follows display/system capabilities.

## 1.3.1 — Clearer motion and known bug fixes

- Make all motion styles easier to see at 1×, with broader Dune crest movement and individually tuned drift, rotation and breathing.
- Move Bloom’s radial glow with its shapes rather than leaving the gradient fixed.
- Preserve smooth loop positions and velocities at the existing 24 fps.
- Give Constellation visible star-field drift, gentle rotation and individual star twinkling in all eight palettes.
- Keep constellation lines attached to their stars through a shared motion transform.
- Keep Mac live wallpaper windows above the system background while still below desktop icons and other apps.
- Apply the same animation to desktop playback, native motion exports and screen savers on both platforms.

## 1.3.0 — Known bug fixes and expanded motion collection

- Add 80 motion wallpapers: ten distinct styles with eight palettes each; retain the original nine (89 total).
- Share original wave geometry, colours, vector scenes and motion parameters across macOS and Windows.
- Use matching artwork in library previews, desktop playback and screen savers.
- Remove Windows Preview labeling; publish standard Windows x64 and ARM64 downloads.
- Generate and retain real JPEG thumbnails for new and existing Windows video imports, with bounded sequential decoding and cache cleanup.
- Fix Windows fullscreen pause falsely triggered by desktop/own/normal maximized windows; compare the visible client area instead of outer resize borders.
- Preserve the installed OpenWall screen saver when syncing native wallpaper; render saver motion with native Core Graphics.
- Leave the current Mac wallpaper as a still frame on Quit, with two bounded snapshot files per display.
- Add a clearly named Windows launcher and first-run/update instructions to the ZIP.

## 1.2.1

- Experimental native live lock-screen sync on macOS 26+, using your current wallpaper and per-user aerial cache.
- Matching high-resolution thumbnails for preparation, battery pause, older macOS, and processing failures.
- Pause desktop playback while the session is locked.
- Back up the original native wallpaper configuration and provide a restore action.
- Reuse up to three prepared videos across launches and remove replaced OpenWall native-cache entries.
- Include third-party attribution for the native wallpaper schema.

Native locked-session playback still needs visual verification. Windows remains the unchanged 1.2.0 preview.

## 1.2.0

- Click any wallpaper card to apply immediately, with no separate Set wallpaper step.
- Ordered playlists with per-wallpaper timers: 1 day, 6 hours, 3 hours, 1 hour, 30 minutes, 5 minutes, Forever.
- Pause-aware countdowns, reordering, next, stop, saved progress, and old Mac shuffle migration.
- Six new original motion palettes, expanding the collection to nine wallpapers.
- Bundled Mac screen saver that reads the current wallpaper from the local library.
- Native Windows preview for x64 and ARM64, with local WebView2 rendering, Explorer wallpaper hosting, playlists, tray controls, and power/full-screen/session-lock pause.
- Windows screen-saver modes and a still lock-screen image action.

Windows downloads and screen-saver support have separate verification limits; see VALIDATION.md.

## 1.1.0

First public release.

- Silent, looping local video wallpapers using AVFoundation.
- Three original animated presets: Northern lights, Afterglow, and Deep current.
- Per-display wallpaper selection and saved local libraries.
- Automatic pause for active full-screen/display-covering apps, enabled by default.
- Battery pause, display-sleep pause, manual pause/resume, and timed shuffle.
- Playback speed settings, menu bar controls, and optional login startup.
- No account, subscription, analytics, or network requests.

Prebuilt download: Apple Silicon, macOS 14+. The app is ad-hoc signed and is not
Apple-notarized. Intel builds, multiple physical displays, long-running battery
impact, and other limitations are documented in `VALIDATION.md`.

## 1.0.0

Initial local prototype, superseded by 1.1.0 before public release.
