# Mural — Architecture & Decisions

Native macOS live-wallpaper app (deployment target macOS 14+, built with Xcode 26). Swift 5 language mode, AppKit, arm64.
Non-sandboxed, ad-hoc-signed, menu-bar only (LSUIElement). One independent
content stack per display. This document is the build spec; follow it exactly.

Top-level model: a menu-bar app owns one borderless `NSWindow` per `NSScreen`,
each pinned at the desktop-picture window level, each hosting either a video
player or a web view. A single `PlaybackGovernor` decides per-display whether
each window's content should play, driven by power source and desktop
visibility.

---

## CONFLICT to resolve first: collection behavior / `canJoinAllSpaces`

The findings disagree with themselves. Subsystem 1 (window placement) says use
`[.stationary, .ignoresCycle, .fullScreenNone]` and explicitly **omit**
`.canJoinAllSpaces`. Subsystem 4 (governor) repeatedly describes the window as
using `[.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]`.

**Decision: do NOT use `.canJoinAllSpaces`.** Ship
`[.stationary, .ignoresCycle, .fullScreenNone]`. Rationale: we create one window
per display keyed on `CGDirectDisplayID`; a per-screen desktop-level window with
`.stationary` already redraws on every Space without joining all Spaces, and
`.canJoinAllSpaces` can re-order the window relative to fullscreen Spaces and
cause flicker (subsystem 1, high confidence). The subsystem-4 mentions of
`.canJoinAllSpaces` are descriptive boilerplate, not a requirement, and its
visibility logic does not depend on that flag. **This is a verify-by-running
item** (see Risks): confirm the wallpaper survives Space switches without it.

No other cross-subsystem conflicts. The "AVPlayerLayer fails in a remote
CAContext" caveat (subsystem 2) is explicitly scoped to the sandboxed
WallpaperExtension model, which we are not using; in our own NSWindow
`AVPlayerLayer` is correct.

---

## 1. Desktop wallpaper window placement

**Approach:** One borderless `NSWindow` per `NSScreen`, sized to the screen's
full `frame`, at `CGWindowLevelForKey(.desktopWindow)` so it sits above the
system desktop picture and below the clickable desktop icons.

**Exact API / config values:**
- `NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)` — use `frame`, never `visibleFrame` (covers menu bar / notch / Dock).
- `window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))` → `-2147483623`. Icons live at `.desktopIconWindow` (`-2147483603`), 20 higher — do not match or exceed it.
- `collectionBehavior = [.stationary, .ignoresCycle, .fullScreenNone]` (see conflict ruling above).
- `isOpaque = true`, `backgroundColor = .black`, `hasShadow = false`.
- `ignoresMouseEvents = true` (full click-through to desktop + icons).
- `isReleasedWhenClosed = false`, `isRestorable = false`, `canHide = false`, `displaysWhenScreenProfileChanges = true`.
- Show with `orderFrontRegardless()`, never `makeKeyAndOrderFront(_:)` (would steal focus).
- `canBecomeKey` / `canBecomeMain` → `false` for video; `canBecomeKey` → `true` only if a web wallpaper needs keyboard.
- Rebuild on `NSApplication.didChangeScreenParametersNotification`; key the window map on `CGDirectDisplayID` from `screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]`.

**Snippet:**
```swift
final class WallpaperWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless,
                   backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.stationary, .ignoresCycle, .fullScreenNone]
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        isRestorable = false
        displaysWhenScreenProfileChanges = true
        setFrame(screen.frame, display: true)
    }
}
```

**Top gotchas:**
- Wrong level = invisible. Use exactly `.desktopWindow`; lower hides under the system picture, `>= .desktopIconWindow` covers the icons.
- `screen.visibleFrame` leaves a gap under the menu bar/notch — always `screen.frame`.
- Never key the window map on the `NSScreen` object or array index (not stable across hot-plug/resolution change). Key on `CGDirectDisplayID`; rebuild the whole set on the screen-parameters notification.
- `isReleasedWhenClosed = false` (or a strong ref) or the window deallocs on `orderOut`.
- Tahoe flashes a black gap during Space/wake transitions; keep `isOpaque = true` with a sane `backgroundColor` and re-assert frames on wake.

