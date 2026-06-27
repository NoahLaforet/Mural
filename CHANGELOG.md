# Changelog

## 1.0.0

First release.

- Video wallpapers (`.mp4` / `.mov` / `.m4v`) with seamless looping and fit modes.
- Web / WebGL / shader wallpapers from a local `index.html` folder or a remote URL.
- Wallpaper Engine import: recursive `project.json` scan, keeps `video` + `web`, skips `scene` / `application`.
- Multi-display with per-display assignment; survives display reconfiguration.
- Battery-aware playback: pauses on battery, on low battery / Low Power Mode, and when the desktop is covered.
- "Get More Wallpapers" menu linking curated free live-wallpaper sites.
- Menu-bar app with a SwiftUI library window; launch at login.
- Library, assignments, and settings persist across launches.
