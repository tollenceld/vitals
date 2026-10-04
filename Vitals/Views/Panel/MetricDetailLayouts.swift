import SwiftUI

struct MetricDetailContent: View {
    let module: MonitorModule
    let metrics: [MonitorMetric]
    let tint: Color
    let theme: MonitorPanelTheme

    var body: some View {
        VStack(spacing: 7) {
            DetailSeparator(kind: module.kind, theme: theme)

            detailLayout
                .padding(.horizontal, 4)
        }
    }

    @ViewBuilder
    private var detailLayout: some View {
        switch module.kind {
        case .cpu:
            GroupedMetricDetailLayout(
                kind: module.kind,
                tint: tint,
                theme: theme,
                sections: [
                    section("使用", "gauge.with.dots.needle.33percent", ["系统", "用户", "闲置"]),
                    section("温度", "thermometer.medium", ["热点温度", "温度来源"]),
                    section("负载", "waveform.path.ecg", ["负载 1m", "负载 5m", "负载 15m"]),
                    section("硬件", "cpu", ["核心", "可用核心", "启动时间"])
                ]
            )
        case .gpu:
            GroupedMetricDetailLayout(
                kind: module.kind,
                tint: tint,
                theme: theme,
                sections: [
                    section("设备", "display", ["型号"]),
                    section("资源", "memorychip", ["GPU内存", "已分配"]),
                    section("活动", "sparkline", ["渲染", "分块"]),
                    section("温度", "thermometer.medium", ["热点温度", "温度来源"])
                ]
            )
#if DIRECT_DISTRIBUTION
        case .fan:
            FanDetailLayout(metrics: metrics, kind: module.kind, tint: tint, theme: theme)
#endif
        case .memory:
            GroupedMetricDetailLayout(
                kind: module.kind,
                tint: tint,
                theme: theme,
                sections: [
                    section("概览", "memorychip", ["已用", "总量", "压力"]),
                    section("组成", "square.stack.3d.up", ["活跃", "非活跃", "常驻", "压缩"]),
                    section("缓存", "externaldrive.connected.to.line.below", ["文件缓存", "可清除", "空闲"]),
                    section("交换", "arrow.left.arrow.right", ["交换已用", "交换总量"])
                ]
            )
        case .storage:
            FallbackMetricDetailLayout(metrics: metrics, kind: module.kind, tint: tint, theme: theme)
        case .network:
            GroupedMetricDetailLayout(
                kind: module.kind,
                tint: tint,
                theme: theme,
                sections: [
                    section("连接", "network", ["接口", "IP 地址"]),
                    section("传输", "arrow.up.arrow.down", ["上传", "下载", "发送包", "接收包"]),
                    section("健康", "checkmark.seal", ["错误包"])
                ]
            )
        case .battery:
            GroupedMetricDetailLayout(
                kind: module.kind,
                tint: tint,
                theme: theme,
                sections: [
                    section("状态", "bolt.badge.automatic", ["状态", "剩余时间", "热状态"]),
                    section("电源", "powerplug", ["适配器", "充电功率", "功耗", "电池功耗"]),
                    section("电池", "battery.100percent", ["健康度", "循环数", "最大容量", "设计容量", "温度"])
                ]
            )
        }
    }

    private func section(_ title: String, _ symbol: String, _ names: [String]) -> MetricDetailSection {
        MetricDetailSection(
            title: title,
            systemImage: symbol,
            metrics: names.compactMap(metric(named:))
        )
    }

    private func metric(named name: String) -> MonitorMetric? {
        metrics.first { $0.name == name }
    }
}

private struct MetricDetailSection: Identifiable {
    let title: String
    let systemImage: String
    let metrics: [MonitorMetric]

    var id: String { title }
}

private struct DetailSeparator: View {
    let kind: MonitorKind
    let theme: MonitorPanelTheme

    var body: some View {
        Rectangle()
            .fill(theme.rowSeparator(for: kind))
            .frame(height: 1)
            .padding(.horizontal, 4)
    }
}

private struct GroupedMetricDetailLayout: View {
    let kind: MonitorKind
    let tint: Color
    let theme: MonitorPanelTheme
    let sections: [MetricDetailSection]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(nonEmptySections) { section in
                MetricDetailSectionView(section: section, kind: kind, tint: tint, theme: theme)
            }
        }
    }

    private var nonEmptySections: [MetricDetailSection] {
        sections.filter { !$0.metrics.isEmpty }
    }
}

private struct MetricDetailSectionView: View {
    let section: MetricDetailSection
    let kind: MonitorKind
    let tint: Color
    let theme: MonitorPanelTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if section.title != "详情" {
                Text(section.title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            // Small, eager grids have a stable intrinsic height during disclosure.
            // Long hardware names and addresses get the full reading width.
            Grid(horizontalSpacing: 12, verticalSpacing: 4) {
                ForEach(Array(metricRows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        if row.count == 1 {
                            MetricDetailTile(metric: row[0], kind: kind, theme: theme)
                                .gridCellColumns(2)
                        } else {
                            MetricDetailTile(metric: row[0], kind: kind, theme: theme)
                            MetricDetailTile(metric: row[1], kind: kind, theme: theme)
                        }
                    }
                }
            }
        }
    }

    private var metricRows: [[MonitorMetric]] {
        var rows: [[MonitorMetric]] = []
        var pending: [MonitorMetric] = []
        for metric in section.metrics {
            if ["型号", "IP 地址", "启动时间", "温度来源", "适配器", "挂载点", "预计可回收", "最大容量", "设计容量"].contains(metric.name) {
                if !pending.isEmpty { rows.append(pending); pending = [] }
                rows.append([metric])
            } else {
                pending.append(metric)
                if pending.count == 2 { rows.append(pending); pending = [] }
            }
        }
        if !pending.isEmpty { rows.append(pending) }
        return rows
    }
}

