// Dev tool: print the largest on-screen window id owned by a given app, with its
// layer + bounds. Pair with `screencapture -l<id>`. Usage:
//   xcrun swift capture_window.swift <AppName>
import Cocoa

let owner = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Mural"

guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
    print("NO_LIST"); exit(1)
}
var best: (id: CGWindowID, area: CGFloat, layer: Int, b: [String: CGFloat])?
for w in list {
    guard (w[kCGWindowOwnerName as String] as? String) == owner,
          let id = w[kCGWindowNumber as String] as? CGWindowID,
          let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
    let area = (b["Width"] ?? 0) * (b["Height"] ?? 0)
    let layer = (w[kCGWindowLayer as String] as? Int) ?? 0
    if best == nil || area > best!.area { best = (id, area, layer, b) }
}
guard let c = best else { print("NO_WINDOW_FOR \(owner)"); exit(2) }
let desktopLevel = Int(CGWindowLevelForKey(.desktopWindow))
print("id=\(c.id) layer=\(c.layer) desktopLevel=\(desktopLevel) " +
      "bounds=\(Int(c.b["X"] ?? 0)),\(Int(c.b["Y"] ?? 0)),\(Int(c.b["Width"] ?? 0))x\(Int(c.b["Height"] ?? 0))")
