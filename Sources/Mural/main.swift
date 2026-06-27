import AppKit

// Entry point. The app's objects are @MainActor; top-level code is nonisolated,
// so assert main-actor isolation for the whole startup (app.run() blocks here,
// keeping `delegate` alive for the process lifetime).
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
