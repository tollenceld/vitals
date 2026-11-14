import Combine
import Foundation
import Darwin
import OSLog

nonisolated protocol CodexQuotaFetching: Sendable {
    nonisolated func fetchSnapshot() async throws -> CodexQuotaSnapshot
}

nonisolated protocol CodexQuotaStreaming: Sendable {
    nonisolated func snapshotStream() -> AsyncThrowingStream<CodexQuotaSnapshot, Error>
}

nonisolated struct CodexQuotaSnapshot: Equatable, Sendable {
    let windows: [CodexQuotaWindowDisplay]
    let resetCredits: Int?
    let planType: String?
    let credits: CodexCreditsSnapshot?
    let individualLimit: CodexSpendControlLimitSnapshot?
    let rateLimitReachedType: String?
    let spendControlReached: Bool?
    let updatedAt: Date
    let otherBucketSummaries: [String]
    let ordinaryUsageAllowed: Bool?

    init(
        response: CodexRateLimitsResponse,
        updatedAt: Date = Date()
    ) {
        let preferredLimit = Self.preferredLimit(from: response)
        let allWindows = Self.collectWindows(from: preferredLimit)
        windows = Self.preferredMenuWindows(from: allWindows)
        resetCredits = response.rateLimitResetCredits?.availableCount
        planType = preferredLimit?.planType
        credits = preferredLimit?.credits
        individualLimit = preferredLimit?.individualLimit
        rateLimitReachedType = preferredLimit?.rateLimitReachedType
        spendControlReached = preferredLimit?.spendControlReached
        self.updatedAt = updatedAt
        ordinaryUsageAllowed = response.ordinaryUsageAllowed
        otherBucketSummaries = (response.rateLimitsByLimitId ?? [:])
            .sorted { $0.key < $1.key }
            .filter { $0.key.caseInsensitiveCompare("codex") != .orderedSame }
            .compactMap { key, limit in
                let bucketWindows = Self.collectWindows(from: limit)
                guard !bucketWindows.isEmpty else { return nil }
                let title = key == "base_model_inference" ? "备用模型额度" : (limit.limitName ?? key)
                return "\(title)：" + bucketWindows.map {
                    $0.toolTipText + ($0.resetText.map { " · \($0)" } ?? "")
                }.joined(separator: "；")
            }
    }

    var menuBarText: String {
        windows.map(\.menuBarText).joined(separator: "  ")
    }

    var menuBarGauges: [CodexQuotaGaugeState] {
        let sortedWindows = windows.sorted { $0.windowDurationMins < $1.windowDurationMins }
        let weeklyWindow: CodexQuotaWindowDisplay?
        if sortedWindows.count > 1 {
            weeklyWindow = sortedWindows.first { $0.windowDurationMins == 7 * 24 * 60 }
                ?? sortedWindows.last
        } else {
            weeklyWindow = sortedWindows.last.flatMap {
                $0.windowDurationMins >= 7 * 24 * 60 ? $0 : nil
            }
        }
        let shortTermWindow = sortedWindows.first { $0 != weeklyWindow }

        return [
            CodexQuotaGaugeState(role: .shortTerm, window: shortTermWindow),
            CodexQuotaGaugeState(role: .weekly, window: weeklyWindow)
        ]
    }

    var toolTipText: String {
        var lines = menuBarGauges.filter { $0.remainingPercent != nil }.map(\.toolTipText)
        if lines.isEmpty { lines.append("Codex 额度暂无数据") }
        lines.append(contentsOf: otherBucketSummaries)

        if let statusText = Self.statusText(for: rateLimitReachedType) {
            lines.append(statusText)
        }

        if ordinaryUsageAllowed == false {
            lines.append("当前常规模型使用受限")
        }

        if spendControlReached == true {
            lines.append("消费限额已达到")
        }

        if let individualLimit {
            lines.append("个人消费限额剩余 \(individualLimit.remainingPercent)%")
        }

        if let credits {
            if credits.unlimited {
                lines.append("额外积分不限量")
            } else if credits.hasCredits {
                lines.append("额外积分余额 \(credits.balance ?? "可用")")
            } else {
                lines.append("额外积分无可用余额")
            }
        }

        if let resetCredits {
            lines.append("可用重置次数 \(resetCredits)")
        }

        lines.append("更新于 \(updatedAt.formatted(date: .abbreviated, time: .standard))")
        return lines.joined(separator: "\n")
    }

    private static func collectWindows(from limit: CodexQuotaLimitResponse?) -> [CodexQuotaWindowDisplay] {
        guard let limit else { return [] }
        var seenKeys = Set<String>()
        var windows: [CodexQuotaWindowDisplay] = []

        appendWindow(limit.primary, into: &windows, seenKeys: &seenKeys)
        appendWindow(limit.secondary, into: &windows, seenKeys: &seenKeys)

        return windows.sorted { lhs, rhs in
            if lhs.windowDurationMins == rhs.windowDurationMins {
                return lhs.label < rhs.label
            }
            return lhs.windowDurationMins < rhs.windowDurationMins
        }
    }

    private static func preferredLimit(from response: CodexRateLimitsResponse) -> CodexQuotaLimitResponse? {
        if let codexLimit = response.rateLimitsByLimitId?["codex"] {
            return codexLimit
        }

        if let codexLimit = response.rateLimitsByLimitId?.first(where: {
            $0.key.caseInsensitiveCompare("codex") == .orderedSame
        })?.value {
            return codexLimit
        }

        // The protocol defines `rateLimits` as the backward-compatible single-bucket
        // view. Prefer it over combining unrelated entries from the multi-bucket map.
        if let rateLimits = response.rateLimits {
            return rateLimits
        }

        // Reserve/model-specific buckets must never masquerade as Codex quota.
        return nil
    }

    private static func appendWindow(
        _ metrics: CodexQuotaWindowMetrics?,
        into windows: inout [CodexQuotaWindowDisplay],
        seenKeys: inout Set<String>
    ) {
        guard let metrics, metrics.usedPercent.isFinite,
              let windowDurationMins = metrics.windowDurationMins, windowDurationMins > 0 else { return }

        let roundedUsedPercent = Int(min(100, max(0, metrics.usedPercent)).rounded())
        let resetKey = metrics.resetsAt?.description ?? "unknown"
        let key = "\(windowDurationMins)-\(roundedUsedPercent)-\(resetKey)"

        guard !seenKeys.contains(key) else { return }
        seenKeys.insert(key)

        windows.append(
            CodexQuotaWindowDisplay(
                label: label(forWindowDuration: windowDurationMins),
                usedPercent: roundedUsedPercent,
                windowDurationMins: windowDurationMins,
                resetsAt: metrics.resetsAt.map { Date(timeIntervalSince1970: $0) }
            )
        )
    }

    private static func preferredMenuWindows(from windows: [CodexQuotaWindowDisplay]) -> [CodexQuotaWindowDisplay] {
        guard !windows.isEmpty else { return [] }

        let sortedWindows = windows.sorted { $0.windowDurationMins < $1.windowDurationMins }
        guard sortedWindows.count > 1 else { return sortedWindows }

        let weeklyWindow = sortedWindows.first { $0.windowDurationMins == 7 * 24 * 60 }
            ?? sortedWindows.last
        let shortWindow = sortedWindows.first { $0 != weeklyWindow }

        return [shortWindow, weeklyWindow]
            .compactMap { $0 }
            .reduce(into: []) { result, window in
                guard !result.contains(window) else { return }
                result.append(window)
            }
    }

    private static func label(forWindowDuration minutes: Int) -> String {
        switch minutes {
        case 7 * 24 * 60:
            return "一周"
        case let value where value > 0 && value % (24 * 60) == 0:
            return "\(value / (24 * 60))d"
        case let value where value > 0 && value % 60 == 0:
            return "\(value / 60)h"
        case let value where value > 0:
            return "\(value)m"
        default:
            return "额度"
        }
    }

    private static func statusText(for reachedType: String?) -> String? {
        switch reachedType {
        case "rate_limit_reached":
            return "已达到当前额度上限"
        case "workspace_owner_credits_depleted", "workspace_member_credits_depleted":
            return "工作区积分已用尽"
        case "workspace_owner_usage_limit_reached", "workspace_member_usage_limit_reached":
            return "工作区用量上限已达到"
        case .some(let value):
            return "额度状态：\(value)"
        case nil:
            return nil
        }
    }
}

