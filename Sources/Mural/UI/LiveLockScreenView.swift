import SwiftUI

/// Configure the live lock-screen rotation: toggle rotation, set the period, and pick which
/// wallpapers (the "active" ones) cycle. Talks to AppController.
struct LiveLockScreenView: View {
    @ObservedObject var app: AppController
    private let columns = [GridItem(.adaptive(minimum: 190), spacing: 16)]
    private let intervals: [Int] = [5, 15, 30, 60, 120]

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            grid
        }
        .frame(minWidth: 660, minHeight: 480)
    }

    // MARK: Controls

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Toggle("Rotate lock screen", isOn: Binding(
                    get: { app.settings.liveRotationEnabled },
                    set: { app.setRotationEnabled($0) }))
                    .toggleStyle(.switch)

                Picker("Every", selection: Binding(
                    get: { app.settings.rotationMinutes },
                    set: { app.setRotationMinutes($0) })) {
                        ForEach(intervals, id: \.self) { m in
                            Text(m < 60 ? "\(m) min" : "\(m / 60) hr").tag(m)
                        }
                    }
                    .pickerStyle(.menu).fixedSize()
                    .disabled(!app.settings.liveRotationEnabled)

                Spacer()

                Button { app.rotateNow() } label: { Label("Rotate Now", systemImage: "arrow.triangle.2.circlepath") }
                    .disabled(app.activeRotationCount == 0)
                Button { app.addAerialInteractive() } label: { Label("Add Video", systemImage: "plus") }
                    .disabled(!app.ffmpegAvailable)
                    .help(app.ffmpegAvailable ? "Add a video to the rotation (transcoded for the lock screen)."
                                              : "Install ffmpeg (brew install ffmpeg) to add your own videos.")
            }
            Text("Pick \"Mural (Rotating)\" once in System Settings → Wallpaper, then Mural cycles the \(app.activeRotationCount) active wallpaper\(app.activeRotationCount == 1 ? "" : "s") below.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Wallpaper Settings…") { app.openWallpaperSettings() }
                .buttonStyle(.link).font(.caption)
        }
        .padding(12)
    }

    // MARK: Grid

    @ViewBuilder private var grid: some View {
        if app.rotationItems.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "lock.display").font(.system(size: 44)).foregroundStyle(.secondary)
                Text("No live wallpapers yet").font(.title3.weight(.semibold))
                Text("Add a video to build your rotation set.").foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(40)
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(app.rotationItems) { item in
                        PoolCard(item: item,
                                 thumbURL: AerialPool.dir.appendingPathComponent("\(item.id).png"),
                                 onToggle: { app.setRotationActive(item.id, !item.active) },
                                 onRemove: { app.removeAerial(item.id) })
                    }
                }.padding(16)
            }
        }
    }
}

private struct PoolCard: View {
    let item: PoolItem
    let thumbURL: URL
    let onToggle: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                thumb
                    .frame(height: 110).frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(item.active ? Color.accentColor : Color.black.opacity(0.12),
                                      lineWidth: item.active ? 3 : 1))
                    .opacity(item.active ? 1 : 0.5)
                Image(systemName: item.active ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(.white, item.active ? Color.accentColor : Color.gray)
                    .padding(6)
            }
            Text(item.name).lineLimit(1).font(.callout.weight(.medium))
            Text(item.active ? "In rotation" : "Off").font(.caption).foregroundStyle(.secondary)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor)))
        .contentShape(Rectangle())
        .onTapGesture { onToggle() }
        .contextMenu {
            Button(item.active ? "Remove from Rotation" : "Add to Rotation") { onToggle() }
            Divider()
            Button("Delete", role: .destructive) { onRemove() }
        }
    }

    @ViewBuilder private var thumb: some View {
        if let img = NSImage(contentsOf: thumbURL) {
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                LinearGradient(colors: [.indigo.opacity(0.6), .purple.opacity(0.4)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "lock.display").font(.system(size: 26)).foregroundStyle(.white.opacity(0.85))
            }
        }
    }
}
