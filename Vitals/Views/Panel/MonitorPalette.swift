import SwiftUI

// Unified Liquid Glass palette for the monitor popover, aligned with the
// menu bar C/G/M telemetry accents.
struct MonitorPalette {
    static let shared = MonitorPalette()

    var panelBackground: Color { Color(nsColor: .windowBackgroundColor) }
    var rowBackground: Color { Color(nsColor: .controlBackgroundColor) }
    var surfaceBorder: Color { Color(nsColor: .separatorColor) }
    var primaryText: Color { .primary }
    var valueText: Color { .primary }
    var secondaryText: Color { Color.primary.opacity(0.65) }
    var captionText: Color { Color.primary.opacity(0.49) }
    var trackFill: Color { Color.primary.opacity(0.10) }
    var displayTint: Color { .primary }
    var displaySeparator: Color { Color.primary.opacity(0.09) }

    var cpuAccent: Color { Color(hex: 0xFF9A3D) }
    var gpuAccent: Color { Color(hex: 0x5FA8FF) }
    var memoryAccent: Color { Color(hex: 0x3BE0CC) }
    var healthyAccent: Color { Color(hex: 0x2EE86C) }

    func moduleTint(for kind: MonitorKind) -> Color {
        switch kind {
        case .cpu: cpuAccent
        case .gpu: gpuAccent
        case .memory: memoryAccent
        default: .primary
        }
    }

    func computeAccent(for module: MonitorModule) -> Color {
        guard module.isAvailable else { return secondaryText }
        if module.kind == .memory, module.pressure == .critical {
            return .red
        }
        if module.severity == .critical {
            return .red
        }
        return moduleTint(for: module.kind)
    }

    func rowSeparator(for kind: MonitorKind) -> Color { displaySeparator }

    func severityTint(for severity: MonitorSeverity) -> Color {
        switch severity {
        case .calm: .primary
        case .warning: .orange
        case .critical: .red
        }
    }

    func glassCellGradient(isHovered: Bool, isActive: Bool) -> LinearGradient {
        let highlight: Double = isActive ? 0.15 : (isHovered ? 0.11 : 0.075)
        let lowerReflection: Double = isActive ? 0.04 : (isHovered ? 0.03 : 0.018)
        return LinearGradient(
            stops: [
                .init(color: .white.opacity(highlight), location: 0),
                .init(color: .white.opacity(highlight * 0.23), location: 0.27),
                .init(color: .clear, location: 0.62),
                .init(color: .white.opacity(lowerReflection), location: 1)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    func glassCellBorderGradient(isActive: Bool, increasedContrast: Bool) -> LinearGradient {
        if increasedContrast {
            let opacity = isActive ? 0.48 : 0.30
            return LinearGradient(
                colors: [Color.primary.opacity(opacity), Color.primary.opacity(opacity * 0.7)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        let highlight = isActive ? 0.52 : 0.39
        let lowerReflection = isActive ? 0.28 : 0.19
        return LinearGradient(
            stops: [
                .init(color: Color.white.opacity(highlight), location: 0.0),
                .init(color: Color.white.opacity(highlight * 0.55), location: 0.20),
                .init(color: Color.white.opacity(0.06), location: 0.51),
                .init(color: Color.white.opacity(0.025), location: 0.75),
                .init(color: Color.white.opacity(lowerReflection), location: 1.0)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    func glassButtonGradient(isHovered: Bool, reduceTransparency: Bool) -> LinearGradient {
        if reduceTransparency {
            let color = Color(nsColor: .controlBackgroundColor)
            return LinearGradient(colors: [color, color], startPoint: .top, endPoint: .bottom)
        }
        return glassCellGradient(isHovered: isHovered, isActive: false)
    }

    func glassButtonBorderGradient(isHovered: Bool, increasedContrast: Bool) -> LinearGradient {
        if increasedContrast {
            let color = Color.primary.opacity(isHovered ? 0.45 : 0.30)
            return LinearGradient(colors: [color, color], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        return glassCellBorderGradient(isActive: isHovered, increasedContrast: false)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