nonisolated enum CodexQuotaGaugeRole: String, CaseIterable, Sendable {
    case shortTerm
    case weekly

    var toolTipTitle: String {
        switch self {
        case .shortTerm:
            return "短期额度"
        case .weekly:
            return "长期额度"
        }
    }
}

nonisolated struct CodexQuotaGaugeState: Equatable, Sendable, Identifiable {
    let role: CodexQuotaGaugeRole
    let remainingPercent: Int?
    let windowDurationMins: Int?
    let toolTipText: String

    var id: CodexQuotaGaugeRole { role }

    init(role: CodexQuotaGaugeRole, window: CodexQuotaWindowDisplay? = nil) {
        self.role = role
        remainingPercent = window?.remainingPercent
        windowDurationMins = window?.windowDurationMins

        if let window {
            var text = "\(window.toolTipTitle) 剩余 \(window.remainingPercent)%"
            if let resetText = window.resetText {
                text += " · \(resetText)"
            }
            toolTipText = text
        } else {
            toolTipText = "\(role.toolTipTitle) 暂无数据"
        }
    }

    static let placeholders = CodexQuotaGaugeRole.allCases.map {
        CodexQuotaGaugeState(role: $0)
    }

    static var placeholderToolTipText: String {
        placeholders.map(\.toolTipText).joined(separator: "\n")
    }
}

