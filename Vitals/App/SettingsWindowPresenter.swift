import AppKit
import SwiftUI
import OSLog

@MainActor
enum SettingsWindowPresenter {
    static let selectedTabDefaultsKey = "settings.selectedTab"

    private static weak var settingsWindow: NSWindow?
    private static var ownedSettingsWindow: NSWindow?
    private static var pendingFocus = false
    private static let lifecycle = SettingsWindowLifecycle()

    static func open(_ openSettings: OpenSettingsAction, tab: SettingsTab? = nil) {
        AppLogger.settings.info("Opening settings window")
        if StorageWindowPresenter.shared.store.isCleaning {
            if let window = settingsWindow { focus(window) }
            return
        }
        if let tab {
            UserDefaults.standard.set(tab.rawValue, forKey: selectedTabDefaultsKey)
        }

        if let window = settingsWindow {
            focus(window)
            return
        }

        pendingFocus = true
        NSApp.activate(ignoringOtherApps: true)
        openSettings()
    }

    static func open(settings: MonitorSettings, tab: SettingsTab? = nil) {
        AppLogger.settings.info("Opening owned settings window")
        if StorageWindowPresenter.shared.store.isCleaning {
            if let window = settingsWindow ?? ownedSettingsWindow { focus(window) }
            return
        }
        if let tab {
            UserDefaults.standard.set(tab.rawValue, forKey: selectedTabDefaultsKey)
        }

        if let window = settingsWindow ?? ownedSettingsWindow {
            focus(window)
            return
        }

        let controller = NSHostingController(rootView: SettingsView(settings: settings))
        // Give the split-view host a real proposal before attaching it. Querying
        // fittingSize before a window exists can place flexible content offscreen.
        controller.sizingOptions = []
        controller.view.frame = NSRect(x: 0, y: 0, width: 780, height: 600)

        let window = NSWindow(contentViewController: controller)
        window.title = "Vitals 设置"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.delegate = lifecycle

        window.setContentSize(NSSize(width: 780, height: 600))
        controller.view.layoutSubtreeIfNeeded()
        window.center()

        ownedSettingsWindow = window
        register(window)
        focus(window)
    }

    static func register(_ window: NSWindow) {
        AppLogger.settings.info("Registering settings window")
        settingsWindow = window
        window.title = "Vitals 设置"

        if pendingFocus {
            pendingFocus = false
            focus(window)
        }
    }

    private static func focus(_ window: NSWindow) {
        AppLogger.settings.debug("Focusing settings window")
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }
}


private final class SettingsWindowLifecycle: NSObject, NSWindowDelegate {
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        !StorageWindowPresenter.shared.store.isCleaning
    }

    func windowWillClose(_ notification: Notification) {
        StorageWindowPresenter.shared.store.cancelScan()
    }
}
