import Foundation
import SwiftUI
import Combine
import OSLog

enum StatusIndicatorSource: String, CaseIterable, Identifiable {
    case combined
    case cpu
    case gpu
    case memory

    var id: String { rawValue }

    var title: String {
        switch self {
        case .combined: "综合"
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: "内存"
        }
    }
}

enum MemoryPressureLevel: Equatable {
    case normal
    case warning
    case critical
    case unknown
}

nonisolated enum MonitorSeverity: Equatable {
    case calm
    case warning
    case critical

    var title: String {
        switch self {
        case .calm:
            String(localized: "severity.calm")
        case .warning:
            String(localized: "severity.warning")
        case .critical:
            String(localized: "severity.critical")
        }
    }
}

enum MonitorKind: String, CaseIterable, Identifiable {
    case cpu
    case gpu
#if DIRECT_DISTRIBUTION
    case fan
#endif
    case memory
    case storage
    case network
    case battery

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpu:
            String(localized: "kind.cpu")
        case .gpu:
            String(localized: "kind.gpu")
#if DIRECT_DISTRIBUTION
        case .fan:
            String(localized: "kind.fan")
#endif
        case .memory:
            String(localized: "kind.memory")
        case .storage:
            String(localized: "kind.storage")
        case .network:
            String(localized: "kind.network")
        case .battery:
            String(localized: "kind.battery")
        }
    }

    var symbol: String {
        switch self {
        case .cpu:
            "cpu"
        case .gpu:
            "display"
#if DIRECT_DISTRIBUTION
        case .fan:
            "fanblades"
#endif
        case .memory:
            "memorychip"
        case .storage:
            "internaldrive"
        case .network:
            "network"
        case .battery:
            "powerplug"
        }
    }
}

struct MonitorMetric: Identifiable {
    let name: String
    let value: String

    var id: String { name }
}

struct MonitorModule: Identifiable {
    let kind: MonitorKind
    var context: String? = nil
    var value: Double
    var summary: String
    var metrics: [MonitorMetric]
    var samples: [Double]
    var pressure: MemoryPressureLevel? = nil
    var isAvailable = true

    var id: MonitorKind { kind }

    var severity: MonitorSeverity {
        guard isAvailable else { return .calm }

        switch kind {
#if DIRECT_DISTRIBUTION
        case .cpu, .gpu, .fan, .memory, .storage:
            if value >= MonitorConstants.criticalThreshold { return .critical }
            if value >= MonitorConstants.warningThreshold { return .warning }
            return .calm
#else
        case .cpu, .gpu, .memory, .storage:
            if value >= MonitorConstants.criticalThreshold { return .critical }
            if value >= MonitorConstants.warningThreshold { return .warning }
            return .calm
#endif
        case .network:
            if value >= MonitorConstants.networkWarningThreshold { return .warning }
            return .calm
        case .battery:
            if metrics.first(where: { $0.name == "类型" })?.value == "外接电源" {
                return .calm
            }
            if value <= MonitorConstants.batteryCriticalThreshold { return .critical }
            if value <= MonitorConstants.batteryWarningThreshold { return .warning }
            return .calm
        }
    }

    nonisolated static func placeholder(kind: MonitorKind) -> MonitorModule {
        MonitorModule(
            kind: kind,
            context: nil,
            value: 0,
            summary: "--",
            metrics: [
                MonitorMetric(name: String(localized: "metric.current"), value: "--"),
                MonitorMetric(name: String(localized: "metric.average"), value: "--"),
                MonitorMetric(name: String(localized: "metric.peak"), value: "--")
            ],
            samples: [],
            isAvailable: false
        )
    }
}

final class MonitorStore: ObservableObject {
    let settings: MonitorSettings

    @Published private(set) var modules: [MonitorModule]
    @Published var selectedKind: MonitorKind = .cpu

    private var allModules: [MonitorModule]
    private let refreshSchedule = MonitorRefreshSchedule()
    private var timerCancellable: AnyCancellable?
    private let sampler = SystemMonitorSampler()
    private let samplingQueue = DispatchQueue(label: "vitals.sampling", qos: .utility)
    private var pendingKinds: Set<MonitorKind> = []
    private var isSampling = false
    private var isPanelVisible = false
    private var cancellables: Set<AnyCancellable> = []

