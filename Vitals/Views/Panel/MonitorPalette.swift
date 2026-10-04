import SwiftUI

struct MonitorPalette {
    let preference: MonitorColorSchemePreference
    let colorScheme: ColorScheme

    private var isDark: Bool {
        colorScheme == .dark
    }

    var panelBackground: Color { Color(nsColor: .windowBackgroundColor) }
    var rowBackground: Color { Color(nsColor: .controlBackgroundColor) }
    var surfaceBorder: Color { Color(nsColor: .separatorColor) }
    var primaryText: Color { .primary }
    var valueText: Color { .primary }
    var secondaryText: Color { .secondary }
    var captionText: Color { .secondary }
    var trackFill: Color { Color.primary.opacity(0.08) }

    func liveDot(for loadLevel: ComputeLoadLevel) -> Color {
        Color(nsColor: loadLevel.coreColor(darkMode: isDark))
    }

    var displayTint: Color {
        switch preference {
        case .balanced:
            Color(hex: 0x4E7FD9)
        case .vibrant:
            Color(hex: 0xFF7EB6)
        }
    }

    func moduleTint(for kind: MonitorKind) -> Color {
        switch preference {
        case .balanced:
            balancedModuleTint(for: kind)
        case .vibrant:
            vibrantModuleTint(for: kind)
        }
    }

    func severityTint(for severity: MonitorSeverity) -> Color {
        switch severity {
        case .calm:
            Color.green
        case .warning:
            Color.orange
        case .critical:
            Color.red
        }
    }

    func rowGlassTint(for kind: MonitorKind) -> Color {
        switch preference {
        case .balanced:
            neutralGlassTint
        case .vibrant:
            moduleTint(for: kind).opacity(isDark ? 0.16 : 0.08)
        }
    }

    func rowSeparator(for kind: MonitorKind) -> Color {
        switch preference {
        case .balanced:
            neutralSeparator
        case .vibrant:
            moduleTint(for: kind).opacity(isDark ? 0.28 : 0.18)
        }
    }

    var displayGlassTint: Color {
        switch preference {
        case .balanced:
            neutralGlassTint
        case .vibrant:
            displayTint.opacity(isDark ? 0.16 : 0.08)
        }
    }

    var displaySeparator: Color {
        switch preference {
        case .balanced:
            neutralSeparator
        case .vibrant:
            displayTint.opacity(isDark ? 0.28 : 0.18)
        }
    }

    var displayBadgeFill: Color {
        switch preference {
        case .balanced:
            Color(hex: 0x7A91B4).opacity(isDark ? 0.16 : 0.10)
        case .vibrant:
            displayTint.opacity(isDark ? 0.18 : 0.10)
        }
    }

    func badgeFill(for kind: MonitorKind) -> Color {
        switch preference {
        case .balanced:
            moduleTint(for: kind).opacity(isDark ? 0.18 : 0.10)
        case .vibrant:
            moduleTint(for: kind).opacity(isDark ? 0.20 : 0.12)
        }
    }

    private var neutralGlassTint: Color {
        Color(hex: 0x7A91B4).opacity(isDark ? 0.12 : 0.06)
    }

    private var neutralSeparator: Color {
        Color(hex: 0x7A91B4).opacity(isDark ? 0.22 : 0.14)
    }

    private func balancedModuleTint(for kind: MonitorKind) -> Color {
        switch kind {
        case .cpu:
            Color.orange
        case .gpu:
            Color.blue
#if DIRECT_DISTRIBUTION
        case .fan:
            Color.purple
#endif
        case .memory:
            Color.teal
        case .storage:
            Color.brown
        case .network:
            Color.teal
        case .battery:
            Color.green
        }
    }

    private func vibrantModuleTint(for kind: MonitorKind) -> Color {
        switch kind {
        case .cpu:
            Color(hex: 0xFA4D56)
        case .gpu:
            Color(hex: 0xA855F7)
#if DIRECT_DISTRIBUTION
        case .fan:
            Color(hex: 0xFF7EB6)
#endif
        case .memory:
            Color(hex: 0x1192E8)
        case .storage:
            Color(hex: 0xB28600)
        case .network:
            Color(hex: 0x009D9A)
        case .battery:
            Color(hex: 0x198038)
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
