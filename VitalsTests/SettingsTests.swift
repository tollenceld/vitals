//
//  SettingsTests.swift
//  VitalsTests
//

import Foundation
import Testing
@testable import Vitals

struct SettingsTests {
    @Test func defaultThemePreference() {
        let suiteName = "VitalsTests.settings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = MonitorSettings(defaults: defaults)
        #expect(settings.themePreference == .system)
    }

    @Test func displayModuleIsHiddenByDefault() {
        let defaults = UserDefaults(suiteName: "displayModuleIsHiddenByDefault")!
        defaults.removePersistentDomain(forName: "displayModuleIsHiddenByDefault")

        let settings = MonitorSettings(defaults: defaults)

        #expect(!settings.displayModuleVisible)
    }

    @Test func displayModuleVisibilityAcceptsBooleanStrings() {
        let suiteName = "VitalsTests.display.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("YES", forKey: "settings.display.moduleVisible")
        #expect(MonitorSettings(defaults: defaults).displayModuleVisible)
        defaults.set("NO", forKey: "settings.display.moduleVisible")
        #expect(!MonitorSettings(defaults: defaults).displayModuleVisible)
    }

    @Test func codexQuotaMenuBarDisplayIsEnabledByDefault() {
        let suiteName = "codexQuotaMenuBarDisplayIsEnabledByDefault"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let settings = MonitorSettings(defaults: defaults)

        #expect(settings.showCodexQuotaInMenuBar)
    }

#if DIRECT_DISTRIBUTION
    @Test func fanModuleIsVisibleForExistingVisibilitySettingsAfterMigration() {
        let suiteName = "fanModuleIsVisibleForExistingVisibilitySettingsAfterMigration"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defaults.set([MonitorKind.cpu.rawValue], forKey: "settings.visibleKinds")

        let settings = MonitorSettings(defaults: defaults)

        #expect(settings.isVisible(.cpu))
        #expect(settings.isVisible(.fan))
    }
#endif

    @Test func visibilityToggle() {
        let suiteName = "VitalsTests.settings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = MonitorSettings(defaults: defaults)
        settings.setVisible(false, for: .cpu)
        #expect(!settings.isVisible(.cpu))
        settings.setVisible(true, for: .cpu)
        #expect(settings.isVisible(.cpu))
    }
}
