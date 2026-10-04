import Foundation

enum ThermalStateModel {
    static func title(for state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal:
            "正常"
        case .fair:
            "轻微升温"
        case .serious:
            "散热压力高"
        case .critical:
            "严重"
        @unknown default:
            "--"
        }
    }

    static func value(for state: ProcessInfo.ThermalState) -> Double {
        switch state {
        case .nominal:
            0
        case .fair:
            35
        case .serious:
            75
        case .critical:
            100
        @unknown default:
            0
        }
    }
}
