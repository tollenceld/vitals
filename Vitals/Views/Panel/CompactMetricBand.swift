import SwiftUI

enum CompactMetricLayout {
    static let computeKinds: [MonitorKind] = [.cpu, .gpu, .memory]
    #if DIRECT_DISTRIBUTION
    static let hardwareKinds: [MonitorKind] = [.fan, .storage]
    #else
    static let hardwareKinds: [MonitorKind] = [.storage]
    #endif

    static let cellCornerRadius: CGFloat = 12
    static let buttonCornerRadius: CGFloat = 8
    static let inset: CGFloat = 12
    static let gridSpacing: CGFloat = 8
    static let computeHeight: CGFloat = 82
    static let hardwarePairHeight: CGFloat = 60
    static let fullWidthHeight: CGFloat = 38
    static let batteryFooterHeight: CGFloat = 30
    static let toolbarFooterHeight: CGFloat = 32
    static let emptyStateHeight: CGFloat = 40
    static let dividerHeight: CGFloat = 0.75
    static let footerDividerSpacing: CGFloat = 6

    static func initialHeight(visibleKinds: Set<MonitorKind>, includesDisplayControls: Bool,
                              availableHeight: CGFloat) -> CGFloat {
        let hasBattery = visibleKinds.contains(.battery)
        let hardwareCount = hardwareKinds.filter(visibleKinds.contains).count
        var rows: [CGFloat] = []
        if !visibleKinds.isDisjoint(with: computeKinds) { rows.append(computeHeight) }
        if hardwareCount > 0 { rows.append(hardwareCount == 2 ? hardwarePairHeight : fullWidthHeight) }
        if includesDisplayControls { rows.append(fullWidthHeight) }
        if visibleKinds.contains(.network) { rows.append(fullWidthHeight) }

        let footerHeight = hasBattery ? batteryFooterHeight : toolbarFooterHeight
        if !rows.isEmpty {
            rows.append(footerHeight + dividerHeight + footerDividerSpacing)
        } else {
            if !hasBattery { rows.append(emptyStateHeight) }
            rows.append(footerHeight)
        }

        let height = 2 * inset + rows.reduce(0, +) + CGFloat(rows.count - 1) * gridSpacing
        return MonitorConstants.boundedPanelHeight(contentHeight: height, availableHeight: availableHeight)
    }
}

extension MonitorModule {
    var panelProgressFraction: Double? {
        guard isAvailable, value.isFinite else { return nil }
        switch kind {
        case .cpu, .gpu, .memory:
            return min(100, max(0, value)) / 100
        default:
            return nil
        }
    }
}

// MARK: - Glass Surface Primitives

struct PanelGlassCellModifier: ViewModifier {
    let palette: MonitorPalette
    var cornerRadius: CGFloat = CompactMetricLayout.cellCornerRadius
    var isHovered: Bool = false
    var isActive: Bool = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    func body(content: Content) -> some View {
        content
            .background {
                if reduceTransparency {
                    shape.fill(Color(nsColor: .controlBackgroundColor)
                        .opacity(isActive ? 1.0 : (isHovered ? 0.92 : 0.78)))
                } else {
                    shape.fill(palette.glassCellGradient(isHovered: isHovered, isActive: isActive))
                }
            }
            .overlay {
                shape.strokeBorder(
                    palette.glassCellBorderGradient(
                        isActive: isActive,
                        increasedContrast: contrast == .increased || reduceTransparency
                    ),
                    lineWidth: contrast == .increased ? 1.0 : 0.75
                )
                .allowsHitTesting(false)
            }
            .clipShape(shape)
    }
}

extension View {
    func panelGlassCell(
        palette: MonitorPalette,
        cornerRadius: CGFloat = CompactMetricLayout.cellCornerRadius,
        isHovered: Bool = false,
        isActive: Bool = false
    ) -> some View {
        modifier(PanelGlassCellModifier(
            palette: palette,
            cornerRadius: cornerRadius,
            isHovered: isHovered,
            isActive: isActive
        ))
    }
}

