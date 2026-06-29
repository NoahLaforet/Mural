import Foundation

/// Drives the live lock-screen rotation: on a timer, advances through the pool's active
/// items and swaps each behind the "Mural (Rotating)" aerial. Replaces the old launchd
/// shell job — Mural runs at login, so it can own the schedule and expose it in the UI.
@MainActor
final class RotationController {
    private let pool: AerialPool
    private var timer: Timer?
    private var index = 0

    private(set) var enabled = false
    private(set) var minutes = 30

    init(pool: AerialPool) { self.pool = pool }

    /// Apply the user's settings: (re)start or stop the timer.
    func apply(enabled: Bool, minutes: Int) {
        self.enabled = enabled
        self.minutes = max(1, minutes)
        restart()
    }

    /// Re-read the active set after the pool changed (e.g. a wallpaper toggled off).
    func poolChanged() { if enabled { restart() } }

    /// Force the next wallpaper immediately (the "rotate now" action).
    func rotateNow() {
        seedAssetIfNeeded()
        advance()
    }

    // MARK: Private

    private func restart() {
        timer?.invalidate(); timer = nil
        guard enabled else { return }
        seedAssetIfNeeded()
        advance() // show one right away so enabling has a visible effect
        let t = Timer.scheduledTimer(withTimeInterval: Double(minutes) * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.advance() }
        }
        timer = t
    }

    /// Make sure the rotating aerial exists in the system store so the user can select it.
    private func seedAssetIfNeeded() {
        let first = pool.active.first ?? pool.items.first
        AerialSystemStore.ensureRotatingAsset(
            seedVideo: first.map { pool.mov($0) },
            seedThumb: first.map { pool.thumb($0) })
    }

    private func advance() {
        let set = pool.active
        guard !set.isEmpty else { return }
        if index >= set.count { index = 0 }
        let item = set[index]
        index = (index + 1) % set.count
        AerialSystemStore.setRotatingVideo(pool.mov(item), thumb: pool.thumb(item))
    }
}