private struct MetricDetailTile: View {
    let metric: MonitorMetric
    let kind: MonitorKind
    let theme: MonitorPanelTheme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(metric.name)
                .help(metric.name == "可用" ? "包含系统预计可回收空间" : metric.name)
                .font(.system(size: 10))
                .foregroundStyle(theme.captionText)
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(metric.value)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(theme.secondaryText)
                .lineLimit(2)
                .fixedSize(horizontal: metric.value.count < 14, vertical: true)
                .help(metric.value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 3)
        .padding(.vertical, 2)
    }
}

#if DIRECT_DISTRIBUTION
private struct FanDetailLayout: View {
    let metrics: [MonitorMetric]
    let kind: MonitorKind
    let tint: Color
    let theme: MonitorPanelTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !fanItems.isEmpty {
                ForEach(fanItems) { item in
                    FanStatusCard(item: item, kind: kind, tint: tint, theme: theme)
                }
            } else {
                FallbackMetricDetailLayout(metrics: metrics, kind: kind, tint: tint, theme: theme)
            }

            if !footerMetrics.isEmpty {
                DetailChipBar(metrics: footerMetrics, kind: kind, theme: theme)
            }
        }
    }

    private var fanItems: [FanDetailItem] {
        let indices = metrics.compactMap { metric -> Int? in
            guard metric.name.hasPrefix("风扇 ") else {
                return nil
            }
            return Int(metric.name.replacingOccurrences(of: "风扇 ", with: ""))
        }

        return Array(Set(indices)).sorted().compactMap { index in
            guard let current = metricValue("风扇 \(index)") else {
                return nil
            }
            return FanDetailItem(
                index: index,
                current: current,
                target: metricValue("目标 \(index)") ?? "-- RPM",
                range: metricValue("范围 \(index)") ?? "-- RPM - -- RPM",
                mode: metricValue("模式 \(index)") ?? "系统自动"
            )
        }
    }

    private var footerMetrics: [MonitorMetric] {
        metrics.filter { ["控制支持", "数据来源"].contains($0.name) }
    }

    private func metricValue(_ name: String) -> String? {
        metrics.first { $0.name == name }?.value
    }
}

private struct FanDetailItem: Identifiable {
    let index: Int
    let current: String
    let target: String
    let range: String
    let mode: String

    var id: Int { index }

    var currentRPM: Double? {
        numbers(in: current).first
    }

    var targetRPM: Double? {
        numbers(in: target).first
    }

    var rangeBounds: (minimum: Double?, maximum: Double?) {
        let values = numbers(in: range)
        return (values.first, values.dropFirst().first)
    }

    var progress: Double {
        guard let currentRPM, let maximum = rangeBounds.maximum, maximum > 0 else {
            return 0
        }
        return min(100, max(0, currentRPM / maximum * 100))
    }

    var minimumText: String {
        guard let value = rangeBounds.minimum else {
            return "-- RPM"
        }
        return "\(Int(value.rounded())) RPM"
    }

    var maximumText: String {
        guard let value = rangeBounds.maximum else {
            return "-- RPM"
        }
        return "\(Int(value.rounded())) RPM"
    }
}

private struct FanStatusCard: View {
    let item: FanDetailItem
    let kind: MonitorKind
    let tint: Color
    let theme: MonitorPanelTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "fanblades")
                    .font(.system(size: 10, weight: .semibold))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(tint)

                Text("风扇 \(item.index)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.primaryText)

                Spacer(minLength: 8)

                Text(item.mode)
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.captionText)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background {
                        Capsule()
                            .fill(theme.badgeFill(for: kind))
                    }
            }

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(item.current)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(theme.valueText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)

                Spacer(minLength: 6)

                FanInlineStat(label: "目标", value: item.target, theme: theme)
            }

            ProgressMeter(value: item.progress, tint: tint, theme: theme)
                .frame(height: 3)

            HStack(spacing: 8) {
                FanInlineStat(label: "最低", value: item.minimumText, theme: theme)
                FanInlineStat(label: "最高", value: item.maximumText, theme: theme)
            }
        }
        .padding(8)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.badgeFill(for: kind).opacity(0.64))
        }
    }
}

private struct FanInlineStat: View {
    let label: String
    let value: String
    let theme: MonitorPanelTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 8, weight: .medium))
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

private struct DetailChipBar: View {
    let metrics: [MonitorMetric]
    let kind: MonitorKind
    let theme: MonitorPanelTheme

    var body: some View {
        HStack(spacing: 6) {
            ForEach(metrics) { metric in
                HStack(spacing: 4) {
                    Text(shortName(for: metric.name))
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(theme.captionText)

                    Text(metric.value)
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .help(metric.value)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background {
                    Capsule()
                        .fill(theme.badgeFill(for: kind).opacity(0.7))
                }
            }
        }
    }

    private func shortName(for name: String) -> String {
        switch name {
        case "控制支持":
            return "控制"
        case "数据来源":
            return "来源"
        default:
            return name
        }
    }
}

#endif

private struct FallbackMetricDetailLayout: View {
    let metrics: [MonitorMetric]
    let kind: MonitorKind
    let tint: Color
    let theme: MonitorPanelTheme

    var body: some View {
        GroupedMetricDetailLayout(
            kind: kind,
            tint: tint,
            theme: theme,
            sections: [
                MetricDetailSection(title: "详情", systemImage: kind.symbol, metrics: metrics)
            ]
        )
    }
}

private func numbers(in text: String) -> [Double] {
    text.split { character in
        !(character.isNumber || character == ".")
    }
    .compactMap { Double($0) }
}
