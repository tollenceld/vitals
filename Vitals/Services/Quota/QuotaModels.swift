import Foundation

nonisolated enum QuotaProviderID: String, CaseIterable, Identifiable, Sendable {
    case codex, openRouter, claude
    var id: String { rawValue }
    var title: String {
        switch self { case .codex: "Codex"; case .openRouter: "OpenRouter"; case .claude: "Claude" }
    }
    static let supported: [Self] = [.codex, .openRouter]
    static func migratedSelection(_ value: Any?) -> [Self] {
        guard let strings = value as? [String] else { return [.codex] }
        if strings.isEmpty { return [] }
        let result = supported.filter { strings.contains($0.rawValue) }
        return result.isEmpty ? [.codex] : result
    }
}

nonisolated struct QuotaWindow: Equatable, Sendable, Identifiable {
    let id: String
    let title: String
    var usedPercent: Double?
    var resetsAt: Date?
    var windowMinutes: Int? = nil
    var remainingPercent: Int? {
        guard let usedPercent, usedPercent.isFinite else { return nil }
        return Int((100 - min(100, max(0, usedPercent))).rounded())
    }
}

nonisolated struct QuotaSnapshot: Equatable, Sendable {
    let provider: QuotaProviderID
    let scope: String
    let windows: [QuotaWindow]
    let updatedAt: Date
    var usedAmount: Double? = nil
    var remainingAmount: Double? = nil
    var limitAmount: Double? = nil
    var resetDescription: String? = nil
    var notes: [String] = []
    var menuWindow: QuotaWindow? {
        if provider == .codex {
            let sorted = windows.sorted { ($0.windowMinutes ?? 0) < ($1.windowMinutes ?? 0) }
            let normalized = CodexRateWindowNormalizer.normalize(primary: sorted.first, secondary: sorted.count > 1 ? sorted.last : nil)
            // Preserve Vitals' handling of nonstandard multi-window durations.
            return normalized.secondary ?? (sorted.count > 1 ? sorted.last : sorted.first.flatMap {
                ($0.windowMinutes ?? 0) >= 10080 ? $0 : nil
            })
        }
        return windows.first
    }
}

nonisolated enum QuotaFailure: Error, Equatable, Sendable {
    case missingCLI, missingKey, authentication, offline, timeout, rateLimited(Date), invalidResponse, unavailable
    var message: String {
        switch self {
        case .missingCLI: "未找到 Codex CLI，请选择已安装的可执行文件。"
        case .missingKey: "尚未连接 API Key"
        case .authentication: "认证失败，请在官方应用登录，或替换 API Key。"
        case .offline: "网络离线，稍后重试。"
        case .timeout: "连接超时，稍后重试。"
        case .rateLimited(let date): "请求受限，将于 \(date.formatted(date: .omitted, time: .standard)) 后重试。"
        case .invalidResponse: "服务返回了无法使用的数据。"
        case .unavailable: "暂时无法连接服务。"
        }
    }
}

nonisolated protocol QuotaProvider: Sendable {
    var id: QuotaProviderID { get }
    func fetch() async throws -> QuotaSnapshot
}

nonisolated struct QuotaProviderState: Equatable, Sendable {
    var snapshot: QuotaSnapshot?
    var failure: QuotaFailure?
    var isRefreshing = false
    var nextAttemptAt: Date?
    func ring(_ id: QuotaProviderID, now: Date) -> QuotaRing {
        let snapshotIsFresh = snapshot.map { now.timeIntervalSince($0.updatedAt) < (id == .codex ? 150 : 660) } ?? false
        let window = snapshot?.menuWindow
        let beforeReset = window?.resetsAt.map { $0 > now } ?? true
        return QuotaRing(provider: id, remainingPercent: failure == nil && snapshotIsFresh && beforeReset ? window?.remainingPercent : nil)
    }
    var statusText: String {
        if let failure { return failure.message }
        if isRefreshing { return "正在同步…" }
        return snapshot == nil ? "尚未同步" : "已连接"
    }
}

nonisolated struct QuotaRing: Equatable, Sendable, Identifiable {
    let provider: QuotaProviderID
    let remainingPercent: Int?
    var id: QuotaProviderID { provider }
    var description: String {
        "\(provider.title)：" + (remainingPercent.map { "剩余 \($0)%" } ?? "暂无实时比例")
    }
}
