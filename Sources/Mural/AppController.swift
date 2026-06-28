import AppKit
import SwiftUI

struct DisplayInfo: Identifiable, Hashable {
    let id: CGDirectDisplayID
    let stableID: String
    let name: String
}

/// The brain of the app. Owns persistence, the desktop windows, and the playback
/// governor, and exposes the actions the menu bar and library UI call.
@MainActor
final class AppController: ObservableObject {
    let store = LibraryStore()
    private let windows = DesktopWindowManager()
    private let governor = PlaybackGovernor()
    private let lockScreen = LockScreenMatcher(supportDir: LibraryStore.supportDir)

    // Published mirrors for SwiftUI.
    @Published private(set) var wallpapers: [Wallpaper] = []
    @Published private(set) var assignments: [String: UUID] = [:]
    @Published private(set) var displays: [DisplayInfo] = []
    @Published var settings = MuralSettings()
    @Published var isPausedByUser = false

    /// Wired by the AppDelegate so import flows can offer "Open Library".
    var onRequestOpenLibrary: (() -> Void)?

    init() {
        wallpapers = store.wallpapers
        assignments = store.assignments
        settings = store.settings

        windows.setGlobalMuted(settings.globalMuted)
        governor.currentDisplays = { [weak self] in self?.windows.displayIDs ?? [] }
        governor.inputs = .init(
            enabled: true,
            pauseOnBattery: settings.pauseOnBattery,
            pauseOnLowBattery: settings.pauseOnLowBattery,
            pauseWhenCovered: settings.pauseWhenCovered)

        governor.onChange = { [weak self] id, play in
            self?.windows.setPlaying(play, on: id)
        }
        windows.onScreensChanged = { [weak self] in
            guard let self else { return }
            self.refreshDisplays()
            self.governor.recompute()   // populate shouldPlay for live displays first
            self.applyAllAssignments()
        }

        refreshDisplays()
        governor.recompute()
        applyAllAssignments()
    }

    // MARK: Display info

    func refreshDisplays() {
        displays = NSScreen.screens.map {
            DisplayInfo(id: $0.displayID, stableID: $0.stableID, name: $0.humanName)
        }
    }

    private func stableID(for id: CGDirectDisplayID) -> String? {
        NSScreen.screens.first { $0.displayID == id }?.stableID
    }

    // MARK: Applying wallpapers

    func applyAllAssignments() {
        for screen in NSScreen.screens {
            let wp = store.assignedWallpaper(forDisplay: screen.stableID)
            // Compute the play state on demand so it never depends on the governor's
            // cached map being populated yet.
            windows.setWallpaper(wp, on: screen.displayID,
                                 playing: governor.desiredState(for: screen.displayID))
        }
        if settings.matchLockScreen { refreshLockScreen() }
    }

    // MARK: Library actions

    func addVideoFile(_ url: URL) {
        let wp = store.add(.videoFile(url, fit: settings.defaultFit))
        sync()
        // First wallpaper added with nothing assigned yet: show it everywhere.
        if store.assignments.isEmpty { assign(wp.id, toDisplayKey: LibraryStore.allDisplaysKey) }
    }

    func addWebURL(_ url: URL) {
        let wp = store.add(.webURL(url))
        sync()
        if store.assignments.isEmpty { assign(wp.id, toDisplayKey: LibraryStore.allDisplaysKey) }
    }

    func addWebFolder(indexHTML url: URL) {
        let wp = store.add(.webFolder(indexHTML: url))
        sync()
        if store.assignments.isEmpty { assign(wp.id, toDisplayKey: LibraryStore.allDisplaysKey) }
    }

    @discardableResult
    func importWallpaperEngineFolder(_ root: URL) -> ImportSummary {
        let summary = WallpaperEngineImporter.scan(root: root)
        for wp in summary.imported { store.add(wp) }
        sync()
        return summary
    }

    func remove(_ id: UUID) {
        store.remove(id: id)
        sync()
        applyAllAssignments()
    }

    /// Assign a wallpaper to a display key (a display's stableID, or `allDisplaysKey`).
    func assign(_ wallpaperID: UUID, toDisplayKey key: String) {
        store.assign(wallpaperID, toDisplay: key)
        sync()
        applyAllAssignments()
    }

    // MARK: Settings

    func setLaunchAtLogin(_ on: Bool) {
        settings.launchAtLogin = LoginItem.setEnabled(on)
        persistSettings()
    }

    func setPauseOnBattery(_ on: Bool) {
        settings.pauseOnBattery = on
        governor.inputs.pauseOnBattery = on
        persistSettings()
    }

    func setPauseOnLowBattery(_ on: Bool) {
        settings.pauseOnLowBattery = on
        governor.inputs.pauseOnLowBattery = on
        persistSettings()
    }

    func setPauseWhenCovered(_ on: Bool) {
        settings.pauseWhenCovered = on
        governor.inputs.pauseWhenCovered = on
        persistSettings()
    }

    func setPerDisplay(_ on: Bool) {
        settings.perDisplay = on
        persistSettings()
        applyAllAssignments()
    }

    func setMuted(_ on: Bool) {
        settings.globalMuted = on
        windows.setGlobalMuted(on)
        persistSettings()
    }

    func setDefaultFit(_ fit: FitMode) {
        settings.defaultFit = fit
        persistSettings()
    }

    func togglePaused() {
        isPausedByUser.toggle()
        governor.inputs.enabled = !isPausedByUser
    }

    // MARK: Lock screen

    /// Turn "match lock screen to wallpaper" on or off. On: remember the user's real
    /// desktop pictures once, then mirror the wallpaper as a still. Off: restore them.
    func setMatchLockScreen(_ on: Bool) {
        settings.matchLockScreen = on
        if on {
            for screen in NSScreen.screens where settings.savedDesktopImages[screen.stableID] == nil {
                settings.savedDesktopImages[screen.stableID] = lockScreen.currentDesktopImage(for: screen)?.path
            }
            refreshLockScreen()
        } else {
            for screen in NSScreen.screens {
                if let path = settings.savedDesktopImages[screen.stableID] {
                    lockScreen.setDesktopImage(URL(fileURLWithPath: path), for: screen)
                }
            }
            settings.savedDesktopImages.removeAll()
        }
        persistSettings()
    }

    /// Regenerate each display's lock-screen still from its assigned wallpaper and set it
    /// as that display's desktop picture (which the lock screen mirrors).
    private func refreshLockScreen() {
        guard settings.matchLockScreen else { return }
        for screen in NSScreen.screens {
            guard let wp = store.assignedWallpaper(forDisplay: screen.stableID) else { continue }
            lockScreen.makeStill(for: wp, renderer: windows.renderer(for: screen.displayID)) { [weak self] url in
                guard let url else { return }
                self?.lockScreen.setDesktopImage(url, for: screen)
            }
        }
    }

    // MARK: Teardown

    func teardown() { windows.teardownAll() }

    // MARK: Private

    private func sync() {
        wallpapers = store.wallpapers
        assignments = store.assignments
    }

    private func persistSettings() {
        store.settings = settings
        store.save()
    }
}