nonisolated struct CodexQuotaWindowDisplay: Equatable, Sendable {
    let label: String
    let usedPercent: Int
    let windowDurationMins: Int
    let resetsAt: Date?

    var remainingPercent: Int {
        max(0, min(100, 100 - usedPercent))
    }

    var menuBarText: String {
        "\(label) \(remainingPercent)%"
    }

    var toolTipText: String {
        "\(label) 剩余 \(remainingPercent)%"
    }

    var toolTipTitle: String {
        switch windowDurationMins {
        case 5 * 60:
            return "5 小时额度"
        case 7 * 24 * 60:
            return "一周额度"
        default:
            return "\(label) 额度"
        }
    }

    var resetText: String? {
        resetsAt.map { "重置于 \($0.formatted(date: .abbreviated, time: .shortened))" }
    }
}

nonisolated struct CodexRateLimitsResponse: Decodable, Equatable, Sendable {
    let rateLimits: CodexQuotaLimitResponse?
    let rateLimitsByLimitId: [String: CodexQuotaLimitResponse]?
    let rateLimitResetCredits: CodexRateLimitResetCredits?
    var ordinaryUsageAllowed: Bool? = nil
}

nonisolated struct CodexQuotaLimitResponse: Decodable, Equatable, Sendable {
    let limitId: String?
    let limitName: String?
    let primary: CodexQuotaWindowMetrics?
    let secondary: CodexQuotaWindowMetrics?
    let planType: String?
    let credits: CodexCreditsSnapshot?
    let individualLimit: CodexSpendControlLimitSnapshot?
    let rateLimitReachedType: String?
    let spendControlReached: Bool?

    init(
        limitId: String?,
        limitName: String?,
        primary: CodexQuotaWindowMetrics?,
        secondary: CodexQuotaWindowMetrics?,
        planType: String?,
        credits: CodexCreditsSnapshot? = nil,
        individualLimit: CodexSpendControlLimitSnapshot? = nil,
        rateLimitReachedType: String? = nil,
        spendControlReached: Bool? = nil
    ) {
        self.limitId = limitId
        self.limitName = limitName
        self.primary = primary
        self.secondary = secondary
        self.planType = planType
        self.credits = credits
        self.individualLimit = individualLimit
        self.rateLimitReachedType = rateLimitReachedType
        self.spendControlReached = spendControlReached
    }
}

nonisolated struct CodexQuotaWindowMetrics: Decodable, Equatable, Sendable {
    let usedPercent: Double
    let windowDurationMins: Int?
    let resetsAt: TimeInterval?
}

nonisolated struct CodexRateLimitResetCredits: Decodable, Equatable, Sendable {
    let availableCount: Int?
}

nonisolated struct CodexCreditsSnapshot: Decodable, Equatable, Sendable {
    let hasCredits: Bool
    let unlimited: Bool
    let balance: String?
}

nonisolated struct CodexSpendControlLimitSnapshot: Decodable, Equatable, Sendable {
    let limit: String
    let remainingPercent: Int
    let resetsAt: TimeInterval
    let used: String
}

@MainActor
final class CodexQuotaMonitor: ObservableObject {
    @Published private(set) var menuBarText = ""
    @Published private(set) var menuBarGauges = CodexQuotaGaugeState.placeholders
    @Published private(set) var toolTipText = CodexQuotaGaugeState.placeholderToolTipText

    private let fetcher: CodexQuotaFetching
    private let streamingClient: CodexQuotaStreaming?
    private let refreshIntervalNanoseconds: UInt64
    private let retryIntervalNanoseconds: UInt64
    private let streamReconnectIntervalNanoseconds: UInt64
    private let immediateRefreshCooldown: TimeInterval
    private var refreshTask: Task<Void, Never>?
    private var streamTask: Task<Void, Never>?
    private var immediateRefreshTask: Task<Void, Never>?
    private var isRefreshing = false
    private var lastRefreshAttemptAt: Date?
    private var lastSuccessfulSnapshot: CodexQuotaSnapshot?

