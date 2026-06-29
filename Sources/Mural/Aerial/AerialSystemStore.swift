import AppKit

/// Talks to macOS's per-user aerial wallpaper store
/// (`~/Library/Application Support/com.apple.wallpaper/aerials`). This is the path the
/// Tahoe wallpaper picker actually reads (the documented `/Library/.../idleassetsd` path is
/// ignored on 26), and it's owned by the user, so no admin rights are needed.
///
/// Mural registers one fixed "Mural (Rotating)" aerial; the RotationController swaps the
/// video file behind it. The user selects that aerial once in System Settings.
enum AerialSystemStore {
    // Fixed, recognizable ids so Mural can manage its own entries idempotently.
    static let categoryID = "DECAF000-0000-4000-8000-000000000001"
    static let subcategoryID = "DECAF000-0000-4000-8000-000000000002"
    static let rotatingAssetID = "DECAF000-0000-4000-8000-000000000003"
    static let rotatingName = "Mural (Rotating)"

    static var aerialsDir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.apple.wallpaper/aerials", isDirectory: true)
    }
    static var videosDir: URL { aerialsDir.appendingPathComponent("videos", isDirectory: true) }
    static var thumbsDir: URL { aerialsDir.appendingPathComponent("thumbnails", isDirectory: true) }
    static var manifestFile: URL { aerialsDir.appendingPathComponent("manifest/entries.json") }

    static var isSupported: Bool { FileManager.default.fileExists(atPath: manifestFile.path) }

    private static var rotatingVideo: URL { videosDir.appendingPathComponent("\(rotatingAssetID).mov") }
    private static var rotatingThumb: URL { thumbsDir.appendingPathComponent("\(rotatingAssetID).png") }

    /// Ensure the Mural category + the "Mural (Rotating)" asset exist in the manifest.
    /// `seedVideo`/`seedThumb` provide the initial frame so the picker has something to show.
    static func ensureRotatingAsset(seedVideo: URL?, seedThumb: URL?) {
        guard isSupported, var manifest = readManifest() else { return }
        try? FileManager.default.createDirectory(at: videosDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: thumbsDir, withIntermediateDirectories: true)

        if let seedVideo, !FileManager.default.fileExists(atPath: rotatingVideo.path) {
            try? FileManager.default.copyItem(at: seedVideo, to: rotatingVideo)
        }
        if let seedThumb, !FileManager.default.fileExists(atPath: rotatingThumb.path) {
            try? FileManager.default.copyItem(at: seedThumb, to: rotatingThumb)
        }

        var assets = manifest["assets"] as? [[String: Any]] ?? []
        var cats = manifest["categories"] as? [[String: Any]] ?? []
        let thumbURL = "file://\(rotatingThumb.path)"
        let videoURL = "file://\(rotatingVideo.path)"

        if !cats.contains(where: { $0["id"] as? String == categoryID }) {
            cats.append([
                "id": categoryID, "localizedNameKey": "Mural", "preferredOrder": 99,
                "localizedDescriptionKey": "Live wallpapers managed by Mural",
                "representativeAssetID": rotatingAssetID,
                "subcategories": [[
                    "id": subcategoryID, "localizedNameKey": "Mural", "preferredOrder": 0,
                    "localizedDescriptionKey": "Live wallpapers managed by Mural",
                    "representativeAssetID": rotatingAssetID, "previewImage": thumbURL,
                ]],
            ])
        }
        if !assets.contains(where: { $0["id"] as? String == rotatingAssetID }) {
            assets.append([
                "id": rotatingAssetID, "accessibilityLabel": rotatingName, "localizedNameKey": rotatingName,
                "shotID": "CUSTOM_" + rotatingAssetID.replacingOccurrences(of: "-", with: "_"),
                "pointsOfInterest": [:], "showInTopLevel": true, "includeInShuffle": false,
                "preferredOrder": 0, "previewImage": thumbURL, "url-4K-SDR-240FPS": videoURL,
                "categories": [categoryID], "subcategories": [subcategoryID],
            ])
        }
        manifest["assets"] = assets
        manifest["categories"] = cats
        writeManifest(manifest)
    }

    /// Swap the video (and thumbnail) behind the rotating aerial, then reload the agent so
    /// the lock screen/desktop picks up the new clip.
    static func setRotatingVideo(_ mov: URL, thumb: URL?) {
        guard isSupported else { return }
        try? FileManager.default.removeItem(at: rotatingVideo)
        try? FileManager.default.copyItem(at: mov, to: rotatingVideo)
        if let thumb, FileManager.default.fileExists(atPath: thumb.path) {
            try? FileManager.default.removeItem(at: rotatingThumb)
            try? FileManager.default.copyItem(at: thumb, to: rotatingThumb)
        }
        reloadAgent()
    }

    /// Restart the wallpaper/idle daemons so manifest + file changes take effect.
    static func reloadAgent() {
        for tool in ["WallpaperAgent", "idleassetsd"] {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            p.arguments = [tool]
            p.standardError = Pipe(); p.standardOutput = Pipe()
            try? p.run(); p.waitUntilExit()
        }
    }

    /// Open System Settings to the Wallpaper pane so the user can pick "Mural (Rotating)".
    static func openWallpaperSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Manifest IO

    private static func readManifest() -> [String: Any]? {
        guard let data = try? Data(contentsOf: manifestFile),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj
    }

    private static func writeManifest(_ obj: [String: Any]) {
        // Back up the pristine manifest once before Mural's first edit.
        let backup = manifestFile.appendingPathExtension("mural-bak")
        if !FileManager.default.fileExists(atPath: backup.path) {
            try? FileManager.default.copyItem(at: manifestFile, to: backup)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted]) else { return }
        try? data.write(to: manifestFile, options: .atomic)
    }
}
