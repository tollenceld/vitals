import AppKit
import Combine
import SwiftUI

@MainActor
final class VitalsAppDelegate: NSObject, NSApplicationDelegate {
    private var statusBarController: StatusBarController?
    private var panelPreviewWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(CommandLine.arguments.contains("--panel-preview") ? .regular : .accessory)
        if CommandLine.arguments.contains("--monitor-panel") {
            statusBarController?.presentPanel()
        }
        if CommandLine.arguments.contains("--storage-analysis") {
            StorageWindowPresenter.shared.open()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func configure(store: MonitorStore) {
        if statusBarController == nil {
            statusBarController = StatusBarController(store: store)
        }
        // A native host for visual inspection uses the same live panel, no mock data.
        if CommandLine.arguments.contains("--panel-preview"), panelPreviewWindow == nil {
            NSApp.setActivationPolicy(.regular)
            store.setPanelVisible(true)
            let height = panelHeight(for: store, screen: NSScreen.main)
            let controller = NSHostingController(rootView: StatusBarPanelHost(
                store: store,
                initialHeight: height,
                maximumHeight: availablePanelHeight(on: NSScreen.main),
                colorSchemeOverride: CommandLine.arguments.contains("--panel-preview-light") ? .light : nil,
                openSettings: { SettingsWindowPresenter.open(settings: store.settings) },
                contentHeightChanged: { [weak self] height in
                    DispatchQueue.main.async { [weak self] in
                        guard let window = self?.panelPreviewWindow else { return }
                        let size = window.frameRect(forContentRect: NSRect(
                            origin: .zero, size: NSSize(width: MonitorConstants.panelWidth, height: height)
                        )).size
                        guard window.frame.size != size else { return }
                        // Preserve the top edge, exactly as a menu-bar popover does.
                        let frame = NSRect(x: window.frame.minX, y: window.frame.maxY - size.height,
                                           width: size.width, height: size.height)
                        window.setFrame(frame, display: true, animate: false)
                    }
                }
            ))
            controller.sizingOptions = []
            let window = NSWindow(contentViewController: controller)
            window.title = "Vitals 面板预览"
            window.styleMask = [.titled, .closable]
            window.setContentSize(NSSize(width: MonitorConstants.panelWidth, height: height))
            window.isReleasedWhenClosed = false
            window.center()
            if let screen = NSScreen.main {
                window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: screen.visibleFrame.maxY - 24))
            }
            window.makeKeyAndOrderFront(nil)
            panelPreviewWindow = window
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

@MainActor
private final class StatusBarController: NSObject, NSPopoverDelegate {
    private let store: MonitorStore
    private let statusItem: NSStatusItem
    #if DIRECT_DISTRIBUTION
    private let codexQuotaMonitor = CodexQuotaMonitor()
    private let menuBarSystemMonitor = MenuBarSystemMetricsMonitor()
    #endif
    private let popover = NSPopover()
    private var cancellables: Set<AnyCancellable> = []
    private var hostingController: NSHostingController<StatusBarPanelHost>?
    private var appearanceObservation: NSKeyValueObservation?
    private var observedDarkMode: Bool?
    private var presentationID = UUID()
    private var pendingResize: DispatchWorkItem?
    #if DIRECT_DISTRIBUTION
    private var renderedCPUGaugeStep: Int?
    private var renderedGPUGaugeStep: Int?
    private var renderedMemoryGaugeStep: Int?
    private var renderedQuotaGauge: CodexQuotaGaugeState?
    private var renderedDarkMode: Bool?
    private var hasRenderedStatusImage = false
    #endif
    private lazy var contextMenu = makeContextMenu()

    init(store: MonitorStore) {
        self.store = store
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        super.init()

        configureStatusItem()
        configurePopover()
        observeStore()
        #if DIRECT_DISTRIBUTION
        menuBarSystemMonitor.start()
        codexQuotaMonitor.setEnabled(true)
        #endif
        updateStatusButton()
    }

    func presentPanel() {
        guard let button = statusItem.button else { return }
        showPopover(from: button)
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(togglePopover(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.imagePosition = .imageOnly
        button.title = ""
        button.setAccessibilityLabel("Vitals")
        button.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        button.toolTip = "Vitals"
        appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self, let button = self.statusItem.button else { return }
                let darkMode = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                guard self.observedDarkMode != darkMode else { return }
                self.updateStatusButton()
            }
        }
    }

    private func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        let settingsItem = NSMenuItem(
            title: "打开设置",
            action: #selector(openSettingsFromMenu(_:)),
            keyEquivalent: ","
        )
        settingsItem.keyEquivalentModifierMask = [.command]
        settingsItem.target = self
        menu.addItem(settingsItem)

        let activityMonitorItem = NSMenuItem(
            title: "活动监视器",
            action: #selector(openActivityMonitorFromMenu(_:)),
            keyEquivalent: ""
        )
        activityMonitorItem.target = self
        menu.addItem(activityMonitorItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "退出 Vitals",
            action: #selector(quitApplication(_:)),
            keyEquivalent: "q"
        )
        quitItem.keyEquivalentModifierMask = [.command]
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    private func observeStore() {
        #if DIRECT_DISTRIBUTION
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.menuBarSystemMonitor.refreshAfterWake()
                self?.codexQuotaMonitor.requestImmediateRefresh()
            }
            .store(in: &cancellables)

        codexQuotaMonitor.$menuBarGauges
            .combineLatest(codexQuotaMonitor.$toolTipText)
            .removeDuplicates { previous, current in
                previous.0 == current.0 && previous.1 == current.1
            }
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusButton()
            }
            .store(in: &cancellables)

        menuBarSystemMonitor.$metrics
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusButton()
            }
            .store(in: &cancellables)
        #endif
    }

    private func updateStatusButton() {
        guard let button = statusItem.button else { return }
        observedDarkMode = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        #if DIRECT_DISTRIBUTION
        if statusItem.length != MenuBarStatusItemIcon.metricsAndQuotaStatusItemLength {
            statusItem.length = MenuBarStatusItemIcon.metricsAndQuotaStatusItemLength
        }
        let darkMode = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let cpuGaugeStep = MenuBarStatusItemIcon.metricGaugeStep(
            for: menuBarSystemMonitor.metrics.cpuUsagePercent
        )
        let gpuGaugeStep = MenuBarStatusItemIcon.metricGaugeStep(
            for: menuBarSystemMonitor.metrics.gpuUsagePercent
        )
        let memoryGaugeStep = MenuBarStatusItemIcon.metricGaugeStep(
            for: menuBarSystemMonitor.metrics.memoryUsagePercent
        )
        let quotaGauge = MenuBarStatusItemIcon.quotaGaugeForMenuBar(codexQuotaMonitor.menuBarGauges)
        let shouldRedraw = !hasRenderedStatusImage
            || renderedCPUGaugeStep != cpuGaugeStep
            || renderedGPUGaugeStep != gpuGaugeStep
            || renderedMemoryGaugeStep != memoryGaugeStep
            || renderedQuotaGauge != quotaGauge
            || renderedDarkMode != darkMode

        if shouldRedraw {
            button.image = MenuBarStatusItemIcon.image(
                darkMode: darkMode,
                systemMetrics: menuBarSystemMonitor.metrics,
                quotaGauges: codexQuotaMonitor.menuBarGauges
            )
            renderedCPUGaugeStep = cpuGaugeStep
            renderedGPUGaugeStep = gpuGaugeStep
            renderedMemoryGaugeStep = memoryGaugeStep
            renderedQuotaGauge = quotaGauge
            renderedDarkMode = darkMode
            hasRenderedStatusImage = true
        }
        let toolTip = "Vitals\n\(menuBarSystemMonitor.metrics.toolTipText)\n\(codexQuotaMonitor.toolTipText)"
        if button.toolTip != toolTip { button.toolTip = toolTip }
        let accessibilityValue = "\(menuBarSystemMonitor.metrics.toolTipText)，\(quotaGauge.toolTipText)"
        if button.accessibilityValue() as? String != accessibilityValue {
            button.setAccessibilityValue(accessibilityValue)
        }
        #else
        if statusItem.length != NSStatusItem.squareLength { statusItem.length = NSStatusItem.squareLength }
        let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        button.image = NSImage(
            systemSymbolName: "waveform.path.ecg",
            accessibilityDescription: "Vitals"
        )?.withSymbolConfiguration(configuration)
        button.image?.isTemplate = true
        button.toolTip = "Vitals"
        #endif
    }

    @objc
    private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }

        if shouldShowContextMenu(for: NSApp.currentEvent) {
            showContextMenu(from: button, event: NSApp.currentEvent)
            return
        }

        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover(from: button)
        }
    }

    private func showPopover(from button: NSStatusBarButton) {
        #if DIRECT_DISTRIBUTION
        codexQuotaMonitor.requestImmediateRefresh()
        #endif
        store.setPanelVisible(true)
        updateStatusButton()
        let height = panelHeight(for: store, screen: button.window?.screen)
        presentationID = UUID()
        let controller = NSHostingController(rootView: makePanelHost(height: height))
        // Explicit endpoint sizing avoids automatic preferred-size recursion.
        // SwiftUI disclosure height is not animated; only final sizes reach AppKit.
        controller.sizingOptions = []
        hostingController = controller
        popover.contentViewController = controller
        popover.contentSize = NSSize(width: MonitorConstants.panelWidth, height: height)
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func popoverDidClose(_ notification: Notification) {
        store.setPanelVisible(false)
        pendingResize?.cancel()
        pendingResize = nil
        presentationID = UUID()
        popover.contentViewController = nil
        hostingController = nil
    }

    private func makePanelHost(height: CGFloat) -> StatusBarPanelHost {
        let id = presentationID
        return StatusBarPanelHost(
            store: store,
            initialHeight: height,
            maximumHeight: availablePanelHeight(on: statusItem.button?.window?.screen),
            openSettings: { [weak self, store] in
                self?.popover.performClose(nil)
                SettingsWindowPresenter.open(settings: store.settings)
            },
            contentHeightChanged: { [weak self] height in
                self?.scheduleResize(height: height, presentationID: id)
            }
        )
    }

    private func scheduleResize(height: CGFloat, presentationID: UUID) {
        guard height.isFinite, height > 0, presentationID == self.presentationID else { return }
        pendingResize?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.popover.isShown, self.presentationID == presentationID else { return }
            let size = NSSize(width: MonitorConstants.panelWidth, height: ceil(height))
            guard self.popover.contentSize != size else { return }
            // One resize for the settled layout, never a stream of animated heights.
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                self.popover.contentSize = size
            }
            self.pendingResize = nil
        }
        pendingResize = work
        DispatchQueue.main.async(execute: work)
    }

    private func shouldShowContextMenu(for event: NSEvent?) -> Bool {
        guard let event else { return false }
        if event.type == .rightMouseUp {
            return true
        }

        return event.type == .leftMouseUp && event.modifierFlags.contains(.control)
    }

    private func showContextMenu(from button: NSStatusBarButton, event: NSEvent?) {
        if popover.isShown {
            popover.performClose(nil)
        }

        let point = event.map { button.convert($0.locationInWindow, from: nil) }
            ?? NSPoint(x: button.bounds.midX, y: button.bounds.minY)
        contextMenu.popUp(positioning: nil, at: point, in: button)
    }

    @objc
    private func openSettingsFromMenu(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(nil)
        }
        SettingsWindowPresenter.open(settings: store.settings)
    }

    @objc
    private func openActivityMonitorFromMenu(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(nil)
        }
        SystemAppActions.openActivityMonitor()
    }

    @objc
    private func quitApplication(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(nil)
        }
        NSApp.terminate(nil)
    }
}

