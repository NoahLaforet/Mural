import AppKit

/// A thing that draws a wallpaper into an NSView and can be paused to save power.
protocol WallpaperRenderer: AnyObject {
    /// The view to install as a desktop window's contentView.
    var view: NSView { get }
    func play()
    func pause()
    /// Stop everything and release heavy resources (players, web content).
    func teardown()
    func apply(fit: FitMode)
    func setMuted(_ muted: Bool)
    func setVolume(_ volume: Double)
    /// Capture the currently rendered frame as a still (for the lock-screen match),
    /// calling back on the main queue. Defaults to nil for renderers that can't.
    func snapshot(_ completion: @escaping (CGImage?) -> Void)
}

extension WallpaperRenderer {
    func setMuted(_ muted: Bool) {}
    func setVolume(_ volume: Double) {}
    func apply(fit: FitMode) {}
    func snapshot(_ completion: @escaping (CGImage?) -> Void) { completion(nil) }
}

enum RendererFactory {
    /// Builds the right renderer for a wallpaper, or nil if its source is unavailable.
    static func make(for wallpaper: Wallpaper, globalMuted: Bool) -> WallpaperRenderer? {
        guard wallpaper.isAvailable, let url = wallpaper.sourceURL else { return nil }
        switch wallpaper.kind {
        case .video:
            return VideoWallpaperRenderer(
                url: url,
                fit: wallpaper.fitMode,
                muted: wallpaper.muted || globalMuted,
                volume: wallpaper.volume
            )
        case .web:
            return WebWallpaperRenderer(url: url, isRemote: wallpaper.isRemote)
        }
    }
}
