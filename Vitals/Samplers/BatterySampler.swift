import Darwin
import Foundation
import IOKit
import IOKit.ps
import OSLog

final class BatterySampler: MonitorSampler {
    var kind: MonitorKind { .battery }

    private var powerTelemetryService: io_service_t = IO_OBJECT_NULL
    private var didSearchPowerTelemetryService = false

    deinit {
        if powerTelemetryService != IO_OBJECT_NULL {
            IOObjectRelease(powerTelemetryService)
        }
    }

    func sample(previous: MonitorModule?) -> MonitorModule {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            AppLogger.sampler.error("BatterySampler failed to read power source info")
            return unavailableModule(previous: previous, summary: "不可用")
        }

        guard let source = sources.first else {
            return unavailableModule(previous: previous, summary: "无电池")
        }

        guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
              let current = doubleValue(description[kIOPSCurrentCapacityKey]),
              let maxCapacity = doubleValue(description[kIOPSMaxCapacityKey]),
              maxCapacity > 0 else {
            AppLogger.sampler.error("BatterySampler received an incomplete power source description")
            return unavailableModule(previous: previous, summary: "不可用")
        }

        let percentage = min(100, max(0, current / maxCapacity * 100))
        let isCharging = (description[kIOPSIsChargingKey] as? Bool) ?? false
        let sourceState = description[kIOPSPowerSourceStateKey] as? String
        let connected = sourceState == kIOPSACPowerValue
        let timeRemaining = timeRemainingText(description: description, connected: connected, isCharging: isCharging)

        let smart = smartBatteryInfo()
        let adapterWatts = smart.adapterWatts ?? externalAdapterWatts()
        let chargingPower = connected ? smart.telemetryChargingWatts : nil
        let systemPower = smart.systemPowerWatts ?? powerTelemetryWatts()

