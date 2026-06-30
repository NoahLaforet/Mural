# Changelog

## 1.3.0

- **Unified window.** The Library and Live Lock Screen are now one **Mural** window with a
  Desktop / Lock Screen segmented control over a single wallpaper collection — add a wallpaper
  once and it's available on both. (Replaces the two separate windows + menu items.)
- **One rotation across both surfaces.** A single Rotate switch, interval (5 min – 2 hr), and
  scope (Both / Desktop only / Lock screen only) cycle your chosen set on the desktop **and**
  the lock screen from one timer. Toggle "in rotation" to pick favorites; local videos are
  transcoded for the lock screen automatically (ffmpeg).
- Desktop rotation uses Mural's own window (continuous motion, no aerial "settle to a still");
  the lock screen uses the system aerial. Menu collapses to **Open Mural…** and **Rotate Wallpapers**.
- Existing lock-screen wallpapers from 1.2.0 are migrated into the unified library.
- Fixes from review: curation toggles no longer jump the visible wallpaper or reset the timer;
  no duplicate transcodes; per-display rotation no longer silently no-ops; the lock-screen swap
  and thumbnail decoding moved off the main thread.

_Known limitations:_ rotation drives all displays with the same item (independent per-display
rotation is planned); transcoded clips are cached on disk and reclaimed when a wallpaper is removed.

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
