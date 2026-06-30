import Foundation

/// The single rotation engine: one timer, one index, one set. Each tick it resolves the
/// rotation set from the library and drives BOTH surfaces (per the scope) — the desktop via
/// `onAdvanceDesktop`, the lock screen via `onAdvanceLock`. Because there's one clock and one
/// index over one set, both surfaces always agree on the current item; the lock screen's
/// settle lag is invisible since it's only seen on the next lock/wake.
@MainActor
final class RotationController {
    /// The current rotation set, in order. Resolved fresh each tick.
    var resolveSet: () -> [Wallpaper] = { [] }
    /// Put `wp` on the desktop (reassign Mural's window).
    var onAdvanceDesktop: (Wallpaper) -> Void = { _ in }
    /// Put `wp` on the lock screen (swap the system aerial). May no-op for web/unready items.
    var onAdvanceLock: (Wallpaper) -> Void = { _ in }
    /// Persist the cursor.
    var onIndexChanged: (Int) -> Void = { _ in }
    /// Make sure the "Mural (Rotating)" aerial exists before the first lock swap.
    var ensureAsset: () -> Void = {}

    private(set) var enabled = false
    private(set) var minutes = 30
    private(set) var scope: RotationScope = .both
    private var index = 0
    private var timer: Timer?
    private var lastLockSwap = Date.distantPast

    func configure(enabled: Bool, minutes: Int, scope: RotationScope, startIndex: Int) {
        self.enabled = enabled
        self.minutes = max(1, minutes)
        self.scope = scope
        self.index = max(0, startIndex)
        restart()
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        if on { restart() } else { timer?.invalidate(); timer = nil }
    }
    func setMinutes(_ m: Int) { minutes = max(1, m); reschedule() } // new interval, no advance
    func setScope(_ s: RotationScope) { scope = s } // takes effect next tick

    /// The set or its readiness changed (a toggle, a removal, a finished transcode). Re-validate
    /// the cursor and re-seed the aerial, but do NOT advance or reset the countdown — the next
    /// tick reads the set fresh. (Advancing here would spuriously jump the visible wallpaper.)
    func setChanged() {
        guard enabled else { return }
        let count = resolveSet().count
        guard count > 0 else { return }
        if index >= count { index = 0; onIndexChanged(index) }
        ensureAsset()
    }

    func rotateNow() { ensureAsset(); advance() }

    // MARK: Private

    private func restart() {
        guard enabled else { timer?.invalidate(); timer = nil; return }
        ensureAsset()
        advance() // visible effect on enable
        reschedule()
    }

    private func reschedule() {
        timer?.invalidate(); timer = nil
        guard enabled else { return }
        let t = Timer.scheduledTimer(withTimeInterval: Double(minutes) * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.advance() }
        }
        timer = t
    }

    private func advance() {
        let set = resolveSet()
        guard !set.isEmpty else { return }
        if index >= set.count { index = 0 }
        let wp = set[index]
        index = (index + 1) % set.count
        onIndexChanged(index)

        if scope != .lockOnly { onAdvanceDesktop(wp) }
        if scope != .desktopOnly {
            // Debounce the system-aerial reload (killall) so rapid "Rotate Now" taps can't
            // catch WallpaperAgent mid-reload; the desktop swap stays instant.
            let now = Date()
            if now.timeIntervalSince(lastLockSwap) >= 2 {
                lastLockSwap = now
                onAdvanceLock(wp)
            }
        }
    }
}
