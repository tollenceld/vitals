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
    func testStorageAnalysisOpensDirectlyInSpaceMap() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--storage-analysis"]
        app.launch()
        let window = app.windows["Vitals 存储分析与清理"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        XCTAssertTrue(window.buttons["storage.chooseFolder"].isEnabled)
        XCTAssertTrue(window.otherElements["storage.sunburst"].exists)
        XCTAssertTrue(window.otherElements["storage.collector"].exists)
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
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: cpu)
        waitForExpectations(timeout: 5)
        let frame = window.frame
        let headerFrame = cpu.frame
        let footer = window.buttons["设置"]
        let footerFrame = footer.frame

        for _ in 0..<3 {
            cpu.click()
            expectation(for: NSPredicate(format: "value == %@", "已展开"), evaluatedWith: cpu)
            waitForExpectations(timeout: 3)
            expectation(for: NSPredicate { _, _ in window.frame.height > frame.height + 50 }, evaluatedWith: window)
            waitForExpectations(timeout: 3)
            XCTAssertEqual(window.frame.width, frame.width, accuracy: 1)
            XCTAssertEqual(cpu.frame.minY, headerFrame.minY, accuracy: 1)
            XCTAssertGreaterThan(footer.frame.minY, footerFrame.minY)
            XCTAssertTrue(footer.isHittable)
            cpu.click()
            expectation(for: NSPredicate(format: "value == %@", "已收起"), evaluatedWith: cpu)
            waitForExpectations(timeout: 3)
            expectation(for: NSPredicate { _, _ in abs(window.frame.height - frame.height) < 1 }, evaluatedWith: window)
            waitForExpectations(timeout: 3)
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
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: storage)
        waitForExpectations(timeout: 5)
        let frame = window.frame
        storage.click()
        let analysis = window.buttons["storage.openAnalysis"]
        expectation(for: NSPredicate { _, _ in analysis.isHittable && window.frame.height > frame.height }, evaluatedWith: window)
        waitForExpectations(timeout: 3)
        XCTAssertTrue(analysis.isHittable)
        XCTAssertTrue(window.buttons["设置"].isHittable)
        XCTAssertTrue(window.buttons["活动监视器"].isHittable)
        XCTAssertGreaterThan(window.frame.height, frame.height)
        XCTAssertEqual(window.frame.width, frame.width, accuracy: 1)
    }

    // Argument-domain overrides avoid depending on or rewriting saved visibility.
    private var panelArguments: [String] {
        ["--panel-preview",
         "-settings.visibleKinds", "(cpu, gpu, memory, storage, network, battery)",
         "-settings.migration.didAddFanModuleVisibility", "YES",
         "-settings.display.moduleVisible", "NO"]
    }

}
