import Foundation

/// Persists the wallpaper library, per-display assignments, and settings to
/// Application Support/Mural/library.json.
final class LibraryStore {
    private(set) var wallpapers: [Wallpaper] = []
    /// display stable-id (or `allDisplaysKey`) -> wallpaper id
    private(set) var assignments: [String: UUID] = [:]
    var settings = MuralSettings()

    static let allDisplaysKey = "all"

    private struct Persisted: Codable {
        var wallpapers: [Wallpaper]
        var assignments: [String: UUID]
        var settings: MuralSettings
    }

    // MARK: Paths

    static var supportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Mural", isDirectory: true)
    }
    private var fileURL: URL { Self.supportDir.appendingPathComponent("library.json") }

    init() {
        try? FileManager.default.createDirectory(at: Self.supportDir, withIntermediateDirectories: true)
        load()
    }

    // MARK: Load / save

    func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let p = try? JSONDecoder().decode(Persisted.self, from: data) else { return }
        wallpapers = p.wallpapers
        assignments = p.assignments
        settings = p.settings
    }

    func save() {
        let p = Persisted(wallpapers: wallpapers, assignments: assignments, settings: settings)
        guard let data = try? JSONEncoder().encode(p) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    // MARK: Library mutation

    /// Adds a wallpaper (de-duplicating by source) and returns the stored copy.
    @discardableResult
    func add(_ wallpaper: Wallpaper) -> Wallpaper {
        if let existing = wallpapers.first(where: { $0.source == wallpaper.source && $0.kind == wallpaper.kind }) {
            return existing
        }
        wallpapers.append(wallpaper)
        save()
        return wallpaper
    }

    func remove(id: UUID) {
        wallpapers.removeAll { $0.id == id }
        for (key, value) in assignments where value == id { assignments.removeValue(forKey: key) }
        save()
    }

    func update(_ wallpaper: Wallpaper) {
        guard let idx = wallpapers.firstIndex(where: { $0.id == wallpaper.id }) else { return }
        wallpapers[idx] = wallpaper
        save()
    }

    /// Mutate a wallpaper in place by id.
    func update(withID id: UUID, _ mutate: (inout Wallpaper) -> Void) {
        guard let idx = wallpapers.firstIndex(where: { $0.id == id }) else { return }
        mutate(&wallpapers[idx])
        save()
    }

    func wallpaper(id: UUID?) -> Wallpaper? {
        guard let id else { return nil }
        return wallpapers.first { $0.id == id }
    }

    // MARK: Assignment

    func assign(_ wallpaperID: UUID, toDisplay key: String) {
        assignments[key] = wallpaperID
        save()
    }

    func clearAssignment(forDisplay key: String) {
        assignments.removeValue(forKey: key)
        save()
    }

    /// Resolves which wallpaper a display should show, honoring per-display vs. global.
    /// Skips wallpapers whose source no longer exists, and uses a deterministic
    /// (sorted-key) last-resort so the choice is stable across launches.
    func assignedWallpaper(forDisplay key: String) -> Wallpaper? {
        if settings.perDisplay, let id = assignments[key],
           let wp = wallpaper(id: id), wp.isAvailable {
            return wp
        }
        if let id = assignments[Self.allDisplaysKey],
           let wp = wallpaper(id: id), wp.isAvailable {
            return wp
        }
        for k in assignments.keys.sorted() {
            if let wp = wallpaper(id: assignments[k]), wp.isAvailable { return wp }
        }
        return nil
    }
}
