import AppKit

extension NSScreen {
    /// The CoreGraphics display id for this screen (valid for the current session).
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// A string id that stays stable across disconnect/reconnect and reboots, so
    /// per-display wallpaper assignments survive. Falls back to the session display id.
    var stableID: String {
        let did = displayID
        if let cfUUID = CGDisplayCreateUUIDFromDisplayID(did)?.takeRetainedValue() {
            return CFUUIDCreateString(nil, cfUUID) as String
        }
        return String(did)
    }

    /// A short human label for menus ("Display 1", "Built-in", etc.).
    var humanName: String {
        if #available(macOS 14.0, *) { return localizedName }
        return "Display \(displayID)"
    }
}
