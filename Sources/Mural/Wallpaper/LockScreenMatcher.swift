import AppKit
import AVFoundation

/// Mirrors the active wallpaper onto the lock screen by writing a still image and pointing
/// the system *desktop picture* at it.
///
/// macOS draws the lock/login screen in a separate secure context that a third-party app
/// cannot render live content into — so a truly animated lock screen isn't possible. But
/// the lock screen derives its (blurred) background from the desktop picture, so swapping
/// the desktop picture for a still of the wallpaper makes the lock screen match. Mural's
/// own desktop window covers the picture, so the swap is invisible on the desktop itself.
final class LockScreenMatcher {
    private let stillsDir: URL

    init(supportDir: URL) {
        stillsDir = supportDir.appendingPathComponent("lockscreen", isDirectory: true)
        try? FileManager.default.createDirectory(at: stillsDir, withIntermediateDirectories: true)
    }

    /// The desktop picture currently set for a screen (saved before we overwrite it).
    func currentDesktopImage(for screen: NSScreen) -> URL? {
        NSWorkspace.shared.desktopImageURL(for: screen)
    }

    /// Point a screen's desktop picture (and thus its lock background) at `url`.
    func setDesktopImage(_ url: URL, for screen: NSScreen) {
        try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
    }

    /// Produce a still representing `wallpaper`, calling back on the main queue with a file
    /// URL (or nil if one can't be made yet). Video frames come straight from the asset;
    /// web/shader wallpapers are snapshotted from their live renderer, so they yield nil
    /// until that renderer is actually on screen.
    func makeStill(for wallpaper: Wallpaper, renderer: WallpaperRenderer?,
                   completion: @escaping (URL?) -> Void) {
        switch wallpaper.kind {
        case .video:
            videoStill(for: wallpaper, completion: completion)
        case .web:
            guard let renderer else { completion(nil); return }
            renderer.snapshot { [weak self] cg in
                completion(cg.flatMap { self?.write($0, name: wallpaper.id.uuidString) })
            }
        }
    }

    // MARK: Private

    private func videoStill(for wallpaper: Wallpaper, completion: @escaping (URL?) -> Void) {
        guard let src = wallpaper.sourceURL else { completion(nil); return }
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: src))
        gen.appliesPreferredTrackTransform = true
        // Any nearby frame is fine; the wide tolerance keeps very short clips from failing.
        gen.requestedTimeToleranceBefore = .positiveInfinity
        gen.requestedTimeToleranceAfter = .positiveInfinity
        let name = wallpaper.id.uuidString
        gen.generateCGImageAsynchronously(for: CMTime(seconds: 1, preferredTimescale: 600)) { [weak self] cg, _, _ in
            let url = cg.flatMap { self?.write($0, name: name) }
            DispatchQueue.main.async { completion(url) }
        }
    }

    /// Write a CGImage to the stills dir as PNG and return its URL (nil on failure).
    private func write(_ image: CGImage, name: String) -> URL? {
        let url = stillsDir.appendingPathComponent("\(name).png")
        let rep = NSBitmapImageRep(cgImage: image)
        guard let data = rep.representation(using: .png, properties: [:]) else { return nil }
        do { try data.write(to: url, options: .atomic); return url } catch { return nil }
    }
}
