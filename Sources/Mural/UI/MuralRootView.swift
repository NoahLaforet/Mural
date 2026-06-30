import SwiftUI

/// The single Mural window. One wallpaper collection, a Desktop/Lock Screen segmented
/// control, and a shared rotation bar that drives both surfaces from the same set.
struct MuralRootView: View {
    @ObservedObject var app: AppController

    enum Surface: String, CaseIterable, Identifiable {
        case desktop = "Desktop"
        case lockScreen = "Lock Screen"
        var id: String { rawValue }
    }

    @State private var surface: Surface = .desktop
    @State private var targetKey: String = LibraryStore.allDisplaysKey

    private let columns = [GridItem(.adaptive(minimum: 190), spacing: 16)]
    private let intervals = [5, 15, 30, 60, 120]

    var body: some View {
        VStack(spacing: 0) {
            rotationBar
            Divider()
            toolbar
            Divider()
            content
        }
        .frame(minWidth: 700, minHeight: 540)
        .onAppear { normalizeTarget() }
        .onChange(of: app.settings.perDisplay) { normalizeTarget() }
    }

    // MARK: Rotation bar (shared by both tabs)

    private var rotationBar: some View {
        HStack(spacing: 14) {
            Toggle("Rotate", isOn: Binding(get: { app.settings.liveRotationEnabled },
                                           set: { app.setRotationEnabled($0) }))
                .toggleStyle(.switch)
            Picker("Every", selection: Binding(get: { app.settings.rotationMinutes },
                                               set: { app.setRotationMinutes($0) })) {
                ForEach(intervals, id: \.self) { Text($0 < 60 ? "\($0) min" : "\($0 / 60) hr").tag($0) }
            }.pickerStyle(.menu).fixedSize().disabled(!app.settings.liveRotationEnabled)
            Picker("On", selection: Binding(get: { app.settings.rotationScope },
                                            set: { app.setRotationScope($0) })) {
                ForEach(RotationScope.allCases) { Text($0.label).tag($0) }
            }.pickerStyle(.menu).fixedSize().disabled(!app.settings.liveRotationEnabled)

            Spacer()
            Text(rotationCaption).font(.caption).foregroundStyle(.secondary)
            Button { app.rotateNow() } label: { Label("Rotate Now", systemImage: "arrow.triangle.2.circlepath") }
                .disabled(app.rotationCount == 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    // MARK: Toolbar (surface switch + adds)

    private var toolbar: some View {
        HStack(spacing: 12) {
            Picker("", selection: $surface) {
                ForEach(Surface.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).fixedSize()

            if surface == .desktop && app.settings.perDisplay && app.displays.count > 1 {
                Picker("Apply to", selection: $targetKey) {
                    Text("All Displays").tag(LibraryStore.allDisplaysKey)
                    ForEach(app.displays) { d in Text(d.name).tag(d.stableID) }
                }.pickerStyle(.menu).frame(maxWidth: 200)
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
                .menuStyle(.borderlessButton).fixedSize()
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        if app.wallpapers.isEmpty {
            emptyState
        } else {
            VStack(spacing: 0) {
                if surface == .lockScreen { lockBanner }
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(app.wallpapers) { wp in
                            UnifiedWallpaperCard(
                                wallpaper: wp, surface: surface,
                                isAssigned: surface == .desktop && assignedID == wp.id,
                                onTap: { tap(wp) },
                                onToggleRotation: { app.setInRotation(wp.id, !wp.inRotation) },
                                onAssign: { app.assign(wp.id, toDisplayKey: targetKey) },
                                onRemove: { app.remove(wp.id) })
                        }
                    }.padding(16)
                }
            }
        }
    }

    @ViewBuilder private var lockBanner: some View {
        if !app.lockScreenSupported {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text("Live lock screen isn't available on this Mac.").font(.caption)
                Spacer()
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor))
        } else {
            HStack(spacing: 10) {
                Image(systemName: "lock.display").foregroundStyle(.secondary)
                Text("Pick \u{201C}Mural (Rotating)\u{201D} once in System Settings \u{2192} Wallpaper; your in-rotation wallpapers then play on the lock screen.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Open Wallpaper Settings") { app.openWallpaperSettings() }.font(.caption)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor))
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle.angled").font(.system(size: 48)).foregroundStyle(.secondary)
            Text("No wallpapers yet").font(.title3.weight(.semibold))
            Text("Add a video, a web/shader URL, or import a Wallpaper Engine folder.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(40)
    }

    // MARK: Logic

    private func tap(_ wp: Wallpaper) {
        switch surface {
        case .desktop: app.assign(wp.id, toDisplayKey: targetKey)
        case .lockScreen: app.setInRotation(wp.id, !wp.inRotation)
        }
    }

    private var assignedID: UUID? {
        if app.settings.perDisplay { return app.assignments[targetKey] ?? app.assignments[LibraryStore.allDisplaysKey] }
        return app.assignments[LibraryStore.allDisplaysKey] ?? app.assignments.values.first
    }

    private func normalizeTarget() {
        if !app.settings.perDisplay { targetKey = LibraryStore.allDisplaysKey }
    }

    /// Count caption, flagging when the rotation set has nothing that can play on the lock screen.
    private var rotationCaption: String {
        let n = app.rotationCount
        if app.settings.rotationScope != .desktopOnly && n > 0 && app.lockEligibleCount == 0 {
            return "\(n) in rotation \u{00B7} none lock-eligible"
        }
        return "\(n) in rotation"
    }
}

/// One card that serves both surfaces: on Desktop it assigns; on Lock Screen it toggles
/// rotation membership and shows the aerial-prep state.
private struct UnifiedWallpaperCard: View {
    let wallpaper: Wallpaper
    let surface: MuralRootView.Surface
    let isAssigned: Bool
    let onTap: () -> Void
    let onToggleRotation: () -> Void
    let onAssign: () -> Void
    let onRemove: () -> Void

    // On the lock tab, only an actually-playable (ready) item gets the active badge.
    private var highlighted: Bool {
        surface == .desktop ? isAssigned : (wallpaper.inRotation && wallpaper.lockState == .ready)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Thumbnail(wallpaper: wallpaper)
                    .frame(height: 110).frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(highlighted ? Color.accentColor : Color.black.opacity(0.12),
                                      lineWidth: highlighted ? 3 : 1))
                if highlighted {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.white, Color.accentColor).padding(6)
                }
                if surface == .desktop && wallpaper.inRotation {
                    VStack {
                        Spacer()
                        HStack {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.caption2).padding(4)
                                .background(.thinMaterial, in: Capsule())
                            Spacer()
                        }
                    }.padding(6)
                }
            }
            Text(wallpaper.title).lineLimit(1).font(.callout.weight(.medium))
            footer
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor)))
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
        .contextMenu {
            if surface == .desktop { Button("Set as Desktop") { onAssign() } }
            Button(wallpaper.inRotation ? "Remove from Rotation" : "Add to Rotation") { onToggleRotation() }
            Divider()
            Button("Delete", role: .destructive) { onRemove() }
        }
    }

    @ViewBuilder private var footer: some View {
        if surface == .desktop {
            Label(wallpaper.kind == .video ? "Video" : "Web",
                  systemImage: wallpaper.kind == .video ? "film" : "globe")
                .font(.caption).foregroundStyle(.secondary)
        } else {
            lockFooter
        }
    }

    @ViewBuilder private var lockFooter: some View {
        switch wallpaper.lockState {
        case .transcoding:
            HStack(spacing: 4) { ProgressView().controlSize(.small); Text("Preparing\u{2026}") }
                .font(.caption).foregroundStyle(.secondary)
        case .ready:
            Text(wallpaper.inRotation ? "In rotation" : "Ready").font(.caption).foregroundStyle(.secondary)
        case .unsupported:
            Text(wallpaper.kind == .web ? "Web \u{2014} desktop only" : "Install ffmpeg (brew install ffmpeg)")
                .font(.caption).foregroundStyle(.orange)
        case .stillOnly:
            Text("Web \u{2014} desktop only").font(.caption).foregroundStyle(.secondary)
        case .none:
            Text(wallpaper.canBeLiveAerial ? (wallpaper.inRotation ? "In rotation" : "Tap to add")
                                           : "Web \u{2014} desktop only")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct Thumbnail: View {
    let wallpaper: Wallpaper
    @State private var image: NSImage?
    private static let cache = NSCache<NSString, NSImage>()

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(colors: [.indigo.opacity(0.6), .purple.opacity(0.4)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: wallpaper.kind == .video ? "film" : "globe")
                        .font(.system(size: 28)).foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .task(id: cacheKey) { await load() }
    }

    private var cacheKey: String { wallpaper.lockScreenStem ?? wallpaper.previewPath ?? "" }

    /// Decode off the main thread and cache, so scrolling a grid never blocks on disk IO.
    private func load() async {
        let key = cacheKey
        guard !key.isEmpty else { image = nil; return }
        if let cached = Self.cache.object(forKey: key as NSString) { image = cached; return }
        let stemURL = wallpaper.lockScreenStem.map { AerialPool.dir.appendingPathComponent("\($0).png") }
        let previewPath = wallpaper.previewPath
        let loaded = await Task.detached { () -> NSImage? in
            if let stemURL, let img = NSImage(contentsOf: stemURL) { return img }
            if let previewPath, let img = NSImage(contentsOfFile: previewPath) { return img }
            return nil
        }.value
        if let loaded {
            Self.cache.setObject(loaded, forKey: key as NSString)
            image = loaded
        }
    }
}
