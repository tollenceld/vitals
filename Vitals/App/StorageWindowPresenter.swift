import AppKit

// One shared analysis session lives inside Settings. Existing entry points route
// here instead of creating a second storage window or beginning an implicit scan.
@MainActor
final class StorageWindowPresenter {
    static let shared = StorageWindowPresenter()
    let store = StorageAnalysisStore()

    func open(settings: MonitorSettings) {
        SettingsWindowPresenter.open(settings: settings, tab: .storage)
    }
}
