#if DIRECT_DISTRIBUTION
import AppKit
import SwiftUI

struct QuotaSettingsPane: View {
    @ObservedObject var settings: MonitorSettings
    @ObservedObject var monitor: QuotaCoordinator
    @State private var enteredKey = ""
    @State private var keyError: String?
    @State private var editingKey = false

    var body: some View {
        SettingsPage(title: "额度监测", subtitle: "管理菜单栏右侧圆环。额度来自服务端，不通过本地 Token 消耗推算。") {
            Section {
                ForEach(QuotaProviderID.supported) { id in
                    Toggle(isOn: selection(id)) {
                        HStack(spacing: 10) {
                            Circle().strokeBorder(id == .codex ? Color.green : Color.blue, lineWidth: 2)
                                .frame(width: 13, height: 13).accessibilityHidden(true)
                            Text(id.title)
                            Spacer()
                            Text(id == .codex ? "外环 · 订阅额度" : "内环 · 密钥预算")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityLabel(id.title)
                    .accessibilityHint(id == .codex ? "订阅额度；多选时位于外环" : "密钥预算；多选时位于内环")
                    .accessibilityIdentifier("quota.select.\(id.rawValue)")
                }
            } header: { Text("菜单栏圆环") } footer: {
                Text("Codex 有 5 小时限额时，上弧显示 5 小时，下弧显示长期额度。仅有长期额度时保留单环。多选时 Codex 在外、OpenRouter 在内。灰色虚线代表暂无实时比例。全部取消会隐藏右侧圆环，并停止后台监测。")
            }
            providerSection(.codex)
            Section {
                LabeledContent("CLI 路径", value: settings.codexCLIPath.isEmpty ? "自动查找官方应用与常见安装位置" : settings.codexCLIPath)
                    .font(.caption).textSelection(.enabled)
                HStack {
                    Button("选择 Codex CLI…", action: chooseCLI)
                    if !settings.codexCLIPath.isEmpty { Button("恢复自动查找") { settings.codexCLIPath = "" } }
                }
                Text("需要先在官方 Codex 应用或 CLI 中登录；Vitals 不读取登录文件、不执行登录流程。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            providerSection(.openRouter)
            Section {
                if !monitor.hasOpenRouterKey || editingKey {
                    SecureField("OpenRouter API Key", text: $enteredKey)
                        .accessibilityIdentifier("quota.openRouter.key")
                    HStack {
                        Button(monitor.hasOpenRouterKey ? "替换密钥" : "连接密钥") { connect() }
                            .disabled(enteredKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if editingKey { Button("取消") { enteredKey = ""; editingKey = false } }
                    }
                } else {
                    HStack {
                        Text("密钥已保存在 Vitals 钥匙串中").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("替换…") { editingKey = true }
                        Button("移除", role: .destructive) {
                            do { try monitor.removeOpenRouterKey(); enteredKey = "" }
                            catch { keyError = "无法移除钥匙串项目，请解锁钥匙串后重试。" }
                        }
                    }
                }
                if let keyError { Text(keyError).font(.caption).foregroundStyle(.red) }
            } footer: {
                Text("仅向 openrouter.ai 的官方 /api/v1/key 查询接口发送此密钥。密钥预算不等于账户余额；其他账户或组织限制仍可能适用。无预算上限时不显示剩余比例。")
            }
            Section("Claude") {
                Toggle("在菜单栏显示 Claude", isOn: .constant(false)).disabled(true)
                Text("暂未接入。当前没有接入适合此功能的公开订阅额度接口；Vitals 不提取订阅令牌、不读取浏览器 Cookie，也不修改 Claude 配置。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onDisappear { enteredKey = ""; editingKey = false }
    }

    @ViewBuilder private func providerSection(_ id: QuotaProviderID) -> some View {
        let state = monitor.states[id] ?? QuotaProviderState()
        Section(id.title) {
            HStack {
                Text((settings.quotaProviderSelection.contains(id) ? "" : "后台监测已关闭 · ") + state.statusText).font(.callout).foregroundStyle(.secondary)
                Spacer()
                if state.isRefreshing { ProgressView().controlSize(.small) }
                Button("刷新") { monitor.refresh(id) }
                    .disabled(state.isRefreshing || (id == .openRouter && !monitor.hasOpenRouterKey))
                    .help("手动刷新有 10 秒冷却；遇到限流会等待服务允许的时间。")
                    .accessibilityIdentifier("quota.refresh.\(id.rawValue)")
            }
            if let snapshot = state.snapshot {
                Text(snapshot.scope).font(.caption).foregroundStyle(.secondary)
                ForEach(snapshot.windows) { window in
                    LabeledContent(window.title) {
                        Text(window.remainingPercent.map { "已用 \(100 - $0)% · 剩余 \($0)%" } ?? "暂无比例")
                            .monospacedDigit()
                    }
                    if let reset = window.resetsAt {
                        LabeledContent("重置／到期", value: reset.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if id == .openRouter {
                    LabeledContent("已用（USD）", value: amount(snapshot.usedAmount))
                    LabeledContent("剩余／上限（USD）", value: "\(amount(snapshot.remainingAmount)) / \(amount(snapshot.limitAmount))")
                    if let reset = snapshot.resetDescription { Text(reset).font(.caption).foregroundStyle(.secondary) }
                }
                LabeledContent(state.failure == nil ? "更新时间" : "上次成功（非实时）",
                               value: snapshot.updatedAt.formatted(date: .abbreviated, time: .standard))
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(snapshot.notes, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
            } else {
                Text(id == .codex ? "每分钟同步长期与短期额度，圆环保持使用长期窗口。" : "连接你自己的 OpenRouter Key，每五分钟查询密钥预算。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private func selection(_ id: QuotaProviderID) -> Binding<Bool> {
        Binding(get: { settings.quotaProviderSelection.contains(id) }, set: { enabled in
            settings.quotaProviderSelection = QuotaProviderID.supported.filter {
                $0 == id ? enabled : settings.quotaProviderSelection.contains($0)
            }
        })
    }
    private func amount(_ value: Double?) -> String {
        value.map { $0.formatted(.number.precision(.fractionLength(0...4))) } ?? "—"
    }
    private func connect() {
        do { try monitor.connectOpenRouter(enteredKey); enteredKey = ""; editingKey = false; keyError = nil }
        catch { enteredKey = ""; keyError = "无法保存密钥，请检查密钥内容及钥匙串访问权限。" }
    }
    private func chooseCLI() {
        let panel = NSOpenPanel()
        panel.title = "选择官方 Codex 可执行文件"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        guard panel.runModal() == .OK, let url = panel.url,
              FileManager.default.isExecutableFile(atPath: url.path) else { return }
        settings.codexCLIPath = url.path
    }
}
#endif
