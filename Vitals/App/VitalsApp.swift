import SwiftUI

@main
struct VitalsApp: App {
    @NSApplicationDelegateAdaptor(VitalsAppDelegate.self) private var appDelegate
    @StateObject private var monitorStore = MonitorStore()

    var body: some Scene {
        let _ = appDelegate.configure(store: monitorStore)

        Settings {
            SettingsView(settings: monitorStore.settings)
                // 设置窗口始终跟随系统外观
        }
        .windowResizability(.contentSize)
        .commands { AppMenuCommands() }
    }
}

// MARK: - Menu Commands

struct AppMenuCommands: Commands {
    @Environment(\.openSettings) private var openSettings

    var body: some Commands {
        CommandGroup(after: .appSettings) {
            Button("存储分析与清理…") { StorageWindowPresenter.shared.open() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .appInfo) {
            Button("关于 Vitals") {
                SettingsWindowPresenter.open(openSettings, tab: .about)
            }

            Divider()

            Button("退出 Vitals") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
    }
}
