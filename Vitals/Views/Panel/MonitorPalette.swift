import SwiftUI

// Legacy preference is retained for settings compatibility. Panel styling is semantic.
struct MonitorPalette {
    let preference: MonitorColorSchemePreference
    let colorScheme: ColorScheme

    var panelBackground: Color { Color(nsColor: .windowBackgroundColor) }
    var rowBackground: Color { Color(nsColor: .controlBackgroundColor) }
    var surfaceBorder: Color { Color(nsColor: .separatorColor) }
    var primaryText: Color { .primary }
    var valueText: Color { .primary }
    var secondaryText: Color { .secondary }
    var captionText: Color { .secondary }
    var trackFill: Color { Color.primary.opacity(0.12) }
    var displayTint: Color { .primary }
    var displaySeparator: Color { surfaceBorder }

    func moduleTint(for kind: MonitorKind) -> Color { .primary }
    func rowSeparator(for kind: MonitorKind) -> Color { surfaceBorder }

    func severityTint(for severity: MonitorSeverity) -> Color {
        switch severity {
        case .calm: .primary
        case .warning: .orange
        case .critical: .red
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