    init(
        fetcher: CodexQuotaFetching = CodexQuotaMonitor.defaultFetcher,
        streamingClient: CodexQuotaStreaming? = nil,
        refreshInterval: TimeInterval = CodexQuotaMonitor.defaultRefreshInterval,
        retryInterval: TimeInterval = 15,
        streamReconnectInterval: TimeInterval = CodexQuotaMonitor.defaultStreamReconnectInterval,
        immediateRefreshCooldown: TimeInterval = 10
    ) {
        self.fetcher = fetcher
        self.streamingClient = streamingClient
        refreshIntervalNanoseconds = UInt64(max(5, refreshInterval) * 1_000_000_000)
        retryIntervalNanoseconds = UInt64(max(10, retryInterval) * 1_000_000_000)
        streamReconnectIntervalNanoseconds = UInt64(max(30, streamReconnectInterval) * 1_000_000_000)
        self.immediateRefreshCooldown = max(5, immediateRefreshCooldown)
    }

    nonisolated private static var defaultFetcher: CodexQuotaFetching {
        CodexAppServerQuotaClient()
    }

    nonisolated private static var defaultRefreshInterval: TimeInterval {
        60
    }

    nonisolated private static var defaultStreamReconnectInterval: TimeInterval {
#if DIRECT_DISTRIBUTION
        600
#else
        60
#endif
    }

    deinit {
        refreshTask?.cancel()
        streamTask?.cancel()
        immediateRefreshTask?.cancel()
    }

    func setEnabled(_ isEnabled: Bool) {
        if isEnabled {
            start()
        } else {
            stop()
        }
    }

    func requestImmediateRefresh() {
        guard refreshTask != nil, immediateRefreshTask == nil, !isRefreshing else { return }

        let now = Date()
        if let lastRefreshAttemptAt,
           now.timeIntervalSince(lastRefreshAttemptAt) < immediateRefreshCooldown {
            return
        }

        immediateRefreshTask = Task { @MainActor [weak self] in
            guard let self else { return }
            _ = await refreshOnce()
            immediateRefreshTask = nil
        }
    }

    private func start() {
        guard refreshTask == nil else { return }

        menuBarGauges = CodexQuotaGaugeState.placeholders
        toolTipText = CodexQuotaGaugeState.placeholderToolTipText
        startStream()
        refreshTask = Task { [weak self] in
            await self?.runRefreshLoop()
        }
    }

    private func stop() {
        refreshTask?.cancel()
        refreshTask = nil
        streamTask?.cancel()
        streamTask = nil
        immediateRefreshTask?.cancel()
        immediateRefreshTask = nil
        isRefreshing = false
        lastRefreshAttemptAt = nil
        lastSuccessfulSnapshot = nil
        menuBarText = ""
        menuBarGauges = CodexQuotaGaugeState.placeholders
        toolTipText = ""
    }

    private func runRefreshLoop() async {
        while !Task.isCancelled {
            let didRefresh = await refreshOnce()

            do {
                try await Task.sleep(nanoseconds: didRefresh ? refreshIntervalNanoseconds : retryIntervalNanoseconds)
            } catch {
                break
            }
        }
    }

    private func startStream() {
        guard streamTask == nil, let streamingClient else { return }

        streamTask = Task { [weak self] in
            await self?.runStreamLoop(streamingClient: streamingClient)
        }
    }

    private func runStreamLoop(streamingClient: CodexQuotaStreaming) async {
        while !Task.isCancelled {
            do {
                for try await snapshot in streamingClient.snapshotStream() {
                    applySnapshot(snapshot)
                }
            } catch is CancellationError {
                break
            } catch {
                AppLogger.codex.debug("Codex quota stream unavailable: \(error.localizedDescription, privacy: .public)")
            }

            guard !Task.isCancelled else { break }

            do {
                try await Task.sleep(nanoseconds: streamReconnectIntervalNanoseconds)
            } catch {
                break
            }
        }
    }

    private func refreshOnce() async -> Bool {
        guard !isRefreshing else { return true }

        isRefreshing = true
        lastRefreshAttemptAt = Date()
        defer {
            isRefreshing = false
        }

        do {
            let snapshot = try await fetcher.fetchSnapshot()
            guard !Task.isCancelled else { return false }
            applySnapshot(snapshot)
            return true
        } catch {
            guard !Task.isCancelled else { return false }
            AppLogger.codex.debug("Codex quota unavailable: \(error.localizedDescription, privacy: .public)")

            if let lastSuccessfulSnapshot {
                menuBarText = lastSuccessfulSnapshot.menuBarText
                menuBarGauges = lastSuccessfulSnapshot.menuBarGauges
                toolTipText = "\(lastSuccessfulSnapshot.toolTipText)\n同步暂不可用，保留上次数据"
            } else {
                menuBarText = ""
                menuBarGauges = CodexQuotaGaugeState.placeholders
                toolTipText = CodexQuotaGaugeState.placeholderToolTipText
            }

            return false
        }
    }

