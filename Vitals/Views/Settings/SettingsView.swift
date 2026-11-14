import AppKit
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case modules
    #if DIRECT_DISTRIBUTION
    case quota
    #endif
    #if DISPLAY_CONTROL
    case displays
    #endif
    case storage
    case tools
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "常规"
        case .modules: "监控模块"
        #if DIRECT_DISTRIBUTION
        case .quota: "额度监测"
        #endif
        #if DISPLAY_CONTROL
        case .displays: "显示器"
        #endif
        case .storage: "存储分析"
        case .tools: "工具与隐私"
        case .about: "关于 Vitals"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .modules: "square.grid.2x2"
        #if DIRECT_DISTRIBUTION
        case .quota: "chart.pie"
        #endif
        #if DISPLAY_CONTROL
        case .displays: "display"
        #endif
        case .storage: "internaldrive"
        case .tools: "hand.raised"
        case .about: "info.circle"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: MonitorSettings
    @ObservedObject private var storageStore = StorageWindowPresenter.shared.store
    @AppStorage(SettingsWindowPresenter.selectedTabDefaultsKey) private var selectedTab = SettingsTab.general.rawValue

    private var currentTab: SettingsTab { SettingsTab(rawValue: selectedTab) ?? .general }
    private var selection: Binding<SettingsTab?> {
        Binding(get: { currentTab }, set: { if let tab = $0 { selectedTab = tab.rawValue } })
    }

    var body: some View {
        NavigationSplitView {
            List(selection: selection) {
                ForEach(SettingsTab.allCases) { tab in
                    Label(tab.title, systemImage: tab.symbol)
                        .font(.system(size: 13))
                        .padding(.vertical, 5)
                        .tag(tab)
                        .accessibilityIdentifier("settings.tab.\(tab.rawValue)")
                }
            }
            .listStyle(.sidebar)
            .disabled(storageStore.isCleaning)
            .navigationSplitViewColumnWidth(min: 176, ideal: 176, max: 200)
        } detail: {
            Group {
                switch currentTab {
                case .general: GeneralSettingsPane(settings: settings)
                case .modules: ModuleSettingsPane(settings: settings)
                #if DIRECT_DISTRIBUTION
                case .quota: QuotaSettingsPane(settings: settings, monitor: .shared)
                #endif
                #if DISPLAY_CONTROL
                case .displays: DisplaySettingsPane(settings: settings)
                #endif
                case .storage: StorageAnalysisView(store: storageStore)
                case .tools: ToolsSettingsPane(settings: settings)
                case .about: AboutPane()
                }
            }
            .navigationTitle("Vitals 设置")
        }
        .navigationSplitViewStyle(.balanced)
        .frame(width: 780, height: 600)
        .background(SettingsWindowTracker())
    }
}

// MARK: - Shared settings components

struct SettingsPage<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 23, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 28)
            .padding(.top, 26)
            .padding(.bottom, 8)

            Form { content }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct SettingsRowLabel: View {
    let title: String
    let symbol: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13))
                if let detail {
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(minHeight: 32)
    }
}

private struct SettingsToggle: View {
    let title: String
    let symbol: String
    var detail: String? = nil
    let identifier: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) { SettingsRowLabel(title: title, symbol: symbol, detail: detail) }
            .toggleStyle(.switch)
            .accessibilityLabel(title)
            .accessibilityHint(detail ?? "")
            .accessibilityIdentifier(identifier)
    }
}

// MARK: - General

private struct GeneralSettingsPane: View {
    @ObservedObject var settings: MonitorSettings