        return MonitorModule(
            kind: .battery,
            value: percentage,
            summary: percent(percentage),
            metrics: [
                MonitorMetric(name: "类型", value: "电池"),
                MonitorMetric(name: "状态", value: isCharging ? "充电中" : (connected ? "外接电源" : "电池供电")),
                MonitorMetric(name: "剩余时间", value: timeRemaining),
                MonitorMetric(name: "适配器", value: wattString(adapterWatts, rounded: true)),
                MonitorMetric(name: "充电功率", value: connected ? wattStringAllowZero(chargingPower) : "--"),
                MonitorMetric(name: "系统功耗（估算）", value: wattString(systemPower)),
                MonitorMetric(name: "电池功耗", value: wattString(smart.batteryPowerWatts)),
                MonitorMetric(name: "健康度", value: smart.healthPercent.map(percent) ?? "--"),
                MonitorMetric(name: "循环数", value: smart.cycleCount.map { "\($0)" } ?? "--"),
                MonitorMetric(name: "最大容量", value: capacityString(smart.maxCapacity)),
                MonitorMetric(name: "设计容量", value: capacityString(smart.designCapacity)),
                MonitorMetric(name: "温度", value: smart.temperatureCelsius.map { "\(String(format: "%.0f", $0))°C" } ?? "--"),
                MonitorMetric(name: "热状态", value: thermalStateText())
            ],
            samples: seedSamples(percentage)
        )
    }

    private func unavailableModule(previous: MonitorModule?, summary: String) -> MonitorModule {
        return MonitorModule(
            kind: .battery,
            value: previous?.value ?? 0,
            summary: summary,
            metrics: [
                MonitorMetric(name: "类型", value: summary == "无电池" ? "无电池" : "--"),
                MonitorMetric(name: "状态", value: summary),
                MonitorMetric(name: "热状态", value: thermalStateText())
            ],
            samples: previous?.samples ?? seedSamples(0),
            isAvailable: false
        )
    }

    private func smartBatteryInfo() -> SmartBatteryInfo {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else {
            return SmartBatteryInfo()
        }
        defer { IOObjectRelease(service) }

        let cycleCount = intRegistryValue(service, "CycleCount")
        let designCapacity = doubleRegistryValue(service, "DesignCapacity")
        let maxCapacity = doubleRegistryValue(service, "AppleRawMaxCapacity")
            ?? doubleRegistryValue(service, "MaxCapacity")
        let voltage = doubleRegistryValue(service, "Voltage")
        let amperage = doubleRegistryValue(service, "Amperage")
        let adapterWatts = adapterWatts(service)
        let systemPowerWatts = systemPowerWatts(service)
        let telemetryChargingWatts = telemetryChargingWatts(service)
        let temperature = doubleRegistryValue(service, "Temperature").map { $0 / 100 }
        let health = if let maxCapacity, let designCapacity, designCapacity > 0 {
            min(100, max(0, maxCapacity / designCapacity * 100))
        } else {
            nil as Double?
        }
        let batteryWatts = if let voltage, let amperage {
            nonZeroWatts(abs(voltage * amperage / 1_000_000))
        } else {
            nil as Double?
        }

        return SmartBatteryInfo(
            cycleCount: cycleCount,
            healthPercent: health,
            batteryPowerWatts: batteryWatts,
            adapterWatts: adapterWatts,
            systemPowerWatts: systemPowerWatts,
            designCapacity: designCapacity,
            maxCapacity: maxCapacity,
            temperatureCelsius: temperature,
            telemetryChargingWatts: telemetryChargingWatts
        )
    }

    private func timeRemainingText(description: [String: Any], connected: Bool, isCharging: Bool) -> String {
        let key = isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
        guard let minutes = intValue(description[key]), minutes > 0 else {
            return connected ? "--" : "计算中"
        }

        let hours = minutes / 60
        let remainder = minutes % 60
        if hours > 0, remainder > 0 {
            return "\(hours)h \(remainder)m"
        }
        if hours > 0 {
            return "\(hours)h"
        }
        return "\(remainder)m"
    }

    private func capacityString(_ value: Double?) -> String {
        guard let value, value > 0 else {
            return "--"
        }
        return "\(Int(value.rounded())) mAh"
    }

    private func thermalStateText() -> String {
        ThermalStateModel.title(for: ProcessInfo.processInfo.thermalState)
    }

    private func adapterWatts(_ service: io_service_t) -> Double? {
        guard let value = IORegistryEntryCreateCFProperty(service, "AdapterDetails" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [String: Any] else {
            return nil
        }
        return doubleValue(value["Watts"])
    }

    private func externalAdapterWatts() -> Double? {
        guard let details = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] else {
            return nil
        }
        return doubleValue(details[kIOPSPowerAdapterWattsKey])
    }

    private func telemetryChargingWatts(_ service: io_service_t) -> Double? {
        guard let value = IORegistryEntryCreateCFProperty(service, "PowerTelemetryData" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [String: Any],
              let bp = signedDoubleValue(value["BatteryPower"]) else {
            return nil
        }
        return Self.chargingWatts(batteryPower: bp)
    }

    /// PowerTelemetryData 的 `BatteryPower` 实测为正时表示正在充电（功率流入电池），为负表示放电。
    /// 非负表示遥测可得（充电中返回功率，未充电返回 0 W）；为负（放电）时返回 nil 表示该项不适用。
    static func chargingWatts(batteryPower: Double) -> Double? {
        batteryPower >= 0 ? batteryPower / 1_000 : nil
    }

    private func powerTelemetryWatts() -> Double? {
        if powerTelemetryService == IO_OBJECT_NULL, !didSearchPowerTelemetryService {
            powerTelemetryService = serviceWithProperty("PowerTelemetryData")
            didSearchPowerTelemetryService = true
        }
        guard powerTelemetryService != IO_OBJECT_NULL else {
            return nil
        }
        return systemPowerWatts(powerTelemetryService)
    }

    private func systemPowerWatts(_ service: io_service_t) -> Double? {
        guard let value = IORegistryEntryCreateCFProperty(service, "PowerTelemetryData" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [String: Any] else {
            return nil
        }

        guard let powerIn = doubleValue(value["SystemPowerIn"]), powerIn > 0 else {
            // 电池供电：用 BatteryPower
            if let bp = signedDoubleValue(value["BatteryPower"]), bp != 0 {
                return abs(bp) / 1_000
            }
            return nil
        }

        let batteryPower = signedDoubleValue(value["BatteryPower"]) ?? 0

        if batteryPower == 0 {
            // 未充电：SystemPowerIn 就是系统功耗
            return powerIn / 1_000
        }

        let systemPower = powerIn - abs(batteryPower)
        if systemPower > 0 {
            // 充电时：系统功耗 = 适配器输入 - 充电功率
            return systemPower / 1_000
        }

        // 遥测瞬时不同步导致差值为负，返回 nil 而非跳到完整 powerIn
        return nil
    }

    private func serviceWithProperty(_ key: String) -> io_service_t {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOService"), &iterator) == KERN_SUCCESS else {
            return IO_OBJECT_NULL
        }
        defer { IOObjectRelease(iterator) }

        while true {
            let service = IOIteratorNext(iterator)
            guard service != IO_OBJECT_NULL else {
                return IO_OBJECT_NULL
            }

            if let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0) {
                value.release()
                return service
            }

            IOObjectRelease(service)
        }
    }

    private func intRegistryValue(_ service: io_service_t, _ key: String) -> Int? {
        guard let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return nil
        }
        return intValue(value)
    }

    private func doubleRegistryValue(_ service: io_service_t, _ key: String) -> Double? {
        guard let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return nil
        }
        return doubleValue(value)
    }
}

private struct SmartBatteryInfo {
    var cycleCount: Int?
    var healthPercent: Double?
    var batteryPowerWatts: Double?
    var adapterWatts: Double?
    var systemPowerWatts: Double?
    var designCapacity: Double?
    var maxCapacity: Double?
    var temperatureCelsius: Double?
    var telemetryChargingWatts: Double?
}