private struct StatusBarPanelHost: View {
    @ObservedObject var store: MonitorStore
    let initialHeight: CGFloat
    let maximumHeight: CGFloat
    var colorSchemeOverride: ColorScheme?
    let openSettings: () -> Void
    let contentHeightChanged: (CGFloat) -> Void
    @State private var measuredHeight: CGFloat?

    private var viewportHeight: CGFloat {
        MonitorConstants.boundedPanelHeight(
            contentHeight: measuredHeight ?? initialHeight, availableHeight: maximumHeight
        )
    }

    var body: some View {
        // Scrolling is enabled only as an escape hatch at the physical screen edge.
        // Ordinary disclosures increase the entire native panel's height.
        ScrollView(.vertical) {
            MonitorPanelView(store: store, openSettingsAction: openSettings)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    ceil(proxy.size.height)
                } action: { height in
                    guard height.isFinite, height > 0, measuredHeight != height else { return }
                    measuredHeight = height
                    contentHeightChanged(MonitorConstants.boundedPanelHeight(
                        contentHeight: height, availableHeight: maximumHeight
                    ))
                }
        }
        .scrollDisabled((measuredHeight ?? initialHeight) <= maximumHeight)
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("panel.metrics")
        .defaultScrollAnchor(.top)
        .frame(width: MonitorConstants.panelWidth, height: viewportHeight, alignment: .top)
        .preferredColorScheme(colorSchemeOverride ?? store.settings.themePreference.colorScheme)
    }
}

@MainActor
private func availablePanelHeight(on screen: NSScreen?) -> CGFloat {
    max(1, (screen?.visibleFrame.height ?? 900) - 60)
}

@MainActor
private func panelHeight(for store: MonitorStore, screen: NSScreen?) -> CGFloat {
    var includesDisplayControls = false
    #if DISPLAY_CONTROL
    includesDisplayControls = store.settings.displayModuleVisible
    #endif
    return MonitorConstants.panelHeight(
        moduleCount: store.modules.count,
        includesDisplayControls: includesDisplayControls,
        availableHeight: availablePanelHeight(on: screen)
    )
}
