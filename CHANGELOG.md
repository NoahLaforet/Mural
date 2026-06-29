# Changelog

## 1.2.0

- **Live Lock Screen** (replaces 1.1.0's still-image match). A real animated wallpaper on the
  macOS lock screen, by registering custom aerials in the per-user `com.apple.wallpaper`
  store (no admin needed). New **Live Lock Screen** window: pick which wallpapers are in the
  rotation, toggle rotation on/off, set the interval (5 min – 2 hr), and **Add Video** to
  transcode your own clips into the 10-bit/bt709 HEVC format aerials require (needs ffmpeg).
  Rotation runs inside Mural (menu bar → Live Lock Screen, or "Rotate Lock Screen" in
  Settings). Select **"Mural (Rotating)"** once in System Settings → Wallpaper.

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