struct PanelGlassTileButtonStyle: ButtonStyle {
    let palette: MonitorPalette
    let isHovered: Bool
    let isActive: Bool
    var cornerRadius: CGFloat = CompactMetricLayout.cellCornerRadius
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .panelGlassCell(
                palette: palette,
                cornerRadius: cornerRadius,
                isHovered: isHovered || configuration.isPressed,
                isActive: isActive
            )
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .animation(reduceMotion ? nil : PanelMotion.interaction, value: isHovered)
            .animation(reduceMotion ? nil : PanelMotion.interaction, value: configuration.isPressed)
            .animation(reduceMotion ? nil : PanelMotion.interaction, value: isActive)
    }
}

struct PanelSquareGlassButtonStyle: ButtonStyle {
    let palette: MonitorPalette
    var isHovered: Bool = false
    var cornerRadius: CGFloat = CompactMetricLayout.buttonCornerRadius
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let active = isHovered || configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        configuration.label
            .background {
                shape.fill(palette.glassButtonFill(isHovered: active, reduceTransparency: reduceTransparency))
            }
            .overlay {
                shape.strokeBorder(
                    palette.glassButtonBorder(isHovered: active, increasedContrast: contrast == .increased),
                    lineWidth: contrast == .increased ? 1.0 : 0.75
                )
                .allowsHitTesting(false)
            }
            .contentShape(shape)
            .animation(reduceMotion ? nil : PanelMotion.interaction, value: active)
    }
}

// MARK: - Segmented Precision Meter (12-tick horizontal optical gauge)

struct SegmentedPrecisionMeter: View {
    let fraction: Double?
    let tint: Color
    let palette: MonitorPalette
    var segmentCount: Int = 12
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    private var litCount: Int {
        guard let fraction, fraction.isFinite, fraction > 0 else { return 0 }
        return min(segmentCount, max(1, Int((fraction * Double(segmentCount)).rounded())))
    }

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<segmentCount, id: \.self) { index in
                let isLit = index < litCount
                let isHead = isLit && index == litCount - 1
                let progressRatio = litCount > 0 ? Double(index + 1) / Double(litCount) : 1.0
                let opacity = isLit ? (0.44 + 0.56 * progressRatio) : 1.0

                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(isLit ? tint.opacity(opacity) : inactiveTrackColor)
                    .frame(maxWidth: .infinity)
                    .frame(height: 9)
                    .shadow(
                        color: (isHead && palette.isDark) ? tint.opacity(0.65) : .clear,
                        radius: isHead ? 3.5 : 0
                    )
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: litCount)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var inactiveTrackColor: Color {
        if contrast == .increased {
            return Color.primary.opacity(0.24)
        }
        return palette.trackFill
    }
}

// Retained for backwards compatibility with any preview or test helpers.
struct MetricProgressLine: View {
    let fraction: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.primary.opacity(contrast == .increased ? 0.3 : 0.12))
                Rectangle().fill(Color.primary.opacity(0.7))
                    .frame(width: geometry.size.width * fraction)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: fraction)
        }
        .frame(height: 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Compute Tile (V5-B: Typography + Horizontal 12-Tick Meter, No Top-Right Icon)

struct ComputeMetricTile: View {
    let module: MonitorModule
    let theme: MonitorPanelTheme
    let isExpanded: Bool
    let isHovered: Bool

    private var accent: Color {
        theme.palette.computeAccent(for: module)
    }

    private var warningTint: Color? {
        guard module.kind == .memory, module.isAvailable else { return nil }
        switch module.pressure {
        case .warning: return .orange
        case .critical: return .red
        default: return nil
        }
    }

    private var numericParts: (main: String, suffix: String?) {
        let trimmed = module.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix("%") {
            return (String(trimmed.dropLast()), "%")
        }
        return (trimmed, nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(module.kind.panelTitle)
                    .font(.system(size: 10.5, weight: .medium))
                    .tracking(0.35)
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
                if let warningTint {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(warningTint)
                        .frame(width: 4, height: 4)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 0)
            }

            HStack(alignment: .firstTextBaseline, spacing: 1.5) {
                Text(numericParts.main)
                    .font(.system(size: 22, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(module.isAvailable ? theme.valueText : theme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if let suffix = numericParts.suffix {
                    Text(suffix)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                }
            }
            .padding(.top, 5)
            .padding(.bottom, 9)

            SegmentedPrecisionMeter(
                fraction: module.panelProgressFraction,
                tint: accent,
                palette: theme.palette
            )
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: CompactMetricLayout.computeHeight, alignment: .leading)
        .contentShape(Rectangle())
    }
}

// MARK: - Hardware Pair Tile (Fan & Storage 2-Column Symmetrical Cells)

struct HardwareMetricTile: View {
    let symbol: String
    let title: String
    let badge: String?
    let primaryValue: String
    let theme: MonitorPanelTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .medium))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(theme.secondaryText)
                    .frame(width: 13)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let badge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.captionText)
                        .lineLimit(1)
                }
            }

            PanelMetricReading(value: primaryValue, size: 16, weight: .semibold)
                .foregroundStyle(theme.valueText)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: CompactMetricLayout.hardwarePairHeight, alignment: .leading)
        .contentShape(Rectangle())
    }
}

