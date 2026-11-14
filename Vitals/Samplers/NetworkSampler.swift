import Darwin
import Foundation
import OSLog

final class NetworkSampler: MonitorSampler {
    var kind: MonitorKind { .network }

    private var previousNetworkBytes: NetworkInterfaceSnapshot?
    private var previousTimestamp: Date?
    private var lastLoggedInterface: String?

    func sample(previous: MonitorModule?) -> MonitorModule {
        let now = Date()
        guard let bytes = networkBytes() else {
            return unavailableModule(previous: previous)
        }
        let previousBytes = previousNetworkBytes
        let previousTimestamp = previousTimestamp
        self.previousNetworkBytes = bytes
        self.previousTimestamp = now

        guard let previousBytes, let previousTimestamp,
              bytes.rawInterface == previousBytes.rawInterface else {
            return MonitorModule(
                kind: .network,
                value: 0,
                summary: bytes.interface,
                metrics: networkMetrics(snapshot: bytes, upload: nil, download: nil, inputPackets: nil, outputPackets: nil),
                samples: seedSamples(0)
            )
        }

        let delta = max(0.1, now.timeIntervalSince(previousTimestamp))
        let upload = Double(counterDelta(bytes.output, previousBytes.output)) / delta
        let download = Double(counterDelta(bytes.input, previousBytes.input)) / delta
        let inputPackets = Double(counterDelta(bytes.inputPackets, previousBytes.inputPackets)) / delta
        let outputPackets = Double(counterDelta(bytes.outputPackets, previousBytes.outputPackets)) / delta
        let value = min(100, log10(max(1, upload + download)) * 14)

        return MonitorModule(
            kind: .network,
            value: value,
            summary: bytes.interface,
            metrics: networkMetrics(snapshot: bytes, upload: upload, download: download, inputPackets: inputPackets, outputPackets: outputPackets),
            samples: seedSamples(value)
        )
    }

    private func unavailableModule(previous: MonitorModule?) -> MonitorModule {
        MonitorModule(
            kind: .network,
            value: previous?.value ?? 0,
            summary: "不可用",
            metrics: [
                MonitorMetric(name: "本地 IP", value: "--"),
                MonitorMetric(name: "接口", value: "--"),
                MonitorMetric(name: "上传", value: "--"),
                MonitorMetric(name: "下载", value: "--")
            ],
            samples: previous?.samples ?? seedSamples(0),
            isAvailable: false
        )
    }

    private func networkBytes() -> NetworkInterfaceSnapshot? {
        var addressList: UnsafeMutablePointer<ifaddrs>?
        var totalsByInterface: [String: NetworkInterfaceCounters] = [:]
        var addressesByInterface: [String: [String]] = [:]

        guard getifaddrs(&addressList) == 0, let firstAddress = addressList else {
            AppLogger.sampler.error("getifaddrs failed, errno: \(errno)")
            return nil
        }
        defer { freeifaddrs(addressList) }

        for pointer in sequence(first: firstAddress, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard let address = interface.ifa_addr else {
                continue
            }

            let name = String(cString: interface.ifa_name)
            guard !shouldIgnoreInterface(name) else {
                continue
            }

            switch Int32(address.pointee.sa_family) {
            case AF_LINK:
                guard let data = interface.ifa_data?.assumingMemoryBound(to: if_data.self).pointee else {
                    continue
                }

                var current = totalsByInterface[name] ?? NetworkInterfaceCounters()
                current.input += UInt64(data.ifi_ibytes)
                current.output += UInt64(data.ifi_obytes)
                current.inputPackets += UInt64(data.ifi_ipackets)
                current.outputPackets += UInt64(data.ifi_opackets)
                current.inputErrors += UInt64(data.ifi_ierrors)
                current.outputErrors += UInt64(data.ifi_oerrors)
                totalsByInterface[name] = current

            case AF_INET, AF_INET6:
                guard let addressText = ipAddress(from: address) else {
                    continue
                }

                var addresses = addressesByInterface[name] ?? []
                if !addresses.contains(addressText) {
                    addresses.append(addressText)
                    addressesByInterface[name] = addresses
                }

            default:
                continue
            }
        }

        let addressedCounters = totalsByInterface.filter { addressesByInterface[$0.key]?.isEmpty == false }
        let active = (addressedCounters.isEmpty ? totalsByInterface : addressedCounters).max {
            ($0.value.input + $0.value.output) < ($1.value.input + $1.value.output)
        }
        guard let active else {
            return nil
        }
        let activeCounters = active.value
        let activeName = active.key
        if activeName != lastLoggedInterface {
            AppLogger.sampler.debug("Network active interface changed to \(activeName, privacy: .public)")
            lastLoggedInterface = activeName
        }

        return NetworkInterfaceSnapshot(
            input: activeCounters.input,
            output: activeCounters.output,
            inputPackets: activeCounters.inputPackets,
            outputPackets: activeCounters.outputPackets,
            inputErrors: activeCounters.inputErrors,
            outputErrors: activeCounters.outputErrors,
            interface: networkInterfaceTitle(active.key),
            rawInterface: activeName,
            addresses: addressesByInterface[active.key] ?? []
        )
    }