    init() {
        let settings = MonitorSettings()
        let initialModules = MonitorKind.allCases.map(MonitorModule.placeholder)
        self.settings = settings
        allModules = initialModules
        modules = initialModules.filter { settings.isVisible($0.kind) }
        settings.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.modules = self.visibleModules(from: self.allModules)
                self.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    deinit {
        timerCancellable?.cancel()
        cancellables.removeAll()
    }

    var selectedModule: MonitorModule {
        allModules.first { $0.kind == selectedKind }
            ?? allModules.first
            ?? MonitorModule.placeholder(kind: selectedKind)
    }

    var combinedComputeLoad: Double {
        switch settings.statusIndicatorSource {
        case .combined:
            let cpu = allModules.first { $0.kind == .cpu }
            let gpu = allModules.first { $0.kind == .gpu }
            let memoryPressure = allModules.first { $0.kind == .memory }?.pressure ?? .unknown
            return ComputeLoadModel.combinedAvailable(
                cpuValue: cpu?.isAvailable == true ? cpu?.value : nil,
                gpuValue: gpu?.isAvailable == true ? gpu?.value : nil,
                memoryPressure: memoryPressure
            )
        case .cpu:
            return allModules.first { $0.kind == .cpu }?.value ?? 0
        case .gpu:
            return allModules.first { $0.kind == .gpu }?.value ?? 0
        case .memory:
            return allModules.first { $0.kind == .memory }?.value ?? 0
        }
    }

    var statusIndicatorLoadLevel: ComputeLoadLevel {
        switch settings.statusIndicatorSource {
        case .combined, .cpu, .gpu:
            return ComputeLoadModel.loadLevel(for: combinedComputeLoad)
        case .memory:
            let pressure = allModules.first { $0.kind == .memory }?.pressure ?? .unknown
            switch pressure {
            case .normal: return .idle
            case .warning: return .busy
            case .critical: return .stressed
            case .unknown: return .working
            }
        }
    }

    func setPanelVisible(_ isVisible: Bool) {
        guard isPanelVisible != isVisible else { return }
        isPanelVisible = isVisible

        if isVisible {
            refreshSchedule.markRefreshed(MonitorKind.allCases, at: Date())
            enqueueSampling(kinds: MonitorKind.allCases)
            startSamplingTimer()
        } else {
            timerCancellable?.cancel()
            timerCancellable = nil
            pendingKinds.removeAll()
        }
    }

    private func startSamplingTimer() {
        guard timerCancellable == nil else { return }

        timerCancellable = Timer.publish(every: refreshSchedule.tickInterval, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.advance()
            }
    }

    private func advance() {
        guard isPanelVisible else { return }
        let kinds = refreshSchedule.dueKinds(at: Date())
        guard !kinds.isEmpty else {
            return
        }
        enqueueSampling(kinds: kinds)
    }

    private func enqueueSampling(kinds: some Sequence<MonitorKind>) {
        pendingKinds.formUnion(kinds)
        startNextSamplingPassIfNeeded()
    }

    private func startNextSamplingPassIfNeeded() {
        guard !isSampling, !pendingKinds.isEmpty else { return }

        let kinds = MonitorKind.allCases.filter(pendingKinds.contains)
        pendingKinds.subtract(kinds)
        let previousModules = allModules
        let sampler = sampler
        isSampling = true

        samplingQueue.async { [weak self] in
            let result = sampler.sample(kinds: kinds, previousModules: previousModules)
            DispatchQueue.main.async {
                self?.finishSampling(result)
            }
        }
    }

    private func finishSampling(_ result: Result<SystemMonitorSnapshot, SamplingError>) {
        switch result {
        case .success(let snapshot):
            allModules = snapshot.modules
            modules = visibleModules(from: allModules)
        case .failure(let error):
            AppLogger.sampler.error("Sampling failed: \(error.description, privacy: .public)")
        }
        isSampling = false
        startNextSamplingPassIfNeeded()
    }

    private func visibleModules(from modules: [MonitorModule]) -> [MonitorModule] {
        modules.filter { settings.isVisible($0.kind) }
    }
}

enum ComputeLoadModel {
    static func combined(
        cpuValue: Double,
        gpuValue: Double,
        memoryPressure: MemoryPressureLevel = .normal
    ) -> Double {
        let cpu = min(100, max(0, cpuValue))
        let gpu = min(100, max(0, gpuValue))
        let memory = memoryPressureScore(memoryPressure)
        return cpu * 0.4 + gpu * 0.4 + memory * 0.2
    }

    static func combinedAvailable(
        cpuValue: Double?,
        gpuValue: Double?,
        memoryPressure: MemoryPressureLevel
    ) -> Double {
        var weightedTotal = 0.0
        var totalWeight = 0.0

        if let cpuValue {
            weightedTotal += min(100, max(0, cpuValue)) * 0.4
            totalWeight += 0.4
        }
        if let gpuValue {
            weightedTotal += min(100, max(0, gpuValue)) * 0.4
            totalWeight += 0.4
        }
        if memoryPressure != .unknown {
            weightedTotal += memoryPressureScore(memoryPressure) * 0.2
            totalWeight += 0.2
        }

        guard totalWeight > 0 else { return 0 }
        return weightedTotal / totalWeight
    }

    static func memoryPressureScore(_ pressure: MemoryPressureLevel) -> Double {
        switch pressure {
        case .normal:
            return 0
        case .warning:
            return 70
        case .critical:
            return 100
        case .unknown:
            return 0
        }
    }

    static func loadLevel(for load: Double) -> ComputeLoadLevel {
        switch load {
        case ..<35: return .idle
        case ..<65: return .working
        case ..<85: return .busy
        default: return .stressed
        }
    }
}

final class MonitorRefreshSchedule {
    let tickInterval: TimeInterval

    private let intervals: [MonitorKind: TimeInterval]
    private var lastRefreshDates: [MonitorKind: Date] = [:]

    init(
        tickInterval: TimeInterval = 1,
        intervals: [MonitorKind: TimeInterval] = MonitorRefreshSchedule.defaultIntervals
    ) {
        self.tickInterval = tickInterval
        self.intervals = intervals
    }

    private static var defaultIntervals: [MonitorKind: TimeInterval] {
        var intervals: [MonitorKind: TimeInterval] = [
            .cpu: 1, .gpu: 2, .memory: 3,
            .storage: 30, .network: 1, .battery: 10
        ]
#if DIRECT_DISTRIBUTION
        intervals[.fan] = 5
#endif
        return intervals
    }

    func dueKinds(at date: Date) -> [MonitorKind] {
        let dueKinds = MonitorKind.allCases.filter { kind in
            let interval = intervals[kind] ?? tickInterval
            guard let lastRefreshDate = lastRefreshDates[kind] else {
                return true
            }

            return date.timeIntervalSince(lastRefreshDate) >= interval
        }
        markRefreshed(dueKinds, at: date)
        return dueKinds
    }

    func markRefreshed(_ kinds: some Sequence<MonitorKind>, at date: Date) {
        for kind in kinds {
            lastRefreshDates[kind] = date
        }
    }

    func interval(for kind: MonitorKind) -> TimeInterval {
        intervals[kind] ?? tickInterval
    }
}
