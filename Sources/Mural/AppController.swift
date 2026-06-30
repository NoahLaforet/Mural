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
    let pool = AerialPool()
    private let rotation = RotationController()

    // Published mirrors for SwiftUI.
    @Published private(set) var wallpapers: [Wallpaper] = []
    @Published private(set) var assignments: [String: UUID] = [:]
    @Published private(set) var displays: [DisplayInfo] = []
    @Published var settings = MuralSettings()
    @Published var isPausedByUser = false

    // Rotation runtime state (not persisted): the item currently driving the desktop, and the
    // ids whose lock-screen aerial is transcoding (guards against duplicate prepares).
    private var currentRotationItemID: UUID?
    private var transcoding: Set<UUID> = []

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
        migrateLegacyPoolItems()
        applyAllAssignments()

        wireRotation()
        rotation.configure(enabled: settings.liveRotationEnabled, minutes: settings.rotationMinutes,
                           scope: settings.rotationScope, startIndex: settings.rotationIndex)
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
        // While rotation drives the desktop, the current item wins on EVERY display, overriding
        // pins without persisting — so pinned per-display assignments return when rotation stops.
        let rotating: Wallpaper? = (settings.liveRotationEnabled && settings.rotationScope != .lockOnly)
            ? store.wallpaper(id: currentRotationItemID) : nil
        for screen in NSScreen.screens {
            let wp = rotating ?? store.assignedWallpaper(forDisplay: screen.stableID)
            // Compute the play state on demand so it never depends on the governor's
            // cached map being populated yet.
            windows.setWallpaper(wp, on: screen.displayID,
                                 playing: governor.desiredState(for: screen.displayID))
        }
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
        if let stem = pool.stem(forWallpaper: id) { pool.remove(stem: stem) }
        store.remove(id: id)
        sync()
        applyAllAssignments()
        rotation.setChanged()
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

    // MARK: Live wallpapers — one rotation across desktop + lock screen

    var ffmpegAvailable: Bool { AerialTranscoder.isAvailable }
    var lockScreenSupported: Bool { AerialSystemStore.isSupported }
    var rotationCount: Int { store.wallpapers.filter(\.inRotation).count }
    /// In-rotation wallpapers that can actually play on the lock screen right now.
    var lockEligibleCount: Int {
        store.wallpapers.filter { $0.inRotation && $0.canBeLiveAerial && $0.lockState == .ready }.count
    }

    func setRotationEnabled(_ on: Bool) {
        settings.liveRotationEnabled = on
        persistSettings()
        if !on { currentRotationItemID = nil; applyAllAssignments() } // restore the static desktop
        rotation.setEnabled(on)
    }

    func setRotationMinutes(_ minutes: Int) {
        settings.rotationMinutes = minutes
        persistSettings()
        rotation.setMinutes(minutes)
    }

    func setRotationScope(_ scope: RotationScope) {
        settings.rotationScope = scope
        persistSettings()
        rotation.setScope(scope)
        applyAllAssignments() // reflect whether the desktop is now rotation-driven
    }

    /// Toggle a wallpaper's membership in the shared rotation set. Adding a local video
    /// prepares its lock-screen aerial (transcode) in the background.
    func setInRotation(_ id: UUID, _ on: Bool) {
        guard store.wallpapers.contains(where: { $0.id == id }) else { return }
        store.update(withID: id) { $0.inRotation = on }
        sync()
        if on { ensureAerialPrepared(id) }
        rotation.setChanged()
    }

    func rotateNow() { rotation.rotateNow() }

    func openWallpaperSettings() { AerialSystemStore.openWallpaperSettings() }

    // MARK: Rotation internals

    private func rotationSet() -> [Wallpaper] { store.wallpapers.filter(\.inRotation) }

    private func wireRotation() {
        rotation.resolveSet = { [weak self] in self?.rotationSet() ?? [] }
        rotation.onIndexChanged = { [weak self] i in
            self?.settings.rotationIndex = i
            self?.persistSettings()
        }
        rotation.ensureAsset = { [weak self] in self?.seedRotatingAsset() }
        rotation.onAdvanceDesktop = { [weak self] wp in
            guard let self else { return }
            self.currentRotationItemID = wp.id
            self.applyAllAssignments()
        }
        rotation.onAdvanceLock = { [weak self] wp in
            guard let self, wp.canBeLiveAerial, wp.lockState == .ready, let stem = wp.lockScreenStem else { return }
            let mov = self.pool.mov(stem: stem)
            let thumb = self.pool.thumb(stem: stem)
            // Off the main thread: the file copy + killall WallpaperAgent would otherwise hitch the UI.
            Task.detached { AerialSystemStore.setRotatingVideo(mov, thumb: thumb) }
        }
    }

    /// Seed the "Mural (Rotating)" aerial with the first ready clip so it's selectable.
    private func seedRotatingAsset() {
        let ready = rotationSet().first(where: { $0.lockState == .ready && $0.lockScreenStem != nil })
            ?? store.wallpapers.first(where: { $0.lockScreenStem != nil })
        let stem = ready?.lockScreenStem
        AerialSystemStore.ensureRotatingAsset(seedVideo: stem.map { pool.mov(stem: $0) },
                                              seedThumb: stem.map { pool.thumb(stem: $0) })
    }

    /// Ensure a wallpaper has a prepared lock-screen aerial, transcoding if needed.
    private func ensureAerialPrepared(_ id: UUID) {
        guard let wp = store.wallpapers.first(where: { $0.id == id }) else { return }
        if wp.lockState == .ready, wp.lockScreenStem != nil { return }
        if transcoding.contains(id) { return } // a prepare is already in flight
        guard wp.canBeLiveAerial else {
            store.update(withID: id) { $0.lockState = wp.kind == .web ? .stillOnly : .unsupported }
            sync(); return
        }
        guard AerialTranscoder.isAvailable else {
            store.update(withID: id) { $0.lockState = .unsupported }; sync(); return
        }
        guard let src = wp.sourceURL else { return }
        transcoding.insert(id)
        store.update(withID: id) { $0.lockState = .transcoding }
        sync()
        Task {
            defer { transcoding.remove(id) }
            do {
                let stem = try await pool.add(source: src, name: wp.title, wallpaperID: id)
                // The wallpaper may have been removed mid-transcode — don't leak the clip.
                guard store.wallpapers.contains(where: { $0.id == id }) else { pool.remove(stem: stem); return }
                store.update(withID: id) { $0.lockScreenStem = stem; $0.lockState = .ready }
                sync()
                rotation.setChanged()
            } catch {
                store.update(withID: id) { $0.lockState = .unsupported }
                sync()
            }
        }
    }

    /// One-time: turn legacy 1.2.0 pool items into library wallpapers so the rotation set carries over.
    private func migrateLegacyPoolItems() {
        guard !pool.unlinked.isEmpty else { return }
        for item in pool.unlinked {
            let mov = pool.mov(stem: item.id)
            guard FileManager.default.fileExists(atPath: mov.path) else { continue }
            var wp = Wallpaper(title: item.name, kind: .video, source: mov.path, origin: "Mural")
            wp.inRotation = item.active
            wp.lockScreenStem = item.id
            wp.lockState = .ready
            let stored = store.add(wp)
            pool.setWallpaperID(stored.id, forStem: item.id)
        }
        sync()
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
