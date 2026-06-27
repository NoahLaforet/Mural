import SwiftUI

/// Grid of wallpapers with per-display assignment. Talks to AppController.
struct LibraryView: View {
    @ObservedObject var app: AppController
    @State private var targetKey: String = LibraryStore.allDisplaysKey

    private let columns = [GridItem(.adaptive(minimum: 190), spacing: 16)]

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            content
        }
        .frame(minWidth: 640, minHeight: 420)
        .onAppear { normalizeTarget() }
        .onChange(of: app.settings.perDisplay) { _ in normalizeTarget() }
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: 12) {
            if app.settings.perDisplay && app.displays.count > 1 {
                Picker("Apply to", selection: $targetKey) {
                    Text("All Displays").tag(LibraryStore.allDisplaysKey)
                    ForEach(app.displays) { d in Text(d.name).tag(d.stableID) }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: 240)
            } else {
                Label("All Displays", systemImage: "display").foregroundStyle(.secondary)
            }

            Spacer()

            Button { app.addVideoInteractive() } label: { Label("Video", systemImage: "film") }
            Button { app.addWebURLInteractive() } label: { Label("Web", systemImage: "globe") }
            Button { app.importWallpaperEngineInteractive() } label: { Label("Import WE", systemImage: "square.and.arrow.down") }
            Menu {
                ForEach(WallpaperSources.all, id: \.name) { src in
                    Button(src.name) { NSWorkspace.shared.open(src.url) }
                }
            } label: { Label("Find More", systemImage: "safari") }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(12)
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        if app.wallpapers.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(app.wallpapers) { wp in
                        WallpaperCard(
                            wallpaper: wp,
                            isAssigned: assignedID == wp.id,
                            onAssign: { app.assign(wp.id, toDisplayKey: targetKey) },
                            onRemove: { app.remove(wp.id) }
                        )
                    }
                }
                .padding(16)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 48)).foregroundStyle(.secondary)
            Text("No wallpapers yet").font(.title3.weight(.semibold))
            Text("Add a video, a web/shader URL, or import a Wallpaper Engine folder.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    private var assignedID: UUID? {
        if app.settings.perDisplay { return app.assignments[targetKey] ?? app.assignments[LibraryStore.allDisplaysKey] }
        return app.assignments[LibraryStore.allDisplaysKey] ?? app.assignments.values.first
    }

    private func normalizeTarget() {
        if !app.settings.perDisplay { targetKey = LibraryStore.allDisplaysKey }
    }
}

private struct WallpaperCard: View {
    let wallpaper: Wallpaper
    let isAssigned: Bool
    let onAssign: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Thumbnail(wallpaper: wallpaper)
                    .frame(height: 110)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(isAssigned ? Color.accentColor : Color.black.opacity(0.12),
                                          lineWidth: isAssigned ? 3 : 1)
                    )
                if isAssigned {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.white, Color.accentColor)
                        .padding(6)
                }
            }
            Text(wallpaper.title).lineLimit(1).font(.callout.weight(.medium))
            HStack {
                Label(wallpaper.kind == .video ? "Video" : "Web",
                      systemImage: wallpaper.kind == .video ? "film" : "globe")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if !wallpaper.isAvailable {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).help("Source file is missing")
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor)))
        .contentShape(Rectangle())
        .onTapGesture { onAssign() }
        .contextMenu {
            Button("Apply") { onAssign() }
            Divider()
            Button("Remove", role: .destructive) { onRemove() }
        }
    }
}

private struct Thumbnail: View {
    let wallpaper: Wallpaper

    var body: some View {
        if let path = wallpaper.previewPath, let img = NSImage(contentsOfFile: path) {
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                LinearGradient(colors: [.indigo.opacity(0.6), .purple.opacity(0.4)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: wallpaper.kind == .video ? "film" : "globe")
                    .font(.system(size: 28)).foregroundStyle(.white.opacity(0.85))
            }
        }
    }
}
