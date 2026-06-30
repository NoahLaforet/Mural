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

/// Lock-screen readiness for a wallpaper. A live aerial needs a transcoded 10-bit clip;
/// web wallpapers can't be live aerials, and videos need ffmpeg to prepare.
enum LockState: String, Codable {
    case none          // not prepared for the lock screen
    case transcoding   // being prepared
    case ready         // a live aerial clip exists
    case stillOnly     // web — can't be a live aerial
    case unsupported   // video but ffmpeg is unavailable
}

/// A single wallpaper. The one source of truth for both surfaces: the desktop renders it
/// live (video/web), and — when `inRotation` and prepared — the lock screen plays its
/// transcoded aerial (`lockScreenStem`).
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

    /// Member of the shared rotation set that feeds both the desktop and the lock screen.
    var inRotation: Bool = false
    /// Stem of the prepared `<stem>.mov`/`<stem>.png` aerial in the pool (nil = not yet transcoded).
    var lockScreenStem: String?
    /// Lock-screen readiness.
    var lockState: LockState = .none

    init(id: UUID = UUID(), title: String, kind: WallpaperKind, source: String,
         isRemote: Bool = false, previewPath: String? = nil, fitMode: FitMode = .fill,
         muted: Bool = true, volume: Double = 0.5, origin: String? = nil,
         inRotation: Bool = false, lockScreenStem: String? = nil, lockState: LockState = .none) {
        self.id = id; self.title = title; self.kind = kind; self.source = source
        self.isRemote = isRemote; self.previewPath = previewPath; self.fitMode = fitMode
        self.muted = muted; self.volume = volume; self.origin = origin
        self.inRotation = inRotation; self.lockScreenStem = lockScreenStem; self.lockState = lockState
    }

    // Explicit, tolerant decoding so adding fields never invalidates an existing library.json
    // (synthesized Decodable does NOT default missing keys). title/kind/source stay required.
    private enum CodingKeys: String, CodingKey {
        case id, title, kind, source, isRemote, previewPath, fitMode, muted, volume, origin
        case inRotation, lockScreenStem, lockState
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        title = try c.decode(String.self, forKey: .title)
        kind = try c.decode(WallpaperKind.self, forKey: .kind)
        source = try c.decode(String.self, forKey: .source)
        isRemote = (try? c.decodeIfPresent(Bool.self, forKey: .isRemote)) ?? false
        previewPath = try? c.decodeIfPresent(String.self, forKey: .previewPath)
        fitMode = (try? c.decodeIfPresent(FitMode.self, forKey: .fitMode)) ?? .fill
        muted = (try? c.decodeIfPresent(Bool.self, forKey: .muted)) ?? true
        volume = (try? c.decodeIfPresent(Double.self, forKey: .volume)) ?? 0.5
        origin = try? c.decodeIfPresent(String.self, forKey: .origin)
        inRotation = (try? c.decodeIfPresent(Bool.self, forKey: .inRotation)) ?? false
        lockScreenStem = try? c.decodeIfPresent(String.self, forKey: .lockScreenStem)
        lockState = (try? c.decodeIfPresent(LockState.self, forKey: .lockState)) ?? .none
    }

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

    /// Only local videos can become a live lock-screen aerial.
    var canBeLiveAerial: Bool { kind == .video && !isRemote }
}
