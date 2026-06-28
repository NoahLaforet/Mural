# Changelog

## 1.1.0

- Match Lock Screen to Wallpaper: a new Settings toggle that mirrors the active wallpaper
  onto the lock screen. macOS draws the lock screen in a secure context that can't host a
  live layer, so it's set as a still — a frame grabbed from the video (or a snapshot of a
  web/shader wallpaper) becomes the desktop picture, which the lock screen blurs and shows.
  Your real desktop pictures are saved and restored when you turn the toggle back off.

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
