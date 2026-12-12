import AppKit
import SwiftUI

struct MonitorPanelView: View {
    @ObservedObject var store: MonitorStore
    var openSettingsAction: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openSettings) private var openSettings
    @State private var expandedKinds: Set<MonitorKind> = []

    private var computeModules: [MonitorModule] {
        CompactMetricLayout.computeKinds.compactMap { kind in store.modules.first { $0.kind == kind } }
    }

    private var hardwarePairModules: [MonitorModule] {
        CompactMetricLayout.hardwareKinds.compactMap { kind in store.modules.first { $0.kind == kind } }
    }

    private var networkModule: MonitorModule? {
        store.modules.first { $0.kind == .network }
    }

    private var batteryModule: MonitorModule? {
        store.modules.first { $0.kind == .battery }
    }

    private var hasDisplayControls: Bool {
        #if DISPLAY_CONTROL
        return store.settings.displayModuleVisible
        #else
        return false
        #endif
    }

    private var hasPrimaryContent: Bool {
        !computeModules.isEmpty || !hardwarePairModules.isEmpty || hasDisplayControls || networkModule != nil
    }

    var body: some View {
        let theme = MonitorPanelTheme(palette: MonitorPalette(
            preference: store.settings.colorSchemePreference, colorScheme: colorScheme
        ))

        VStack(spacing: CompactMetricLayout.gridSpacing) {
            if !computeModules.isEmpty {
                computeSection(theme: theme)
            }

            if !hardwarePairModules.isEmpty {
                hardwareSection(theme: theme)
            }

            #if DISPLAY_CONTROL
            if store.settings.displayModuleVisible {
                DisplayControlsSection(settings: store.settings)
            }
            #endif

            if let network = networkModule {
                FullWidthMetricCard(
                    module: network,
                    theme: theme,
                    isExpanded: expandedKinds.contains(.network),
                    openStorage: openStorageAnalysis,
                    toggleExpansion: { toggleExpansion(.network) }
                )
            }

            if !hasPrimaryContent && batteryModule == nil {
                Text("在设置中选择要显示的监控项目")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondaryText)
                    .frame(minHeight: CompactMetricLayout.emptyStateHeight)
            }

            footerSection(theme: theme)
        }
        .padding(CompactMetricLayout.inset)
        .frame(width: MonitorConstants.panelWidth)
        .background {
            // The NSPopover supplies its own adaptive Liquid Glass material on every supported OS.
            if reduceTransparency { Color(nsColor: .windowBackgroundColor) }
        }
        .transaction { if reduceMotion { $0.disablesAnimations = true } }
    }

    // MARK: - Compute 3-Column Strip (Independent Tiles + Horizontal 12-Tick Precision Meters)

    private func computeSection(theme: MonitorPanelTheme) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: CompactMetricLayout.gridSpacing) {
                ForEach(computeModules) { module in
                    ComputeTileButton(
                        module: module,
                        theme: theme,
                        isExpanded: expandedKinds.contains(module.kind),
                        toggleExpansion: { toggleExpansion(module.kind) }
                    )
                }
            }

            ForEach(computeModules) { module in
                AnchoredDisclosureContent(isExpanded: expandedKinds.contains(module.kind), bottomPadding: 0) {
                    GlassDetailDrawerCard(
                        title: "\(module.kind.panelTitle) 详情",
                        accent: theme.palette.computeAccent(for: module),
                        theme: theme
                    ) {
                        MetricDetailContent(
                            module: module,
                            metrics: module.metrics,
                            theme: theme,
                            showTopDivider: false
                        )
                    }
                    .padding(.top, CompactMetricLayout.gridSpacing)
                }
            }
        }
    }

    // MARK: - Hardware Pair (Fan & Storage 2-Col Symmetrical Cards, or Full-Width Solo Card)

    private func hardwareSection(theme: MonitorPanelTheme) -> some View {
        VStack(spacing: 0) {
            if hardwarePairModules.count == 2 {
                HStack(spacing: CompactMetricLayout.gridSpacing) {
                    ForEach(hardwarePairModules) { module in
                        HardwarePairButton(
                            module: module,
                            theme: theme,
                            isExpanded: expandedKinds.contains(module.kind),
                            toggleExpansion: { toggleExpansion(module.kind) }
                        )
                    }
                }

                ForEach(hardwarePairModules) { module in
                    AnchoredDisclosureContent(isExpanded: expandedKinds.contains(module.kind), bottomPadding: 0) {
                        GlassDetailDrawerCard(
                            title: "\(module.kind.panelTitle) 详情",
                            accent: nil,
                            theme: theme
                        ) {
                            VStack(spacing: 10) {
                                MetricDetailContent(
                                    module: module,
                                    metrics: module.metrics,
                                    theme: theme,
                                    showTopDivider: false
                                )
                                if module.kind == .storage {
                                    StorageVolumeDetailList(volumes: parseExternalVolumes(module.context))
                                    StorageAnalysisFooter(
                                        module: module,
                                        theme: theme,
                                        openStorage: openStorageAnalysis
                                    )
                                }
                            }
                        }
                        .padding(.top, CompactMetricLayout.gridSpacing)
                    }
                }
            } else if let solo = hardwarePairModules.first {
                FullWidthMetricCard(
                    module: solo,
                    theme: theme,
                    isExpanded: expandedKinds.contains(solo.kind),
                    openStorage: openStorageAnalysis,
                    toggleExpansion: { toggleExpansion(solo.kind) }
                )
            }
        }
    }

    // MARK: - Unified Footer (Battery + Rounded-Square Specular Glass Toolbar Buttons)

    @ViewBuilder
    private func footerSection(theme: MonitorPanelTheme) -> some View {
        VStack(spacing: 0) {
            if hasPrimaryContent {
                PanelDivider()
                    .padding(.bottom, CompactMetricLayout.footerDividerSpacing)
            }
            if let battery = batteryModule {
                BatteryMonitorRow(
                    module: battery,
                    theme: theme,
                    isExpanded: expandedKinds.contains(.battery),
                    openSettings: openPanelSettings
                ) {
                    toggleExpansion(.battery)
                }
            } else {
                HStack {
                    Spacer()
                    PanelToolbar(theme: theme, openSettings: openPanelSettings)
                }
                .frame(height: CompactMetricLayout.toolbarFooterHeight)
            }
        }
    }

    private func toggleExpansion(_ kind: MonitorKind) {
        if expandedKinds.contains(kind) { expandedKinds.remove(kind) }
        else { expandedKinds.insert(kind) }
    }

    private func openStorageAnalysis() {
        StorageWindowPresenter.shared.open(settings: store.settings)
    }

    private func openPanelSettings() {
        if let openSettingsAction { openSettingsAction() }
        else { SettingsWindowPresenter.open(openSettings) }
    }
}

