# Mural

A free, native macOS live-wallpaper app. Play looping video and web / WebGL / shader
content as your desktop background, behind the icons, on every Space and every display.
Wallpaper Engine-like, and it can reuse the Wallpaper Engine wallpapers you already own.

![Mural rendering an animated web wallpaper](docs/media/demo.png)

## Features

- **Video wallpapers** — `.mp4` / `.mov` / `.m4v`, seamless looping, fit modes (fill / fit / stretch / center), muted by default with optional audio.
- **Web / shader wallpapers** — a local `index.html` folder or a remote URL, in a transparent, click-through WebView. Covers WebGL and shader wallpapers.
- **Wallpaper Engine import** — point it at a copied WE workshop folder; it scans for `project.json`, keeps the playable `video` and `web` wallpapers, and skips `scene` / `application` (which only run inside Wallpaper Engine).
- **Find more** — a "Get More Wallpapers" menu opens curated free live-wallpaper sites; download an `.mp4` and add it.
- **Multi-display** — one wallpaper per screen, survives connect / disconnect and resolution changes. Assign a **different wallpaper per monitor**.
- **Battery-aware** — pauses on battery, on low battery / Low Power Mode, and when the desktop is fully covered, so it costs nothing when you can't see it.
- **One window, two surfaces** — a single **Mural** window with **Desktop** and **Lock Screen** tabs over one collection. Add a wallpaper once; it's available on both.
- **Live lock screen + rotation** — a real *animated* wallpaper on the macOS lock screen (registered in the per-user wallpaper store, no admin), and a single timer that rotates your chosen set across **both** the desktop and the lock screen. Pick favorites, set the interval (5 min – 2 hr) and scope (Both / Desktop / Lock screen); videos are transcoded for the lock screen automatically.
- **Menu-bar app** — no Dock clutter. Launches at login.

## Requirements

- macOS 14 or later (built and tested on macOS 26, Apple Silicon).
- [Xcode](https://developer.apple.com/xcode/) and [XcodeGen](https://github.com/yonyz/XcodeGen) (`brew install xcodegen`) to build.
- [ffmpeg](https://ffmpeg.org) (`brew install ffmpeg`) only if you want to generate the bundled sample wallpaper.

## Build & install

```bash
git clone https://github.com/NoahLaforet/Mural.git
cd Mural
./run.sh            # builds, installs to ~/Applications/Mural.app, and launches
```

`run.sh` ad-hoc signs the app (no Apple Developer ID needed) and installs it to a stable
location so "Launch at Login" keeps working. Look for the Mural icon in your menu bar.

To just build without installing: `./build.sh` (output in `build/Mural.app`).

> Because the app is ad-hoc signed (not notarized), macOS treats it as a local build. Built
> on your own machine it launches with no Gatekeeper prompts. If you copy it to another Mac,
> clear the quarantine flag: `xattr -dr com.apple.quarantine /Applications/Mural.app`.

## Using it

Click the menu-bar icon:

- **Add Video File…** — pick any `.mp4` / `.mov`.
- **Add Web URL…** — a web page, a shader page, or a local `index.html` path.
- **Import Wallpaper Engine Folder…** — see below.
- **Open Mural…** — one window with **Desktop** and **Lock Screen** tabs over your whole
  collection. On Desktop, click a wallpaper to set it (choose which monitor when per-display
  is on). On Lock Screen, tap to add it to the rotation. The shared bar toggles rotation and
  sets the interval and scope (Both / Desktop / Lock screen). For the lock screen, select
  **"Mural (Rotating)"** once in System Settings → Wallpaper.
- **Get More Wallpapers** — opens curated free live-wallpaper sites in your browser.
- **Settings** — Launch at Login, Pause on Battery, Pause on Low Battery, Pause When
  Covered, Per-Display Wallpapers, Mute Audio, and Rotate Wallpapers. All toggleable.

## Bringing over Wallpaper Engine wallpapers

Wallpaper Engine is Windows-only, but its **video** and **web** wallpapers are just `.mp4`
files and HTML folders, so Mural can play them directly.

1. On the Windows PC, the wallpapers live under
   `Steam/steamapps/workshop/content/431960/<id>/` — each folder has a `project.json`, the
   media file, and a `preview` image.
2. Copy the folders you want over to the Mac (external drive, network share, cloud, etc.).
3. In Mural: **Import Wallpaper Engine Folder…** and pick the copied folder. Mural scans it
   recursively, imports the `video` and `web` wallpapers, and tells you what it skipped.

`scene` (proprietary packed format) and `application` (Windows binary) wallpapers can't run
outside Wallpaper Engine, so they're skipped. `.webm` / VP9 videos aren't decodable by macOS —
re-encode them to `.mp4` (H.264/HEVC) first.

## How it works

One borderless `NSWindow` per display, pinned at the desktop-picture window level (above the
system wallpaper, below the icons) on the user's Spaces. Video renders through
`AVQueuePlayer` + `AVPlayerLooper` in an `AVPlayerLayer`; web renders in a transparent,
non-interactive `WKWebView`. A playback governor watches power state and per-display
coverage (via `CGWindowList`) and pauses rendering when it isn't visible. See
[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for the full design.

## Limitations

- Wallpaper Engine `scene` and `application` wallpapers are not supported (proprietary).
- Audio-reactive web wallpapers load but don't react (no system-audio tap yet).
- WE wallpaper "properties" (the in-app sliders some wallpapers expose) aren't surfaced.
- The live lock screen registers aerials in macOS's per-user wallpaper store, so videos are transcoded to 10-bit HEVC (bt709-tagged) — the format the aerial engine needs, or it shows a frozen still. Adding your own videos requires ffmpeg (`brew install ffmpeg`). macOS desktop aerials animate on wake then settle to a still (a system power-saving behavior), so continuous *desktop* motion is served by Mural's own window instead.
- Rotation drives every display with the same item (independent per-display rotation is planned). Transcoded lock-screen clips are cached on disk and reclaimed when a wallpaper is removed.
- No notarized distribution; build it yourself.

## License

MIT. See [LICENSE](LICENSE).
