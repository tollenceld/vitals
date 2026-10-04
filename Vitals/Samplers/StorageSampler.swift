import Foundation
import OSLog

final class StorageSampler: MonitorSampler {
    var kind: MonitorKind { .storage }

    func sample(previous: MonitorModule?) -> MonitorModule {
        do {
            let rootURL = URL(fileURLWithPath: "/")
            let values = try rootURL.resourceValues(forKeys: [
                .volumeTotalCapacityKey,
                .volumeAvailableCapacityKey,
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeLocalizedFormatDescriptionKey,
                .volumeIsReadOnlyKey
            ])
            let attributes = try FileManager.default.attributesOfFileSystem(forPath: "/")
            let total = Double(values.volumeTotalCapacity ?? Int((attributes[.systemSize] as? NSNumber)?.int64Value ?? 0))
            let free = Double(values.volumeAvailableCapacity ?? Int((attributes[.systemFreeSize] as? NSNumber)?.int64Value ?? 0))
            let capacity = StorageCapacity(total: total, free: free, importantAvailable: values.volumeAvailableCapacityForImportantUsage.map(Double.init))
            let used = capacity.used
            let percentage = capacity.percentage

            return MonitorModule(
                kind: .storage,
                context: externalVolumesJSON(),
                value: percentage,
                summary: percent(percentage),
                metrics: [
                    MonitorMetric(name: "已用", value: bytes(used)),
                    MonitorMetric(name: "可用", value: bytes(capacity.available)),
                    MonitorMetric(name: "空闲", value: bytes(capacity.free)),
                    MonitorMetric(name: "预计可回收", value: bytes(capacity.reclaimable)),
                    MonitorMetric(name: "总量", value: bytes(total)),
                    MonitorMetric(name: "格式", value: values.volumeLocalizedFormatDescription ?? "--"),
                    MonitorMetric(name: "状态", value: values.volumeIsReadOnly == true ? "只读" : "可写")
                ],
                samples: seedSamples(percentage)
            )
        } catch {
            AppLogger.sampler.error("StorageSampler failed to read storage info: \(error.localizedDescription, privacy: .public)")
            return placeholderModule(.storage, summary: "无法读取")
        }
    }

    private func externalVolumesJSON() -> String? {
        let volumes = detectExternalVolumes()
        guard !volumes.isEmpty else { return nil }

        let payload = volumes.map { vol in
            let pct = vol.total > 0 ? Int((vol.used / vol.total * 100).rounded()) : 0
            return ExternalVolumePayload(
                name: vol.name,
                used: bytes(vol.used),
                free: bytes(vol.free),
                total: bytes(vol.total),
                percentage: pct,
                format: vol.format,
                status: vol.status
            )
        }

        guard let data = try? JSONEncoder().encode(payload) else {
            return nil
        }

        return String(data: data, encoding: .utf8)
    }

    private func detectExternalVolumes() -> [ExternalVolume] {
        let keys: [URLResourceKey] = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeNameKey,
            .volumeIsInternalKey,
            .volumeIsEjectableKey,
            .volumeIsReadOnlyKey,
            .volumeLocalizedFormatDescriptionKey
        ]
        guard let volumeURLs = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: []) else {
            return []
        }

        var volumes: [ExternalVolume] = []
        for url in volumeURLs {
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  let totalCapacity = values.volumeTotalCapacity,
                  let availableCapacity = values.volumeAvailableCapacity,
                  let name = values.volumeName,
                  // 用 volumeIsInternalKey == false 检测外置卷，比 removable 更准确
                  values.volumeIsInternal == false else {
                continue
            }

            let total = Double(totalCapacity)
            let capacity = StorageCapacity(total: total, free: Double(availableCapacity), importantAvailable: values.volumeAvailableCapacityForImportantUsage.map(Double.init))
            let free = capacity.available
            let used = capacity.used

            guard total > 0 else { continue }

            let ejectable = values.volumeIsEjectable == true ? "可弹出" : "固定"
            let writable = values.volumeIsReadOnly == true ? "只读" : "可写"
            volumes.append(ExternalVolume(
                name: name,
                used: used,
                free: free,
                total: total,
                format: values.volumeLocalizedFormatDescription ?? "--",
                status: "\(ejectable) · \(writable)"
            ))
        }

        // 最多 3 个，避免撑高面板
        return Array(volumes.prefix(3))
    }
}

private struct ExternalVolume {
    let name: String
    let used: Double
    let free: Double
    let total: Double
    let format: String
    let status: String
}

private struct ExternalVolumePayload: Encodable {
    let name: String
    let used: String
    let free: String
    let total: String
    let percentage: Int
    let format: String
    let status: String
}

// Available capacity includes space macOS expects to recover from nonessential data.
// Keep raw free bytes separately; never add the available estimate to free bytes.
nonisolated struct StorageCapacity: Sendable {
    let total: Double
    let free: Double
    let available: Double
    var reclaimable: Double { max(0, available - free) }
    var used: Double { max(0, total - available) }
    var percentage: Double { total > 0 ? used / total * 100 : 0 }

    init(total: Double, free: Double, importantAvailable: Double?) {
        self.total = max(0, total)
        self.free = min(self.total, max(0, free))
        let estimate = importantAvailable.flatMap { $0 >= 0 ? $0 : nil } ?? self.free
        self.available = min(self.total, max(self.free, estimate))
    }
}