    var body: some View {
        SettingsPage(title: "常规", subtitle: "设置启动方式与监控面板的外观。更改会立即生效。") {
            Section("启动") {
                SettingsToggle(title: "登录时启动", symbol: "power", detail: "登录 Mac 后，在菜单栏中运行 Vitals。",
                               identifier: "settings.launchAtLogin", isOn: $settings.launchAtLogin)
            }
            Section {
                Picker(selection: $settings.themePreference) {
                    ForEach(AppThemePreference.allCases) { theme in Text(theme.title).tag(theme) }
                } label: {
                    SettingsRowLabel(title: "面板外观", symbol: "circle.lefthalf.filled")
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("settings.appearance")
            } header: { Text("外观") } footer: {
                Text("仅应用于监控弹窗；设置窗口跟随 macOS 外观。玻璃材质会适应桌面背景。")
            }
            Section {
                #if DIRECT_DISTRIBUTION
                SettingsRowLabel(title: "系统用量与 AI 额度", symbol: "gauge.with.dots.needle.50percent",
                                 detail: "左侧圆环显示 CPU、GPU 和内存；右侧圆环显示所选服务的额度。")
                SettingsRowLabel(title: "额度自动同步", symbol: "arrow.trianglehead.2.clockwise.rotate.90",
                                 detail: "在“额度监测”中管理 Codex 与 OpenRouter；悬停菜单栏图标可查看读数。")
                #else
                SettingsRowLabel(title: "菜单栏入口", symbol: "menubar.rectangle",
                                 detail: "点击 Vitals 图标查看系统监控面板。")
                #endif
            } header: { Text("菜单栏") } footer: {
                #if DIRECT_DISTRIBUTION
                Text("在“额度监测”中选择菜单栏服务、连接密钥或更改 Codex CLI 路径。")
                #endif
            }
        }
    }
}

// MARK: - Monitor modules

private struct ModuleSettingsPane: View {
    @ObservedObject var settings: MonitorSettings

    var body: some View {
        SettingsPage(title: "监控模块", subtitle: "选择监控面板中显示的项目，排列顺序与面板保持一致。") {
            Section {
                ForEach(MonitorKind.allCases) { kind in
                    SettingsToggle(title: moduleTitle(kind), symbol: moduleSymbol(kind), detail: moduleDescription(kind),
                                   identifier: "settings.module.\(kind.rawValue)",
                                   isOn: Binding(get: { settings.isVisible(kind) },
                                                 set: { settings.setVisible($0, for: kind) }))
                }
            } header: { Text("面板内容") } footer: {
                Text("关闭模块会隐藏其面板内容；底部的活动监视器与设置入口始终保留。")
            }
        }
    }

    private func moduleTitle(_ kind: MonitorKind) -> String {
        switch kind {
        case .storage: "磁盘"
        case .battery: "电池与电源"
        default: kind.title
        }
    }

    private func moduleSymbol(_ kind: MonitorKind) -> String {
        switch kind {
        case .network: "wifi"
        case .battery: "battery.100percent"
        default: kind.symbol
        }
    }

    private func moduleDescription(_ kind: MonitorKind) -> String {
        switch kind {
        case .cpu: "使用率、系统负载与核心信息"
        case .gpu: "使用率、设备信息与图形内存"
        #if DIRECT_DISTRIBUTION
        case .fan: "风扇数量与实时转速"
        #endif
        case .memory: "内存用量、压力与交换空间"
        case .storage: "可用容量与存储分析入口"
        case .network: "上传、下载与手动公网 IP 检测"
        case .battery: "电量、供电状态与电池健康"
        }
    }
}

#if DISPLAY_CONTROL
// Display settings have their own flat page; no nested disclosure or clipped arrows.
private struct DisplaySettingsPane: View {
    @ObservedObject var settings: MonitorSettings

