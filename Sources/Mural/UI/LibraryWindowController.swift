import AppKit
import SwiftUI

/// Hosts the SwiftUI LibraryView in a normal titled window. Because Mural is an
/// accessory (menu-bar) app, we activate explicitly so the window comes forward.
@MainActor
final class LibraryWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let app: AppController

    init(app: AppController) {
        self.app = app
        super.init()
    }

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: MuralRootView(app: app))
            let win = NSWindow(contentViewController: host)
            win.title = "Mural"
            win.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            win.setContentSize(NSSize(width: 780, height: 540))
            win.isReleasedWhenClosed = false
            win.delegate = self
            win.center()
            window = win
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
