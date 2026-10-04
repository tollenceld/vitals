import Darwin
import Foundation
import IOKit
import OSLog

final class GPUSampler: MonitorSampler {
    var kind: MonitorKind { .gpu }

    private let thermalSampler = ThermalSensorSampler.shared

    func sample(previous: MonitorModule?) -> MonitorModule {
        guard let reading = gpuReading() else {
            AppLogger.sampler.error("gpuReading() returned nil, GPU data unavailable")
            return placeholderModule(.gpu, summary: "无法读取")
        }

        let utilization = reading.utilization.map { min(100, max(0, $0)) }
        let ioReportTemperature = thermalSampler.gpuTemperature()
        let temperature = reading.temperature ?? ioReportTemperature?.celsius
        var metrics = [
            MonitorMetric(name: "型号", value: reading.model),
            MonitorMetric(name: "利用率", value: utilization.map(percent) ?? "--"),
            MonitorMetric(name: "GPU内存", value: reading.usedMemory.map(bytes) ?? "--"),
            MonitorMetric(name: "已分配", value: reading.allocatedMemory.map(bytes) ?? "--")
        ]

        if let temperature {
            let temperatureSource = reading.temperature == nil
                ? (ioReportTemperature?.source ?? "IOReport")
                : "IOAccelerator"
            metrics.append(contentsOf: [
                MonitorMetric(name: "热点温度", value: temperatureString(temperature)),
                MonitorMetric(name: "温度来源", value: temperatureSource)
            ])
        }

        if let renderUtilization = reading.renderUtilization {
            metrics.append(MonitorMetric(name: "渲染", value: percent(renderUtilization)))
        }

        if let tilerUtilization = reading.tilerUtilization {
            metrics.append(MonitorMetric(name: "分块", value: percent(tilerUtilization)))
        }

        return MonitorModule(
            kind: .gpu,
            value: utilization ?? 0,
            summary: utilization.map(percent) ?? "--",
            metrics: metrics,
            samples: seedSamples(utilization ?? 0),
            isAvailable: utilization != nil
        )
    }

    private func gpuReading() -> GPUReading? {
        let accelerators = acceleratorServices()
        guard !accelerators.isEmpty else {
            AppLogger.sampler.error("No IOAccelerator services found")
            return nil
        }
        defer {
            accelerators.forEach { IOObjectRelease($0) }
        }

        var best: GPUReading?
        for accelerator in accelerators {
            guard let stats = registryDictionaryValue(accelerator, "PerformanceStatistics") else {
                AppLogger.sampler.error("Failed to read PerformanceStatistics from IOAccelerator service")
                continue
            }

            let utilization = doubleValue(stats["Device Utilization %"])
                ?? doubleValue(stats["GPU Activity(%)"])
            let render = doubleValue(stats["Renderer Utilization %"])
            let tiler = doubleValue(stats["Tiler Utilization %"])
            let temperature = doubleValue(stats["Temperature(C)"])
            let usedMemory = doubleValue(stats["In use system memory"])
            let allocatedMemory = doubleValue(stats["Alloc system memory"])
            let model = registryStringValue(accelerator, "model")
                ?? registryStringValue(accelerator, "IOClass")
                ?? "GPU"

            let reading = GPUReading(
                model: model,
                utilization: utilization,
                renderUtilization: render,
                tilerUtilization: tiler,
                temperature: temperature,
                usedMemory: usedMemory,
                allocatedMemory: allocatedMemory
            )

            if best == nil || (reading.utilization ?? -1) > (best?.utilization ?? -1) {
                best = reading
            }
        }

        return best
    }

    private func acceleratorServices() -> [io_service_t] {
        var iterator: io_iterator_t = 0
        let result = IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator)
        guard result == KERN_SUCCESS else {
            AppLogger.sampler.error("IOServiceGetMatchingServices for IOAccelerator failed with result: \(result)")
            return []
        }
        defer { IOObjectRelease(iterator) }

        var services: [io_service_t] = []
        while true {
            let service = IOIteratorNext(iterator)
            guard service != IO_OBJECT_NULL else {
                break
            }
            services.append(service)
        }
        return services
    }
}

private struct GPUReading {
    let model: String
    let utilization: Double?
    let renderUtilization: Double?
    let tilerUtilization: Double?
    let temperature: Double?
    let usedMemory: Double?
    let allocatedMemory: Double?
}
