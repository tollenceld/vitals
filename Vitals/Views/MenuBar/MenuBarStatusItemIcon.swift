import AppKit
import Foundation

enum MenuBarStatusItemIcon {
    static let metricGaugeStepCount = 20
    static let metricsAndQuotaImageSize = NSSize(width: 52, height: 22)
    static let metricsAndQuotaStatusItemLength = CGFloat(60)

    static func image(darkMode: Bool, systemMetrics: MenuBarSystemMetrics, quotaRings: [QuotaRing]) -> NSImage {
        let size = quotaRings.isEmpty ? NSSize(width: 24, height: 22) : metricsAndQuotaImageSize
        let image = NSImage(size: size)
        image.lockFocus()
        drawSystemGauge(systemMetrics, in: NSRect(x: 0, y: 0, width: 24, height: 22), darkMode: darkMode)
        let rect = NSRect(x: 28, y: 0, width: 24, height: 22)
        let center = NSPoint(x: rect.midX, y: rect.midY - 0.8)
        let isSingle = quotaRings.count == 1
        let ink = darkMode ? NSColor.white : NSColor.black
        for (index, ring) in quotaRings.enumerated() {
            let radius = 9.35 - CGFloat(index) * 3
            let accent = ring.provider == .codex ? quotaGreen(darkMode: darkMode) : gpuBlue(darkMode: darkMode)
            if let fiveHour = ring.fiveHour {
                let lineWidth: CGFloat = isSingle ? 1.85 : 1.5
                drawQuotaArc(fiveHour.remainingPercent, center: center, radius: radius,
                             startAngle: 142, sweep: -104, lineWidth: lineWidth, accent: accent, ink: ink)
                drawQuotaArc(ring.remainingPercent, center: center, radius: radius,
                             startAngle: 169, sweep: 202, lineWidth: lineWidth, accent: accent, ink: ink)
                if isSingle { drawQuotaDiamond(at: center, ink: ink) }
            } else {
                let trackOpacity = isSingle ? (darkMode ? 0.26 : 0.18) : (ring.remainingPercent == nil ? 0.50 : 0.20)
                drawQuotaArc(ring.remainingPercent, center: center, radius: radius,
                             startAngle: 214, sweep: -248, lineWidth: isSingle ? 2.45 : 1.5,
                             accent: accent, ink: ink, trackOpacity: trackOpacity)
                if isSingle {
                    drawGaugeValue(ring.remainingPercent.map(String.init) ?? "--", in: rect,
                                   darkMode: darkMode, hasValue: ring.remainingPercent != nil)
                }
            }
        }
        image.unlockFocus()
        image.isTemplate = false
        return image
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

    private static func drawQuotaArc(
        _ remainingPercent: Int?, center: NSPoint, radius: CGFloat,
        startAngle: CGFloat, sweep: CGFloat, lineWidth: CGFloat,
        accent: NSColor, ink: NSColor, trackOpacity: CGFloat? = nil
    ) {
        func arc(fraction: CGFloat) -> NSBezierPath {
            let path = NSBezierPath()
            path.appendArc(withCenter: center, radius: radius, startAngle: startAngle,
                           endAngle: startAngle + sweep * fraction, clockwise: sweep < 0)
            path.lineWidth = lineWidth
            path.lineCapStyle = .round
            return path
        }
        let track = arc(fraction: 1)
        if remainingPercent == nil { track.setLineDash([1.5, 2], count: 2, phase: 0) }
        ink.withAlphaComponent(trackOpacity ?? (remainingPercent == nil ? 0.45 : 0.24)).setStroke()
        track.stroke()

        guard let remainingPercent, remainingPercent > 0 else { return }
        accent.setStroke()
        arc(fraction: CGFloat(min(100, remainingPercent)) / 100).stroke()
    }

    private static func drawQuotaDiamond(at center: NSPoint, ink: NSColor) {
        let diamond = NSBezierPath(roundedRect: NSRect(x: -2.6, y: -2.6, width: 5.2, height: 5.2),
                                   xRadius: 0.75, yRadius: 0.75)
        diamond.transform(using: AffineTransform(rotationByDegrees: 45))
        diamond.transform(using: AffineTransform(translationByX: center.x, byY: center.y))
        ink.withAlphaComponent(0.42).setFill()
        diamond.fill()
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