---

## 2. Seamless looping local video (AVFoundation)

**Approach:** `AVQueuePlayer` + `AVPlayerLooper` + `AVPlayerLayer` in a
layer-backed `NSView`, one full stack per display; do **not** use the
`AVSampleBufferDisplayLayer` dual-reader approach (only needed in the sandboxed
extension model, which we don't use).

**Exact API / config values:**
- `AVPlayerLooper(player: queuePlayer, templateItem: AVPlayerItem(asset:))` — **store in a strong property** (the #1 bug is losing it).
- `queuePlayer.automaticallyWaitsToMinimizeStalling = false` (local file).
- `queuePlayer.isMuted = true`; expose `volume` for opt-in audio.
- `queuePlayer.preventsDisplaySleepDuringVideoPlayback = false` (default is true — a wallpaper must not block sleep).
- `videoGravity`: `.resizeAspectFill` = fill, `.resizeAspect` = fit, `.resize` = stretch; "center" ≈ `.resizeAspect`.
- Validate import with `try await AVURLAsset(url:).load(.isPlayable)`.
- Pause levels: `pause()` (warm, instant resume) for brief idle; `playerLayer.player = nil` + reattach for deep idle (display asleep, fullscreen cover, Low Power).
- Codecs: H.264 + HEVC (incl. HDR HLG/PQ, auto tone-mapped). VP9/WebM will NOT decode — reject or transcode to H.264/HEVC MP4 with ffmpeg on import.

**Snippet:**
```swift
@MainActor
final class WallpaperVideoView: NSView {
    enum FillMode { case fill, fit, stretch, center }
    private let queuePlayer = AVQueuePlayer()
    private var looper: AVPlayerLooper?          // MUST retain
    private let playerLayer = AVPlayerLayer()
    private var isPaused = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer = CALayer()
        layer?.contentsScale = window?.backingScaleFactor ?? 2
        playerLayer.player = queuePlayer
        playerLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        playerLayer.frame = bounds
        layer?.addSublayer(playerLayer)
        queuePlayer.automaticallyWaitsToMinimizeStalling = false
        queuePlayer.isMuted = true
        queuePlayer.preventsDisplaySleepDuringVideoPlayback = false
    }
    required init?(coder: NSCoder) { fatalError() }

    func load(url: URL, fill: FillMode = .fill) async {
        let asset = AVURLAsset(url: url)
        guard (try? await asset.load(.isPlayable)) == true else { return }
        queuePlayer.removeAllItems()
        looper = AVPlayerLooper(player: queuePlayer,
                                templateItem: AVPlayerItem(asset: asset))
        setFill(fill)
        if !isPaused { queuePlayer.play() }
    }

    func setFill(_ m: FillMode) {
        playerLayer.videoGravity = (m == .fill) ? .resizeAspectFill
            : (m == .stretch) ? .resize : .resizeAspect
    }
    func pause()   { isPaused = true;  queuePlayer.pause() }
    func resume()  { isPaused = false; queuePlayer.play() }
    func suspend() { pause(); playerLayer.player = nil }
    func wake()    { playerLayer.player = queuePlayer; resume() }
}
```

**Top gotchas:**
- Losing the looper ref → plays once then freezes. Retain looper and queue player.
- One independent player stack per display; never share a player/layer across screens.
- `preventsDisplaySleepDuringVideoPlayback = false` — non-obvious default.
- React to `backingScaleFactor` changes (Retina ↔ non-Retina) or secondary monitor looks blurry; set `contentsScale`.
- Looper is for local files only — never point it at an HLS stream.

---

## 3. Web / WebGL / shader wallpapers (WKWebView)

**Approach:** A transparent, non-interactive, app-paused `WKWebView` subclass
hosted full-bleed in the same per-display desktop-level window.

**Exact API / config values:**
- Transparency needs BOTH: `webView.setValue(false, forKey: "drawsBackground")` (private KVC; guard it) AND `underPageBackgroundColor = .clear`, plus `layer?.backgroundColor = .clear` and injected `html,body{background:transparent!important;margin:0}`.
- Local load: `loadFileURL(indexURL, allowingReadAccessTo: folderURL)` — read root is the **containing folder**, never the file.
- `cfg.websiteDataStore = .nonPersistent()`; `cfg.defaultWebpagePreferences.allowsContentJavaScript = true`; `cfg.mediaTypesRequiringUserActionForPlayback = []` (autoplay embedded audio/video).
- Inertness: override `hitTest -> nil`, `acceptsFirstResponder -> false`, `willOpenMenu` empties the menu; inject CSS `user-select:none;overflow:hidden;cursor:none` and `preventDefault` on `contextmenu/wheel/mousedown/selectstart/dragstart`; host window `ignoresMouseEvents = true`.
- Inject the transparency CSS + pause bridge at `WKUserScript` `injectionTime: .atDocumentStart` (avoids white flash).
- Pause (must be app-driven; Page Visibility / rAF throttling do NOT fire for desktop windows): `evaluateJavaScript("window.__muralSetPaused(true)")` to stop the rAF loop, plus `pauseAllMediaPlayback()`. Hard stop: `isHidden = true`. Deep idle: tear down + recreate the web view to release the GPU/Web Content processes.
- Wallpaper Engine shims: inject no-op `window.wallpaperPropertyListener = {}` and `window.wallpaperRegisterAudioListener = function(){}` so feature-detecting wallpapers don't throw (no real audio reactivity in v1).

**Snippet:**
```swift
final class WallpaperWebView: WKWebView {
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override var acceptsFirstResponder: Bool { false }
    override func willOpenMenu(_ menu: NSMenu, with e: NSEvent) { menu.removeAllItems() }

    static func make() -> WallpaperWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        let js = """
        var s=document.createElement('style');
        s.textContent='html,body{background:transparent!important;margin:0;overflow:hidden;\
        user-select:none;-webkit-user-select:none;cursor:none}';
        document.documentElement.appendChild(s);
        ['contextmenu','selectstart','dragstart','wheel','mousedown']
          .forEach(e=>window.addEventListener(e,ev=>ev.preventDefault(),{passive:false}));
        window.__muralPaused=false;
        window.__muralSetPaused=function(p){window.__muralPaused=p;
          document.dispatchEvent(new Event(p?'mural-pause':'mural-resume'));};
        if(!window.wallpaperPropertyListener) window.wallpaperPropertyListener={};
        if(!window.wallpaperRegisterAudioListener) window.wallpaperRegisterAudioListener=function(){};
        """
        cfg.userContentController.addUserScript(
            WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let wv = WallpaperWebView(frame: .zero, configuration: cfg)
        wv.setValue(false, forKey: "drawsBackground")     // guard in real code
        wv.underPageBackgroundColor = .clear
        wv.wantsLayer = true
        wv.layer?.backgroundColor = .clear
        wv.allowsMagnification = false
        return wv
    }

    func loadWallpaper(folder: URL) {
        let index = folder.appendingPathComponent("index.html")
        loadFileURL(index, allowingReadAccessTo: folder)
    }
    func setPaused(_ paused: Bool) {
        evaluateJavaScript("window.__muralSetPaused(\(paused))")
        if paused { pauseAllMediaPlayback() }
    }
}
```
Guard the private KVC call so a future WebKit can't crash the app:
```swift
private func setDrawsBackgroundFalse() {
    let key = "drawsBackground"
    if responds(to: NSSelectorFromString("setDrawsBackground:")) || true {
        do { try ObjC.catching { self.setValue(false, forKey: key) } } catch { /* fall back to transparent host window */ }
    }
}
```
(If no `ObjC.catching` helper exists, wrap in a small `@objc` exception-catching shim; do not let it propagate.)

**Top gotchas:**
- `underPageBackgroundColor` alone leaves the page opaque white — you need `drawsBackground = false` too.
- `allowingReadAccessTo` must be the folder, not `index.html`, or relative assets fail and the page is blank.
- Page Visibility / rAF throttling won't save battery here — you must pause from Swift.
- Inject transparency CSS at `.atDocumentStart` or you get a white flash.
- `pauseAllMediaPlayback()` does not stop the rAF render loop (the real shader cost) — stop it via the JS bridge or hide/destroy the view.
- WKWebView keeps a GPU process alive when paused; for deep idle destroy + recreate.

---

## 4. Power-aware playback governor

**Approach:** A single `@MainActor PlaybackGovernor` that holds a per-display
desired play/pause state and recomputes it on events from four inputs (user
setting, power source, screen sleep/lock/screensaver, per-display desktop
visibility), with a 5 s safety poll only while content is playing.

**Decisive ruling:** Do **not** gate playback on `NSWindow.occlusionState` — it
lies for desktop-level windows (often reports `.visible` when fully buried).
Detect visibility with `CGWindowListCopyWindowInfo`.

**Exact API / config values:**
- Power: `IOPSGetProvidingPowerSourceType(IOPSCopyPowerSourcesInfo())` vs `kIOPSBatteryPowerValue`; push updates via `IOPSNotificationCreateRunLoopSource` added to `CFRunLoopGetMain()` in `.defaultMode`. Callback carries no payload — re-read inside it.
- Visibility per display: `CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)`, keep `kCGWindowLayer == 0`, exclude `kCGWindowOwnerPID == getpid()`, and if any single window's `kCGWindowBounds` encloses `CGDisplayBounds(display)` within a 2 pt epsilon, that display is occluded. **Compare against `CGDisplayBounds` (top-left origin), not `NSScreen.frame` (bottom-left).**
- Events: `NSWorkspace` `activeSpaceDidChange`, `didActivateApplication`, `screensDidSleep/Wake`, `sessionDidResignActive/BecomeActive`; `DistributedNotificationCenter` `com.apple.screensaver.didstart/didstop`, `com.apple.screenIsLocked/Unlocked`.
- Safety `Timer` at 5 s, only while `shouldPlay.values.contains(true)`; invalidate when all paused. Debounce notification bursts.
- Precedence: `want = settings.enabled && !(pauseOnBattery && onBattery) && desktopVisible(display)`.

**Snippet (core; see findings JSON for the full class):**
```swift
@MainActor
final class PlaybackGovernor {
    struct Settings { var enabled = true; var pauseOnBattery = true }
    var settings = Settings() { didSet { recompute() } }
    private(set) var shouldPlay: [CGDirectDisplayID: Bool] = [:]
    var onChange: ((CGDirectDisplayID, Bool) -> Void)?

    private func onBattery() -> Bool {
        guard let snap = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let t = IOPSGetProvidingPowerSourceType(snap)?.takeRetainedValue()
        else { return false }
        return (t as String) == kIOPSBatteryPowerValue
    }

    private func isDesktopVisible(on display: CGDirectDisplayID) -> Bool {
        let bounds = CGDisplayBounds(display)
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return true }
        let me = ProcessInfo.processInfo.processIdentifier
        let eps: CGFloat = 2
        for w in list {
            guard let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let r = CGRect(x: b["X"]!, y: b["Y"]!, width: b["Width"]!, height: b["Height"]!)
            if r.minX <= bounds.minX + eps, r.minY <= bounds.minY + eps,
               r.maxX >= bounds.maxX - eps, r.maxY >= bounds.maxY - eps { return false }
        }
        return true
    }

    func recompute() {
        let battery = settings.pauseOnBattery && onBattery()
        for (d, _) in shouldPlay {
            let want = settings.enabled && !battery && isDesktopVisible(on: d)
            if shouldPlay[d] != want { shouldPlay[d] = want; onChange?(d, want) }
        }
        // start/stop the 5s safety timer based on whether anything is playing
    }
}
```

**Top gotchas:**
- `occlusionState` is unreliable for desktop windows — never the sole reason to keep playing.
- `IOPSNotificationCreateRunLoopSource` callback has no payload and needs a running run loop (use main).
- Coordinate spaces: `CGWindowBounds`/`CGDisplayBounds` are top-left origin; `NSScreen.frame` is bottom-left. Mixing them mis-detects coverage.
- Exclude your own PID or you'll see your own wallpaper window and think the desktop is covered.
- Per-display state: pause a covered display even while another is visible. Pause on `activeSpaceDidChange` for fullscreen Spaces (the fullscreen window may not enumerate on the wallpaper's Space).
- Run the safety timer only while playing, and debounce — the governor must not burn the battery it's saving.

---

## 5. Login item + packaging

**Approach:** `SMAppService.mainApp` self-registration (works for ad-hoc-signed
apps), menu-bar-only via `LSUIElement`, non-sandboxed with no entitlements
file, ad-hoc signed with `CODE_SIGN_IDENTITY="-"`, installed to one fixed path.

**Exact API / config values:**
- `SMAppService.mainApp.register() / .unregister()` (throwing); read `.status` (`.enabled`, `.requiresApproval`, `.notRegistered`, `.notFound`). On `.requiresApproval`, call `SMAppService.openSystemSettingsLoginItems()`.
- Register only from a user toggle, never at launch.
- `LSUIElement = true` in Info.plist + `NSApp.setActivationPolicy(.accessory)` at launch.
- No `com.apple.security.app-sandbox` key, no entitlements file.
- Build settings: `SWIFT_VERSION=5.0`, `deploymentTarget macOS 14.0`, `ENABLE_HARDENED_RUNTIME=NO`, `CODE_SIGN_STYLE=Manual`.
- build.sh builds with `CODE_SIGNING_ALLOWED=NO` (Xcode's inline codesign trips over stray xattrs), then `xattr -cr` + `codesign --force --deep --sign -` to ad-hoc sign (required to run on arm64).
- Install to a stable home (`~/Applications/Mural.app`) before registering; re-`unregister()`+`register()` if relocated.
- Data + imported media under `~/Library/Application Support/Mural/`; copy imports in so paths survive.
- `CFBundleIdentifier = com.noahlaforet.mural`, kept constant across rebuilds.

**Snippet:**
```swift
import ServiceManagement
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    @discardableResult
    static func setEnabled(_ on: Bool) -> Bool {
        do {
            if on {
                if SMAppService.mainApp.status == .requiresApproval {
                    SMAppService.openSystemSettingsLoginItems()
                } else { try SMAppService.mainApp.register() }
            } else { try SMAppService.mainApp.unregister() }
        } catch { NSLog("Mural login item \(on ? "register" : "unregister") failed: \(error)") }
        return isEnabled
    }
}
```

**Top gotchas:**
- Stale-path trap: `register()` records the resolved path — install to one fixed location before registering, never DerivedData.
- Unsigned arm64 won't exec on Tahoe — ad-hoc (`"-"`), not `CODE_SIGNING_ALLOWED=NO`.
- Changing bundle id or signature between builds spawns a duplicate login item + a new approval prompt. Keep both constant.
- If the user disabled it in System Settings, `.status` is `.requiresApproval` and `register()` won't re-enable — open Login Items pane instead.
- Don't add the sandbox "just in case" — it would force security-scoped bookmarks and break the copy-into-Application-Support model.
- Quarantine only matters if the build is transferred off-machine (`xattr -dr com.apple.quarantine`).

---

## 6. Wallpaper Engine importer

**Approach:** Recursively scan a user-picked root for `project.json`, decode
with a lenient `Codable` struct, keep only `type == video` and `type == web`,
list `scene`/`application`/`preset` grayed-out with a reason.

**Exact API / config values:**
- `NSOpenPanel` for the root (typically `steamapps/workshop/content/431960/`).
- `FileManager.enumerator(at:includingPropertiesForKeys:[.isRegularFileKey], options:[.skipsHiddenFiles])`, match strictly `lastPathComponent == "project.json"`.
- Decode per-file with `try?` and skip on failure; `file` and `preview` paths resolve relative to the `project.json` folder via `appendingPathComponent`.
- `workshopid` may be Int or String — custom enum decoder. `general.properties` is free-form — type-erased (`AnyCodable`) or omitted in v1.
- Video → `makeLoopingPlayer` (subsystem 2). Web → `loadFileURL(index, allowingReadAccessTo: folder)`.
- Preview: `NSImage(contentsOf:)`; `.gif` animated via `NSImageView.animates = true` (SwiftUI `Image` does NOT animate GIFs — wrap `NSImageView` in `NSViewRepresentable`).
- Existence-check `file`/`preview` with `FileManager.fileExists` before marking playable.

**Snippet (model + scan):**
```swift
enum WallpaperType: String, Codable { case video, web, scene, application, preset
    var isPlayableOnMac: Bool { self == .video || self == .web } }

struct WallpaperProject: Codable {
    let title: String?; let type: WallpaperType?
    let file: String?; let preview: String?
    let description: String?; let tags: [String]?
    // workshopid: Int|String → custom enum (see findings); general.properties: AnyCodable
}

enum PlayableKind { case video(URL), web(URL) }
struct LibraryItem: Identifiable {
    let id = UUID(); let title: String; let folder: URL
    let previewURL: URL?; let previewIsAnimated: Bool
    let kind: PlayableKind?; let skippedReason: String?
}

enum WallpaperImporter {
    static func scan(root: URL) -> [LibraryItem] {
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]) else { return [] }
        var items: [LibraryItem] = []
        for case let url as URL in walker where url.lastPathComponent == "project.json" {
            guard let data = try? Data(contentsOf: url),
                  let proj = try? JSONDecoder().decode(WallpaperProject.self, from: data)
            else { continue }
            items.append(makeItem(folder: url.deletingLastPathComponent(), proj: proj))
        }
        return items.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }
    // makeItem: resolve preview/file, set kind or skippedReason per type (see findings)
}
```

**Top gotchas:**
- `scene` = proprietary packed `scene.pkg` — never parseable; skip with a visible reason, don't silently drop.
- `application` = compiled Windows binary — skip with reason.
- `file`/`preview` are relative to each `project.json` folder, not the scan root.
- `workshopid` Int-or-String, and any foreign/corrupt JSON — `try?` + skip; never crash the whole scan.
- Web load must pass the **folder** as read root or relative scripts/audio fail blank.
- SwiftUI `Image` won't animate GIFs — `NSImageView` representable (or first-frame thumbnail).
- Retain the `AVPlayerLooper` (cross-reference subsystem 2).

---

## Module map

All files under `Sources/`. `@MainActor` on every type that touches AppKit/WebKit.

| File | Responsibility | Public interface |
|---|---|---|
| `AppDelegate.swift` | App entry, `.accessory` policy, status item + menu, owns the singletons. | `@main final class AppDelegate: NSObject, NSApplicationDelegate` — `applicationDidFinishLaunching(_:)`. Holds `WallpaperController`, `PlaybackGovernor`, `LibraryStore`. |
| `WallpaperWindow.swift` | Borderless desktop-level window per display. | `final class WallpaperWindow: NSWindow` — `init(screen: NSScreen)`; `func setContent(_ view: NSView)`. |
| `WallpaperController.swift` | Lifecycle of one window+content stack per `CGDirectDisplayID`; rebuild on screen changes; route play/pause from governor. | `@MainActor final class WallpaperController` — `init()`; `func assign(_ item: LibraryItem, to display: CGDirectDisplayID)`; `func setPlaying(_:on:)`; `func rebuild()`; `var displays: [CGDirectDisplayID]`. Subscribes to `didChangeScreenParametersNotification`. |
| `DisplayContent.swift` | Per-display content wrapper that owns either a video view or web view and forwards pause/resume/suspend/wake. | `@MainActor final class DisplayContent` — `init(displayID:)`; `func load(_ kind: PlayableKind, fill:)`; `func pause()/resume()/suspend()/wake()`; `var view: NSView`. |
| `WallpaperVideoView.swift` | Video player stack (subsystem 2). | `@MainActor final class WallpaperVideoView: NSView` — `enum FillMode`; `func load(url:fill:) async`; `func setFill(_:)`; `pause/resume/suspend/wake`. |
| `WallpaperWebView.swift` | Transparent inert web wallpaper (subsystem 3). | `final class WallpaperWebView: WKWebView` — `static func make()`; `func loadWallpaper(folder:)`; `func setPaused(_:)`. |
| `PlaybackGovernor.swift` | Per-display desired play state from power + visibility (subsystem 4). | `@MainActor final class PlaybackGovernor` — `struct Settings`; `var settings`; `init(displays:)`; `func recompute()`; `func setDisplays(_:)`; `private(set) var shouldPlay: [CGDirectDisplayID: Bool]`; `var onChange: ((CGDirectDisplayID, Bool) -> Void)?`. |
| `WallpaperProject.swift` | `project.json` Codable model + lenient decoders. | `enum WallpaperType`; `struct WallpaperProject: Codable`; `struct AnyCodable: Codable`. |
| `WallpaperImporter.swift` | Recursive scan → `[LibraryItem]` (subsystem 6). | `enum PlayableKind`; `struct LibraryItem: Identifiable`; `enum WallpaperImporter { static func scan(root:) -> [LibraryItem] }`. |
| `LibraryStore.swift` | Owns imported library, copies media into Application Support, persists per-display assignments. | `@MainActor final class LibraryStore: ObservableObject` — `@Published var items`; `func importRoot(_ url: URL)`; `func assignment(for:) -> LibraryItem?`; `func setAssignment(_:for:)`. |
| `LoginItem.swift` | `SMAppService.mainApp` toggle (subsystem 5). | `enum LoginItem` — `static var isEnabled`; `static func setEnabled(_:) -> Bool`. |
| `AppSupport.swift` | Resolve/create `~/Library/Application Support/Mural/`, copy-in helper. | `enum AppSupport` — `static let root: URL`; `static func wallpapersDir() -> URL`; `static func copyIn(_:) throws -> URL`. |
| `SettingsView.swift` | SwiftUI settings: master on/off, pause-on-battery, per-display picker, launch-at-login, import button, preview grid. | `struct SettingsView: View`. Binds to `LibraryStore`, `PlaybackGovernor.Settings`, `LoginItem`. |
| `GIFImageView.swift` | `NSViewRepresentable` wrapping `NSImageView` for animated GIF previews. | `struct GIFImageView: NSViewRepresentable` — `init(url:)`. |
| `Info.plist` / `project.yml` / `build.sh` | Packaging (subsystem 5). | `LSUIElement=true`, bundle id `com.noahlaforet.mural`, `LSMinimumSystemVersion 14.0`; ad-hoc build + install-to-`~/Applications` + relaunch. |

Integration contract:
- `AppDelegate` constructs `LibraryStore`, then `WallpaperController`, then `PlaybackGovernor(displays: controller.displays)` and wires `governor.onChange = { id, play in controller.setPlaying(play, on: id) }`.
- `WallpaperController.rebuild()` calls `governor.setDisplays(displays)` after diffing screens so a hot-plugged display gets a desired state.
- `DisplayContent` is the only thing that knows whether a display currently shows video or web; the governor and controller speak only in `CGDirectDisplayID` + bool.

---

## Runtime data flow

**Selected wallpaper → pixels on a display:**
1. User picks a `LibraryItem` for a display in `SettingsView`; `LibraryStore.setAssignment(item, for: displayID)` copies media into `~/Library/Application Support/Mural/Wallpapers/` (if not already) and persists the mapping.
2. `WallpaperController.assign(item, to: displayID)` finds (or creates) the `WallpaperWindow` for that `CGDirectDisplayID` and its `DisplayContent`.
3. `DisplayContent.load(item.kind, fill:)`:
   - `.video(url)` → builds/loads `WallpaperVideoView` (`AVQueuePlayer` + retained `AVPlayerLooper` + `AVPlayerLayer`).
   - `.web(url)` → `WallpaperWebView.make()` + `loadWallpaper(folder:)` (folder as read root).
4. The content `NSView` is installed as the window's `contentView`; the window is shown with `orderFrontRegardless()` at `.desktopWindow` level — it composites above the system picture, below icons.
5. The window's content fills `screen.frame`; `AVPlayerLayer` honors `videoGravity`, the web view paints transparently over the desktop.
6. The player/rAF loop renders frames continuously until the governor says otherwise.

**Governor pause/resume:**
1. An input changes — power notification (IOKit.ps), a `NSWorkspace`/`DistributedNotificationCenter` event, or the 5 s safety tick.
2. `PlaybackGovernor.recompute()` evaluates `enabled && !battery-pause && desktopVisible(display)` for each `CGDirectDisplayID`, using `CGWindowListCopyWindowInfo` coverage vs `CGDisplayBounds` (never `occlusionState`).
3. For each display whose desired state flipped, `onChange(displayID, shouldPlay)` fires.
4. `WallpaperController.setPlaying(_:on:)` forwards to that display's `DisplayContent`:
   - resume → `resume()` (video `play()` / web `setPaused(false)`).
   - brief pause → `pause()`.
   - deep idle (screen asleep / fullscreen cover / Low Power) → `suspend()` (video detaches `playerLayer.player`; web hides or tears down the GPU process).
5. The 5 s safety timer runs only while at least one display is playing and stops when all are paused.

---

## Risks / verify-by-running (launch + screenshot the desktop)

1. **Window level / z-order.** Screenshot the desktop with a wallpaper running: video/web must be visible, desktop icons must still render on top and stay click-/drag-/rename-able. If the wallpaper hides icons → level too high; if it's invisible → level too low or `isOpaque` wrong. (Highest-impact, most likely to be subtly off.)
2. **Space-switch survival without `.canJoinAllSpaces`** (the resolved conflict). Switch Spaces, enter/leave a native-fullscreen app, sleep/wake. Screenshot each: wallpaper must redraw on every regular Space and reappear after leaving fullscreen. If it goes black/empty on a secondary Space, fall back per subsystem-1 alternative (re-assert `setFrame`+`orderFrontRegardless` on `activeSpaceDidChangeNotification`) before considering `.canJoinAllSpaces`.
3. **WKWebView transparency.** Load a web/shader wallpaper and screenshot: the page must composite over the desktop with no opaque white background and no white flash on load. If white → `drawsBackground` KVC didn't take (verify the guarded call ran) and/or CSS injected too late.
4. **Governor actually pauses (and resumes) per display.** With a video wallpaper running, unplug power (or toggle Low Power), maximize a window to fully cover one of two displays, and lock the screen. Verify via Activity Monitor / a frame-counter overlay that the covered/battery/locked display's player stops and the visible one keeps running, then resumes on reverse. The `CGDisplayBounds` vs `NSScreen.frame` coordinate mismatch and self-PID exclusion are the likely failure points; a wrong sign here means it never pauses or always pauses.

Low-confidence / watch items: the private `drawsBackground` KVC key (guarded, with transparent-host-window fallback); Tahoe's known black-flash during transitions (mitigated by `isOpaque=true` + re-asserting frames on wake); VP9/WebM imports (reject or ffmpeg-transcode, not runtime-decodable).
