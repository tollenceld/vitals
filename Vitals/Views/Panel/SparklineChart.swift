import SwiftUI

// A fixed-height canvas keeps compact trend rendering lightweight.
struct SparklineChart: View {
    let samples: [Double]
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let values = samples.suffix(24).filter(\.isFinite)
            guard !values.isEmpty, size.width > 0, size.height > 0 else { return }
            var points: [CGPoint] = []
            let strokeInset: CGFloat = 0.65
            for (index, value) in values.enumerated() {
                let fraction = CGFloat(min(100, max(0, value)) / 100)
                let x: CGFloat = values.count == 1 ? size.width - 1.5
                    : strokeInset + (size.width - 2 * strokeInset) * CGFloat(index) / CGFloat(values.count - 1)
                let y = (size.height - 2 * strokeInset) * (1 - fraction) + strokeInset
                points.append(CGPoint(x: x, y: y))
            }
            guard let first = points.first, let last = points.last else { return }
            if points.count == 1 {
                context.fill(Path(ellipseIn: CGRect(x: first.x - 1.5, y: first.y - 1.5, width: 3, height: 3)), with: .color(tint))
                return
            }
            var line = Path()
            line.move(to: first)
            for point in points.dropFirst() { line.addLine(to: point) }
            var area = line
            area.addLine(to: CGPoint(x: last.x, y: size.height))
            area.addLine(to: CGPoint(x: first.x, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .linearGradient(Gradient(colors: [tint.opacity(0.22), tint.opacity(0.015)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
        }
    }
}
