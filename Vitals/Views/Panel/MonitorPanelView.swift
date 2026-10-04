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

    var body: some View {
        let theme = MonitorPanelTheme(palette: MonitorPalette(
            preference: store.settings.colorSchemePreference,
            colorScheme: colorScheme
        ))

        VStack(spacing: 0) {
            VStack(spacing: 0) {
                ForEach(store.modules) { module in
                    row(for: module, theme: theme)
                }
                #if DISPLAY_CONTROL
                if store.settings.displayModuleVisible {
                    DisplayControlsSection(settings: store.settings)
                }
                #endif
                if store.modules.isEmpty {
                    Text("在设置中选择要显示的监控项目")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.captionText)
                        .padding(.vertical, 24)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)

            footer(theme: theme)
        }
        .frame(width: MonitorConstants.panelWidth)
        .background {
            if reduceTransparency {
                Color(nsColor: .windowBackgroundColor)
            } else {
                Rectangle().fill(.regularMaterial)
                    .background(Color(nsColor: .windowBackgroundColor))
            }
        }
        .containerBackground(.clear, for: .window)
        .background(TransparentWindowBackground(colorSchemeOverride: store.settings.themePreference.colorScheme))
        .transaction { if reduceMotion { $0.disablesAnimations = true } }
    }

    private func footer(theme: MonitorPanelTheme) -> some View {
        HStack(spacing: 4) {
            Spacer()
            PanelFooterActionButton(title: "活动监视器", systemImage: "waveform.path.ecg", theme: theme) {
                SystemAppActions.openActivityMonitor()
            }
            PanelFooterActionButton(title: "设置", systemImage: "gearshape", theme: theme) {
                if let openSettingsAction {
                    openSettingsAction()
                } else {
                    SettingsWindowPresenter.open(openSettings)
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 28)

    }

    @ViewBuilder
    private func row(for module: MonitorModule, theme: MonitorPanelTheme) -> some View {
        switch module.kind {
        case .cpu:
            MetricGlassRow(
                module: module,
                theme: theme,
                detail: module.summary,
                samples: module.samples,
                details: module.metrics,
                isExpanded: expandedKinds.contains(module.kind)
            ) {
                toggleExpansion(for: module.kind)
            }
        case .gpu:
            MetricGlassRow(
                module: module,
                theme: theme,
                detail: module.summary,
                samples: module.samples,
                details: module.metrics,
                isExpanded: expandedKinds.contains(module.kind)
            ) {
                toggleExpansion(for: module.kind)
            }
#if DIRECT_DISTRIBUTION
        case .fan:
            MetricGlassRow(
                module: module,
                theme: theme,
                detail: module.summary,
                details: module.metrics,
                isExpanded: expandedKinds.contains(module.kind)
            ) {
                toggleExpansion(for: module.kind)
            }
#endif
        case .memory:
            MetricGlassRow(
                module: module,
                theme: theme,
                detail: module.summary,
                details: module.metrics,
                isExpanded: expandedKinds.contains(module.kind)
            ) {
                toggleExpansion(for: module.kind)
            }
        case .storage:
            MetricGlassRow(
                module: module,
                theme: theme,
                detail: module.summary,
                details: module.metrics,
                isExpanded: expandedKinds.contains(module.kind)
            ) {
                toggleExpansion(for: module.kind)
            }
        case .network:
            NetworkGlassRow(
                module: module,
                theme: theme,
                isExpanded: expandedKinds.contains(module.kind)
            ) {
                toggleExpansion(for: module.kind)
            }
        case .battery:
            BatteryGlassRow(
                module: module,
                theme: theme,
                isExpanded: expandedKinds.contains(module.kind)
            ) {
                toggleExpansion(for: module.kind)
            }
        }
    }

    private func toggleExpansion(for kind: MonitorKind) {
        if expandedKinds.contains(kind) {
            expandedKinds.remove(kind)
        } else {
            expandedKinds.insert(kind)
        }
    }

}

// MARK: - Metric Row

private struct MetricGlassRow: View {
    let module: MonitorModule
    let theme: MonitorPanelTheme
    let detail: String
    var samples: [Double] = []
    var details: [MonitorMetric] = []
    var isExpanded = false
    var toggleExpansion: (() -> Void)?
    @State private var isHovered = false

    private var tint: Color {
        theme.moduleTint(for: module.kind)
    }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                toggleExpansion?()
            } label: {
                CompactMetricBand(
                    symbol: module.kind.symbol,
                    title: module.kind.title,
                    primaryValue: primaryValue,
                    caption: compactCaption,
                    captionTint: compactCaptionTint,
                    theme: theme,
                    tint: tint,
                    isExpanded: isExpanded,
                    hasDetails: !details.isEmpty
                ) {
                    integratedVisual
                }
            }
            .buttonStyle(PanelRowHeaderButtonStyle(tint: tint, isHovered: isHovered))
            .accessibilityIdentifier("panel.metric.\(module.kind.rawValue)")
            .accessibilityValue(isExpanded ? "已展开" : "已收起")
            .accessibilityHint(isExpanded ? "收起详细指标" : "展开详细指标")
            .disabled(details.isEmpty)
            .onHover { hovering in
                withAnimation(PanelMotion.interaction) {
                    isHovered = hovering
                }
            }

            if !details.isEmpty {
                AnchoredDisclosureContent(isExpanded: isExpanded) {
                    VStack(spacing: 10) {
                        if let storageVolumes {
                            StorageVolumeDetailList(volumes: storageVolumes, kind: module.kind, tint: tint, theme: theme)
                        } else {
                            MetricDetailContent(module: module, metrics: details, tint: tint, theme: theme)
                        }
                        if module.kind == .storage {
                            Button { StorageWindowPresenter.shared.open() } label: {
                                HStack {
                                    Label("分析与清理存储", systemImage: "folder.badge.magnifyingglass")
                                    Spacer()
                                    Image(systemName: "arrow.up.forward")
                                }
                                .font(.system(size: 11, weight: .medium))
                                .padding(.vertical, 3)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("storage.openAnalysis")
                        }
                    }
                }
                .padding(.horizontal, 10)

            }
        }
        .modifier(IntegratedMetricSurface(theme: theme, isExpanded: isExpanded))
        .zIndex(isExpanded ? 1 : 0)
    }

    private var primaryValue: String {
        module.kind == .storage && module.isAvailable ? metricValue("可用") : detail
    }

    private var compactCaption: String? {
        guard module.isAvailable else { return nil }
        switch module.kind {
        case .memory:
            let pressure = metricValue("压力")
            return module.pressure == .warning || module.pressure == .critical ? "压力" + pressure : nil
        case .storage: return "可用"
        default: return nil
        }
    }

    private var compactCaptionTint: Color? {
        guard module.kind == .memory, module.isAvailable else { return nil }
        switch module.pressure {
        case .warning: return theme.palette.severityTint(for: .warning)
        case .critical: return theme.palette.severityTint(for: .critical)
        default: return nil
        }
    }

    @ViewBuilder
    private var integratedVisual: some View {
        if module.isAvailable {
            switch module.kind {
            case .cpu, .gpu:
                SparklineChart(samples: samples, tint: tint)
                    .frame(height: CompactMetricLayout.secondaryHeight)
                    .accessibilityHidden(true)
            case .memory:
                ProgressMeter(value: module.value, tint: tint, theme: theme)
                    .frame(height: 4)
                    .accessibilityHidden(true)
            case .storage:
                ProgressMeter(value: 100 - module.value, tint: tint, theme: theme)
                    .frame(height: 4)
                    .accessibilityHidden(true)
            default:
                Color.clear
            }
        } else {
            Color.clear
        }
    }

    private var storageVolumes: [StorageVolumeInfo]? {
        guard module.kind == .storage else {
            return nil
        }

        let externalVolumes = parseExternalVolumes(module.context)
        guard !externalVolumes.isEmpty else {
            return nil
        }

        return [systemVolumeInfo] + externalVolumes
    }

    private var systemVolumeInfo: StorageVolumeInfo {
        StorageVolumeInfo(
            id: "system",
            name: "系统盘",
            used: metricValue("已用"),
            free: metricValue("可用"),
            total: metricValue("总量"),
            percentage: Int(module.value.rounded()),
            format: metricValue("格式"),
            status: metricValue("状态"),
            isExternal: false
        )
    }

    private func metricValue(_ name: String) -> String {
        details.first { $0.name == name }?.value ?? "--"
    }
}

