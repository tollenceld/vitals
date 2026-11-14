import AppKit
import Combine
import SwiftUI

@MainActor
final class VitalsAppDelegate: NSObject, NSApplicationDelegate {
    private var statusBarController: StatusBarController?
    private var panelPreviewWindow: NSWindow?
    private var didFinishLaunching = false
    private var requestedInitialPanel = false
    private var settings: MonitorSettings?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(CommandLine.arguments.contains("--panel-preview") ? .regular : .accessory)
        didFinishLaunching = true
        presentInitialPanelIfNeeded()
        if CommandLine.arguments.contains("--storage-analysis"), let settings {
            StorageWindowPresenter.shared.open(settings: settings)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let storage = StorageWindowPresenter.shared.store
        guard !storage.isCleaning else { return .terminateCancel }
        storage.cancelScan()
        #if DIRECT_DISTRIBUTION
        QuotaCoordinator.shared.stopAll()
        #endif
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func configure(store: MonitorStore) {
        settings = store.settings
        if statusBarController == nil {
            statusBarController = StatusBarController(store: store)
        }
        presentInitialPanelIfNeeded()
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
                        // SwiftUI already supplies the intermediate spring heights.
                        // A second AppKit animation would lag behind the content.
                        window.setFrame(frame, display: true, animate: false)
                    }
                }
            ))
            controller.sizingOptions = []
            let window = NSWindow(contentViewController: PanelPreviewController(hostingController: controller))
            window.setAccessibilityEnabled(true)
            window.isOpaque = false
            window.backgroundColor = .clear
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

    private func presentInitialPanelIfNeeded() {
        guard didFinishLaunching, statusBarController != nil, !requestedInitialPanel,
              CommandLine.arguments.contains("--monitor-panel") else { return }
        requestedInitialPanel = true
        DispatchQueue.main.async { [weak self] in self?.statusBarController?.presentPanel() }
    }
}

@MainActor
private final class StatusBarController: NSObject, NSPopoverDelegate {
    private let store: MonitorStore
    private let statusItem: NSStatusItem
    #if DIRECT_DISTRIBUTION
    private let codexQuotaMonitor = QuotaCoordinator.shared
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
    private var renderedQuotaGauge: [QuotaRing]?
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
        codexQuotaMonitor.configure(settings: store.settings)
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
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.delegate = self
    }

    private func observeStore() {
        store.settings.$themePreference
            .receive(on: RunLoop.main)
            .sink { [weak self] preference in
                switch preference {
                case .system: self?.popover.appearance = nil
                case .light: self?.popover.appearance = NSAppearance(named: .aqua)
                case .dark: self?.popover.appearance = NSAppearance(named: .darkAqua)
                }
            }
            .store(in: &cancellables)

        #if DIRECT_DISTRIBUTION
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.menuBarSystemMonitor.refreshAfterWake()
                self?.codexQuotaMonitor.refreshSelected()
            }
            .store(in: &cancellables)

        codexQuotaMonitor.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusButton() }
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
        let desiredLength: CGFloat = codexQuotaMonitor.rings.isEmpty ? 32 : 60
        if statusItem.length != desiredLength { statusItem.length = desiredLength }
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
        let quotaGauge = codexQuotaMonitor.rings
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
                quotaRings: codexQuotaMonitor.rings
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
        let accessibilityValue = "\(menuBarSystemMonitor.metrics.toolTipText)，\(codexQuotaMonitor.toolTipText)"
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
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #if DIRECT_DISTRIBUTION
        codexQuotaMonitor.refreshSelected()
        #endif
        store.setPanelVisible(true)
        updateStatusButton()
        let height = panelHeight(for: store, screen: button.window?.screen)
        presentationID = UUID()
        let controller = NSHostingController(rootView: makePanelHost(height: height))
        // Explicit sizing avoids automatic preferred-size recursion. The host
        // follows the bounded heights from the single SwiftUI reveal animation.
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
            // Follow the single SwiftUI reveal animation. Re-animating each
            // size would leave the glass shell behind the moving rows.
            let animates = self.popover.animates
            self.popover.animates = false
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                self.popover.contentSize = size
            }
            self.popover.animates = animates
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
        availableHeight: availablePanelHeight(on: screen),
        includesBattery: store.modules.contains { $0.kind == .battery },
        includesNetwork: store.modules.contains { $0.kind == .network }
    )
}

// The preview wraps the same hosting controller as the popover in one native
// material. Keeping a single SwiftUI host preserves disclosure state and sizing.
@MainActor
private final class PanelPreviewController: NSViewController {
    private let hostingController: NSViewController
    private var accessibilityObserver: NSObjectProtocol?

    init(hostingController: NSViewController) {
        self.hostingController = hostingController
        super.init(nibName: nil, bundle: nil)
        addChild(hostingController)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        view = NSView()
        view.setAccessibilityEnabled(true)
        installMaterial()
        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.installMaterial() }
        }
    }

    deinit {
        if let accessibilityObserver { NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver) }
    }

    private func installMaterial() {
        hostingController.view.removeFromSuperview()
        view.subviews.forEach { $0.removeFromSuperview() }
        let surface: NSView
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            surface = NSView()
            surface.wantsLayer = true
            surface.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            surface.addSubview(hostingController.view)
            constrainContent(to: surface)
        } else if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = 18
            glass.contentView = hostingController.view
            surface = glass
        } else {
            let material = NSVisualEffectView()
            material.material = .popover
            material.blendingMode = .behindWindow
            material.state = .active
            material.addSubview(hostingController.view)
            constrainContent(to: material)
            surface = material
        }
        surface.setAccessibilityEnabled(true)
        surface.frame = view.bounds
        surface.autoresizingMask = [.width, .height]
        view.addSubview(surface)
    }

    private func constrainContent(to surface: NSView) {
        let content = hostingController.view
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            content.topAnchor.constraint(equalTo: surface.topAnchor),
            content.bottomAnchor.constraint(equalTo: surface.bottomAnchor)
        ])
    }
}
