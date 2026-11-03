# OpenWall 2.0.0

- [x] Locate the repository and confirm existing media paths and release format.
- [x] Match the supplied dark music-player reference on Mac and Windows: floating tabs, search, large wallpaper cards, queue/collections panels, and a bottom transport bar.
- [x] Implement previous/next wallpaper and persistent shuffle with a non-repeating shuffled cycle.
- [x] Show the installed version and add check/download/install/restart controls.
- [x] Validate update version, platform, trusted release URL, SHA-256, size, and package identity before installation.
- [x] Replace application files in place; clean staging/old application caches only. Never move, delete, or relocate imported media, source videos, library state, or playlists.
- [x] Package Mac DMG and normal per-user Windows EXE installers; automate verified publication before pruning obsolete release assets/records.
- [x] Test UI, playback navigation/shuffle, updater validation, failure behavior, and media preservation; build both platforms.
- [x] Publish source and the 2.0.0 release to GitHub and verify public downloads.

The durable local library remains `~/Library/Application Support/org.openwall.desktop/` on Mac and `%LOCALAPPDATA%\\OpenWall\\` on Windows. Installation directories and disposable updater/browser/thumbnail/transcode caches are distinct from `Media` and `library.json`. Never delete arbitrary Downloads files, entire user-data roots, or external original videos. Release cleanup runs only after all new platform artifacts and their checksums are published and validated.

## Update-cycle requirements

- Check automatically on launch, every five hours, and once after reconnecting.
- Offline checks must not show an error or modal dialog.
- Show **Update Available** only when a newer compatible release exists; clicking it downloads immediately.
- Disable/grey the update control after download; a separate **Restart and install** control applies the verified package.
- Check again immediately after the download completes, then start the next five-hour cycle.
- Display a non-blocking download prompt when a check discovers an update.

## Verified release

OpenWall 2.0.0 was published with a Mac ARM64 DMG and Windows x64/ARM64 setup EXEs. The release workflow passed Mac integration, updater/preservation and UI checks, both Windows builds, and Windows installer replacement checks. Public downloads and the latest update manifest were verified before older release assets and records were removed.

The published DMG was downloaded and installed on the development Mac. The native interface showed version 2.0.0 and Up to date. All 49 existing media files retained their exact paths and SHA-256 hashes; all 48 video records and 49 playlist entries were preserved. The verified 1.4 app and screen saver backups were removed after successful launch. Personal file names and hashes remain in ignored local verification records.