struct AnchoredDisclosureContent<Content: View>: View {
    let isExpanded: Bool
    private let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(isExpanded: Bool, @ViewBuilder content: () -> Content) {
        self.isExpanded = isExpanded
        self.content = content()
    }

    var body: some View {
        // Only the final expanded geometry reaches AppKit. Animating layout
        // height here would enqueue a native resize for every animation frame.
        if isExpanded {
            content
                .padding(.bottom, 8)
                .fixedSize(horizontal: false, vertical: true)
                .transaction { $0.animation = nil }
        }
    }
}

private struct StorageVolumeDetailList: View {
    let volumes: [StorageVolumeInfo]
    let kind: MonitorKind
    let tint: Color
    let theme: MonitorPanelTheme

    var body: some View {
        VStack(spacing: 8) {
            Rectangle()
                .fill(theme.rowSeparator(for: kind))
                .frame(height: 1)
                .padding(.leading, 28)

            VStack(spacing: 8) {
                ForEach(Array(volumes.enumerated()), id: \.element.id) { index, volume in
                    if index > 0 {
                        Rectangle()
                            .fill(theme.rowSeparator(for: kind).opacity(0.72))
                            .frame(height: 1)
                            .padding(.leading, 22)
                    }

                    StorageVolumeRow(volume: volume, kind: kind, tint: tint, theme: theme)
                }
            }
            .padding(.leading, 28)
        }
    }
}

