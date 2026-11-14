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
            preference: store.settings.colorSchemePreference, colorScheme: colorScheme
        ))
        VStack(spacing: 0) {
            ForEach(store.modules.filter { ![.network, .battery].contains($0.kind) }) { module in
                metricRow(module, theme: theme)
            }
            #if DISPLAY_CONTROL
            if store.settings.displayModuleVisible {
                DisplayControlsSection(settings: store.settings)
            }
            #endif
            if let network = store.modules.first(where: { $0.kind == .network }) {
                if hasHardwareRows { sectionBoundary }
                metricRow(network, theme: theme)
            }
            if hasHardwareRows || store.modules.contains(where: { $0.kind == .network }) { sectionBoundary }
            if let battery = store.modules.first(where: { $0.kind == .battery }) {
                BatteryMonitorRow(module: battery, theme: theme,
                                  isExpanded: expandedKinds.contains(.battery),
                                  openSettings: openPanelSettings) {
                    toggleExpansion(.battery)
                }
            } else {
                if store.modules.isEmpty && !hasHardwareRows {
                    Text("在设置中选择要显示的监控项目")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                }
                HStack {
                    Spacer()
                    PanelToolbar(openSettings: openPanelSettings)
                }
                .frame(height: CompactMetricLayout.rowHeight)
            }
        }
        .padding(MonitorConstants.panelInset)
        .frame(width: MonitorConstants.panelWidth)
        .background {
            // The NSPopover supplies its own adaptive material on every supported OS.
            if reduceTransparency { Color(nsColor: .windowBackgroundColor) }
        }
        .transaction { if reduceMotion { $0.disablesAnimations = true } }
    }

    private var hasHardwareRows: Bool {
        #if DISPLAY_CONTROL
        if store.settings.displayModuleVisible { return true }
        #endif
        return store.modules.contains { ![.network, .battery].contains($0.kind) }
    }

    private var sectionBoundary: some View {
        PanelDivider().padding(.vertical, 6)
    }

    private func metricRow(_ module: MonitorModule, theme: MonitorPanelTheme) -> some View {
        MonitorMetricRow(module: module, theme: theme,
                         isExpanded: expandedKinds.contains(module.kind),
                         openStorage: { StorageWindowPresenter.shared.open(settings: store.settings) },
                         toggleExpansion: { toggleExpansion(module.kind) })
    }

    private func toggleExpansion(_ kind: MonitorKind) {
        if expandedKinds.contains(kind) { expandedKinds.remove(kind) }
        else { expandedKinds.insert(kind) }
    }

    private func openPanelSettings() {
        if let openSettingsAction { openSettingsAction() }
        else { SettingsWindowPresenter.open(openSettings) }
    }
}

extension MonitorKind {
    var panelTitle: String { self == .storage ? "磁盘" : title }
}

private struct MonitorMetricRow: View {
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

    private var warningTint: Color? {
        guard module.kind == .memory, module.isAvailable else { return nil }
        switch module.pressure {
        case .warning: return .orange
        case .critical: return .red
        default: return nil
        }
    }

    private var description: String {
        if module.kind == .network { return "网络，上传 \(value("上传"))，下载 \(value("下载"))" }
        if module.kind == .storage { return "磁盘，已用 \(module.summary)，可用 \(primaryValue)" }
        return module.kind.panelTitle + "，" + primaryValue
            + (warningTint == nil ? "" : "，内存压力" + value("压力"))
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: toggleExpansion) {
                CompactMetricBand(
                    symbol: module.kind == .network ? "wifi" : module.kind.symbol,
                    title: module.kind.panelTitle,
                    primaryValue: primaryValue,
                    caption: module.kind == .storage && module.isAvailable ? "可用" : nil,
                    statusTint: warningTint,
                    statusLabel: warningTint == nil ? nil : "内存压力" + value("压力"),
                    progressFraction: module.panelProgressFraction,
                    helpText: module.kind == .storage
                        ? description + "。可用容量包含系统预计可回收空间"
                        : (warningTint == nil ? nil : "内存压力" + value("压力")),
                    theme: theme,
                    isExpanded: isExpanded, hasDetails: !module.metrics.isEmpty
                ) {
                    if module.kind == .network {
                        NetworkTransferSummary(upload: value("上传"), download: value("下载"), theme: theme)
                    }
                }
            }
            .buttonStyle(PanelRowHeaderButtonStyle(isHovered: isHovered))
            .accessibilityLabel(description)
            .accessibilityIdentifier("panel.metric.\(module.kind.rawValue)")
            .accessibilityValue(isExpanded ? "已展开" : "已收起")
            .accessibilityHint(isExpanded ? "收起详细指标" : "展开详细指标")
            .disabled(module.metrics.isEmpty)
            .onHover { isHovered = $0 }

