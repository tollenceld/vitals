#if DIRECT_DISTRIBUTION
import Foundation

final class FanSampler: MonitorSampler {
    var kind: MonitorKind { .fan }

    func sample(previous: MonitorModule?) -> MonitorModule {
        if let snapshot = SMCFanReader.shared.readSnapshot() {
            return module(from: snapshot)
        }

        return MonitorModule(
            kind: .fan,
            value: 0,
            summary: "不可用",
            metrics: [
                MonitorMetric(name: "当前转速", value: "-- RPM"),
                MonitorMetric(name: "控制方式", value: "系统自动"),
                MonitorMetric(name: "控制支持", value: "只读监测"),
                MonitorMetric(name: "数据来源", value: "无公开 RPM 接口")
            ],
            samples: seedSamples(0),
            isAvailable: false
        )
    }

    private func module(from snapshot: FanSnapshot) -> MonitorModule {
        let averageRPM = snapshot.averageRPM ?? 0
        let summary = "\(snapshot.readings.count) 个 · \(rpmString(averageRPM))"
        let metrics = snapshot.readings.flatMap { reading in
            [
                MonitorMetric(name: "风扇 \(reading.index + 1)", value: rpmString(reading.currentRPM)),
                MonitorMetric(name: "目标 \(reading.index + 1)", value: rpmString(reading.targetRPM)),
                MonitorMetric(name: "范围 \(reading.index + 1)", value: rpmRangeString(minimum: reading.minimumRPM, maximum: reading.maximumRPM)),
                MonitorMetric(name: "模式 \(reading.index + 1)", value: reading.controlMode)
            ]
        } + [
            MonitorMetric(name: "控制支持", value: snapshot.controlSupport),
            MonitorMetric(name: "数据来源", value: snapshot.source)
        ]

        return MonitorModule(
            kind: .fan,
            value: snapshot.averageLoad,
            summary: summary,
            metrics: metrics,
            samples: seedSamples(snapshot.averageLoad)
        )
    }

    private func rpmString(_ value: Double?) -> String {
        guard let value else {
            return "-- RPM"
        }
        return "\(Int(value.rounded())) RPM"
    }

    private func rpmRangeString(minimum: Double?, maximum: Double?) -> String {
        "\(rpmString(minimum)) - \(rpmString(maximum))"
    }
}
#endif
