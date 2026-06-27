import AppKit

/// A borderless window pinned at the desktop-picture level: above the system
/// wallpaper, below the desktop icons, click-through, on the user's Spaces.
final class DesktopWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)

        // Exactly the desktop-picture level. Lower hides under the system wallpaper;
        // higher (desktopIcon) covers the icons.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        // No .canJoinAllSpaces: per-screen desktop-level windows already redraw on
        // every Space, and the flag mis-orders against fullscreen Spaces.
        collectionBehavior = [.stationary, .ignoresCycle, .fullScreenNone]

        isOpaque = true
        backgroundColor = .black           // shows during Tahoe's transition flashes instead of a gap
        hasShadow = false
        ignoresMouseEvents = true          // full click-through to desktop + icons
        isReleasedWhenClosed = false
        isRestorable = false
        displaysWhenScreenProfileChanges = true

        setFrame(screen.frame, display: true) // full frame: covers menu bar / notch / Dock
    }

    /// Installs (or clears) the renderer's view as the full-bleed content.
    func setContent(_ view: NSView?) {
        contentView = view
        if let view, let content = contentView {
            view.frame = content.bounds
            view.autoresizingMask = [.width, .height]
        }
    }
}
