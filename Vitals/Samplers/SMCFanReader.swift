#if DIRECT_DISTRIBUTION
import Foundation
import IOKit

struct FanSpeedReading: Equatable {
    let index: Int
    let currentRPM: Double
    let minimumRPM: Double?
    let maximumRPM: Double?
    let targetRPM: Double?
    let controlMode: String
}

struct FanSnapshot: Equatable {
    let readings: [FanSpeedReading]
    let source: String
    let controlSupport: String

    var averageRPM: Double? {
        guard !readings.isEmpty else {
            return nil
        }
        return readings.map(\.currentRPM).reduce(0, +) / Double(readings.count)
    }

    var averageLoad: Double {
        let loads = readings.compactMap { reading -> Double? in
            guard let maximum = reading.maximumRPM, maximum > 0 else {
                return nil
            }
            return min(max(reading.currentRPM / maximum * 100, 0), 100)
        }

        guard !loads.isEmpty else {
            return 0
        }
        return loads.reduce(0, +) / Double(loads.count)
    }
}

final class SMCFanReader {
    static let shared = SMCFanReader()

    private init() {}

    func readSnapshot() -> FanSnapshot? {
        guard let connection = SMCConnection() else {
            return nil
        }

        guard let count = connection.readUInt8(key: "FNum"), count > 0 else {
            return nil
        }

        let readings = (0..<Int(count)).compactMap { index -> FanSpeedReading? in
            guard let current = connection.readRPM(key: fanKey(index: index, suffix: "Ac")) else {
                return nil
            }

            return FanSpeedReading(
                index: index,
                currentRPM: current,
                minimumRPM: connection.readRPM(key: fanKey(index: index, suffix: "Mn")),
                maximumRPM: connection.readRPM(key: fanKey(index: index, suffix: "Mx")),
                targetRPM: connection.readRPM(key: fanKey(index: index, suffix: "Tg")),
                controlMode: controlMode(connection: connection, index: index)
            )
        }

        guard !readings.isEmpty else {
            return nil
        }

        return FanSnapshot(
            readings: readings,
            source: "AppleSMC",
            controlSupport: "只读监测"
        )
    }

    private func fanKey(index: Int, suffix: String) -> String {
        "F\(index)\(suffix)"
    }

    private func controlMode(connection: SMCConnection, index: Int) -> String {
        if let mode = connection.readUInt8(key: fanKey(index: index, suffix: "Md")) {
            return mode == 0 ? "系统自动" : "手动"
        }

        if let mode = connection.readUInt8(key: "F\(index)md") {
            return mode == 0 ? "系统自动" : "手动"
        }

        return "未知"
    }

}

private final class SMCConnection {
    private let connection: io_connect_t

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else {
            return nil
        }
        defer { IOObjectRelease(service) }

