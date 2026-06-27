import AppKit
import IOKit.ps

/// Decides, per display, whether the wallpaper should be playing, by combining:
///  - the master enable + pause-on-battery + pause-when-covered settings
///  - power source (IOKit, push notifications)
///  - per-display visibility (a window fully covers that screen) via CGWindowList
///  - screen sleep / lock / screensaver / space changes (event-driven)
final class PlaybackGovernor {
    struct Inputs {
        var enabled = true
        var pauseOnBattery = true
        var pauseOnLowBattery = true
        var pauseWhenCovered = true
    }

    /// Battery percentage at/below which "pause on low battery" kicks in.
    static let lowBatteryThreshold = 20

    var inputs = Inputs() { didSet { recompute() } }

    /// Called when a display's desired play state flips. (displayID, shouldPlay)
    var onChange: ((CGDirectDisplayID, Bool) -> Void)?

    /// Source of the current display list (kept in sync with the window manager).
    var currentDisplays: () -> [CGDirectDisplayID] = { NSScreen.screens.map(\.displayID) }

    private(set) var shouldPlay: [CGDirectDisplayID: Bool] = [:]
    private var psSource: CFRunLoopSource?
    private var safetyTimer: Timer?

    init() {
        startPowerNotifications()
        observeSystemEvents()
        recompute()
    }

    // MARK: Power

    /// Current power state: whether we're on battery, and the battery percentage (0...100).
    private func powerSnapshot() -> (onBattery: Bool, percent: Int?) {
        // IOPSCopyPowerSourcesInfo is a "Copy" (owned -> takeRetained); but
        // IOPSGetProvidingPowerSourceType is a "Get" (borrowed -> takeUnretained).
        guard let snap = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return (false, nil) }
        let onBattery = (IOPSGetProvidingPowerSourceType(snap)?.takeUnretainedValue() as String?) == kIOPSBatteryPowerValue
        guard let sources = IOPSCopyPowerSourcesList(snap)?.takeRetainedValue() as? [CFTypeRef] else {
            return (onBattery, nil)
        }
        for s in sources {
            guard let desc = IOPSGetPowerSourceDescription(snap, s)?.takeUnretainedValue() as? [String: Any],
                  let cur = desc[kIOPSCurrentCapacityKey as String] as? Int,
                  let max = desc[kIOPSMaxCapacityKey as String] as? Int, max > 0 else { continue }
            return (onBattery, Int((Double(cur) / Double(max) * 100).rounded()))
        }
        return (onBattery, nil)
    }

    /// True when the user's power settings say playback should pause right now.
    private func powerWantsPause() -> Bool {
        let snap = powerSnapshot()
        if inputs.pauseOnBattery && snap.onBattery { return true }
        if inputs.pauseOnLowBattery {
            if ProcessInfo.processInfo.isLowPowerModeEnabled { return true }
            if snap.onBattery, (snap.percent ?? 100) <= Self.lowBatteryThreshold { return true }
        }
        return false
    }

    private func startPowerNotifications() {
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let src = IOPSNotificationCreateRunLoopSource({ raw in
            guard let raw else { return }
            let me = Unmanaged<PlaybackGovernor>.fromOpaque(raw).takeUnretainedValue()
            DispatchQueue.main.async { me.recompute() }
        }, ctx)?.takeRetainedValue() else { return }
        psSource = src
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
    }

    // MARK: Visibility (CGWindowList, NOT occlusionState which lies for desktop windows)

    private func isDesktopVisible(on display: CGDirectDisplayID) -> Bool {
        let bounds = CGDisplayBounds(display) // global, top-left origin like CG window bounds
        let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else { return true }
        let myPID = ProcessInfo.processInfo.processIdentifier
        let eps: CGFloat = 2
        for w in list {
            guard let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != myPID,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let width = b["Width"], let height = b["Height"]
            else { continue }
            let r = CGRect(x: x, y: y, width: width, height: height)
            if r.minX <= bounds.minX + eps, r.minY <= bounds.minY + eps,
               r.maxX >= bounds.maxX - eps, r.maxY >= bounds.maxY - eps {
                return false
            }
        }
        return true
    }

    // MARK: Combine

    /// Computes whether a display should be playing right now, from live inputs
    /// (does not depend on the cached `shouldPlay` map being populated yet).
    func desiredState(for id: CGDirectDisplayID) -> Bool {
        let visible = inputs.pauseWhenCovered ? isDesktopVisible(on: id) : true
        return inputs.enabled && !powerWantsPause() && visible
    }

    func recompute() {
        let displays = currentDisplays()
        // Prune displays that went away.
        for id in shouldPlay.keys where !displays.contains(id) { shouldPlay[id] = nil }

        for id in displays {
            let want = desiredState(for: id)
            if shouldPlay[id] != want {
                shouldPlay[id] = want
                onChange?(id, want)
            }
        }

        // Run the safety poll only while something is playing (catches drag-to-cover
        // with no notification), and stop it otherwise so the governor isn't the drain.
        let anyPlaying = shouldPlay.values.contains(true)
        if anyPlaying, safetyTimer == nil {
            safetyTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
                self?.recompute()
            }
        } else if !anyPlaying {
            safetyTimer?.invalidate()
            safetyTimer = nil
        }
    }

    private func observeSystemEvents() {
        let nc = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidResignActiveNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
        ]
        for n in names {
            nc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.recompute() }
        }
        // Low Power Mode toggling (and other power-state changes).
        NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in self?.recompute() }

        let dc = DistributedNotificationCenter.default()
        for name in ["com.apple.screensaver.didstart", "com.apple.screensaver.didstop",
                     "com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            dc.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                self?.recompute()
            }
        }
    }

    deinit {
        if let s = psSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .defaultMode) }
        safetyTimer?.invalidate()
    }
}
