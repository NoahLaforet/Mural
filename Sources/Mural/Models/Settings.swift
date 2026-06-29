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

    /// Rotate the live lock-screen wallpaper through the pool's active items.
    var liveRotationEnabled: Bool = false
    /// Minutes between rotations.
    var rotationMinutes: Int = 30

    init() {}

    private enum CodingKeys: String, CodingKey {
        case launchAtLogin, pauseWhenCovered, pauseOnBattery, pauseOnLowBattery
        case perDisplay, globalMuted, defaultFit, liveRotationEnabled, rotationMinutes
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
        if let v = try c.decodeIfPresent(Bool.self, forKey: .liveRotationEnabled) { liveRotationEnabled = v }
        if let v = try c.decodeIfPresent(Int.self, forKey: .rotationMinutes) { rotationMinutes = v }
    }
}