        var openedConnection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &openedConnection) == kIOReturnSuccess else {
            return nil
        }

        connection = openedConnection
    }

    deinit {
        IOServiceClose(connection)
    }

    func keyExists(_ key: String) -> Bool {
        keyInfo(for: key) != nil
    }

    func readUInt8(key: String) -> UInt8? {
        guard let (bytes, _) = readKey(key), !bytes.isEmpty else {
            return nil
        }
        return bytes[0]
    }

    func readRPM(key: String) -> Double? {
        guard let (bytes, keyInfo) = readKey(key),
              let dataType = dataTypeString(keyInfo.dataType) else {
            return nil
        }

        let value: Float
        switch dataType {
        case "flt ":
            guard keyInfo.dataSize == 4, bytes.count >= 4 else { return nil }
            value = bytes.withUnsafeBytes { rawBuffer in
                rawBuffer.loadUnaligned(as: Float.self)
            }
        case "fpe2":
            guard bytes.count >= 2 else { return nil }
            let rawValue = bytes.withUnsafeBytes { rawBuffer in
                UInt16(bigEndian: rawBuffer.loadUnaligned(as: UInt16.self))
            }
            value = Float(rawValue) / 4.0
        case "ui16":
            guard bytes.count >= 2 else { return nil }
            let rawValue = bytes.withUnsafeBytes { rawBuffer in
                UInt16(bigEndian: rawBuffer.loadUnaligned(as: UInt16.self))
            }
            value = Float(rawValue)
        default:
            return nil
        }

        guard value.isFinite, value >= 0, value <= 20_000 else {
            return nil
        }

        return Double(value)
    }

    private func readKey(_ key: String) -> (bytes: [UInt8], keyInfo: SMCKeyInfo)? {
        guard let keyInfo = keyInfo(for: key) else {
            return nil
        }

        var input = SMCParamStruct()
        input.key = fourCharCode(key)
        input.keyInfo.dataSize = keyInfo.dataSize
        input.data8 = SMCCommand.readBytes.rawValue

        guard let output = call(input), output.result == SMCResult.success.rawValue else {
            return nil
        }

        let bytes = withUnsafeBytes(of: output.bytes) { rawBuffer in
            Array(rawBuffer.prefix(Int(keyInfo.dataSize)))
        }

        return (bytes, keyInfo)
    }

    private func dataTypeString(_ value: UInt32) -> String? {
        let bytes = [
            UInt8((value >> 24) & 0xff),
            UInt8((value >> 16) & 0xff),
            UInt8((value >> 8) & 0xff),
            UInt8(value & 0xff)
        ]
        return String(bytes: bytes, encoding: .ascii)
    }

    private func keyInfo(for key: String) -> SMCKeyInfo? {
        var input = SMCParamStruct()
        input.key = fourCharCode(key)
        input.data8 = SMCCommand.readKeyInfo.rawValue

        guard let output = call(input), output.result == SMCResult.success.rawValue else {
            return nil
        }

        return output.keyInfo
    }

    private func call(_ input: SMCParamStruct) -> SMCParamStruct? {
        var request = SMCParamStruct()
        request.key = input.key
        request.keyInfo.dataSize = input.keyInfo.dataSize
        request.data8 = input.data8
        request.data32 = input.data32
        request.bytes = input.bytes

        var response = SMCParamStruct()
        var responseSize = MemoryLayout<SMCParamStruct>.stride

        let result = IOConnectCallStructMethod(
            connection,
            UInt32(SMCCommand.kernelIndex.rawValue),
            &request,
            MemoryLayout<SMCParamStruct>.stride,
            &response,
            &responseSize
        )

        guard result == kIOReturnSuccess else {
            return nil
        }

        return response
    }

    private func fourCharCode(_ key: String) -> UInt32 {
        key.utf8.prefix(4).reduce(0) { ($0 << 8) | UInt32($1) }
    }
}

private enum SMCCommand: UInt8 {
    case kernelIndex = 2
    case readBytes = 5
    case readKeyInfo = 9
}

private enum SMCResult: UInt8 {
    case success = 0
}

private struct SMCVersion {
    var major: UInt8 = 0
    var minor: UInt8 = 0
    var build: UInt8 = 0
    var reserved: UInt8 = 0
    var release: UInt16 = 0
}

private struct SMCPowerLimit {
    var version: UInt16 = 0
    var length: UInt16 = 0
    var cpuPLimit: UInt32 = 0
    var gpuPLimit: UInt32 = 0
    var memPLimit: UInt32 = 0
}

private struct SMCKeyInfo {
    var dataSize: UInt32 = 0
    var dataType: UInt32 = 0
    var dataAttributes: UInt8 = 0
}

private struct SMCParamStruct {
    typealias Bytes32 = (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    )

    var key: UInt32 = 0
    var version = SMCVersion()
    var powerLimit = SMCPowerLimit()
    var keyInfo = SMCKeyInfo()
    var padding: UInt16 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: Bytes32 = (
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    )
}
#endif