    func applySnapshot(_ snapshot: CodexQuotaSnapshot) {
        guard lastSuccessfulSnapshot.map({ snapshot.updatedAt >= $0.updatedAt }) ?? true else { return }
        lastSuccessfulSnapshot = snapshot
        menuBarText = snapshot.menuBarText
        menuBarGauges = snapshot.menuBarGauges
        toolTipText = snapshot.toolTipText
    }
}

nonisolated struct CodexAppServerQuotaClient: CodexQuotaFetching, CodexQuotaStreaming {
    var executableURL: URL?
    var timeout: TimeInterval = 12

    nonisolated init(executableURL: URL? = nil, timeout: TimeInterval = 12) {
        self.executableURL = executableURL
        self.timeout = timeout
    }

    nonisolated func fetchSnapshot() async throws -> CodexQuotaSnapshot {
        let resolvedExecutableURL = executableURL ?? Self.defaultExecutableURL()

        guard let resolvedExecutableURL, Self.isUsableExecutable(resolvedExecutableURL) else {
            throw CodexQuotaError.codexExecutableNotFound
        }

        let cancellation = CodexRequestCancellation()
        return try await withTaskCancellationHandler {
            let response = try await Task.detached(priority: .utility) {
                try Self.fetchRateLimits(executableURL: resolvedExecutableURL, timeout: timeout, cancellation: cancellation)
            }.value
            try Task.checkCancellation()
            return CodexQuotaSnapshot(response: response)
        } onCancel: {
            cancellation.cancel()
        }
    }

    nonisolated func snapshotStream() -> AsyncThrowingStream<CodexQuotaSnapshot, Error> {
        AsyncThrowingStream { continuation in
            let resolvedExecutableURL = executableURL ?? Self.defaultExecutableURL()

            guard let resolvedExecutableURL, Self.isUsableExecutable(resolvedExecutableURL) else {
                continuation.finish(throwing: CodexQuotaError.codexExecutableNotFound)
                return
            }

            let session = CodexAppServerStreamingSession(
                executableURL: resolvedExecutableURL,
                continuation: continuation
            )

            do {
                try session.start()
            } catch {
                session.stop()
                continuation.finish(throwing: error)
            }

            continuation.onTermination = { _ in
                session.stop()
            }
        }
    }

    nonisolated static func executableCandidates(applicationDirectories: [URL]) -> [URL] {
        // Prefer the vendor's launcher: it follows the package's current binary layout.
        let entrypoints = [
            "Contents/Resources/codex-cli/bin/codex",
            "Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
            "Contents/Resources/codex"
        ]
        return applicationDirectories.flatMap { directory in
            ["ChatGPT.app", "Codex.app"].flatMap { app in
                entrypoints.map { directory.appendingPathComponent(app).appendingPathComponent($0) }
            }
        } + ["/opt/homebrew/bin/codex", "/usr/local/bin/codex"].map { URL(fileURLWithPath: $0) }
    }

    nonisolated static func defaultExecutableURL() -> URL? {
        executableCandidates(applicationDirectories: [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        ]).first(where: isUsableExecutable)
    }

    nonisolated static func isUsableExecutable(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && !isDirectory.boolValue && FileManager.default.isExecutableFile(atPath: url.path)
    }

    private nonisolated static func fetchRateLimits(
        executableURL: URL,
        timeout: TimeInterval,
        cancellation: CodexRequestCancellation
    ) throws -> CodexRateLimitsResponse {
        let process = Process()
        let standardInput = Pipe()
        let standardOutput = Pipe()
        let standardError = Pipe()
        let responseSemaphore = DispatchSemaphore(value: 0)
        let responseState = CodexAppServerResponseState(
            input: standardInput.fileHandleForWriting,
            semaphore: responseSemaphore
        )

        cancellation.install { responseState.resolve(error: CancellationError()) }
        defer { cancellation.clear() }
        try cancellation.check()

        process.executableURL = executableURL
        process.arguments = ["app-server"]
        process.standardInput = standardInput
        process.standardOutput = standardOutput
        process.standardError = standardError

        standardOutput.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                responseState.resolve(error: CodexQuotaError.emptyResponse)
                return
            }
            responseState.appendOutput(data)
        }

        standardError.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            }
        }

        defer {
            standardOutput.fileHandleForReading.readabilityHandler = nil
            standardError.fileHandleForReading.readabilityHandler = nil
            try? standardInput.fileHandleForWriting.close()
            CodexProcessCleanup.stop(process)
        }

        do {
            try process.run()
            let startupMessages = try startupRequestData()
            try standardInput.fileHandleForWriting.write(contentsOf: startupMessages)
        } catch {
            standardOutput.fileHandleForReading.readabilityHandler = nil
            standardError.fileHandleForReading.readabilityHandler = nil
            throw error
        }

        let waitResult = responseSemaphore.wait(timeout: .now() + timeout)

        standardOutput.fileHandleForReading.readabilityHandler = nil
        standardError.fileHandleForReading.readabilityHandler = nil

        if waitResult == .timedOut {
            throw CodexQuotaError.timeout
        }

        let (resolvedResponse, resolvedError) = responseState.resolvedValues()

        if let resolvedError {
            throw resolvedError
        }

        guard let resolvedResponse else {
            throw CodexQuotaError.emptyResponse
        }

        return resolvedResponse
    }

    private nonisolated static func startupRequestData() throws -> Data {
        let message: [String: Any] = [
            "method": "initialize",
            "id": 1,
            "params": [
                "clientInfo": [
                    "name": "vitals",
                    "title": "Vitals",
                    "version": "0.11.1"
                ]
            ]
        ]

        var data = try JSONSerialization.data(withJSONObject: message)
        data.append(10)
        return data
    }
}

