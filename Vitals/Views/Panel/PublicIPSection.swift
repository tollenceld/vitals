import SwiftUI

struct PublicIPSection: View {
    @StateObject private var detector = PublicIPDetector()
    @Environment(\.colorScheme) private var colorScheme
    @State private var isButtonHovered = false

    private var isChecking: Bool { detector.state == .checking }

    var body: some View {
        let palette = MonitorPalette(preference: .balanced, colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 8) {
            PanelDivider()
            HStack {
                Text("公网出口 IP").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                if isChecking { ProgressView().controlSize(.mini) }
                Button {
                    detector.detect()
                } label: {
                    Text(isChecking ? "检测中…" : "检测 IP")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                }
                .buttonStyle(PanelSquareGlassButtonStyle(
                    palette: palette,
                    isHovered: isButtonHovered,
                    cornerRadius: 6
                ))
                    .onHover { isButtonHovered = $0 }
                    .disabled(isChecking)
                    .accessibilityIdentifier("network.detectPublicIP")
            }
            Group {
                switch detector.state {
                case .idle:
                    Text("尚未检测，点击后向 ipify 发起 HTTPS 请求。")
                case .checking:
                    Text("正在检测本次请求的网络出口…")
                case let .detected(address, checkedAt):
                    VStack(alignment: .leading, spacing: 4) {
                        Text(address).font(.system(size: address.count > 24 ? 12 : 13)).monospaced()
                            .textSelection(.enabled)
                            .accessibilityIdentifier("network.publicIP")
                        Text("检测于 \(checkedAt.formatted(date: .omitted, time: .standard)) · ipify")
                            .foregroundStyle(.secondary)
                    }
                case let .failed(message):
                    Text(message)
                }
            }
            .font(.system(size: 11))
            .fixedSize(horizontal: false, vertical: true)
            Text("仅代表本 App 的 HTTPS 出口，可能受系统代理、VPN 或按应用分流影响；其他应用可能不同。不会自动检测或写入磁盘。")
                .font(.system(size: 10)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10)
        .onDisappear { detector.cancel() }
    }
}