extension MonitorKind {
    var panelTitle: String { self == .storage ? "磁盘" : title }
}

// MARK: - Compute Tile Button

private struct ComputeTileButton: View {
    let module: MonitorModule
    let theme: MonitorPanelTheme
    let isExpanded: Bool
    let toggleExpansion: () -> Void
    @State private var isHovered = false

    private var warningLabel: String? {
        guard module.kind == .memory, module.isAvailable else { return nil }
        switch module.pressure {
        case .warning, .critical:
            let pressure = module.metrics.first { $0.name == "压力" }?.value ?? ""
            return pressure.isEmpty ? nil : "内存压力\(pressure)"
        default:
            return nil
        }
    }

    private var description: String {
        module.kind.panelTitle + "，" + module.summary
            + (warningLabel.map { "，\($0)" } ?? "")
    }

    var body: some View {
        Button(action: toggleExpansion) {
            ComputeMetricTile(
                module: module,
                theme: theme,
                isExpanded: isExpanded,
                isHovered: isHovered
            )
        }
        .buttonStyle(PanelGlassTileButtonStyle(
            palette: theme.palette,
            isHovered: isHovered,
            isActive: isExpanded
        ))
        .help(warningLabel ?? (isExpanded ? "收起\(module.kind.panelTitle)详情" : "展开\(module.kind.panelTitle)详情"))
        .accessibilityLabel(description)
        .accessibilityIdentifier("panel.metric.\(module.kind.rawValue)")
        .accessibilityValue(isExpanded ? "已展开" : "已收起")
        .accessibilityHint(isExpanded ? "收起详细指标" : "展开详细指标")
        .disabled(module.metrics.isEmpty)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Hardware Pair Tile Button (Fan / Storage)

private struct HardwarePairButton: View {
    let module: MonitorModule
    let theme: MonitorPanelTheme
    let isExpanded: Bool
    let toggleExpansion: () -> Void
    @State private var isHovered = false

    private var parsedReading: (badge: String?, value: String) {
        if module.kind == .storage {
            let free = module.metrics.first { $0.name == "可用" }?.value ?? "--"
            return (module.isAvailable ? "可用" : nil, module.isAvailable ? free : module.summary)
        }
        #if DIRECT_DISTRIBUTION
        if module.kind == .fan {
            let parts = module.summary.components(separatedBy: " · ")
            if parts.count == 2 {
                return (parts[0], parts[1])
            }
        }
        #endif
        return (nil, module.summary)
    }

    private var description: String {
        if module.kind == .storage {
            return "磁盘，已用 \(module.summary)，可用 \(parsedReading.value)"
        }
        return "\(module.kind.panelTitle)，\(module.summary)"
    }

    var body: some View {
        Button(action: toggleExpansion) {
            HardwareMetricTile(
                symbol: module.kind.symbol,
                title: module.kind.panelTitle,
                badge: parsedReading.badge,
                primaryValue: parsedReading.value,
                theme: theme
            )
        }
        .buttonStyle(PanelGlassTileButtonStyle(
            palette: theme.palette,
            isHovered: isHovered,
            isActive: isExpanded
        ))
        .help(module.kind == .storage
              ? description + "。可用容量包含系统预计可回收空间"
              : (isExpanded ? "收起\(module.kind.panelTitle)详情" : "展开\(module.kind.panelTitle)详情"))
        .accessibilityLabel(description)
        .accessibilityIdentifier("panel.metric.\(module.kind.rawValue)")
        .accessibilityValue(isExpanded ? "已展开" : "已收起")
        .accessibilityHint(isExpanded ? "收起详细指标" : "展开详细指标")
        .disabled(module.metrics.isEmpty)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Full-Width Glass Card (Network & Solo Hardware Row)

private struct FullWidthMetricCard: View {
    let module: MonitorModule
    let theme: MonitorPanelTheme
    let isExpanded: Bool
    let openStorage: () -> Void
    let toggleExpansion: () -> Void
    @State private var isHovered = false

    private var primaryValue: String {
        if module.kind == .network { return "" }
        if module.kind == .storage && module.isAvailable { return value("可用") }
        return module.summary
    }

    private var description: String {
        if module.kind == .network { return "网络，上传 \(value("上传"))，下载 \(value("下载"))" }
        if module.kind == .storage { return "磁盘，已用 \(module.summary)，可用 \(primaryValue)" }
        return "\(module.kind.panelTitle)，\(primaryValue)"
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: toggleExpansion) {
                CompactMetricBand(
                    symbol: module.kind == .network ? "wifi" : module.kind.symbol,
                    title: module.kind.panelTitle,
                    primaryValue: primaryValue,
                    caption: module.kind == .storage && module.isAvailable ? "可用" : nil,
                    helpText: module.kind == .storage
                        ? description + "。可用容量包含系统预计可回收空间"
                        : nil,
                    theme: theme,
                    isExpanded: isExpanded,
                    hasDetails: !module.metrics.isEmpty
                ) {
                    if module.kind == .network {
                        NetworkTransferSummary(upload: value("上传"), download: value("下载"), theme: theme)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(description)
            .accessibilityIdentifier("panel.metric.\(module.kind.rawValue)")
            .accessibilityValue(isExpanded ? "已展开" : "已收起")
            .accessibilityHint(isExpanded ? "收起详细指标" : "展开详细指标")
            .disabled(module.metrics.isEmpty)
            .onHover { isHovered = $0 }

            AnchoredDisclosureContent(isExpanded: isExpanded, bottomPadding: 0) {
                VStack(spacing: 10) {
                    MetricDetailContent(module: module, metrics: module.metrics, theme: theme)
                    if module.kind == .storage {
                        StorageVolumeDetailList(volumes: parseExternalVolumes(module.context))
                        StorageAnalysisFooter(module: module, theme: theme, openStorage: openStorage)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.bottom, 10)
            }
        }
        .panelGlassCell(
            palette: theme.palette,
            isHovered: isHovered,
            isActive: isExpanded
        )
    }

    private func value(_ name: String) -> String {
        module.metrics.first { $0.name == name }?.value ?? "--"
    }
}

// MARK: - Glass Detail Drawer Card (Shared Wrapper for Expanded Grid Items)

private struct GlassDetailDrawerCard<Content: View>: View {
    let title: String
    let accent: Color?
    let theme: MonitorPanelTheme
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                if let accent {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(accent)
                        .frame(width: 3, height: 10)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                Spacer(minLength: 0)
            }
            .padding(.bottom, 6)

            PanelDivider()

            content()
        }
        .padding(.horizontal, 11)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .panelGlassCell(palette: theme.palette, isActive: true)
    }
}

private struct StorageAnalysisFooter: View {
    let module: MonitorModule
    let theme: MonitorPanelTheme
    let openStorage: () -> Void
    @State private var isHovered = false

    private func value(_ name: String) -> String {
        module.metrics.first { $0.name == name }?.value ?? "--"
    }

    var body: some View {
        VStack(spacing: 8) {
            PanelDivider()
            HStack(spacing: 6) {
                Text([value("格式"), value("状态")].filter { $0 != "--" }.joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button(action: openStorage) {
                    Label("分析存储", systemImage: "arrow.up.right")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }
                .buttonStyle(PanelSquareGlassButtonStyle(
                    palette: theme.palette,
                    isHovered: isHovered,
                    cornerRadius: 6
                ))
                .onHover { isHovered = $0 }
                .accessibilityLabel("分析与清理存储")
                .accessibilityIdentifier("storage.openAnalysis")
            }
        }
    }
}

// MARK: - Anchored Disclosure Reveal

struct AnchoredDisclosureContent<Content: View>: View {
    let isExpanded: Bool
    var bottomPadding: CGFloat = 10
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        content()
            .padding(.bottom, bottomPadding)
            .fixedSize(horizontal: false, vertical: true)
            // Measure the uncompressed content, independently of its reveal frame.
            .onGeometryChange(for: CGFloat.self) { proxy in
                ceil(proxy.size.height)
            } action: { height in
                guard height.isFinite, height >= 0, contentHeight != height else { return }
                var transaction = Transaction()
                transaction.animation = nil
                withTransaction(transaction) { contentHeight = height }
            }
            .modifier(PanelDisclosureReveal(
                progress: isExpanded ? 1 : 0, contentHeight: contentHeight
            ))
            .animation(reduceMotion ? nil : (isExpanded ? PanelMotion.disclosure : PanelMotion.collapse), value: isExpanded)
            .allowsHitTesting(isExpanded)
            .accessibilityHidden(!isExpanded)
    }
}

// One animation drives both the layout and the visible reveal. The host
// follows that measured layout without starting a second window animation.
private struct PanelDisclosureReveal: AnimatableModifier {
    var progress: CGFloat
    let contentHeight: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let revealFraction = min(1, max(0, progress))
        // Match the popover's whole-point sizing so fractional reveal heights
        // cannot change the pixel alignment of the stationary cards above it.
        let revealHeight = (contentHeight * revealFraction).rounded()
        content
            .frame(height: revealHeight, alignment: .top)
            .clipped()
            .opacity(Double(revealFraction))
    }
}

// MARK: - Footer Battery Row & Rounded-Square Specular Toolbar

private struct BatteryMonitorRow: View {
    let module: MonitorModule
    let theme: MonitorPanelTheme
    let isExpanded: Bool
    let openSettings: () -> Void
    let toggleExpansion: () -> Void
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hasBattery: Bool { value("类型") == "电池" }
    private var symbol: String {
        guard hasBattery else { return "powerplug" }
        if value("状态") != "电池供电" { return "battery.100percent.bolt" }
        switch module.value {
        case 76...100: return "battery.100percent"
        case 51..<76: return "battery.75percent"
        case 26..<51: return "battery.50percent"
        case 11..<26: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    private var iconTint: Color {
        guard hasBattery && module.isAvailable else { return theme.secondaryText }
        switch module.severity {
        case .calm: return theme.palette.healthyAccent
        case .warning: return .orange
        case .critical: return .red
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: toggleExpansion) {
                    HStack(spacing: 7) {
                        Image(systemName: symbol)
                            .font(.system(size: 14, weight: .medium))
                            .frame(width: 18)
                            .foregroundStyle(iconTint)
                        Text(hasBattery ? "电池" : "电源")
                            .font(.system(size: 12.5, weight: .medium))
                        PanelMetricReading(value: module.summary, size: 12.5, weight: .semibold)
                        Spacer(minLength: 0)
                        PanelDisclosureIndicator(isExpanded: isExpanded, theme: theme)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: CompactMetricLayout.batteryFooterHeight)
                    .background {
                        if isHovered || isExpanded {
                            RoundedRectangle(cornerRadius: CompactMetricLayout.buttonCornerRadius, style: .continuous)
                                .fill(Color.primary.opacity(theme.palette.isDark ? 0.065 : 0.048))
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: CompactMetricLayout.buttonCornerRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .animation(reduceMotion ? nil : PanelMotion.interaction, value: isHovered)
                .onHover { isHovered = $0 }
                .accessibilityLabel("电源 \(module.summary)，\(value("状态"))")
                .accessibilityIdentifier("panel.metric.battery")
                .accessibilityValue(isExpanded ? "已展开" : "已收起")
                .accessibilityHint(isExpanded ? "收起详细指标" : "展开详细指标")
                .disabled(module.metrics.isEmpty)

                PanelToolbar(theme: theme, openSettings: openSettings)
            }

            AnchoredDisclosureContent(isExpanded: isExpanded, bottomPadding: 0) {
                GlassDetailDrawerCard(
                    title: hasBattery ? "电池详情" : "电源详情",
                    accent: nil,
                    theme: theme
                ) {
                    MetricDetailContent(
                        module: module,
                        metrics: module.metrics,
                        theme: theme,
                        showTopDivider: false
                    )
                }
                .padding(.top, CompactMetricLayout.gridSpacing)
            }
        }
    }

    private func value(_ name: String) -> String {
        module.metrics.first { $0.name == name }?.value ?? "--"
    }
}

private struct PanelToolbar: View {
    let theme: MonitorPanelTheme
    let openSettings: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            ToolbarIconButton(
                title: "活动监视器",
                symbol: "waveform.path.ecg",
                theme: theme,
                action: SystemAppActions.openActivityMonitor
            )
            ToolbarIconButton(
                title: "设置",
                symbol: "gearshape",
                theme: theme,
                action: openSettings
            )
        }
        .fixedSize()
    }
}

private struct ToolbarIconButton: View {
    let title: String
    let symbol: String
    let theme: MonitorPanelTheme
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(isHovered ? theme.primaryText : theme.secondaryText)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(PanelSquareGlassButtonStyle(
            palette: theme.palette,
            isHovered: isHovered
        ))
        .onHover { isHovered = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}

// MARK: - Storage External Volumes

private struct StorageVolumeDetailList: View {
    let volumes: [StorageVolumeInfo]

    var body: some View {
        ForEach(volumes) { volume in
            VStack(alignment: .leading, spacing: 8) {
                PanelDivider()
                Label(volume.name, systemImage: volume.symbol)
                    .font(.system(size: 12)).lineLimit(2)
                HStack {
                    volumeStat("已用", volume.used)
                    volumeStat("可用", volume.free)
                    volumeStat("总量", volume.total)
                }
                Text(volume.detailText).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }

    private func volumeStat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            PanelMetricReading(value: value, size: 12)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StorageVolumeInfo: Identifiable {
    let id: String
    let name: String
    let used: String
    let free: String
    let total: String
    let percentage: Int
    let format: String
    let status: String

    var isExternal: Bool

    var symbol: String {
        isExternal ? "externaldrive" : "internaldrive"
    }

    var clampedPercentage: Int {
        min(100, max(0, percentage))
    }

    var detailText: String {
        [format, status]
            .filter { !$0.isEmpty && $0 != "--" }
            .joined(separator: " · ")
    }
}

private func parseExternalVolumes(_ context: String?) -> [StorageVolumeInfo] {
    guard let context, let data = context.data(using: .utf8) else {
        return []
    }

    if let payload = try? JSONDecoder().decode([ExternalVolumePayload].self, from: data) {
        return payload.enumerated().map { index, volume in
            StorageVolumeInfo(
                id: "external-\(index)-\(volume.name)",
                name: volume.name,
                used: volume.used,
                free: volume.free,
                total: volume.total,
                percentage: volume.percentage,
                format: volume.format ?? "--",
                status: volume.status ?? "--",
                isExternal: true
            )
        }
    }

    return parseLegacyExternalVolumes(context)
}

private struct ExternalVolumePayload: Decodable {
    let name: String
    let used: String
    let free: String
    let total: String
    let percentage: Int
    let format: String?
    let status: String?
}

private func parseLegacyExternalVolumes(_ context: String) -> [StorageVolumeInfo] {
    context.split(separator: ";").enumerated().compactMap { index, item in
        let parts = item.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 5 else {
            return nil
        }

        return StorageVolumeInfo(
            id: "external-\(index)-\(parts[0])",
            name: String(parts[0]),
            used: String(parts[1]),
            free: String(parts[2]),
            total: String(parts[3]),
            percentage: Int(parts[4]) ?? 0,
            format: "--",
            status: "--",
            isExternal: true
        )
    }
}

// MARK: - Shared Panel Primitives

struct PanelDivider: View {
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(contrast == .increased ? 0.38 : 0.10))
            .frame(height: CompactMetricLayout.dividerHeight)
            .accessibilityHidden(true)
    }
}

struct PanelVerticalDivider: View {
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(contrast == .increased ? 0.38 : 0.16))
            .frame(width: 0.5)
            .accessibilityHidden(true)
    }
}

struct PanelDisclosureIndicator: View {
    let isExpanded: Bool
    let theme: MonitorPanelTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(theme.captionText)
            .frame(width: 10, height: 16)
            .rotationEffect(.degrees(isExpanded ? 0 : -90))
            .animation(reduceMotion ? nil : (isExpanded ? PanelMotion.disclosure : PanelMotion.collapse), value: isExpanded)
    }
}

// Retained for any shared row header styles (neutral surface hover, no double glassEffect).
struct PanelRowHeaderButtonStyle: ButtonStyle {
    var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        let isActive = isHovered || configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: CompactMetricLayout.cellCornerRadius, style: .continuous)
        configuration.label
            .foregroundStyle(.primary)
            .background {
                if isActive {
                    if reduceTransparency {
                        shape.fill(Color(nsColor: .controlBackgroundColor))
                    } else {
                        shape.fill(Color.primary.opacity(0.06))
                    }
                }
            }
            .overlay {
                if isActive && (contrast == .increased || reduceTransparency) {
                    shape.strokeBorder(Color.primary.opacity(0.35), lineWidth: 0.5)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(shape)
            .animation(reduceMotion ? nil : PanelMotion.interaction, value: isActive)
    }
}

struct MonitorPanelTheme {
    let palette: MonitorPalette
    var primaryText: Color { palette.primaryText }
    var valueText: Color { palette.valueText }
    var secondaryText: Color { palette.secondaryText }
    var captionText: Color { palette.captionText }
    var trackFill: Color { palette.trackFill }
}
