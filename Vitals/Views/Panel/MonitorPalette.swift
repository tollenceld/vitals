import SwiftUI

// Legacy preference is retained for settings compatibility. Panel styling uses
// adaptive Liquid Glass surfaces with restrained semantic telemetry accents.
struct MonitorPalette {
    let preference: MonitorColorSchemePreference
    let colorScheme: ColorScheme

    var isDark: Bool { colorScheme == .dark }

    var panelBackground: Color { Color(nsColor: .windowBackgroundColor) }
    var rowBackground: Color { Color(nsColor: .controlBackgroundColor) }
    var surfaceBorder: Color { Color(nsColor: .separatorColor) }
    var primaryText: Color { .primary }
    var valueText: Color { .primary }
    var secondaryText: Color { Color.primary.opacity(isDark ? 0.56 : 0.54) }
    var captionText: Color { Color.primary.opacity(isDark ? 0.36 : 0.38) }
    var trackFill: Color { Color.primary.opacity(isDark ? 0.10 : 0.095) }
    var displayTint: Color { .primary }
    var displaySeparator: Color { Color.primary.opacity(isDark ? 0.09 : 0.09) }

    // Semantic telemetry accents aligned with the menu bar C/G/M gauge palette.
    var cpuAccent: Color {
        isDark ? Color(hex: 0xFF9A3D) : Color(hex: 0xEA6B08)
    }

    var gpuAccent: Color {
        isDark ? Color(hex: 0x5FA8FF) : Color(hex: 0x2563EB)
    }

    var memoryAccent: Color {
        isDark ? Color(hex: 0x3BE0CC) : Color(hex: 0x0D9488)
    }

    var healthyAccent: Color {
        isDark ? Color(hex: 0x2EE86C) : Color(hex: 0x16A34A)
    }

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
        if module.kind == .memory {
            switch module.pressure {
            case .warning: return .orange
            case .critical: return .red
            default: break
            }
        }
        switch module.severity {
        case .critical: return .red
        case .warning: return .orange
        case .calm: return moduleTint(for: module.kind)
        }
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
        if isDark {
            let topOpacity: Double = isActive ? 0.11 : (isHovered ? 0.085 : 0.046)
            let bottomOpacity: Double = isActive ? 0.055 : (isHovered ? 0.040 : 0.018)
            return LinearGradient(
                colors: [Color.white.opacity(topOpacity), Color.white.opacity(bottomOpacity)],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            let topOpacity: Double = isActive ? 0.84 : (isHovered ? 0.70 : 0.48)
            let bottomOpacity: Double = isActive ? 0.64 : (isHovered ? 0.46 : 0.26)
            return LinearGradient(
                colors: [Color.white.opacity(topOpacity), Color.white.opacity(bottomOpacity)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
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
        if isDark {
            let highlight = isActive ? 0.26 : 0.17
            let mid = isActive ? 0.09 : 0.05
            let low = isActive ? 0.14 : 0.09
            return LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(highlight), location: 0.0),
                    .init(color: Color.white.opacity(mid), location: 0.45),
                    .init(color: Color.white.opacity(0.02), location: 0.78),
                    .init(color: Color.white.opacity(low), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            let topHighlight = isActive ? 0.96 : 0.90
            return LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(topHighlight), location: 0.0),
                    .init(color: Color.black.opacity(isActive ? 0.11 : 0.07), location: 0.55),
                    .init(color: Color.white.opacity(0.55), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    func glassButtonFill(isHovered: Bool, reduceTransparency: Bool) -> Color {
        if reduceTransparency {
            return Color(nsColor: .controlBackgroundColor).opacity(isHovered ? 1.0 : 0.85)
        }
        if isDark {
            return Color.white.opacity(isHovered ? 0.13 : 0.058)
        } else {
            return Color.white.opacity(isHovered ? 0.86 : 0.54)
        }
    }

    func glassButtonBorder(isHovered: Bool, increasedContrast: Bool) -> Color {
        if increasedContrast {
            return Color.primary.opacity(isHovered ? 0.45 : 0.30)
        }
        if isDark {
            return Color.white.opacity(isHovered ? 0.24 : 0.13)
        } else {
            return Color.black.opacity(isHovered ? 0.16 : 0.09)
        }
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