private nonisolated final class CodexAppServerStreamingSession: @unchecked Sendable {
    private let executableURL: URL
    private let continuation: AsyncThrowingStream<CodexQuotaSnapshot, Error>.Continuation
    private let lock = NSLock()
    private var process: Process?
    private var standardInput: Pipe?
    private var standardOutput: Pipe?
    private var standardError: Pipe?
    private var state: CodexAppServerStreamingState?
    private var didStop = false

    init(
        executableURL: URL,
        continuation: AsyncThrowingStream<CodexQuotaSnapshot, Error>.Continuation
    ) {
        self.executableURL = executableURL
        self.continuation = continuation
    }

    func start() throws {
        let process = Process()
        let standardInput = Pipe()
        let standardOutput = Pipe()
        let standardError = Pipe()
        let state = CodexAppServerStreamingState(
            input: standardInput.fileHandleForWriting,
            continuation: continuation
        )

        process.executableURL = executableURL
        process.arguments = ["app-server"]
        process.standardInput = standardInput
        process.standardOutput = standardOutput
        process.standardError = standardError

        standardOutput.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                self?.finishIfNeeded(CodexQuotaError.emptyResponse)
                return
            }
            state.appendOutput(data)
        }

        standardError.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            }
        }
        process.terminationHandler = { [weak self] process in
            self?.finishIfNeeded(CodexQuotaError.processExited(process.terminationStatus))
        }

        lock.lock()
        self.process = process
        self.standardInput = standardInput
        self.standardOutput = standardOutput
        self.standardError = standardError
        self.state = state
        lock.unlock()

        do {
            try process.run()
            try state.sendStartupMessages()
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        lock.lock()
        guard !didStop else {
            lock.unlock()
            return
        }

        didStop = true
        let process = process
        let standardInput = standardInput
        let standardOutput = standardOutput
        let standardError = standardError
        let state = state

        self.process = nil
        self.standardInput = nil
        self.standardOutput = nil
        self.standardError = nil
        self.state = nil
        lock.unlock()

        standardOutput?.fileHandleForReading.readabilityHandler = nil
        standardError?.fileHandleForReading.readabilityHandler = nil
        state?.finish(nil)

        try? standardInput?.fileHandleForWriting.close()

        if let process { CodexProcessCleanup.stop(process) }
    }

    private func finishIfNeeded(_ error: Error) {
        lock.lock()
        guard !didStop else {
            lock.unlock()
            return
        }

        didStop = true
        let process = process
        let standardInput = standardInput
        let standardOutput = standardOutput
        let standardError = standardError
        let state = state

        self.process = nil
        self.standardInput = nil
        self.standardOutput = nil
        self.standardError = nil
        self.state = nil
        lock.unlock()

        standardOutput?.fileHandleForReading.readabilityHandler = nil
        standardError?.fileHandleForReading.readabilityHandler = nil
        state?.finish(error)

        try? standardInput?.fileHandleForWriting.close()

        if let process { CodexProcessCleanup.stop(process) }
    }
}

