import Foundation

enum MonitorConstants {
    // MARK: Severity Thresholds
    static let criticalThreshold = 88.0
    static let warningThreshold = 72.0
    static let networkWarningThreshold = 85.0
    static let batteryCriticalThreshold = 12.0
    static let batteryWarningThreshold = 25.0

    // MARK: Panel Dimensions
    static let panelWidth = 288.0

    // Initial compact size; subsequent native sizes follow final content geometry.
    static func panelHeight(moduleCount: Int, includesDisplayControls: Bool, availableHeight: Double) -> Double {
        let rows = max(0, moduleCount) + (includesDisplayControls ? 1 : 0)
        let overviewHeight = 36.0 + Double(rows) * 40
        return min(max(100, overviewHeight), max(1, availableHeight))
    }
    static func boundedPanelHeight(contentHeight: Double, availableHeight: Double) -> Double {
        guard contentHeight.isFinite, contentHeight > 0 else { return 1 }
        return min(ceil(contentHeight), max(1, availableHeight))
    }

    static let rowCornerRadius = 14.0

    // MARK: Animation Durations
    static let cpuAnimationDuration = 0.30
    static let batteryAnimationDuration = 2.20
    static let gpuAnimationDuration = 0.85
    static let defaultAnimationDuration = 1.65

    // MARK: Sampling
    static let maxSamples = 28
    static let sparklineMaxPoints = 24
}