            AnchoredDisclosureContent(isExpanded: isExpanded) {
                VStack(spacing: 10) {
                    MetricDetailContent(module: module, metrics: module.metrics, theme: theme)
                    if module.kind == .storage {
                        StorageVolumeDetailList(volumes: parseExternalVolumes(module.context))
                        storageFooter
                    }
                }
            }
        }
    }

    private func value(_ name: String) -> String {
        module.metrics.first { $0.name == name }?.value ?? "--"
    }

    private var storageFooter: some View {
        VStack(spacing: 8) {
            PanelDivider()
            HStack(spacing: 6) {
                Text([value("格式"), value("状态")].filter { $0 != "--" }.joined(separator: " · "))
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                Button(action: openStorage) {
                    Label("分析存储", systemImage: "arrow.up.right")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("分析与清理存储")
                .accessibilityIdentifier("storage.openAnalysis")
            }
        }
    }
}

struct AnchoredDisclosureContent<Content: View>: View {
    let isExpanded: Bool
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        content()
            .padding(.bottom, 10)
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

// One system spring drives both the layout and the visible reveal. The host
// follows that measured layout without starting a second window animation.
private struct PanelDisclosureReveal: AnimatableModifier {
    var progress: CGFloat
    let contentHeight: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        // Preserve spring overshoot in layout so the following rows and native shell
        // can lift past their resting height and settle together. Only opacity is clamped.
        let heightFraction = max(0, progress)
        let visibility = min(1, max(0, progress))
        content
            // Clip vertically while leaving room for nested hover glass at both sides.
            .padding(.horizontal, 10)
            .frame(height: contentHeight * heightFraction, alignment: .top)
            .clipped()
            .padding(.horizontal, -10)
            .opacity(Double(visibility))
    }
}

private struct BatteryMonitorRow: View {
    let module: MonitorModule
    let theme: MonitorPanelTheme
    let isExpanded: Bool
    let openSettings: () -> Void
    let toggleExpansion: () -> Void
    @State private var isHovered = false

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

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: toggleExpansion) {
                    HStack(spacing: 10) {
                        Image(systemName: symbol)
                            .font(.system(size: 20)).frame(width: 24)
                            .foregroundStyle(hasBattery && module.isAvailable
                                             ? theme.palette.severityTint(for: module.severity) : .primary)
                        Text(hasBattery ? "电池" : "电源").font(.system(size: 13))
                        PanelMetricReading(value: module.summary, size: 13)
                        Spacer(minLength: 0)
                        if isExpanded { PanelDisclosureIndicator(isExpanded: true, theme: theme) }
                    }
                    .frame(height: CompactMetricLayout.rowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PanelRowHeaderButtonStyle(isHovered: isHovered))
                .onHover { isHovered = $0 }
                .accessibilityLabel("电源 \(module.summary)，\(value("状态"))")
                .accessibilityIdentifier("panel.metric.battery")
                .accessibilityValue(isExpanded ? "已展开" : "已收起")
                .accessibilityHint(isExpanded ? "收起详细指标" : "展开详细指标")
                .disabled(module.metrics.isEmpty)
                PanelToolbar(openSettings: openSettings)
            }
            AnchoredDisclosureContent(isExpanded: isExpanded) {
                MetricDetailContent(module: module, metrics: module.metrics, theme: theme)
            }
        }
    }

    private func value(_ name: String) -> String {
        module.metrics.first { $0.name == name }?.value ?? "--"
    }
}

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


struct PanelDivider: View {
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        Rectangle().fill(Color.primary.opacity(contrast == .increased ? 0.4 : 0.14))
            .frame(height: 1).accessibilityHidden(true)
    }
}

struct PanelVerticalDivider: View {
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        Rectangle().fill(Color.primary.opacity(contrast == .increased ? 0.4 : 0.24))
            .frame(width: 0.5).accessibilityHidden(true)
    }
}

