import AppKit
import SwiftUI

/// The menu-bar icon and its menu, rebuilt on each open so toggle states stay live.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let app: AppController
    private var libraryWC: LibraryWindowController?
    private var liveWindow: NSWindow?

    init(app: AppController) {
        self.app = app
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "photo.on.rectangle.angled",
                                   accessibilityDescription: "Mural")
            button.image?.isTemplate = true
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) { rebuild(menu) }

    // MARK: Menu construction

    private func rebuild(_ menu: NSMenu) {
        menu.removeAllItems()

        add(menu, "Open Library…", #selector(openLibrary), key: "l")
        add(menu, "Live Lock Screen…", #selector(openLiveLock))
        menu.addItem(.separator())

        add(menu, "Add Video File…", #selector(addVideo))
        add(menu, "Add Web URL…", #selector(addWebURL))
        add(menu, "Import Wallpaper Engine Folder…", #selector(importWE))

        let more = NSMenuItem(title: "Get More Wallpapers", action: nil, keyEquivalent: "")
        more.submenu = wallpaperSourcesSubmenu()
        menu.addItem(more)
        menu.addItem(.separator())

        add(menu, app.isPausedByUser ? "Resume Wallpapers" : "Pause Wallpapers", #selector(togglePause))
        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Settings", action: nil, keyEquivalent: "")
        settings.submenu = settingsSubmenu()
        menu.addItem(settings)
        menu.addItem(.separator())

        add(menu, "Quit Mural", #selector(quit), key: "q")
    }

    private func settingsSubmenu() -> NSMenu {
        let m = NSMenu()
        check(m, "Launch at Login", app.settings.launchAtLogin, #selector(toggleLogin))
        check(m, "Pause on Battery", app.settings.pauseOnBattery, #selector(togglePauseBattery))
        check(m, "Pause on Low Battery", app.settings.pauseOnLowBattery, #selector(togglePauseLowBattery))
        check(m, "Pause When Covered", app.settings.pauseWhenCovered, #selector(togglePauseCovered))
        check(m, "Per-Display Wallpapers", app.settings.perDisplay, #selector(togglePerDisplay))
        m.addItem(.separator())
        check(m, "Mute Audio", app.settings.globalMuted, #selector(toggleMute))
        m.addItem(.separator())
        check(m, "Rotate Lock Screen", app.settings.liveRotationEnabled, #selector(toggleRotation))
        return m
    }

    private func wallpaperSourcesSubmenu() -> NSMenu {
        let m = NSMenu()
        for src in WallpaperSources.all {
            let item = NSMenuItem(title: src.name, action: #selector(openSource(_:)), keyEquivalent: "")
            item.target = self
            item.toolTip = src.detail
            item.representedObject = src.url
            m.addItem(item)
        }
        m.addItem(.separator())
        let tip = NSMenuItem(title: "Download an .mp4, then “Add Video File…”", action: nil, keyEquivalent: "")
        tip.isEnabled = false
        m.addItem(tip)
        return m
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    private func check(_ menu: NSMenu, _ title: String, _ on: Bool, _ action: Selector) {
        let item = add(menu, title, action)
        item.state = on ? .on : .off
    }

    // MARK: Actions

    @objc func openLibrary() {
        if libraryWC == nil { libraryWC = LibraryWindowController(app: app) }
        libraryWC?.show()
    }

    @objc private func addVideo() { app.addVideoInteractive() }
    @objc private func addWebURL() { app.addWebURLInteractive() }
    @objc private func importWE() { app.importWallpaperEngineInteractive() }

    @objc private func openSource(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func togglePause() { app.togglePaused() }
    @objc private func toggleLogin() { app.setLaunchAtLogin(!app.settings.launchAtLogin) }
    @objc private func togglePauseBattery() { app.setPauseOnBattery(!app.settings.pauseOnBattery) }
    @objc private func togglePauseLowBattery() { app.setPauseOnLowBattery(!app.settings.pauseOnLowBattery) }
    @objc private func togglePauseCovered() { app.setPauseWhenCovered(!app.settings.pauseWhenCovered) }
    @objc private func togglePerDisplay() { app.setPerDisplay(!app.settings.perDisplay) }
    @objc private func toggleMute() { app.setMuted(!app.settings.globalMuted) }
    @objc private func toggleRotation() { app.setRotationEnabled(!app.settings.liveRotationEnabled) }

    @objc func openLiveLock() {
        if liveWindow == nil {
            let host = NSHostingController(rootView: LiveLockScreenView(app: app))
            let win = NSWindow(contentViewController: host)
            win.title = "Live Lock Screen"
            win.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            win.setContentSize(NSSize(width: 720, height: 520))
            win.isReleasedWhenClosed = false
            win.center()
            liveWindow = win
        }
        NSApp.activate(ignoringOtherApps: true)
        liveWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func quit() {
        app.teardown()
        NSApp.terminate(nil)
    }
}