private nonisolated final class CodexAppServerStreamingState: @unchecked Sendable {
    private let input: FileHandle
    private let continuation: AsyncThrowingStream<CodexQuotaSnapshot, Error>.Continuation
    private let lock = NSLock()
    private var outputBuffer = Data()
    private var pendingRateLimitRequestID: Int?
    private var shouldRefreshAfterPendingResponse = false
    private var nextRequestID = 2
    private var didInitialize = false
    private var didFinish = false

    init(
        input: FileHandle,
        continuation: AsyncThrowingStream<CodexQuotaSnapshot, Error>.Continuation
    ) {
        self.input = input
        self.continuation = continuation
    }

    func sendStartupMessages() throws {
        let messages: [[String: Any]] = [
            [
                "method": "initialize",
                "id": 1,
                "params": [
                    "clientInfo": [
                        "name": "vitals",
                        "title": "Vitals",
                        "version": "0.11.1"
                    ]
                ]
            ]
        ]

        try input.write(contentsOf: Self.requestData(messages))
    }

    func appendOutput(_ data: Data) {
        let messages = extractMessages(from: data)
        messages.forEach(handleMessage)
    }

    func finish(_ error: Error?) {
        lock.lock()
        guard !didFinish else {
            lock.unlock()
            return
        }

        didFinish = true
        lock.unlock()

        if let error {
            continuation.finish(throwing: error)
        } else {
            continuation.finish()
        }
    }

    private func extractMessages(from data: Data) -> [Data] {
        lock.lock()
        defer { lock.unlock() }

        guard !didFinish else { return [] }

        outputBuffer.append(data)

        var messages: [Data] = []
        while let newlineIndex = outputBuffer.firstIndex(of: 10) {
            let lineData = outputBuffer[..<newlineIndex]
            outputBuffer.removeSubrange(...newlineIndex)

            guard !lineData.isEmpty else { continue }
            messages.append(Data(lineData))
        }

        return messages
    }

    private func handleMessage(_ data: Data) {
        guard let envelope = try? JSONDecoder().decode(CodexJSONRPCEnvelope.self, from: data) else {
            return
        }

        if envelope.method == "account/rateLimits/updated" {
            requestRateLimitsRead()
            return
        }

        if envelope.id == 1 {
            if let response = try? JSONDecoder().decode(CodexJSONRPCResponse<CodexRateLimitsResponse>.self, from: data),
               let error = response.error {
                finish(CodexQuotaError.rpc(error.message))
            } else {
                completeInitialization()
            }
            return
        }

        guard let id = envelope.id, isPendingRateLimitRequest(id) else {
            return
        }

        do {
            let response = try JSONDecoder().decode(
                CodexJSONRPCResponse<CodexRateLimitsResponse>.self,
                from: data
            )

            if let result = response.result {
                handleRateLimitsResponse(id: id, response: result)
            } else if let error = response.error {
                finish(CodexQuotaError.rpc(error.message))
            }
        } catch {
            finish(error)
        }
    }

    private func completeInitialization() {
        lock.lock()
        guard !didFinish, !didInitialize else {
            lock.unlock()
            return
        }
        didInitialize = true
        lock.unlock()

        do {
            try input.write(contentsOf: Self.requestData([
                [
                    "method": "initialized",
                    "params": [:]
                ]
            ]))
            requestRateLimitsRead()
        } catch {
            finish(error)
        }
    }

    private func isPendingRateLimitRequest(_ id: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        return pendingRateLimitRequestID == id
    }

    private func handleRateLimitsResponse(
        id: Int,
        response: CodexRateLimitsResponse
    ) {
        lock.lock()
        pendingRateLimitRequestID = pendingRateLimitRequestID == id ? nil : pendingRateLimitRequestID
        let shouldRefresh = shouldRefreshAfterPendingResponse
        shouldRefreshAfterPendingResponse = false
        lock.unlock()

        continuation.yield(CodexQuotaSnapshot(response: response))

        if shouldRefresh {
            requestRateLimitsRead()
        }
    }

    private func requestRateLimitsRead() {
        let id: Int
        let requestData: Data

        lock.lock()
        guard !didFinish else {
            lock.unlock()
            return
        }

        if pendingRateLimitRequestID != nil {
            shouldRefreshAfterPendingResponse = true
            lock.unlock()
            return
        }

        id = nextRequestID
        nextRequestID += 1
        pendingRateLimitRequestID = id

        do {
            requestData = try Self.requestData([
                [
                    "method": "account/rateLimits/read",
                    "id": id
                ]
            ])
        } catch {
            pendingRateLimitRequestID = nil
            lock.unlock()
            finish(error)
            return
        }

        lock.unlock()

        do {
            try input.write(contentsOf: requestData)
        } catch {
            lock.lock()
            if pendingRateLimitRequestID == id {
                pendingRateLimitRequestID = nil
            }
            lock.unlock()
            finish(error)
        }
    }

    private static func requestData(_ messages: [[String: Any]]) throws -> Data {
        try messages.reduce(into: Data()) { data, message in
            data.append(try JSONSerialization.data(withJSONObject: message))
            data.append(10)
        }
    }
}

