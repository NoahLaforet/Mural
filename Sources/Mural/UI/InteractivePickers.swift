import AppKit
import UniformTypeIdentifiers

/// Panel/alert flows shared by the menu bar and the library window.
extension AppController {
    func addVideoInteractive() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a video to use as a wallpaper (.mp4 / .mov)."
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url { addVideoFile(url) }
    }

    func addWebURLInteractive() {
        let alert = NSAlert()
        alert.messageText = "Add a Web Wallpaper"
        alert.informativeText = "Enter a URL (a web page, a WebGL/shader page, or a local index.html path)."
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = "https://…"
        alert.accessoryView = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if FileManager.default.fileExists(atPath: text) {
            addWebFolder(indexHTML: URL(fileURLWithPath: text))
        } else if let url = URL(string: text), let scheme = url.scheme, scheme.hasPrefix("http") {
            addWebURL(url)
        } else {
            presentError("That doesn't look like a URL or a file path.")
        }
    }

    func importWallpaperEngineInteractive() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a Wallpaper Engine folder (e.g. steamapps/workshop/content/431960)."
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let summary = importWallpaperEngineFolder(url)
        let alert = NSAlert()
        alert.messageText = "Imported \(summary.imported.count) wallpaper\(summary.imported.count == 1 ? "" : "s")"
        var info = summary.imported.isEmpty
            ? "No playable video or web wallpapers were found in that folder."
            : "Added \(summary.imported.count) to your library."
        if !summary.skipped.isEmpty {
            info += "\n\nSkipped \(summary.skipped.count) (scene/application or unsupported formats)."
        }
        alert.informativeText = info
        alert.addButton(withTitle: "OK")
        if !summary.imported.isEmpty { alert.addButton(withTitle: "Open Library") }
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn { onRequestOpenLibrary?() }
    }

    /// Pick a video and add it to the lock-screen rotation pool (transcoded).
    func addAerialInteractive() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a video to add to the lock-screen rotation."
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let name = url.deletingPathExtension().lastPathComponent
        Task { await addAerial(from: url, name: name) }
    }

    func presentAerialError(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Couldn't add that wallpaper"
        if case AerialTranscoder.TranscodeError.ffmpegMissing = error {
            alert.informativeText = "ffmpeg is required to prepare videos for the lock screen.\nInstall it with: brew install ffmpeg"
        } else {
            alert.informativeText = "\(error)"
        }
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func presentError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Couldn't add that"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