private struct StorageVolumeRow: View {
    let volume: StorageVolumeInfo
    let kind: MonitorKind
    let tint: Color
    let theme: MonitorPanelTheme

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: volume.symbol)
                .font(.system(size: 11, weight: .semibold))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(tint)
                .frame(width: 14)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(volume.name)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(volume.name)

                    Spacer(minLength: 8)

                    Text("\(volume.clampedPercentage)%")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background {
                            Capsule()
                                .fill(theme.badgeFill(for: kind))
                        }
                }

                if !volume.detailText.isEmpty {
                    Text(volume.detailText)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(theme.captionText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(volume.detailText)
                }

                ProgressMeter(value: Double(volume.clampedPercentage), tint: tint, theme: theme)
                    .frame(height: 3)

                HStack(spacing: 8) {
                    StorageVolumeStat(label: "已用", value: volume.used, theme: theme)
                    StorageVolumeStat(label: "可用", value: volume.free, theme: theme)
                    StorageVolumeStat(label: "总量", value: volume.total, theme: theme)
                }
            }
        }
    }
}

private struct StorageVolumeStat: View {
    let label: String
    let value: String
    let theme: MonitorPanelTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(theme.captionText)
                .lineLimit(1)

            Text(value)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(theme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

// MARK: - Network Row

private struct NetworkGlassRow: View {
    let module: MonitorModule
    let theme: MonitorPanelTheme
    var isExpanded = false
    var toggleExpansion: (() -> Void)?
    @State private var isHovered = false

    private var tint: Color {
        theme.moduleTint(for: module.kind)
    }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                toggleExpansion?()
            } label: {
                CompactMetricBand(
                    symbol: "wifi",
                    title: "网络",
                    primaryValue: "",
                    theme: theme,
                    tint: tint,
                    isExpanded: isExpanded,
                    hasDetails: !detailMetrics.isEmpty
                ) {
                    NetworkTransferSummary(upload: value("上传"), download: value("下载"), theme: theme)
                }
            }
            .buttonStyle(PanelRowHeaderButtonStyle(tint: tint, isHovered: isHovered))
            .accessibilityIdentifier("panel.metric.\(module.kind.rawValue)")
            .accessibilityValue(isExpanded ? "已展开" : "已收起")
            .accessibilityHint(isExpanded ? "收起详细指标" : "展开详细指标")
            .disabled(detailMetrics.isEmpty)
            .onHover { hovering in
                withAnimation(PanelMotion.interaction) {
                    isHovered = hovering
                }
            }

            if !detailMetrics.isEmpty {
                AnchoredDisclosureContent(isExpanded: isExpanded) {
                    MetricDetailContent(module: module, metrics: detailMetrics, tint: tint, theme: theme)
                }
                .padding(.horizontal, 10)

            }
        }
        .modifier(IntegratedMetricSurface(theme: theme, isExpanded: isExpanded))
        .zIndex(isExpanded ? 1 : 0)
    }

    private var detailMetrics: [MonitorMetric] {
        module.metrics.filter { metric in
            !["上传", "下载"].contains(metric.name)
        }
    }

    private func value(_ name: String) -> String {
        module.metrics.first { $0.name == name }?.value ?? "--"
    }
}

