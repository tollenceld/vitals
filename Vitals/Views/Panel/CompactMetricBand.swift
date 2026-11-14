import SwiftUI

enum CompactMetricLayout {
    static let rowHeight: CGFloat = MonitorConstants.panelRowHeight
}

extension MonitorModule {
    var panelProgressFraction: Double? {
        guard isAvailable, value.isFinite else { return nil }
        switch kind {
        case .cpu, .gpu, .memory:
            return min(100, max(0, value)) / 100
        default:
            return nil
        }
    }
}

struct MetricProgressLine: View {
    let fraction: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.primary.opacity(contrast == .increased ? 0.3 : 0.12))
                Rectangle().fill(Color.primary.opacity(0.7))
                    .frame(width: geometry.size.width * fraction)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: fraction)
        }
        .frame(height: 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct CompactMetricBand<Secondary: View>: View {
    let symbol: String
    let title: String
    let primaryValue: String
    var caption: String?
    var statusTint: Color?
    var statusLabel: String?
    var progressFraction: Double?
    var helpText: String?
    let theme: MonitorPanelTheme
    let isExpanded: Bool
    let hasDetails: Bool
    @ViewBuilder let secondary: () -> Secondary

    var body: some View {
        Group {
            if let helpText { content.help(helpText) }
            else { content }
        }
    }

    private var content: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .regular))
                .symbolRenderingMode(.monochrome)
                .frame(width: 24)
                .overlay(alignment: .bottomTrailing) {
                    if let statusTint {
                        Image(systemName: "circle.fill")
                            .font(.system(size: 4)).foregroundStyle(statusTint)
                    }
                }
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 13))
                .fixedSize()
            secondary()
            Spacer(minLength: 0)
            if !primaryValue.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if let caption {
                        Text(caption).font(.system(size: 12))
                    }
                    PanelMetricReading(value: primaryValue, size: 14)
                }
                .layoutPriority(1)
            }
            if hasDetails {
                PanelDisclosureIndicator(isExpanded: isExpanded, theme: theme)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(theme.primaryText)
        .frame(height: CompactMetricLayout.rowHeight)
        .overlay(alignment: .bottom) {
            if let progressFraction, !isExpanded {
                MetricProgressLine(fraction: progressFraction)
                    .padding(.leading, 78)
                    .padding(.trailing, 38)
                    .padding(.bottom, 5)
            }
        }
        .contentShape(Rectangle())
    }
}

struct PanelMetricReading: View {
    let value: String
    var size: CGFloat = 14

    private var components: (number: String, unit: String?) {
        let parts = value.split(separator: " ")
        let units: Set<String> = ["B", "KB", "MB", "GB", "TB", "B/s", "KB/s", "MB/s", "GB/s", "RPM"]
        if parts.count == 2, units.contains(String(parts[1])) {
            return (String(parts[0]), String(parts[1]))
        }
        return (value, nil)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(components.number).font(.system(size: size))
            if let unit = components.unit {
                Text(unit).font(.system(size: max(10, size - 1)))
                    .foregroundStyle(.secondary)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value)
    }
}

struct NetworkTransferSummary: View {
    let upload: String
    let download: String
    let theme: MonitorPanelTheme

    var body: some View {
        HStack(spacing: 6) {
            transfer(upload, symbol: "arrow.up", label: "上传")
            PanelVerticalDivider().frame(height: 16)
            transfer(download, symbol: "arrow.down", label: "下载")
        }
        .frame(maxWidth: .infinity)
        .foregroundStyle(theme.valueText)
    }

    private func transfer(_ value: String, symbol: String, label: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(.secondary)
            PanelMetricReading(value: value, size: 12)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(value)")
    }
}
