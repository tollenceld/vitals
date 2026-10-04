import Darwin
import Foundation
import OSLog

struct ThermalSensorReading: Equatable {
    let celsius: Double
    let source: String
    let sensorCount: Int
}

#if DIRECT_DISTRIBUTION
final class ThermalSensorSampler {
    static let shared = ThermalSensorSampler()

    private let ioReportReader = IOReportTemperatureReader()
    private let cacheInterval: TimeInterval = 10
    private let lock = NSLock()
    private var cachedReadings: [SensorKind: CachedReading] = [:]

    func cpuTemperature() -> ThermalSensorReading? {
        cachedReading(for: .cpu) {
            ioReportReader.readTemperature(
                group: "PMP",
                subgroup: "Volt-Temp HM",
                acceptedNames: ["E0_V_T", "P0_V_T", "P1_V_T"],
                source: "IOReport PMP"
            )
        }
    }

    func gpuTemperature() -> ThermalSensorReading? {
        cachedReading(for: .gpu) {
            ioReportReader.readTemperature(
                group: "GPU Stats",
                subgroup: "Temperature",
                preferredNameSuffix: "Latest",
                source: "IOReport GPU Stats"
            )
        }
    }

    private func cachedReading(
        for kind: SensorKind,
        load: () -> ThermalSensorReading?
    ) -> ThermalSensorReading? {
        lock.lock()
        defer { lock.unlock() }

        let now = Date()
        if let cached = cachedReadings[kind],
           now.timeIntervalSince(cached.sampledAt) < cacheInterval {
            return cached.reading
        }

        let reading = load()
        cachedReadings[kind] = CachedReading(reading: reading, sampledAt: now)
        return reading
    }

    private enum SensorKind: Hashable {
        case cpu
        case gpu
    }

    private struct CachedReading {
        let reading: ThermalSensorReading?
        let sampledAt: Date
    }
}

private final class IOReportTemperatureReader {
    private typealias CopyChannelsInGroup = @convention(c) (
        CFString,
        CFString?,
        UInt64,
        UInt64,
        UInt64
    ) -> Unmanaged<CFMutableDictionary>?
    private typealias CreateSubscription = @convention(c) (
        UnsafeRawPointer?,
        CFMutableDictionary,
        UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>?,
        UInt64,
        CFTypeRef?
    ) -> Unmanaged<CFTypeRef>?
    private typealias CreateSamples = @convention(c) (
        CFTypeRef,
        CFMutableDictionary,
        CFTypeRef?
    ) -> Unmanaged<CFDictionary>?
    private typealias SimpleGetIntegerValue = @convention(c) (
        CFDictionary,
        Int32
    ) -> Int64

    private struct Functions {
        let copyChannelsInGroup: CopyChannelsInGroup
        let createSubscription: CreateSubscription
        let createSamples: CreateSamples
        let simpleGetIntegerValue: SimpleGetIntegerValue
    }

    private let functions: Functions?
    private var sessions: [String: Session] = [:]

    private final class Session {
        let subscription: CFTypeRef
        let subscribedChannels: CFMutableDictionary

        init(subscription: CFTypeRef, subscribedChannels: CFMutableDictionary) {
            self.subscription = subscription
            self.subscribedChannels = subscribedChannels
        }
    }

    init() {
        functions = Self.loadFunctions()
    }

