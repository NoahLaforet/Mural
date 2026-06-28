import Foundation

/// User-tunable behavior. All headline behaviors default ON.
///
/// Decoding is tolerant of missing keys (via `decodeIfPresent`) so adding a new
/// setting in a later version never invalidates an existing `library.json`.
struct MuralSettings: Codable, Equatable {
    var launchAtLogin: Bool = true
    var pauseWhenCovered: Bool = true
    var pauseOnBattery: Bool = true
    var pauseOnLowBattery: Bool = true
    var perDisplay: Bool = true

    /// Global audio mute for video wallpapers (most desktop wallpapers stay silent).
    var globalMuted: Bool = true
    /// Default fit applied to newly added wallpapers.
    var defaultFit: FitMode = .fill

    /// Mirror the active wallpaper onto the lock screen (as a still — macOS won't let a
    /// third-party app render live content into the secure lock context).
    var matchLockScreen: Bool = false
    /// The user's real desktop picture per display (stableID -> path), saved while
    /// `matchLockScreen` is on so we can put them back when it's turned off.
    var savedDesktopImages: [String: String] = [:]

    init() {}

    private enum CodingKeys: String, CodingKey {
        case launchAtLogin, pauseWhenCovered, pauseOnBattery, pauseOnLowBattery
        case perDisplay, globalMuted, defaultFit, matchLockScreen, savedDesktopImages
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let v = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) { launchAtLogin = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .pauseWhenCovered) { pauseWhenCovered = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .pauseOnBattery) { pauseOnBattery = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .pauseOnLowBattery) { pauseOnLowBattery = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .perDisplay) { perDisplay = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .globalMuted) { globalMuted = v }
        if let v = try c.decodeIfPresent(FitMode.self, forKey: .defaultFit) { defaultFit = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .matchLockScreen) { matchLockScreen = v }
        if let v = try c.decodeIfPresent([String: String].self, forKey: .savedDesktopImages) { savedDesktopImages = v }
    }
}
