import Combine
import Darwin
import Foundation
import IOKit

nonisolated struct MenuBarSystemMetrics: Equatable, Sendable {
    let cpuUsagePercent: Int?
    let gpuUsagePercent: Int?
    let memoryUsagePercent: Int?

    static let placeholders = MenuBarSystemMetrics(
        cpuUsagePercent: nil,
        gpuUsagePercent: nil,
        memoryUsagePercent: nil
    )

    var toolTipText: String {
        "CPU \(formatted(cpuUsagePercent)) · GPU \(formatted(gpuUsagePercent)) · 内存 \(formatted(memoryUsagePercent))"
    }

    private func formatted(_ value: Int?) -> String {
        value.map { "\($0)%" } ?? "--"
    }
}

@MainActor
final class MenuBarSystemMetricsMonitor: ObservableObject {
    @Published private(set) var metrics = MenuBarSystemMetrics.placeholders

    private let sampler = MenuBarSystemMetricsSampler()
    private let refreshInterval: TimeInterval
    private var timerCancellable: AnyCancellable?

    init(refreshInterval: TimeInterval = 5) {
        self.refreshInterval = max(5, refreshInterval)
    }

    deinit {
        timerCancellable?.cancel()
    }

    func refreshAfterWake() {
        sampler.resetCPUHistory()
        metrics = sampler.sample()
    }

    func start() {
        guard timerCancellable == nil else { return }

        metrics = sampler.sample()
        timerCancellable = Timer.publish(
            every: refreshInterval,
            tolerance: min(1, refreshInterval * 0.2),
            on: .main,
            in: .common
        )
        .autoconnect()
        .sink { [weak self] _ in
            guard let self else { return }
            metrics = sampler.sample()
        }
    }
}

private final class MenuBarSystemMetricsSampler {
    private var previousCPUInfo: host_cpu_load_info?
    private let totalMemorySize = MenuBarSystemMetricsSampler.memoryTotalSize()
    private let gpuReader = MenuBarGPUUsageReader()

    func resetCPUHistory() {
        previousCPUInfo = nil
    }

    func sample() -> MenuBarSystemMetrics {
        MenuBarSystemMetrics(
            cpuUsagePercent: cpuUsagePercent(),
            gpuUsagePercent: gpuReader.usagePercent(),
            memoryUsagePercent: memoryUsagePercent()
        )
    }

    private func cpuUsagePercent() -> Int? {
        guard let current = hostCPULoadInfo() else { return nil }
        defer { previousCPUInfo = current }
        guard let previousCPUInfo else { return nil }

        let user = Double(current.cpu_ticks.0 &- previousCPUInfo.cpu_ticks.0)
        let system = Double(current.cpu_ticks.1 &- previousCPUInfo.cpu_ticks.1)
        let idle = Double(current.cpu_ticks.2 &- previousCPUInfo.cpu_ticks.2)
        let nice = Double(current.cpu_ticks.3 &- previousCPUInfo.cpu_ticks.3)
        let total = user + system + idle + nice
        guard total > 0 else { return nil }

        return Self.roundedPercent((user + system + nice) / total * 100)
    }

    private func memoryUsagePercent() -> Int? {
        guard totalMemorySize > 0 else { return nil }

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size
        )
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let pageSize = Double(vm_kernel_page_size)
        let active = Double(stats.active_count) * pageSize
        let speculative = Double(stats.speculative_count) * pageSize
        let inactive = Double(stats.inactive_count) * pageSize
        let wired = Double(stats.wire_count) * pageSize
        let compressed = Double(stats.compressor_page_count) * pageSize
        let purgeable = Double(stats.purgeable_count) * pageSize
        let external = Double(stats.external_page_count) * pageSize
        let used = max(0, active + inactive + speculative + wired + compressed - purgeable - external)

        return Self.roundedPercent(used / totalMemorySize * 100)
    }

    private func hostCPULoadInfo() -> host_cpu_load_info? {
        let expectedCount = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride
        )
        var count = expectedCount
        var info = host_cpu_load_info()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(expectedCount)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info : nil
    }

    private static func memoryTotalSize() -> Double {
        var info = host_basic_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_basic_info_data_t>.size / MemoryLayout<integer_t>.size
        )
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_info(mach_host_self(), HOST_BASIC_INFO, $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.max_mem) : 0
    }

    private static func roundedPercent(_ value: Double) -> Int {
        Int(min(100, max(0, value)).rounded())
    }
}

/// Reads the already-published IOAccelerator utilization dictionary on the
/// menu bar's existing low-frequency timer. Service handles are discovered
/// once and retained so each sample is a single registry-property read.
private final class MenuBarGPUUsageReader {
    private var accelerators: [io_service_t] = []

    init() {
        accelerators = Self.discoverAccelerators()
    }

    deinit {
        accelerators.forEach { IOObjectRelease($0) }
    }

    func usagePercent() -> Int? {
        var highestUsage: Double?

        for accelerator in accelerators {
            guard let stats = Self.performanceStatistics(for: accelerator) else {
                continue
            }
            let usage = Self.doubleValue(stats["Device Utilization %"])
                ?? Self.doubleValue(stats["GPU Activity(%)"])
            guard let usage else { continue }
            highestUsage = max(highestUsage ?? usage, usage)
        }

        guard let highestUsage else { return nil }
        return Int(min(100, max(0, highestUsage)).rounded())
    }

    private static func discoverAccelerators() -> [io_service_t] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        ) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var services: [io_service_t] = []
        while true {
            let service = IOIteratorNext(iterator)
            guard service != IO_OBJECT_NULL else { break }
            services.append(service)
        }
        return services
    }

    private static func performanceStatistics(for service: io_service_t) -> [String: Any]? {
        IORegistryEntryCreateCFProperty(
            service,
            "PerformanceStatistics" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() as? [String: Any]
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if let number = value as? NSNumber {
            return number.doubleValue
        }
        if let string = value as? String {
            return Double(string)
        }
        return nil
    }
}
