import Foundation

/// Curated places to find free live wallpapers. Download an `.mp4` from any of these,
/// then add it with "Add Video File…" (or drop it in a folder and Import it).
struct WallpaperSource {
    let name: String
    let detail: String
    let url: URL
}

enum WallpaperSources {
    static let all: [WallpaperSource] = [
        WallpaperSource(name: "MoeWalls",
                        detail: "Free anime / game live wallpapers (mp4)",
                        url: URL(string: "https://moewalls.com")!),
        WallpaperSource(name: "MyLiveWallpapers",
                        detail: "Free desktop live wallpapers (mp4)",
                        url: URL(string: "https://mylivewallpapers.com")!),
        WallpaperSource(name: "MotionBGS",
                        detail: "Free live wallpapers for desktop & mobile",
                        url: URL(string: "https://motionbgs.com")!),
        WallpaperSource(name: "Pexels Videos",
                        detail: "Free stock video, great for ambient loops",
                        url: URL(string: "https://www.pexels.com/videos/")!),
        WallpaperSource(name: "Pixabay Videos",
                        detail: "Free stock video clips",
                        url: URL(string: "https://pixabay.com/videos/")!),
    ]
}
