import AppKit
import SwiftUI

@MainActor
final class StorageWindowPresenter: NSObject, NSWindowDelegate {
    static let shared = StorageWindowPresenter()
    private var window: NSWindow?
    private let store = StorageAnalysisStore()

    func open() {
        if window == nil {
            let controller = NSHostingController(rootView: StorageAnalysisView(store: store))
            let window = NSWindow(contentViewController: controller)
            window.title = "Vitals 存储分析与清理"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 1080, height: 760))
            window.minSize = NSSize(width: 860, height: 620)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        store.beginIfNeeded()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        !store.isCleaning
    }

    func windowWillClose(_ notification: Notification) {
        store.cancelScan()
    }
}
