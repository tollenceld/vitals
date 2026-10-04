import SwiftUI

struct ProgressMeter: View {
    let value: Double
    let tint: Color
    let theme: MonitorPanelTheme

    var body: some View {
        ProgressView(value: value.isFinite ? min(100, max(0, value)) : 0, total: 100)
            .progressViewStyle(.linear)
            .controlSize(.mini)
            .tint(tint)
    }
}
