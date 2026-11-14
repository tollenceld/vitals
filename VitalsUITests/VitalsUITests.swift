import AppKit
import XCTest

final class VitalsUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testAppLaunches() throws {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.exists)
    }
    @MainActor
    func testStorageAnalysisOpensInsideSettingsWithoutAutomaticScanning() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--storage-analysis"]
        app.launch()
        let window = app.windows["Vitals 设置"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        XCTAssertTrue(window.buttons["storage.chooseFolder"].isEnabled)
        XCTAssertTrue(window.descendants(matching: .any)["storage.emptyState"].waitForExistence(timeout: 5))
        XCTAssertFalse(window.buttons["storage.stop"].exists)
        XCTAssertTrue(window.descendants(matching: .any)["storage.collector"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testPanelDisclosuresGrowWindowWithoutMovingTopEdge() throws {
        let app = XCUIApplication()
        app.launchArguments = panelArguments
        app.launch()
        let window = app.windows["Vitals 面板预览"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        let cpu = window.buttons["panel.metric.cpu"]
        XCTAssertTrue(cpu.waitForExistence(timeout: 5))
        XCTAssertTrue(cpu.isHittable)
        let frame = window.frame
        let headerFrame = cpu.frame
        let footer = window.buttons["设置"]
        let footerFrame = footer.frame

        cpu.hover()
        let hoverCapture = XCTAttachment(screenshot: window.screenshot())
        hoverCapture.name = "Neutral glass hover"
        hoverCapture.lifetime = .keepAlways
        add(hoverCapture)

        for _ in 0..<3 {
            cpu.click()
            XCTAssertEqual(cpu.value as? String, "已展开")
            XCTAssertGreaterThan(window.frame.height, frame.height + 50)
            XCTAssertEqual(window.frame.width, frame.width, accuracy: 1)
            XCTAssertEqual(cpu.frame.minY, headerFrame.minY, accuracy: 1)
            XCTAssertGreaterThan(footer.frame.minY, footerFrame.minY)
            XCTAssertTrue(footer.isHittable)
            cpu.click()
            XCTAssertEqual(cpu.value as? String, "已收起")
            XCTAssertEqual(window.frame.height, frame.height, accuracy: 1)
            XCTAssertEqual(cpu.frame.minY, headerFrame.minY, accuracy: 1)
        }
    }

    @MainActor
    func testExpandedStorageGrowsToExposeAnalysisWithoutScrolling() throws {
        let app = XCUIApplication()
        app.launchArguments = panelArguments + ["--panel-preview-light"]
        app.launch()
        let window = app.windows["Vitals 面板预览"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        let storage = window.buttons["panel.metric.storage"]
        XCTAssertTrue(storage.waitForExistence(timeout: 5))
        XCTAssertTrue(storage.isHittable)
        let frame = window.frame
        storage.click()
        let analysis = window.buttons["storage.openAnalysis"]
        XCTAssertTrue(analysis.waitForExistence(timeout: 3))
        XCTAssertTrue(analysis.isHittable)
        XCTAssertTrue(window.buttons["设置"].isHittable)
        XCTAssertTrue(window.buttons["活动监视器"].isHittable)
        XCTAssertGreaterThan(window.frame.height, frame.height)
        XCTAssertEqual(window.frame.width, frame.width, accuracy: 1)
    }

    @MainActor
    func testCPUDetailsUseThreeGroupsWithoutMoreInformation() throws {
        let app = XCUIApplication()
        app.launchArguments = panelArguments
        app.launch()
        let window = app.windows["Vitals 面板预览"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        let cpu = window.buttons["panel.metric.cpu"]
        XCTAssertTrue(cpu.waitForExistence(timeout: 5))
        cpu.click()
        let capture = XCTAttachment(screenshot: window.screenshot())
        capture.name = "CPU detail inspection"
        capture.lifetime = .keepAlways
        add(capture)
        XCTAssertEqual(cpu.value as? String, "已展开")
        for label in ["系统", "用户", "闲置", "负载", "1m", "5m", "15m", "核心", "可用核心", "启动时间"] {
            if label == "负载" {
                XCTAssertTrue(window.staticTexts[label].exists)
            } else {
                XCTAssertTrue(window.descendants(matching: .any)["panel.detail.\(label)"].exists,
                              "Missing CPU detail: \(label)")
            }
        }
        XCTAssertFalse(window.buttons["panel.more.cpu"].exists)
        window.buttons["panel.metric.gpu"].click()
        XCTAssertEqual(cpu.value as? String, "已展开")
        XCTAssertEqual(window.buttons["panel.metric.gpu"].value as? String, "已展开")
        XCTAssertFalse(window.buttons["panel.more.gpu"].exists)
        XCTAssertTrue(window.buttons["设置"].isHittable)
    }

    @MainActor
    func testEveryDetailAndBatteryToolbarRemainAvailable() throws {
        let app = XCUIApplication()
        app.launchArguments = panelArguments
        app.launch()
        let window = app.windows["Vitals 面板预览"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        for kind in ["gpu", "memory", "storage", "network", "battery"] {
            let row = window.buttons["panel.metric.\(kind)"]
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.click()
            XCTAssertEqual(row.value as? String, "已展开")
            if kind == "network" {
                XCTAssertTrue(window.buttons["network.detectPublicIP"].exists)
                XCTAssertFalse(window.staticTexts["network.publicIP"].exists)
            }
            XCTAssertTrue(window.buttons["设置"].isHittable)
            XCTAssertTrue(window.buttons["活动监视器"].isHittable)
            row.click()
            XCTAssertEqual(row.value as? String, "已收起")
        }
    }

    @MainActor
    func testEmptyConfigurationKeepsFooterActions() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--panel-preview", "-settings.visibleKinds", "()",
                               "-settings.migration.didAddFanModuleVisibility", "YES",
                               "-settings.display.moduleVisible", "NO"]
        app.launch()
        let window = app.windows["Vitals 面板预览"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        XCTAssertTrue(window.buttons["设置"].isHittable)
        XCTAssertTrue(window.buttons["活动监视器"].isHittable)
        XCTAssertFalse(window.buttons["panel.metric.battery"].exists)
    }

    @MainActor
    func testNativePopoverGlassAppearances() async throws {
        let app: XCUIApplication
        if let path = ProcessInfo.processInfo.environment["VITALS_UI_TEST_APP"] {
            app = XCUIApplication(url: URL(fileURLWithPath: path))
        } else {
            app = XCUIApplication()
        }
        let backdrop = NSWindow(contentRect: NSScreen.main!.frame, styleMask: .borderless,
                                backing: .buffered, defer: false)
        backdrop.isReleasedWhenClosed = false
        backdrop.ignoresMouseEvents = true
        backdrop.level = .floating
        backdrop.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        defer { backdrop.close() }
        for appearance in ["light", "dark"] {
            backdrop.contentView = GlassTestBackdrop(isDark: appearance == "dark")
            backdrop.orderFrontRegardless()
            app.launchArguments = ["-settings.themePreference", appearance,
                                   "-settings.visibleKinds", "(cpu, gpu, fan, memory, storage, network, battery)",
                                   "-settings.migration.didAddFanModuleVisibility", "YES",
                                   "-settings.display.moduleVisible", "NO"]
            try await launchQAApp(app)
            backdrop.orderFrontRegardless()
            XCTAssertTrue(backdrop.isVisible)
            let status = app.statusItems["Vitals"]
            XCTAssertTrue(status.waitForExistence(timeout: 5))
            status.click()
            let cpu = app.buttons["panel.metric.cpu"]
            XCTAssertTrue(cpu.waitForExistence(timeout: 8))
            let bundleID = ProcessInfo.processInfo.environment["VITALS_UI_TEST_APP"]
                .flatMap { Bundle(url: URL(fileURLWithPath: $0))?.bundleIdentifier } ?? "com.vitals"
            let targetPID = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .first?.processIdentifier ?? -1
            let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
            let popoverLevel = windows.filter {
                ($0[kCGWindowOwnerPID as String] as? Int) == Int(targetPID)
                    && (($0[kCGWindowBounds as String] as? [String: Any])?["Width"] as? Double ?? 0) > 300
            }.compactMap { $0[kCGWindowLayer as String] as? Int }.max()
            if let popoverLevel {
                backdrop.level = NSWindow.Level(rawValue: popoverLevel - 1)
                backdrop.orderFrontRegardless()
            }
            for kind in ["gpu", "memory", "storage", "network", "battery"] {
                XCTAssertTrue(app.buttons["panel.metric.\(kind)"].isHittable)
            }
            let overview = XCTAttachment(screenshot: app.popovers.firstMatch.screenshot())
            overview.name = "Native overview \(appearance)"
            overview.lifetime = .keepAlways
            add(overview)
            cpu.click()
            XCTAssertEqual(cpu.value as? String, "已展开")
            for name in ["系统", "用户", "闲置"] {
                XCTAssertTrue(app.descendants(matching: .any)["panel.detail.\(name)"].exists)
            }
            let expanded = XCTAttachment(screenshot: app.popovers.firstMatch.screenshot())
            expanded.name = "Native CPU expanded \(appearance)"
            expanded.lifetime = .keepAlways
            add(expanded)
            app.terminate()
        }
    }

    @MainActor
    func testDirectDisplayControlsStayAboveNetwork() async throws {
        guard let path = ProcessInfo.processInfo.environment["VITALS_UI_TEST_APP"] else {
            throw XCTSkip("Requires an explicitly built Direct app URL")
        }
        let app = XCUIApplication(url: URL(fileURLWithPath: path))
        app.launchArguments = ["-settings.visibleKinds", "(cpu, gpu, fan, memory, storage, network, battery)",
                               "-settings.migration.didAddFanModuleVisibility", "YES",
                               "-settings.display.moduleVisible", "YES"]
        try await launchQAApp(app)
        let status = app.statusItems["Vitals"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        status.click()
        let display = app.buttons["panel.metric.display"]
        XCTAssertTrue(display.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["panel.metric.fan"].exists)
        XCTAssertLessThan(display.frame.minY, app.buttons["panel.metric.network"].frame.minY)
        display.click()
        XCTAssertEqual(display.value as? String, "已展开")
        XCTAssertTrue(app.buttons["设置"].isHittable)
        display.click()
        app.buttons["panel.metric.fan"].click()
        XCTAssertEqual(app.buttons["panel.metric.fan"].value as? String, "已展开")
        XCTAssertTrue(app.buttons["活动监视器"].isHittable)
        app.terminate()
    }

    @MainActor
    private func launchQAApp(_ app: XCUIApplication) async throws {
        guard let path = ProcessInfo.processInfo.environment["VITALS_UI_TEST_APP"] else {
            app.launch()
            return
        }
        // Xcode only manages the scheme's App Store target. Launch the explicit
        // Direct product with public AppKit, then bind automation to that process.
        if app.state != .notRunning { app.terminate() }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.arguments = app.launchArguments
        configuration.createsNewApplicationInstance = true
        let running = try await NSWorkspace.shared.openApplication(
            at: URL(fileURLWithPath: path), configuration: configuration)
        XCTAssertGreaterThan(running.processIdentifier, 0)
        app.activate()
    }

    // Argument-domain overrides avoid depending on or rewriting saved visibility.
    private var panelArguments: [String] {
        ["--panel-preview",
         "-settings.visibleKinds", "(cpu, gpu, memory, storage, network, battery)",
         "-settings.migration.didAddFanModuleVisibility", "YES",
         "-settings.display.moduleVisible", "NO"]
    }

}

// Controlled backdrops exercise real window-server blur without changing the wallpaper.
@MainActor
private final class GlassTestBackdrop: NSView {
    let isDark: Bool
    init(isDark: Bool) {
        self.isDark = isDark
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ dirtyRect: NSRect) {
        let low = NSColor(white: isDark ? 0.08 : 0.68, alpha: 1)
        let high = NSColor(white: isDark ? 0.32 : 0.98, alpha: 1)
        NSGradient(starting: low, ending: high)?.draw(in: bounds, angle: 35)
        NSColor(white: isDark ? 0.5 : 1, alpha: 0.2).setFill()
        let band = NSBezierPath()
        band.move(to: NSPoint(x: bounds.width * 0.2, y: 0))
        band.line(to: NSPoint(x: bounds.width * 0.45, y: 0))
        band.line(to: NSPoint(x: bounds.width, y: bounds.height))
        band.line(to: NSPoint(x: bounds.width * 0.75, y: bounds.height))
        band.close()
        band.fill()
    }
}
