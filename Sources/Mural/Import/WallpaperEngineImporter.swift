import Foundation

struct SkippedWallpaper: Identifiable {
    let id = UUID()
    let title: String
    let reason: String
}

struct ImportSummary {
    var imported: [Wallpaper] = []
    var skipped: [SkippedWallpaper] = []
}

/// Recursively scans a folder for Wallpaper Engine `project.json` files (Steam app 431960),
/// keeping only the playable `video` and `web` types.
enum WallpaperEngineImporter {
    /// Container formats AVFoundation can't decode on macOS (WE ships some of these).
    static let unsupportedVideoExtensions: Set<String> = ["webm", "mkv", "avi", "flv", "wmv"]

    /// Lean model: decode only what we need so a messy real-world library never fails parsing.
    private struct WEProject: Codable {
        let title: String?
        let type: String?
        let file: String?
        let preview: String?
    }

    /// Resolves a project.json path value against its folder, tolerating Windows-origin
    /// backslashes and stray leading slashes (real WE files use a bare filename, but
    /// hand-edited / exported projects vary).
    private static func resolve(_ raw: String, in folder: URL) -> URL {
        var s = raw.replacingOccurrences(of: "\\", with: "/")
        if s.hasPrefix("/") {
            return URL(fileURLWithPath: s).standardizedFileURL
        }
        while s.hasPrefix("/") { s.removeFirst() }
        return folder.appendingPathComponent(s).standardizedFileURL
    }

    static func scan(root: URL) -> ImportSummary {
        var summary = ImportSummary()
        let fm = FileManager.default
        guard let walker = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return summary }

        for case let url as URL in walker where url.lastPathComponent == "project.json" {
            guard let data = try? Data(contentsOf: url),
                  let proj = try? JSONDecoder().decode(WEProject.self, from: data) else { continue }

            let folder = url.deletingLastPathComponent()
            let title = (proj.title?.isEmpty == false) ? proj.title! : folder.lastPathComponent

            // Resolve preview relative to the project.json's own folder.
            var previewPath: String?
            if let p = proj.preview {
                let pu = resolve(p, in: folder)
                if fm.fileExists(atPath: pu.path) { previewPath = pu.path }
            }

            switch (proj.type ?? "").lowercased() {
            case "video":
                guard let f = proj.file else {
                    summary.skipped.append(.init(title: title, reason: "No video file listed in project.json")); continue
                }
                let media = resolve(f, in: folder)
                guard fm.fileExists(atPath: media.path) else {
                    summary.skipped.append(.init(title: title, reason: "Video file \"\(f)\" missing")); continue
                }
                if unsupportedVideoExtensions.contains(media.pathExtension.lowercased()) {
                    summary.skipped.append(.init(title: title, reason: "\(media.pathExtension.uppercased()) isn't decodable on macOS. Re-encode to .mp4 (H.264/HEVC)."))
                    continue
                }
                summary.imported.append(Wallpaper(
                    title: title, kind: .video, source: media.path,
                    previewPath: previewPath, origin: "Wallpaper Engine"))

            case "web":
                let entry = proj.file ?? "index.html"
                let index = resolve(entry, in: folder)
                guard fm.fileExists(atPath: index.path) else {
                    summary.skipped.append(.init(title: title, reason: "Web entry \"\(entry)\" missing")); continue
                }
                summary.imported.append(Wallpaper(
                    title: title, kind: .web, source: index.path,
                    previewPath: previewPath, origin: "Wallpaper Engine"))

            case "scene":
                summary.skipped.append(.init(title: title, reason: "Scene wallpapers use Wallpaper Engine's proprietary packed format and can't play outside Wallpaper Engine."))
            case "application":
                summary.skipped.append(.init(title: title, reason: "Application wallpapers are compiled Windows binaries and can't run on macOS."))
            default:
                summary.skipped.append(.init(title: title, reason: "Unsupported wallpaper type."))
            }
        }
        summary.imported.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        return summary
    }
}

extension Wallpaper {
    static func videoFile(_ url: URL, fit: FitMode = .fill) -> Wallpaper {
        Wallpaper(title: url.deletingPathExtension().lastPathComponent, kind: .video,
                  source: url.path, fitMode: fit, origin: "Video file")
    }

    static func webURL(_ url: URL) -> Wallpaper {
        Wallpaper(title: url.host ?? url.absoluteString, kind: .web,
                  source: url.absoluteString, isRemote: true, origin: "Web URL")
    }

    static func webFolder(indexHTML url: URL) -> Wallpaper {
        Wallpaper(title: url.deletingLastPathComponent().lastPathComponent, kind: .web,
                  source: url.path, origin: "Web folder")
    }
}
