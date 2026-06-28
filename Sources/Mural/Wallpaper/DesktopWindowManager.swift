import AppKit

/// Owns one desktop window + renderer per physical display, keyed by CGDirectDisplayID,
/// and rebuilds them when displays connect/disconnect or change resolution.
final class DesktopWindowManager {
    private var windows: [CGDirectDisplayID: DesktopWindow] = [:]
    private var renderers: [CGDirectDisplayID: WallpaperRenderer] = [:]
    private(set) var globalMuted = true

    /// Fired after a screen reconfiguration so the owner can re-apply assignments.
    var onScreensChanged: (() -> Void)?

    init() {
        rebuildWindows()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(spaceChanged),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }

    var displayIDs: [CGDirectDisplayID] { NSScreen.screens.map(\.displayID) }

    func screen(for id: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { $0.displayID == id }
    }

    @objc private func screensChanged() {
        rebuildWindows()
        onScreensChanged?()
    }

    // Fallback robustness: re-assert frame + ordering on Space change so the wallpaper
    // never gets stuck behind the system gap on a secondary Space.
    @objc private func spaceChanged() {
        for (id, win) in windows {
            if let s = screen(for: id) { win.setFrame(s.frame, display: true) }
            win.orderFrontRegardless()
        }
    }

    private func rebuildWindows() {
        let live = Set(displayIDs)
        for (id, win) in windows where !live.contains(id) {
            renderers[id]?.teardown()
            renderers[id] = nil
            win.orderOut(nil)
            windows[id] = nil
        }
        for screen in NSScreen.screens {
            let id = screen.displayID
            if let win = windows[id] {
                win.setFrame(screen.frame, display: true)
                if let view = renderers[id]?.view { view.frame = win.contentView?.bounds ?? .zero }
            } else {
                let win = DesktopWindow(screen: screen)
                win.orderFrontRegardless()
                windows[id] = win
            }
        }
    }

    /// Replaces the wallpaper on one display. `playing` is the governor's desired
    /// initial state: when false the renderer is created but never started (so a web
    /// wallpaper assigned while paused never boots its web process).
    func setWallpaper(_ wallpaper: Wallpaper?, on id: CGDirectDisplayID, playing: Bool) {
        guard let win = windows[id] else { return }
        renderers[id]?.teardown()
        renderers[id] = nil
        win.setContent(nil)

        guard let wallpaper,
              let renderer = RendererFactory.make(for: wallpaper, globalMuted: globalMuted) else { return }
        renderers[id] = renderer
        win.setContent(renderer.view)
        if playing { renderer.play() }
    }

    func hasRenderer(on id: CGDirectDisplayID) -> Bool { renderers[id] != nil }

    /// The live renderer on a display, if any (used to snapshot web wallpapers for the lock screen).
    func renderer(for id: CGDirectDisplayID) -> WallpaperRenderer? { renderers[id] }

    func setPlaying(_ playing: Bool, on id: CGDirectDisplayID) {
        guard let r = renderers[id] else { return }
        if playing { r.play() } else { r.pause() }
    }

    func setAllPlaying(_ playing: Bool) {
        for id in renderers.keys { setPlaying(playing, on: id) }
    }

    func setGlobalMuted(_ muted: Bool) {
        globalMuted = muted
        for r in renderers.values { r.setMuted(muted) }
    }

    func teardownAll() {
        renderers.values.forEach { $0.teardown() }
        renderers.removeAll()
        windows.values.forEach { $0.orderOut(nil) }
        windows.removeAll()
    }
}