private nonisolated final class CodexAppServerResponseState: @unchecked Sendable {
    private let input: FileHandle
    private let lock = NSLock()
    private let semaphore: DispatchSemaphore
    private var outputBuffer = Data()
    private var resolvedResponse: CodexRateLimitsResponse?
    private var resolvedError: Error?
    private var didResolve = false
    private var didInitialize = false

    init(input: FileHandle, semaphore: DispatchSemaphore) {
        self.input = input
        self.semaphore = semaphore
    }

    func appendOutput(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }

        outputBuffer.append(data)

        while let newlineIndex = outputBuffer.firstIndex(of: 10) {
            let lineData = outputBuffer[..<newlineIndex]
            outputBuffer.removeSubrange(...newlineIndex)

            guard !lineData.isEmpty else { continue }

            if let envelope = try? JSONDecoder().decode(CodexJSONRPCEnvelope.self, from: Data(lineData)),
               envelope.id == 1 {
                if let response = try? JSONDecoder().decode(CodexJSONRPCResponse<CodexRateLimitsResponse>.self, from: Data(lineData)),
                   let error = response.error {
                    resolveLocked(error: CodexQuotaError.rpc(error.message))
                } else {
                    completeInitializationLocked()
                }
                continue
            }

            do {
                let response = try JSONDecoder().decode(
                    CodexJSONRPCResponse<CodexRateLimitsResponse>.self,
                    from: Data(lineData)
                )

                guard response.id == 2 else { continue }

                if let result = response.result {
                    resolveLocked(response: result)
                } else if let error = response.error {
                    resolveLocked(error: CodexQuotaError.rpc(error.message))
                }
            } catch {
                continue
            }
        }
    }

    private func completeInitializationLocked() {
        guard !didResolve, !didInitialize else { return }
        didInitialize = true

        do {
            let messages: [[String: Any]] = [
                [
                    "method": "initialized",
                    "params": [:]
                ],
                [
                    "method": "account/rateLimits/read",
                    "id": 2
                ]
            ]
            let data = try messages.reduce(into: Data()) { data, message in
                data.append(try JSONSerialization.data(withJSONObject: message))
                data.append(10)
            }
            try input.write(contentsOf: data)
        } catch {
            resolveLocked(error: error)
        }
    }

    func resolvedValues() -> (CodexRateLimitsResponse?, Error?) {
        lock.lock()
        defer { lock.unlock() }
        return (resolvedResponse, resolvedError)
    }

    func resolve(error: Error) {
        lock.lock()
        defer { lock.unlock() }
        resolveLocked(error: error)
    }

    private func resolveLocked(
        response: CodexRateLimitsResponse? = nil,
        error: Error? = nil
    ) {
        guard !didResolve else { return }

        didResolve = true
        resolvedResponse = response
        resolvedError = error
        semaphore.signal()
    }
}

private nonisolated struct CodexJSONRPCResponse<Result: Decodable & Sendable>: Decodable, Sendable {
    let id: Int?
    let result: Result?
    let error: CodexJSONRPCError?
}

private nonisolated struct CodexJSONRPCEnvelope: Decodable, Sendable {
    let id: Int?
    let method: String?
}

private nonisolated struct CodexJSONRPCError: Decodable, Sendable {
    let message: String
}

nonisolated enum CodexQuotaError: LocalizedError, Sendable {
    case codexExecutableNotFound
    case timeout
    case emptyResponse
    case processExited(Int32)
    case rpc(String)

    var errorDescription: String? {
        switch self {
        case .codexExecutableNotFound:
            return "Codex executable was not found."
        case .timeout:
            return "Codex quota request timed out."
        case .emptyResponse:
            return "Codex quota response was empty."
        case .processExited(let status):
            return "Codex app-server exited with status \(status)."
        case .rpc(let message):
            return message
        }
    }
}

// A misbehaving helper must not turn a request timeout or app quit into an
// unbounded wait. The polling client invokes cleanup on its utility worker.
private nonisolated enum CodexProcessCleanup {
    static func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        for _ in 0..<50 {
            guard process.isRunning else { return }
            usleep(10_000)
        }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }
}

// Cancellation wakes the utility worker; process cleanup never blocks the main actor.
private nonisolated final class CodexRequestCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var handler: (@Sendable () -> Void)?
    func install(_ handler: @escaping @Sendable () -> Void) {
        lock.lock()
        self.handler = handler
        let shouldCancel = cancelled
        lock.unlock()
        if shouldCancel { handler() }
    }
    func check() throws {
        lock.lock()
        let value = cancelled
        lock.unlock()
        if value { throw CancellationError() }
    }
    func clear() {
        lock.lock()
        handler = nil
        lock.unlock()
    }
    func cancel() {
        lock.lock()
        cancelled = true
        let callback = handler
        lock.unlock()
        callback?()
    }
}