    func readTemperature(
        group: String,
        subgroup: String?,
        preferredNameSuffix: String? = nil,
        acceptedNames: Set<String>? = nil,
        source: String
    ) -> ThermalSensorReading? {
        guard let functions else {
            return nil
        }

        let sessionKey = "\(group)|\(subgroup ?? "")"
        guard let session = sessions[sessionKey] ?? makeSession(
            functions: functions,
            group: group,
            subgroup: subgroup,
            key: sessionKey
        ) else {
            return nil
        }

        guard let samples = functions.createSamples(
            session.subscription,
            session.subscribedChannels,
            nil
        )?.takeRetainedValue() as NSDictionary? else {
            sessions[sessionKey] = nil
            AppLogger.sampler.debug("IOReport sampling failed for \(group, privacy: .public) / \(subgroup ?? "--", privacy: .public)")
            return nil
        }

        guard let sampleChannels = samples["IOReportChannels"] as? [NSDictionary] else {
            return nil
        }

        let values = sampleChannels.compactMap { channel -> (name: String, value: Double)? in
            guard let name = channelName(channel) else {
                return nil
            }

            if let acceptedNames, !acceptedNames.contains(name) {
                return nil
            }

            if let preferredNameSuffix,
               !name.localizedCaseInsensitiveContains(preferredNameSuffix) {
                return nil
            }

            let rawValue = functions.simpleGetIntegerValue(channel as CFDictionary, 0)
            guard let celsius = validatedCelsius(rawValue) else {
                return nil
            }
            return (name, celsius)
        }

        guard !values.isEmpty else {
            return nil
        }

        let selectedValue = values.map(\.value).max() ?? values[0].value
        return ThermalSensorReading(
            celsius: selectedValue,
            source: source,
            sensorCount: values.count
        )
    }

    private func makeSession(
        functions: Functions,
        group: String,
        subgroup: String?,
        key: String
    ) -> Session? {
        guard let channels = functions.copyChannelsInGroup(group as CFString, subgroup as CFString?, 0, 0, 0)?
            .takeRetainedValue() else {
            AppLogger.sampler.debug("No IOReport channels for \(group, privacy: .public) / \(subgroup ?? "--", privacy: .public)")
            return nil
        }

        var subscribedChannels: Unmanaged<CFMutableDictionary>?
        guard let subscription = functions.createSubscription(nil, channels, &subscribedChannels, 0, nil)?
            .takeRetainedValue(),
              let subscribed = subscribedChannels?.takeRetainedValue() else {
            return nil
        }

        let session = Session(subscription: subscription, subscribedChannels: subscribed)
        sessions[key] = session
        return session
    }

    private static func loadFunctions() -> Functions? {
        guard let handle = dlopen("/usr/lib/libIOReport.dylib", RTLD_LAZY | RTLD_LOCAL) else {
            AppLogger.sampler.debug("libIOReport unavailable: \(String(cString: dlerror()), privacy: .public)")
            return nil
        }

        guard let copyChannels = typedSymbol(CopyChannelsInGroup.self, "IOReportCopyChannelsInGroup", handle),
              let createSubscription = typedSymbol(CreateSubscription.self, "IOReportCreateSubscription", handle),
              let createSamples = typedSymbol(CreateSamples.self, "IOReportCreateSamples", handle),
              let simpleGetIntegerValue = typedSymbol(SimpleGetIntegerValue.self, "IOReportSimpleGetIntegerValue", handle)
        else {
            AppLogger.sampler.debug("Required IOReport symbols unavailable")
            dlclose(handle)
            return nil
        }

        return Functions(
            copyChannelsInGroup: copyChannels,
            createSubscription: createSubscription,
            createSamples: createSamples,
            simpleGetIntegerValue: simpleGetIntegerValue
        )
    }

    private static func typedSymbol<T>(_ type: T.Type, _ name: String, _ handle: UnsafeMutableRawPointer) -> T? {
        guard let symbol = dlsym(handle, name) else {
            return nil
        }
        return unsafeBitCast(symbol, to: T.self)
    }

    private func channelName(_ channel: NSDictionary) -> String? {
        guard let legend = channel["LegendChannel"] as? [Any],
              let name = legend.last
        else {
            return nil
        }
        return String(describing: name)
    }

    private func validatedCelsius(_ rawValue: Int64) -> Double? {
        guard rawValue != Int64.min else {
            return nil
        }

        let value = Double(rawValue)
        guard value >= 0, value <= 125 else {
            return nil
        }
        return value
    }
}

#else
final class ThermalSensorSampler {
    static let shared = ThermalSensorSampler()
    func cpuTemperature() -> ThermalSensorReading? { nil }
    func gpuTemperature() -> ThermalSensorReading? { nil }
}
#endif
