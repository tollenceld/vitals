import SwiftUI

struct MetricDetailContent: View {
    let module: MonitorModule
    let metrics: [MonitorMetric]
    let theme: MonitorPanelTheme
    var showTopDivider: Bool = true

    var body: some View {
        VStack(spacing: 0) {
            if showTopDivider { PanelDivider() }
            detailLayout
        }
    }

    @ViewBuilder
    private var detailLayout: some View {
        switch module.kind {
        case .cpu:
            DetailMetricColumns(metrics: required(["系统", "用户", "闲置"]))
            PanelDivider()
            HStack(spacing: 6) {
                Text("负载").font(.system(size: 11)).foregroundStyle(.secondary)
                DetailMetricColumns(metrics: required(["负载 1m", "负载 5m", "负载 15m"])
                    .map { MonitorMetric(name: $0.name.replacingOccurrences(of: "负载 ", with: ""), value: $0.value) })
            }
            PanelDivider()
            DetailMetricColumns(metrics: required(["核心", "可用核心", "启动时间"]))
            section("传感器", ["热点温度", "温度来源"])
        case .gpu:
            section("", ["型号"])
            section("资源", ["GPU内存", "已分配"])
            section("活动", ["渲染", "分块"])
            section("传感器", ["热点温度", "温度来源"])
        #if DIRECT_DISTRIBUTION
        case .fan:
            FanDetailLayout(metrics: metrics)
        #endif
        case .memory:
            section("", ["已用", "总量", "压力"])
            section("组成", ["活跃", "非活跃", "常驻", "压缩"])
            section("缓存", ["文件缓存", "可清除", "空闲"])
            section("交换", ["交换已用", "交换总量"])
        case .storage:
            VStack(spacing: 6) {
                ForEach(selected(["已用", "空闲", "预计可回收", "总量"])) { metric in
                    DetailMetricLedger(metric: metric)
                }
            }.padding(.top, 10)
        case .network:
            section("", ["接口", "本地 IP"])
            PublicIPSection()
            section("传输", ["上传", "下载", "发送包", "接收包"])
            section("健康", ["错误包"])
        case .battery:
            section("", ["状态", "剩余时间", "热状态"])
            section("电源", ["适配器", "充电功率", "系统功耗（估算）", "电池功耗"])
            section("电池", ["健康度", "循环数", "最大容量", "设计容量", "温度"])
        }
    }

    private func selected(_ names: [String]) -> [MonitorMetric] {
        names.compactMap { name in metrics.first { $0.name == name } }
    }

    private func required(_ names: [String]) -> [MonitorMetric] {
        names.map { name in metrics.first { $0.name == name } ?? MonitorMetric(name: name, value: "--") }
    }

    @ViewBuilder
    private func section(_ title: String, _ names: [String]) -> some View {
        let values = selected(names)
        if !values.isEmpty {
            DetailMetricSection(title: title, metrics: values)
        }
    }
}

private struct DetailMetricColumns: View {
    let metrics: [MonitorMetric]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(metrics.enumerated()), id: \.element.id) { index, metric in
                if index > 0 { PanelVerticalDivider().frame(height: 27) }
                VStack(spacing: 5) {
                    Text(metric.name).font(.system(size: 11)).foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(metric.value).font(.system(size: metric.value.count > 8 ? 12 : 14))
                        .monospacedDigit().lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 3)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("panel.detail.\(metric.name)")
            }
        }
        .padding(.vertical, 11)
    }
}

private struct DetailMetricSection: View {
    let title: String
    let metrics: [MonitorMetric]

    private var fullWidthMetrics: [MonitorMetric] {
        metrics.filter { ["型号", "接口", "本地 IP", "状态", "热状态", "温度来源", "控制支持", "数据来源"].contains($0.name) || $0.value.count > 18 }
    }
    private var columnMetrics: [MonitorMetric] {
        metrics.filter { metric in !fullWidthMetrics.contains { $0.id == metric.id } }
    }
    private var columnRows: [[MonitorMetric]] {
        let count = columnMetrics.count == 4 ? 2 : 3
        return stride(from: 0, to: columnMetrics.count, by: count).map {
            Array(columnMetrics[$0..<min($0 + count, columnMetrics.count)])
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !title.isEmpty {
                PanelDivider().padding(.bottom, 10)
                Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            ForEach(fullWidthMetrics) { metric in
                DetailMetricLedger(metric: metric).padding(.vertical, 4)
            }
            ForEach(Array(columnRows.enumerated()), id: \.offset) { _, row in
                DetailMetricColumns(metrics: row)
            }
        }
        .padding(.top, title.isEmpty ? 8 : 0)
        .padding(.bottom, 6)
    }
}

private struct DetailMetricLedger: View {
    let metric: MonitorMetric

    var body: some View {
        Group {
            if metric.value.count > 20 {
                VStack(alignment: .leading, spacing: 4) {
                    label
                    value
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    label
                    Spacer(minLength: 4)
                    value
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: 22)
        .accessibilityElement(children: .combine)
        .help(metric.name == "预计可回收" ? "系统估计可回收的空间，已包含在可用容量中" : metric.value)
    }

    private var label: some View {
        Text(metric.name).font(.system(size: 11)).foregroundStyle(.secondary)
    }
    private var value: some View {
        Text(metric.value).font(.system(size: 13)).monospacedDigit()
            .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }
}

#if DIRECT_DISTRIBUTION
private struct FanDetailLayout: View {
    let metrics: [MonitorMetric]

    private var indices: [Int] {
        metrics.compactMap { metric in
            guard metric.name.hasPrefix("风扇 ") else { return nil }
            return Int(metric.name.dropFirst(3))
        }.sorted()
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(indices, id: \.self) { index in
                DetailMetricSection(title: "风扇 \(index)", metrics:
                    ["风扇 \(index)", "目标 \(index)", "范围 \(index)", "模式 \(index)"].compactMap { name in
                        metrics.first { $0.name == name }.map { metric in
                            MonitorMetric(name: metric.name.hasPrefix("风扇 ") ? "当前" : String(metric.name.prefix(2)), value: metric.value)
                        }
                    })
            }
            DetailMetricSection(title: indices.isEmpty ? "" : "说明", metrics:
                metrics.filter { indices.isEmpty || ["控制支持", "数据来源"].contains($0.name) })
        }
    }
}
#endif
