import AppKit
import Foundation

enum MenuBarStatusItemIcon {
    static let metricGaugeStepCount = 20
    static let metricsAndQuotaImageSize = NSSize(width: 52, height: 22)
    static let metricsAndQuotaStatusItemLength = CGFloat(60)

    static func image(
        darkMode: Bool,
        systemMetrics: MenuBarSystemMetrics,
        quotaGauges: [CodexQuotaGaugeState]
    ) -> NSImage {
        let image = NSImage(size: metricsAndQuotaImageSize)
        image.lockFocus()

        NSGraphicsContext.current?.imageInterpolation = .high
        NSColor.clear.setFill()
        NSRect(origin: .zero, size: metricsAndQuotaImageSize).fill()

        drawSystemGauge(
            systemMetrics,
            in: NSRect(x: 0, y: 0, width: 24, height: 22),
            darkMode: darkMode
        )
        drawQuotaGauge(
            quotaGaugeForMenuBar(quotaGauges),
            in: NSRect(x: 28, y: 0, width: 24, height: 22),
            accentColor: quotaGreen(darkMode: darkMode),
            darkMode: darkMode
        )

        image.unlockFocus()
        image.isTemplate = false
        return image
    }

    static func image(darkMode: Bool, systemMetrics: MenuBarSystemMetrics, quotaRings: [QuotaRing]) -> NSImage {
        let size = NSSize(width: quotaRings.isEmpty ? 24 : 52, height: 22)
        let image = NSImage(size: size)
        image.lockFocus()
        drawSystemGauge(systemMetrics, in: NSRect(x: 0, y: 0, width: 24, height: 22), darkMode: darkMode)
        if quotaRings.count == 1, let ring = quotaRings.first {
            let window = ring.remainingPercent.map {
                CodexQuotaWindowDisplay(label: "", usedPercent: 100 - $0, windowDurationMins: 10080, resetsAt: nil)
            }
            drawQuotaGauge(CodexQuotaGaugeState(role: .weekly, window: window),
                           in: NSRect(x: 28, y: 0, width: 24, height: 22),
                           accentColor: ring.provider == .codex ? quotaGreen(darkMode: darkMode) : gpuBlue(darkMode: darkMode),
                           darkMode: darkMode)
        } else {
            for (index, ring) in quotaRings.enumerated() {
                let center = NSPoint(x: 40, y: 10.2)
                let radius = 9.35 - CGFloat(index) * 3
                let ink = darkMode ? NSColor.white : NSColor.black
                let track = NSBezierPath()
                track.appendArc(withCenter: center, radius: radius, startAngle: 214, endAngle: -34, clockwise: true)
                track.lineWidth = 1.5
                track.lineCapStyle = .round
                if ring.remainingPercent == nil { track.setLineDash([1.5, 2], count: 2, phase: 0) }
                ink.withAlphaComponent(ring.remainingPercent == nil ? 0.5 : 0.2).setStroke()
                track.stroke()
                if let value = ring.remainingPercent, value > 0 {
                    let arc = NSBezierPath()
                    arc.appendArc(withCenter: center, radius: radius, startAngle: 214,
                                  endAngle: 214 - 248 * CGFloat(min(100, value)) / 100, clockwise: true)
                    arc.lineWidth = 1.5
                    arc.lineCapStyle = .round
                    (ring.provider == .codex ? quotaGreen(darkMode: darkMode) : gpuBlue(darkMode: darkMode)).setStroke()
                    arc.stroke()
                }
            }
        }
        image.unlockFocus()
        image.isTemplate = false
        return image
    }

    static func quotaGaugeForMenuBar(_ gauges: [CodexQuotaGaugeState]) -> CodexQuotaGaugeState {
        gauges.first { $0.role == .weekly } ?? CodexQuotaGaugeState(role: .weekly)
    }

    static func metricGaugeStep(for value: Int?) -> Int? {
        guard let value else { return nil }
        let clampedValue = max(0, min(100, value))
        guard clampedValue > 0 else { return 0 }
        return min(
            metricGaugeStepCount,
            Int(ceil(Double(clampedValue) / 100 * Double(metricGaugeStepCount)))
        )
    }

    private static func drawSystemGauge(
        _ metrics: MenuBarSystemMetrics,
        in rect: NSRect,
        darkMode: Bool
    ) {
        let center = NSPoint(x: rect.midX, y: rect.midY - 0.35)
        drawMetricArc(
            value: metrics.cpuUsagePercent,
            center: center,
            radius: 9.35,
            accentColor: cpuOrange(darkMode: darkMode),
            darkMode: darkMode
        )
        drawMetricArc(
            value: metrics.gpuUsagePercent,
            center: center,
            radius: 6.65,
            accentColor: gpuBlue(darkMode: darkMode),
            darkMode: darkMode
        )
        drawMetricArc(
            value: metrics.memoryUsagePercent,
            center: center,
            radius: 3.95,
            accentColor: memoryTeal(darkMode: darkMode),
            darkMode: darkMode
        )
        drawMetricLegend(in: rect, darkMode: darkMode)
    }