    var body: some View {
        SettingsPage(title: "显示器", subtitle: "在监控面板中调节受支持显示器的亮度、音量与对比度。") {
            Section {
                SettingsToggle(title: "显示器控制", symbol: "display", detail: "在磁盘与网络之间显示控制入口。",
                               identifier: "settings.display.enabled", isOn: $settings.displayModuleVisible)
            } footer: {
                Text(settings.displayModuleVisible ? "下方选项决定显示哪些设备与控制项。" : "开启后可在面板中调节显示器。关闭时保留以下偏好。")
            }
            Section("显示范围") {
                SettingsToggle(title: "包含内置显示器", symbol: "laptopcomputer",
                               identifier: "settings.display.builtIn", isOn: $settings.showBuiltInDisplays)
            }
            .disabled(!settings.displayModuleVisible)
            Section {
                SettingsToggle(title: "亮度", symbol: "sun.max",
                               identifier: "settings.display.brightness", isOn: $settings.displayBrightnessControlEnabled)
                SettingsToggle(title: "音量", symbol: "speaker.wave.2",
                               identifier: "settings.display.volume", isOn: $settings.displayVolumeControlEnabled)
                SettingsToggle(title: "对比度", symbol: "circle.lefthalf.filled",
                               identifier: "settings.display.contrast", isOn: $settings.displayContrastControlEnabled)
            } header: { Text("控制项目") } footer: {
                Text("可用项目取决于显示器、连接方式及硬件支持。不支持的控制不会作为可调项显示。")
            }
            .disabled(!settings.displayModuleVisible)
        }
    }
}
#endif

// MARK: - Tools and privacy

private struct ToolsSettingsPane: View {
    @ObservedObject var settings: MonitorSettings
    var body: some View {
        SettingsPage(title: "工具与隐私", subtitle: "了解功能的运行方式，以及数据何时离开这台 Mac。") {
            Section {
                HStack(spacing: 12) {
                    SettingsRowLabel(title: "存储分析与清理", symbol: "internaldrive",
                                     detail: "查看空间分布，检查后将选中项目移到废纸篓。")
                    Spacer(minLength: 8)
                    Button("打开…") { StorageWindowPresenter.shared.open(settings: settings) }
                        .accessibilityLabel("打开存储分析与清理")
                        .accessibilityIdentifier("settings.storage.open")
                }
            } header: { Text("存储工具") } footer: {
                Text("分析读取本地文件元数据，不上传扫描结果；不会自动清空废纸篓。")
            }
            Section {
                SettingsRowLabel(title: "公网 IP 检测", symbol: "network",
                                 detail: "在监控面板展开“网络”，点击“检测 IP”后才向 ipify 发送 HTTPS 请求。")
                SettingsRowLabel(title: "当前应用的网络出口", symbol: "arrow.up.right",
                                 detail: "代理、VPN 或按应用分流可能让其他应用使用不同出口。检测结果不写入磁盘。")
            } header: { Text("网络与隐私") }
            #if DIRECT_DISTRIBUTION
            Section {
                SettingsRowLabel(title: "AI 额度监测", symbol: "chart.pie",
                                 detail: "Codex 使用官方本机接口；OpenRouter 使用主动填写的密钥查询预算，密钥仅存于 Vitals 钥匙串。不读取对话、其他应用凭据或浏览器 Cookie。Claude 暂未接入。")
            } footer: { Text("系统监控数据在本机处理。Vitals 不提供分析或追踪服务。") }
            #endif
        }
    }
}

// MARK: - Native window registration

private struct SettingsWindowTracker: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { SettingsWindowTrackingView(frame: .zero) }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let window = nsView.window else { return }
        Task { @MainActor in
            SettingsWindowPresenter.register(window)
            window.standardWindowButton(.closeButton)?.isEnabled = !StorageWindowPresenter.shared.store.isCleaning
        }
    }
}

private final class SettingsWindowTrackingView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        Task { @MainActor in
            SettingsWindowPresenter.register(window)
            window.standardWindowButton(.closeButton)?.isEnabled = !StorageWindowPresenter.shared.store.isCleaning
        }
    }
}

// MARK: - About

private struct AboutPane: View {
    private var appVersion: String {
        guard let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
              !version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "未知" }
        return version
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 28)
            VStack(spacing: 12) {
                Image("AboutIcon")
                    .resizable()
                    .frame(width: 82, height: 82)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(color: .black.opacity(0.14), radius: 14, y: 8)
                VStack(spacing: 4) {
                    Text("Vitals").font(.title2).fontWeight(.semibold)
                    Text("版本 \(appVersion)").font(.callout).foregroundStyle(.secondary)
                }
                Text("macOS 菜单栏硬件监控工具")
                    .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Text(distributionName)
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 32)
            Text("© 2026 Vitals").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var distributionName: String {
        #if DIRECT_DISTRIBUTION
        "Direct 版 · Apple Silicon · macOS 15+"
        #else
        "沙盒版 · Apple Silicon · macOS 15+"
        #endif
    }
}
