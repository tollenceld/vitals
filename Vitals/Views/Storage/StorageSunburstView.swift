import SwiftUI

struct StorageSunburstView: View {
    @ObservedObject var store: StorageAnalysisStore

    static func color(index: Int, depth: Int = 0) -> Color {
        let hues: [Double] = [0.31, 0.68, 0.79, 0.88, 0.96, 0.08, 0.15, 0.48, 0.55, 0.60]
        return Color(hue: hues[index % hues.count], saturation: max(0.40, 0.83 - Double(depth) * 0.085), brightness: 0.93)
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let geometry = MapGeometry(size: size, depthCount: (store.segments.map(\.depth).max() ?? 0) + 1)
            ZStack {
                Canvas { context, _ in
                    if store.segments.isEmpty {
                        for depth in 0..<4 {
                            var ring = Path()
                            let radius = geometry.innerRadius + CGFloat(depth + 1) * geometry.ringWidth / 4
                            ring.addArc(center: geometry.center, radius: radius, startAngle: .degrees(-90), endAngle: .degrees(270), clockwise: false)
                            context.stroke(ring, with: .color(.secondary.opacity(0.12)), lineWidth: max(1, geometry.ringWidth / 4 - 3))
                        }
                    }
                    for segment in store.segments {
                        let path = geometry.path(for: segment)
                        let active = store.hoveredURL == segment.id || store.selection.contains(segment.id)
                        context.fill(path, with: .color(Self.color(index: segment.colorIndex, depth: segment.depth).opacity(active ? 1 : 0.84)))
                        context.stroke(path, with: .color(Color(nsColor: .windowBackgroundColor)), lineWidth: 0.7)
                        if active { context.stroke(path, with: .color(.white.opacity(0.9)), lineWidth: 1.5) }
                    }
                }
                VStack(spacing: 5) {
                    Text(store.snapshot == nil ? (store.isScanning ? "分析中" : "等待扫描") : centerSize).font(.system(size: 23, weight: .medium, design: .rounded)).monospacedDigit()
                    Text(store.snapshot == nil ? "系统盘空间分布" : store.focusedItem?.name ?? "已扫描大小")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.center)
                }
                .frame(width: geometry.innerRadius * 1.7)
                .position(geometry.center)
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    let url = geometry.hit(point, segments: store.segments)?.id
                    if store.hoveredURL != url { store.hoveredURL = url }
                case .ended:
                    if store.hoveredURL != nil { store.hoveredURL = nil }
                }
            }
            .gesture(SpatialTapGesture().onEnded { tap in
                guard let segment = geometry.hit(tap.location, segments: store.segments) else {
                    if hypot(tap.location.x - geometry.center.x, tap.location.y - geometry.center.y) < geometry.innerRadius { store.goBack() }
                    return
                }
                store.selection = [segment.id]
                if segment.item.canBrowse { store.browse(segment.item) }
            })
            .draggable(store.focusedItem?.url.absoluteString ?? "")
            .accessibilityIdentifier("storage.sunburst")
            .accessibilityLabel("文件空间分布图")
            .accessibilityHint("在右侧列表中也可打开文件夹或将项目加入待清理")
        }
    }

    private var centerSize: String {
        let size = store.focusedItem?.size ?? store.snapshot?.items[store.directory ?? URL(fileURLWithPath: "/")]?.size ?? store.snapshot?.totalSize ?? 0
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}

private struct MapGeometry {
    let center: CGPoint
    let innerRadius: CGFloat
    let ringWidth: CGFloat

    init(size: CGSize, depthCount: Int) {
        center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = max(1, min(size.width, size.height) * 0.46)
        innerRadius = radius * 0.24
        ringWidth = (radius - innerRadius) / CGFloat(max(1, depthCount))
    }

    func path(for segment: StorageMapSegment) -> Path {
        let inner = innerRadius + CGFloat(segment.depth) * ringWidth
        let outer = inner + ringWidth - 1
        let start = segment.startAngle + 0.0015
        let end = segment.endAngle - 0.0015
        var path = Path()
        path.addArc(center: center, radius: outer, startAngle: .radians(start), endAngle: .radians(end), clockwise: false)
        path.addArc(center: center, radius: inner, startAngle: .radians(end), endAngle: .radians(start), clockwise: true)
        path.closeSubpath()
        return path
    }

    func hit(_ point: CGPoint, segments: [StorageMapSegment]) -> StorageMapSegment? {
        let x = point.x - center.x
        let y = point.y - center.y
        let radius = hypot(x, y)
        guard radius >= innerRadius else { return nil }
        let depth = Int((radius - innerRadius) / ringWidth)
        var angle = atan2(Double(y), Double(x))
        if angle < -Double.pi / 2 { angle += 2 * Double.pi }
        return segments.first { $0.depth == depth && angle >= $0.startAngle && angle <= $0.endAngle }
    }
}
