import AppKit

/// One prepared lock-screen aerial on disk (`<id>.mov` + `<id>.png`), tied to the Wallpaper
/// it was derived from. `active` is legacy (rotation membership now lives on
/// `Wallpaper.inRotation`); kept so 1.2.0 pools migrate cleanly.
struct PoolItem: Codable, Identifiable, Hashable {
    var id: String              // file stem
    var name: String
    var active: Bool = true
    var wallpaperID: UUID?
}

/// A transcode CACHE for lock-screen aerials at
/// `~/Library/Application Support/Mural/rotation/pool/`. Each entry is the 10-bit/bt709 HEVC
/// clip prepared from a library Wallpaper; `pool.json` records names and the wallpaper link.
@MainActor
final class AerialPool {
    static var dir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Mural/rotation/pool", isDirectory: true)
    }
    private var jsonURL: URL { Self.dir.appendingPathComponent("pool.json") }

    private(set) var items: [PoolItem] = []

    init() {
        try? FileManager.default.createDirectory(at: Self.dir, withIntermediateDirectories: true)
        load()
    }

    func mov(stem: String) -> URL { Self.dir.appendingPathComponent("\(stem).mov") }
    func thumb(stem: String) -> URL { Self.dir.appendingPathComponent("\(stem).png") }

    func item(forWallpaper id: UUID) -> PoolItem? { items.first { $0.wallpaperID == id } }
    func stem(forWallpaper id: UUID) -> String? { item(forWallpaper: id)?.id }

    /// Items not yet linked to a Wallpaper (legacy 1.2.0 pool entries awaiting migration).
    var unlinked: [PoolItem] { items.filter { $0.wallpaperID == nil } }

    func load() {
        if let data = try? Data(contentsOf: jsonURL),
           let decoded = try? JSONDecoder().decode([PoolItem].self, from: data) {
            items = decoded
        }
        let stems = onDiskStems()
        items.removeAll { !stems.contains($0.id) }
        for stem in stems where !items.contains(where: { $0.id == stem }) {
            items.append(PoolItem(id: stem, name: "Wallpaper \(stem)", active: true))
        }
        items.sort { $0.id < $1.id }
        save()
    }

    func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: jsonURL, options: .atomic)
    }

    func setWallpaperID(_ id: UUID, forStem stem: String) {
        guard let i = items.firstIndex(where: { $0.id == stem }) else { return }
        items[i].wallpaperID = id
        save()
    }

    /// Transcode `source` into the pool for `wallpaperID`; returns the new stem.
    func add(source: URL, name: String, wallpaperID: UUID) async throws -> String {
        let stem = nextStem()
        let base = Self.dir.appendingPathComponent(stem)
        try await Task.detached(priority: .userInitiated) {
            try AerialTranscoder.makeAerial(from: source, destBase: base)
        }.value
        items.append(PoolItem(id: stem, name: name, active: true, wallpaperID: wallpaperID))
        items.sort { $0.id < $1.id }
        save()
        return stem
    }

    func remove(stem: String) {
        try? FileManager.default.removeItem(at: mov(stem: stem))
        try? FileManager.default.removeItem(at: thumb(stem: stem))
        items.removeAll { $0.id == stem }
        save()
    }

    // MARK: Private

    private func onDiskStems() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: Self.dir.path)) ?? []
        return files.filter { $0.hasSuffix(".mov") }.map { String($0.dropLast(4)) }.sorted()
    }

    private func nextStem() -> String {
        let used = Set(items.map(\.id) + onDiskStems())
        var n = 1
        while true {
            let s = String(format: "%02d", n)
            if !used.contains(s) { return s }
            n += 1
        }
    }
}