struct PanelDisclosureIndicator: View {
    let isExpanded: Bool
    let theme: MonitorPanelTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 10, height: 18)
            .rotationEffect(.degrees(isExpanded ? 0 : -90))
            .animation(reduceMotion ? nil : (isExpanded ? PanelMotion.symbol : PanelMotion.collapse), value: isExpanded)
    }
}

struct PanelRowHeaderButtonStyle: ButtonStyle {
    var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            // Extend the material, not the text columns or the button's hit region.
            .padding(.horizontal, 10)
            .modifier(PanelHoverGlass(isActive: isHovered || configuration.isPressed))
            .padding(.horizontal, -10)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .animation(reduceMotion ? nil : PanelMotion.interaction, value: configuration.isPressed)
            .animation(reduceMotion ? nil : PanelMotion.interaction, value: isHovered)
    }
}

private struct PanelHoverGlass: ViewModifier {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
    }

    func body(content: Content) -> some View {
        Group {
            if reduceTransparency {
                content.background {
                    if isActive { shape.fill(Color(nsColor: .controlBackgroundColor)) }
                }
            } else if #available(macOS 26.0, *) {
                // Glass affects the complete control, including its adaptive
                // foreground treatment; it is absent while the row is idle.
                content.glassEffect(isActive ? .regular.interactive(!reduceMotion) : .identity, in: shape)
            } else {
                content.background {
                    if isActive { shape.fill(.ultraThinMaterial) }
                }
            }
        }
        .overlay {
            if isActive && (contrast == .increased || reduceTransparency) {
                shape.strokeBorder(Color.primary.opacity(0.35), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct PanelToolbar: View {
    let openSettings: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            PanelVerticalDivider().frame(height: 17)
            action("活动监视器", "waveform.path.ecg", SystemAppActions.openActivityMonitor)
            PanelVerticalDivider().frame(height: 17)
            action("设置", "gearshape", openSettings)
        }
        .fixedSize()
    }

    private func action(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17))
                .frame(width: 25, height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title).accessibilityLabel(title)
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

#Preview("Long readings · light") {
    VStack(spacing: 0) {
        MonitorMetricRow(module: MonitorModule(kind: .storage, value: 91, summary: "91%",
            metrics: [MonitorMetric(name: "可用", value: "1024.24 GB")], samples: []),
            theme: MonitorPanelTheme(palette: MonitorPalette(preference: .balanced, colorScheme: .light)),
            isExpanded: false, openStorage: {}, toggleExpansion: {})
        MonitorMetricRow(module: MonitorModule(kind: .network, value: 50, summary: "",
            metrics: [MonitorMetric(name: "上传", value: "1023 KB/s"), MonitorMetric(name: "下载", value: "999.9 MB/s")], samples: []),
            theme: MonitorPanelTheme(palette: MonitorPalette(preference: .balanced, colorScheme: .light)),
            isExpanded: false, openStorage: {}, toggleExpansion: {})
    }.padding(16).frame(width: 320).preferredColorScheme(.light)
}

#Preview("Unavailable · dark") {
    MonitorMetricRow(module: .placeholder(kind: .cpu),
        theme: MonitorPanelTheme(palette: MonitorPalette(preference: .vibrant, colorScheme: .dark)),
        isExpanded: false, openStorage: {}, toggleExpansion: {})
        .padding(16).frame(width: 320).preferredColorScheme(.dark)
}

#Preview("Long GPU name and address") {
    VStack {
        MetricDetailContent(module: MonitorModule(kind: .gpu, value: 25, summary: "25%", metrics: [], samples: []),
            metrics: [MonitorMetric(name: "型号", value: "Apple Silicon GPU with a long external device description"),
                      MonitorMetric(name: "GPU内存", value: "1024 MB"), MonitorMetric(name: "已分配", value: "2048 MB")],
            theme: MonitorPanelTheme(palette: MonitorPalette(preference: .balanced, colorScheme: .light)))
        MetricDetailContent(module: MonitorModule(kind: .network, value: 0, summary: "--", metrics: [], samples: []),
            metrics: [MonitorMetric(name: "本地 IP", value: "fe80::1234:5678:abcd:ef01%en0 · 192.168.100.123")],
            theme: MonitorPanelTheme(palette: MonitorPalette(preference: .balanced, colorScheme: .light)))
    }.padding(16).frame(width: 320)
}