// MARK: - Full-Width Glass Strip (Network, Display Controls, Solo Hardware Row)

struct CompactMetricBand<Secondary: View>: View {
    let symbol: String
    let title: String
    let primaryValue: String
    var caption: String?
    var statusTint: Color?
    var statusLabel: String?
    var progressFraction: Double?
    var helpText: String?
    let theme: MonitorPanelTheme
    let isExpanded: Bool
    let hasDetails: Bool
    @ViewBuilder let secondary: () -> Secondary

    var body: some View {
        Group {
            if let helpText { content.help(helpText) }
            else { content }
        }
    }

    private var content: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 13.5, weight: .medium))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(theme.secondaryText)
                .frame(width: 16)
                .overlay(alignment: .bottomTrailing) {
                    if let statusTint {
                        Circle()
                            .fill(statusTint)
                            .frame(width: 4.5, height: 4.5)
                    }
                }
                .accessibilityHidden(true)

            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(theme.primaryText)
                .fixedSize()

            secondary()

            Spacer(minLength: 0)

            if !primaryValue.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if let caption {
                        Text(caption)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.secondaryText)
                    }
                    PanelMetricReading(value: primaryValue, size: 13, weight: .medium)
                }
                .layoutPriority(1)
            }

            if hasDetails {
                PanelDisclosureIndicator(isExpanded: isExpanded, theme: theme)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(theme.primaryText)
        .padding(.horizontal, 11)
        .frame(height: CompactMetricLayout.fullWidthHeight)
        .contentShape(Rectangle())
    }
}

struct PanelMetricReading: View {
    let value: String
    var size: CGFloat = 14
    var weight: Font.Weight = .regular

    private var components: (number: String, unit: String?) {
        let parts = value.split(separator: " ")
        let units: Set<String> = ["B", "KB", "MB", "GB", "TB", "B/s", "KB/s", "MB/s", "GB/s", "RPM"]
        if parts.count == 2, units.contains(String(parts[1])) {
            return (String(parts[0]), String(parts[1]))
        }
        return (value, nil)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(components.number)
                .font(.system(size: size, weight: weight))
            if let unit = components.unit {
                Text(unit)
                    .font(.system(size: max(10, size - 4.5), weight: .regular))
                    .foregroundStyle(.secondary)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.82)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value)
    }
}

struct NetworkTransferSummary: View {
    let upload: String
    let download: String
    let theme: MonitorPanelTheme

    var body: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 4)
            transfer(upload, symbol: "arrow.up", label: "上传")
            PanelVerticalDivider().frame(height: 12)
            transfer(download, symbol: "arrow.down", label: "下载")
        }
        .foregroundStyle(theme.valueText)
    }

    private func transfer(_ value: String, symbol: String, label: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
            PanelMetricReading(value: value, size: 12, weight: .medium)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(value)")
    }
}
