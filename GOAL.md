# Mural — Goal & Spec

A free, native macOS live-wallpaper app. Plays looping video and web/WebGL/shader
content as the desktop background, behind the icons, on every Space and every display.
Wallpaper Engine-like, including reusing Wallpaper Engine wallpapers you already own.

## Why

Backdrop is paid and watermarks the free tier. Wallpaper Engine is Windows-only. The
free Mac options (Plash, Wallspace, Apple Aerials) each miss something. Building our own
gets exactly the feature set we want, costs nothing, and reuses a Wallpaper Engine library
copied over from a Windows PC.

## Platform / stack

- macOS 26 (Tahoe), Apple Silicon. Native **Swift 6 + AppKit**, SwiftUI for the library/settings windows.
- Menu-bar only app (`LSUIElement`), no Dock icon.
- Built from the CLI with **XcodeGen + xcodebuild**, ad-hoc signed (no Developer ID needed for personal use).
- Not sandboxed (needs to read arbitrary folders the user picks).

## v1 scope (the "ready for use" target)

1. **Video wallpapers** — mp4/mov/m4v, seamless loop, muted by default with optional audio, fit modes (fill / fit / stretch / center).
2. **Web / shader wallpapers** — local `index.html` folder or remote URL, transparent, non-interactive, in a WKWebView (covers WebGL/shader wallpapers).
3. **Wallpaper Engine import** — point at a copied WE workshop folder; scan recursively for `project.json`, parse, show a library of the playable ones (video + web), skip `scene`/`application` types with a clear reason. Use the WE `preview` image as the thumbnail.
4. **Multi-display** — one wallpaper window per screen, survives connect/disconnect and resolution changes. **Per-display** assignment (different wallpaper on each monitor).
5. **Menu-bar control** — pick/assign wallpapers, open the library window, toggle settings, pause/resume, quit.
6. **Library window (SwiftUI)** — grid of imported/added wallpapers with thumbnails; assign to "all displays" or a specific display.
7. **Behaviors (all default ON, each toggleable):**
   - Launch at login (`SMAppService`).
   - Pause when the desktop is fully covered (occluded) — invisible battery/CPU win.
   - Pause on battery — pause video when unplugged, resume on AC.
   - Per-display wallpapers.
8. **Persistence** — library + per-display assignments + settings saved to Application Support, restored on launch.

## Explicitly out of scope for v1 (note for later)

- WE `scene` (proprietary `.pkg`) and `application` wallpapers — not playable by a third party.
- WE wallpaper "properties" UI (user-adjustable sliders the wallpaper exposes).
- Playlists / scheduled rotation.
- Audio-reactive / mic-driven wallpapers.
- Notarized public distribution (this is a personal local build first).

## Definition of done

- `./build.sh` produces `Mural.app`; `./run.sh` launches it.
- A live video wallpaper is visibly rendering behind the desktop icons (verified by screenshot).
- Switching to a web wallpaper works.
- Importing a folder of WE-style `project.json` wallpapers populates the library and filters out non-playable types.
- Multi-display + per-display assignment works (degrades cleanly with one display).
- Pause-on-battery, pause-when-covered, and launch-at-login toggles function.
- Quitting cleanly removes the wallpaper windows and restores the normal desktop.
- README documents install + how to copy WE wallpapers over from a Windows PC.
