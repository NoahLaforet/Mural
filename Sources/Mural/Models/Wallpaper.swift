import Foundation

/// What kind of content a wallpaper renders.
enum WallpaperKind: String, Codable {
    case video
    case web
}

/// How the content is scaled to fill its display.
enum FitMode: String, Codable, CaseIterable, Identifiable {
    case fill    // aspect fill, crop to cover (default, looks best for most wallpapers)
    case fit     // aspect fit, letterbox
    case stretch // fill ignoring aspect ratio
    case center  // no scaling

    var id: String { rawValue }
    var label: String {
        switch self {
        case .fill: return "Fill"
        case .fit: return "Fit"
        case .stretch: return "Stretch"
        case .center: return "Center"
        }
    }
}

/// A single wallpaper the user can assign to one or more displays.
struct Wallpaper: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String
    var kind: WallpaperKind

    /// For local content this is a file-system path. For remote web wallpapers it is a URL string.
    var source: String
    /// True when `source` is a remote URL (web wallpapers only).
    var isRemote: Bool = false

    /// Optional thumbnail image path (e.g. a Wallpaper Engine `preview.gif`/`.jpg`).
    var previewPath: String?

    var fitMode: FitMode = .fill
    var muted: Bool = true
    var volume: Double = 0.5

    /// Human label for where this came from: "Wallpaper Engine", "Video file", "Web URL".
    var origin: String?

    var sourceURL: URL? {
        if isRemote { return URL(string: source) }
        return URL(fileURLWithPath: source)
    }

    var previewURL: URL? {
        guard let previewPath else { return nil }
        return URL(fileURLWithPath: previewPath)
    }

    /// Whether the underlying content still exists (remote wallpapers are assumed reachable).
    var isAvailable: Bool {
        if isRemote { return URL(string: source) != nil }
        return FileManager.default.fileExists(atPath: source)
    }
}
