import AppKit
import AVFoundation

/// Seamlessly loops a local video as a wallpaper using AVQueuePlayer + AVPlayerLooper.
final class VideoWallpaperRenderer: NSObject, WallpaperRenderer {
    let view: NSView

    private let playerView: PlayerLayerView
    private let queuePlayer: AVQueuePlayer
    // AVPlayerLooper MUST be retained for the loop to keep working.
    private var looper: AVPlayerLooper?

    init(url: URL, fit: FitMode, muted: Bool, volume: Double) {
        let asset = AVURLAsset(url: url)
        let templateItem = AVPlayerItem(asset: asset)

        let player = AVQueuePlayer()
        player.isMuted = muted
        player.volume = Float(volume)
        player.automaticallyWaitsToMinimizeStalling = false
        player.actionAtItemEnd = .none
        // A wallpaper must never keep the display awake, or it wrecks battery and sleep.
        player.preventsDisplaySleepDuringVideoPlayback = false
        queuePlayer = player
        looper = AVPlayerLooper(player: player, templateItem: templateItem)

        playerView = PlayerLayerView()
        view = playerView
        super.init()

        playerView.playerLayer.player = player
        apply(fit: fit)
    }

    func play() { queuePlayer.play() }

    func pause() { queuePlayer.pause() }

    func teardown() {
        queuePlayer.pause()
        looper?.disableLooping()
        looper = nil
        queuePlayer.removeAllItems()
        playerView.playerLayer.player = nil
    }

    func apply(fit: FitMode) {
        playerView.playerLayer.videoGravity = fit.videoGravity
    }

    func setMuted(_ muted: Bool) { queuePlayer.isMuted = muted }

    func setVolume(_ volume: Double) { queuePlayer.volume = Float(max(0, min(1, volume))) }
}

/// A layer-backed view whose backing layer IS the AVPlayerLayer, so it resizes for free.
private final class PlayerLayerView: NSView {
    let playerLayer = AVPlayerLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
        playerLayer.backgroundColor = NSColor.black.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func makeBackingLayer() -> CALayer { playerLayer }
}

extension FitMode {
    var videoGravity: AVLayerVideoGravity {
        switch self {
        case .fill: return .resizeAspectFill
        case .fit, .center: return .resizeAspect
        case .stretch: return .resize
        }
    }
}
