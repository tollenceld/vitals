import SwiftUI

enum CompactMetricLayout {
    static let rowHeight: CGFloat = 40
    static let secondaryHeight: CGFloat = 20
}

// One compact instrument per line. Names live in tooltips and accessibility;
// the visible reading order is symbol, activity, value, disclosure.
struct CompactMetricBand<Secondary: View>: View {
    let symbol: String
    let title: String
    let primaryValue: String
    var caption: String?
    var captionTint: Color?
    let theme: MonitorPanelTheme
    let tint: Color
    let isExpanded: Bool
    let hasDetails: Bool
    @ViewBuilder let secondary: () -> Secondary

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .regular))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(tint)
                .frame(width: 20)
                .accessibilityLabel(title)

            secondary()
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: CompactMetricLayout.secondaryHeight)
                .clipped()

            if !primaryValue.isEmpty {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(primaryValue)
                        .font(.system(size: 14, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(theme.valueText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if let caption {
                        Text(caption)
                            .font(.system(size: 9))
                            .foregroundStyle(captionTint ?? theme.captionText)
                            .lineLimit(1)
                    }
                }
                .frame(width: 94, alignment: .trailing)
            }

            Group {
                if hasDetails {
                    PanelDisclosureIndicator(isExpanded: isExpanded, theme: theme)
                } else {
                    Color.clear.frame(width: 10, height: 18)
                }
            }
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 10)
        .frame(height: CompactMetricLayout.rowHeight)
        .contentShape(Rectangle())
        .help(title)
    }
}

struct NetworkTransferSummary: View {
    let upload: String
    let download: String
    let theme: MonitorPanelTheme

    var body: some View {
        HStack(spacing: 8) {
            Label(upload, systemImage: "arrow.up")
            Spacer(minLength: 8)
            Label(download, systemImage: "arrow.down")
        }
        .font(.system(size: 12, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(theme.valueText)
        .lineLimit(1)
        .minimumScaleFactor(0.9)
    }
}

#if DEBUG
// Small deterministic fixtures exercise the shared geometry without samplers.
private struct CompactMetricBandPreview: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = MonitorPanelTheme(palette: MonitorPalette(preference: .balanced, colorScheme: colorScheme))
        VStack(spacing: 0) {
            band(.cpu, value: "100%", theme: theme) {
                SparklineChart(samples: [18, 35, 28, 72, 89, 100], tint: theme.moduleTint(for: .cpu))
            }
            band(.gpu, value: "不可用", theme: theme) {
                Text("暂无实时数据").font(.system(size: 10)).foregroundStyle(theme.captionText)
            }
            band(.memory, value: "100%", caption: "压力极高", theme: theme) {
                ProgressMeter(value: 100, tint: theme.moduleTint(for: .memory), theme: theme).frame(height: 4)
            }
            band(.storage, value: "994.66 GB", caption: "可用", theme: theme) {
                ProgressMeter(value: 100, tint: theme.moduleTint(for: .storage), theme: theme).frame(height: 4)
            }
            band(.network, value: "", theme: theme) {
                NetworkTransferSummary(upload: "999.9 MB/s", download: "999.9 MB/s", theme: theme)
            }
            band(.battery, value: "100%", caption: "外接电源", theme: theme) {
                ProgressMeter(value: 100, tint: theme.moduleTint(for: .battery), theme: theme).frame(height: 4)
            }
        }
        .padding(12)
        .frame(width: MonitorConstants.panelWidth)
        .background(colorScheme == .dark ? Color(hex: 0x25272B) : Color(hex: 0xF4F5F7))
    }

    private func band<Content: View>(_ kind: MonitorKind, value: String, caption: String? = nil,
                                    theme: MonitorPanelTheme, @ViewBuilder secondary: @escaping () -> Content) -> some View {
        CompactMetricBand(symbol: kind.symbol, title: kind.title, primaryValue: value, caption: caption,
                          theme: theme, tint: theme.moduleTint(for: kind), isExpanded: false, hasDetails: true,
                          secondary: secondary)
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.captionText.opacity(0.13)).frame(height: 0.5).padding(.horizontal, 12)
            }
    }
}

#Preview("统一指标网格 · 深色") {
    CompactMetricBandPreview().preferredColorScheme(.dark)
}

#Preview("统一指标网格 · 浅色") {
    CompactMetricBandPreview().preferredColorScheme(.light)
}
#endif