// MARK: - Battery Row

private struct BatteryGlassRow: View {
    let module: MonitorModule
    let theme: MonitorPanelTheme
    var isExpanded = false
    var toggleExpansion: (() -> Void)?
    @State private var isHovered = false

    private var tint: Color {
        theme.moduleTint(for: module.kind)
    }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                if !detailMetrics.isEmpty {
                    toggleExpansion?()
                }
            } label: {
                CompactMetricBand(
                    symbol: powerSymbol,
                    title: "电源",
                    primaryValue: module.summary,
                    theme: theme,
                    tint: tint,
                    isExpanded: isExpanded,
                    hasDetails: !detailMetrics.isEmpty
                ) {
                    if hasBattery && module.isAvailable {
                        HStack(spacing: 6) {
                            if isConnectedToPower {
                                Image(systemName: "powerplug.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(theme.captionText)
                                    .accessibilityLabel(value("状态"))
                            }
                            ProgressMeter(value: module.value, tint: tint, theme: theme)
                                .frame(height: 3)
                                .accessibilityHidden(true)
                        }
                    } else {
                        Color.clear
                    }
                }
            }
            .buttonStyle(PanelRowHeaderButtonStyle(tint: tint, isHovered: isHovered))
            .accessibilityIdentifier("panel.metric.\(module.kind.rawValue)")
            .accessibilityValue(isExpanded ? "已展开" : "已收起")
            .accessibilityHint(isExpanded ? "收起详细指标" : "展开详细指标")
            .disabled(detailMetrics.isEmpty)
            .onHover { hovering in
                withAnimation(PanelMotion.interaction) {
                    isHovered = hovering
                }
            }

            if !detailMetrics.isEmpty {
                AnchoredDisclosureContent(isExpanded: isExpanded) {
                    MetricDetailContent(module: module, metrics: detailMetrics, tint: tint, theme: theme)
                }
                .padding(.horizontal, 10)

            }
        }
        .modifier(IntegratedMetricSurface(theme: theme, isExpanded: isExpanded))
        .zIndex(isExpanded ? 1 : 0)
    }

    private var hasBattery: Bool {
        value("类型") == "电池"
    }

    private var isCharging: Bool {
        value("状态") == "充电中"
    }

    private var powerSymbol: String {
        guard hasBattery else {
            return "powerplug"
        }
        if isCharging {
            return "battery.100percent.bolt"
        }
        switch module.value {
        case 76...100:
            return "battery.100percent"
        case 51..<76:
            return "battery.75percent"
        case 26..<51:
            return "battery.50percent"
        case 11..<26:
            return "battery.25percent"
        default:
            return "battery.0percent"
        }
    }

    private var detailMetrics: [MonitorMetric] {
        let names: [String]
        if hasBattery {
            names = isConnectedToPower
                ? ["状态", "剩余时间", "适配器", "充电功率", "功耗", "电池功耗", "健康度", "循环数", "最大容量", "设计容量", "温度", "热状态"]
                : ["状态", "剩余时间", "功耗", "电池功耗", "健康度", "循环数", "最大容量", "设计容量", "温度", "热状态"]
        } else {
            names = ["状态", "适配器", "功耗", "热状态"]
        }

        return names.compactMap { name in
            guard let metric = module.metrics.first(where: { $0.name == name }) else {
                return nil
            }
            return metric
        }
    }

    private func value(_ name: String) -> String {
        module.metrics.first { $0.name == name }?.value ?? "--"
    }

    private var isConnectedToPower: Bool {
        value("状态") != "电池供电"
    }
}

// MARK: - Transparent Window Background

private struct TransparentWindowBackground: NSViewRepresentable {
    let colorSchemeOverride: ColorScheme?

    func makeNSView(context: Context) -> NSView {
        let nsView = TransparentBackgroundView()
        nsView.apply(colorSchemeOverride: colorSchemeOverride)
        return nsView
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let nsView = nsView as? TransparentBackgroundView else {
            return
        }

        nsView.apply(colorSchemeOverride: colorSchemeOverride)
    }
}

