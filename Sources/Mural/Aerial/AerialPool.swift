import AppKit

/// One prepared live wallpaper in the rotation pool. `id` is the file stem on disk
/// (`<id>.mov` + `<id>.png`); `active` means it participates in rotation.
struct PoolItem: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var active: Bool = true
}

/// Owns Mural's pool of aerial-ready videos at
/// `~/Library/Application Support/Mural/rotation/pool/` plus the `pool.json` that records
/// names and which ones are active. Adding a wallpaper transcodes it into the pool.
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

    func mov(_ item: PoolItem) -> URL { Self.dir.appendingPathComponent("\(item.id).mov") }
    func thumb(_ item: PoolItem) -> URL { Self.dir.appendingPathComponent("\(item.id).png") }
    var active: [PoolItem] { items.filter(\.active) }

    /// Load `pool.json`, then reconcile against what's actually on disk so files added or
    /// removed out-of-band stay in sync.
    func load() {
        if let data = try? Data(contentsOf: jsonURL),
           let decoded = try? JSONDecoder().decode([PoolItem].self, from: data) {
            items = decoded
        }
        let stems = onDiskStems()
        items.removeAll { !stems.contains($0.id) }                 // drop items whose video vanished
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

    func setActive(_ id: String, _ on: Bool) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].active = on
        save()
    }

    func rename(_ id: String, to name: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].name = name
        save()
    }

    func remove(_ id: String) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: mov(item))
        try? FileManager.default.removeItem(at: thumb(item))
        items.removeAll { $0.id == id }
        save()
    }

    /// Transcode `source` into the pool as a new aerial and return the new item.
    /// Throws if ffmpeg is unavailable or the encode fails.
    func add(source: URL, name: String) async throws -> PoolItem {
        let stem = nextStem()
        let base = Self.dir.appendingPathComponent(stem)
        try await Task.detached(priority: .userInitiated) {
            try AerialTranscoder.makeAerial(from: source, destBase: base)
        }.value
        let item = PoolItem(id: stem, name: name.isEmpty ? "Wallpaper \(stem)" : name, active: true)
        items.append(item)
        items.sort { $0.id < $1.id }
        save()
        return item
    }

    // MARK: Private

    private func onDiskStems() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: Self.dir.path)) ?? []
        return files.filter { $0.hasSuffix(".mov") }.map { String($0.dropLast(4)) }.sorted()
    }

    /// Next two-digit free stem ("07", "08", …).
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