    private func networkMetrics(
        snapshot: NetworkInterfaceSnapshot,
        upload: Double?,
        download: Double?,
        inputPackets: Double?,
        outputPackets: Double?
    ) -> [MonitorMetric] {
        [
            MonitorMetric(name: "本地 IP", value: networkAddressSummary(snapshot.addresses)),
            MonitorMetric(name: "接口", value: snapshot.rawInterface),
            MonitorMetric(name: "上传", value: upload.map(bytesPerSecond) ?? "--"),
            MonitorMetric(name: "下载", value: download.map(bytesPerSecond) ?? "--"),
            MonitorMetric(name: "发送包", value: outputPackets.map(packetsPerSecond) ?? "--"),
            MonitorMetric(name: "接收包", value: inputPackets.map(packetsPerSecond) ?? "--"),
            MonitorMetric(name: "错误包", value: "\(snapshot.inputErrors + snapshot.outputErrors)")
        ]
    }

    private func counterDelta(_ current: UInt64, _ previous: UInt64) -> UInt64 {
        current >= previous ? current - previous : 0
    }

    private func networkInterfaceTitle(_ name: String?) -> String {
        guard let name else {
            return "网络"
        }

        if name == "en0" {
            return "Wi-Fi"
        }
        if name.hasPrefix("en") {
            return "以太网"
        }
        if name.hasPrefix("bridge") {
            return "桥接"
        }
        if name.hasPrefix("pdp_ip") {
            return "蜂窝"
        }
        return name
    }

    private func shouldIgnoreInterface(_ name: String) -> Bool {
        name == "lo0" || name.hasPrefix("utun") || name.hasPrefix("awdl")
    }

    private func ipAddress(from socketAddress: UnsafePointer<sockaddr>) -> String? {
        let family = Int32(socketAddress.pointee.sa_family)
        let maxLength = Int(NI_MAXHOST)
        var host = [CChar](repeating: 0, count: maxLength)
        let length: socklen_t

        switch family {
        case AF_INET:
            length = socklen_t(MemoryLayout<sockaddr_in>.size)
        case AF_INET6:
            length = socklen_t(MemoryLayout<sockaddr_in6>.size)
        default:
            return nil
        }

        let result = getnameinfo(
            socketAddress,
            length,
            &host,
            socklen_t(maxLength),
            nil,
            0,
            NI_NUMERICHOST
        )

        guard result == 0 else {
            return nil
        }

        let address = String(cString: host)
        guard !address.isEmpty, !address.hasPrefix("fe80:") else {
            return nil
        }
        return address
    }
}

struct NetworkInterfaceSnapshot {
    let input: UInt64
    let output: UInt64
    let inputPackets: UInt64
    let outputPackets: UInt64
    let inputErrors: UInt64
    let outputErrors: UInt64
    let interface: String
    let rawInterface: String
    let addresses: [String]
}

private struct NetworkInterfaceCounters {
    var input: UInt64 = 0
    var output: UInt64 = 0
    var inputPackets: UInt64 = 0
    var outputPackets: UInt64 = 0
    var inputErrors: UInt64 = 0
    var outputErrors: UInt64 = 0
}

func networkAddressSummary(_ addresses: [String]) -> String {
    guard !addresses.isEmpty else {
        return "--"
    }

    return addresses.joined(separator: ", ")
}

private func packetsPerSecond(_ value: Double) -> String {
    "\(Int(max(0, value).rounded())) pkt/s"
}