private final class TransparentBackgroundView: NSView {
    private weak var configuredWindow: NSWindow?
    private var appliedAppearanceName: NSAppearance.Name?
    private var currentColorSchemeOverride: ColorScheme?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()

        guard let window else { return }
        configure(window)

        apply(colorSchemeOverride: currentColorSchemeOverride)
    }

    func apply(colorSchemeOverride: ColorScheme?) {
        currentColorSchemeOverride = colorSchemeOverride

        guard let window else { return }
        configure(window)

        guard let colorSchemeOverride else {
            guard appliedAppearanceName != nil else { return }
            appliedAppearanceName = nil
            window.appearance = nil
            window.contentView?.appearance = nil
            return
        }

        let appearanceName: NSAppearance.Name = colorSchemeOverride == .dark ? .darkAqua : .aqua
        guard appliedAppearanceName != appearanceName else { return }

        appliedAppearanceName = appearanceName
        let appearance = NSAppearance(named: appearanceName)
        window.appearance = appearance
        window.contentView?.appearance = appearance
    }

    private func configure(_ window: NSWindow) {
        guard configuredWindow !== window else { return }
        configuredWindow = window
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView?.wantsLayer = true
        window.contentView?.layer?.backgroundColor = NSColor.clear.cgColor
        window.contentView?.superview?.wantsLayer = true
        window.contentView?.superview?.layer?.backgroundColor = NSColor.clear.cgColor

        var parent = superview
        while let current = parent {
            current.wantsLayer = true
            current.layer?.backgroundColor = NSColor.clear.cgColor
            parent = current.superview
        }
    }
}

// MARK: - External Volumes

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

struct IntegratedMetricSurface: ViewModifier {
    let theme: MonitorPanelTheme
    let isExpanded: Bool

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.palette.surfaceBorder.opacity(0.6))
                    .frame(height: 0.5)
                    .padding(.leading, 44)
                    .padding(.trailing, 10)
                    .allowsHitTesting(false)
            }
    }
}

struct PanelDisclosureIndicator: View {
    let isExpanded: Bool
    let theme: MonitorPanelTheme

    var body: some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 8, weight: .medium))
            .foregroundStyle(theme.captionText)
            .frame(width: 10, height: 18)
            .rotationEffect(.degrees(isExpanded ? 0 : -90))
            .opacity(isExpanded ? 0.95 : 0.62)
            .animation(PanelMotion.symbol, value: isExpanded)
    }
}

struct PanelRowHeaderButtonStyle: ButtonStyle {
    let tint: Color
    let isHovered: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(RoundedRectangle(cornerRadius: MonitorConstants.rowCornerRadius, style: .continuous))
            .background {
                RoundedRectangle(cornerRadius: MonitorConstants.rowCornerRadius - 2, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.08 : (isHovered ? 0.04 : 0)))
            }
            .animation(PanelMotion.interaction, value: configuration.isPressed)
            .animation(PanelMotion.interaction, value: isHovered)
    }
}

private struct PanelFooterActionButton: View {
    let title: String
    let systemImage: String
    let theme: MonitorPanelTheme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .frame(width: 24, height: 22)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .foregroundStyle(.secondary)
        .accessibilityLabel(title)
        .help(title)
    }
}

// MARK: - Theme

struct MonitorPanelTheme {
    let palette: MonitorPalette

    var primaryText: Color {
        palette.primaryText
    }

    var valueText: Color {
        palette.valueText
    }

    var secondaryText: Color {
        palette.secondaryText
    }

    var captionText: Color {
        palette.captionText
    }

    var trackFill: Color {
        palette.trackFill
    }

    func liveDot(for loadLevel: ComputeLoadLevel) -> Color {
        palette.liveDot(for: loadLevel)
    }

    func moduleTint(for kind: MonitorKind) -> Color {
        palette.moduleTint(for: kind)
    }

    func rowGlassTint(for kind: MonitorKind) -> Color {
        palette.rowGlassTint(for: kind)
    }

    func rowSeparator(for kind: MonitorKind) -> Color {
        palette.rowSeparator(for: kind)
    }

    func badgeFill(for kind: MonitorKind) -> Color {
        palette.badgeFill(for: kind)
    }
}