    private static func drawMetricArc(
        value: Int?,
        center: NSPoint,
        radius: CGFloat,
        accentColor: NSColor,
        darkMode: Bool
    ) {
        let ink = darkMode ? NSColor.white : NSColor.black
        let lineWidth = CGFloat(1.25)
        let startAngle = CGFloat(124)
        let sweep = CGFloat(248)
        let track = NSBezierPath()
        track.appendArc(
            withCenter: center,
            radius: radius,
            startAngle: startAngle,
            endAngle: startAngle - sweep,
            clockwise: true
        )
        track.lineWidth = lineWidth
        track.lineCapStyle = .round
        ink.withAlphaComponent(darkMode ? 0.24 : 0.17).setStroke()
        track.stroke()

        guard let step = metricGaugeStep(for: value), step > 0 else { return }
        let progress = CGFloat(step) / CGFloat(metricGaugeStepCount)
        let progressPath = NSBezierPath()
        progressPath.appendArc(
            withCenter: center,
            radius: radius,
            startAngle: startAngle,
            endAngle: startAngle - sweep * progress,
            clockwise: true
        )
        progressPath.lineWidth = lineWidth
        progressPath.lineCapStyle = .round
        accentColor.setStroke()
        progressPath.stroke()
    }

    private static func drawMetricLegend(
        in rect: NSRect,
        darkMode: Bool
    ) {
        let labels: [(String, CGFloat, NSColor)] = [
            ("C", 16.6, cpuOrange(darkMode: darkMode)),
            ("G", 10.5, gpuBlue(darkMode: darkMode)),
            ("M", 4.4, memoryTeal(darkMode: darkMode))
        ]
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center

        for (label, centerY, color) in labels {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 5.35, weight: .bold),
                .foregroundColor: color.withAlphaComponent(0.94),
                .paragraphStyle: paragraph
            ]
            let text = NSAttributedString(string: label, attributes: attributes)
            let size = text.size()
            text.draw(in: NSRect(
                x: rect.minX + 3.25 - size.width / 2,
                y: centerY - size.height / 2 - 0.35,
                width: size.width,
                height: size.height
            ))
        }
    }

    private static func drawQuotaGauge(
        _ gauge: CodexQuotaGaugeState,
        in rect: NSRect,
        accentColor: NSColor,
        darkMode: Bool
    ) {
        let center = NSPoint(x: rect.midX, y: rect.midY - 0.8)
        let radius = min(rect.width, rect.height) / 2 - 1.65
        let lineWidth = CGFloat(2.45)
        let arcStartAngle = CGFloat(214)
        let arcSweep = CGFloat(248)
        let ink = darkMode ? NSColor.white : NSColor.black

        let track = NSBezierPath()
        track.appendArc(
            withCenter: center,
            radius: radius,
            startAngle: arcStartAngle,
            endAngle: arcStartAngle - arcSweep,
            clockwise: true
        )
        if gauge.remainingPercent == nil { track.setLineDash([1.5, 2], count: 2, phase: 0) }
        track.lineWidth = lineWidth
        track.lineCapStyle = .round
        ink.withAlphaComponent(darkMode ? 0.26 : 0.18).setStroke()
        track.stroke()

        if let remainingPercent = gauge.remainingPercent {
            let clampedPercent = max(0, min(100, remainingPercent))
            if clampedPercent > 0 {
                let progress = CGFloat(clampedPercent) / 100
                let progressPath = NSBezierPath()
                progressPath.appendArc(
                    withCenter: center,
                    radius: radius,
                    startAngle: arcStartAngle,
                    endAngle: arcStartAngle - arcSweep * progress,
                    clockwise: true
                )
                progressPath.lineWidth = lineWidth
                progressPath.lineCapStyle = .round
                accentColor.setStroke()
                progressPath.stroke()
            }
        }

        drawGaugeValue(
            gauge.remainingPercent.map(String.init) ?? "--",
            in: rect,
            darkMode: darkMode,
            hasValue: gauge.remainingPercent != nil
        )
    }

    private static func drawGaugeValue(
        _ text: String,
        in rect: NSRect,
        darkMode: Bool,
        hasValue: Bool
    ) {
        let fontSize: CGFloat
        switch text.count {
        case 3...:
            fontSize = 6.5
        case 2:
            fontSize = 8.65
        default:
            fontSize = 9.0
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center

        let ink = darkMode ? NSColor.white : NSColor.black
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: ink.withAlphaComponent(hasValue ? 0.90 : 0.48),
            .paragraphStyle: paragraph
        ]

        let attributedText = NSAttributedString(string: text, attributes: attributes)
        let textSize = attributedText.size()
        let textRect = NSRect(
            x: rect.midX - textSize.width / 2,
            y: rect.midY - textSize.height / 2 - 0.95,
            width: textSize.width,
            height: textSize.height
        )
        attributedText.draw(in: textRect)
    }

    private static func cpuOrange(darkMode: Bool) -> NSColor {
        darkMode
            ? NSColor(red: 1.00, green: 0.55, blue: 0.14, alpha: 1)
            : NSColor(red: 0.93, green: 0.41, blue: 0.04, alpha: 1)
    }

    private static func memoryTeal(darkMode: Bool) -> NSColor {
        darkMode
            ? NSColor(red: 0.24, green: 0.86, blue: 0.80, alpha: 1)
            : NSColor(red: 0.05, green: 0.55, blue: 0.52, alpha: 1)
    }

    private static func gpuBlue(darkMode: Bool) -> NSColor {
        darkMode
            ? NSColor(red: 0.31, green: 0.60, blue: 1.00, alpha: 1)
            : NSColor(red: 0.16, green: 0.42, blue: 0.91, alpha: 1)
    }

    private static func quotaGreen(darkMode: Bool) -> NSColor {
        darkMode
            ? NSColor(red: 0.17, green: 0.96, blue: 0.48, alpha: 1)
            : NSColor(red: 0.03, green: 0.68, blue: 0.28, alpha: 1)
    }
}
