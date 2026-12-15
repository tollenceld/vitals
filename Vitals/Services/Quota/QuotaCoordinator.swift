import Combine
import Foundation

@MainActor
final class QuotaCoordinator: ObservableObject {
    static let shared = QuotaCoordinator()
    @Published private(set) var states: [QuotaProviderID: QuotaProviderState] = [:]
    @Published private(set) var rings: [QuotaRing] = []
    @Published private(set) var hasOpenRouterKey = false
    private var selected: [QuotaProviderID] = []
    private var providers: [QuotaProviderID: any QuotaProvider]
    private let keyStore: any QuotaKeyStore
    private var requests: [QuotaProviderID: Task<Void, Never>] = [:]
    private var loops: [QuotaProviderID: Task<Void, Never>] = [:]
    private var generations: [QuotaProviderID: UUID] = [:]
    private var lastAttempt: [QuotaProviderID: Date] = [:]
    private var failureCount: [QuotaProviderID: Int] = [:]
    private var subscriptions = Set<AnyCancellable>()
    private let now: () -> Date
    private var configured = false

    init(providers: [any QuotaProvider] = [CodexQuotaProvider(), OpenRouterQuotaProvider()],
         keyStore: any QuotaKeyStore = OpenRouterKeyStore(), now: @escaping () -> Date = Date.init) {
        self.providers = Dictionary(uniqueKeysWithValues: providers.map { ($0.id, $0) })
        self.keyStore = keyStore
        self.now = now
    }

    func configure(settings: MonitorSettings) {
        guard !configured else { return }
        configured = true
        hasOpenRouterKey = (try? keyStore.read()) != nil
        settings.$quotaProviderSelection.removeDuplicates().sink { [weak self] in self?.setSelection($0) }.store(in: &subscriptions)
        settings.$codexCLIPath.removeDuplicates().sink { [weak self] path in
            guard let self else { return }
            self.reset(.codex)
            self.providers[.codex] = CodexQuotaProvider(executableURL: path.isEmpty ? nil : URL(fileURLWithPath: path))
            if self.selected.contains(.codex) { self.startLoop(.codex) }
        }.store(in: &subscriptions)
    }

    func setSelection(_ ids: [QuotaProviderID]) {
        selected = QuotaProviderID.supported.filter { ids.contains($0) }
        for id in QuotaProviderID.supported {
            if selected.contains(id) { startLoop(id) } else { stop(id) }
        }
        updateRings()
    }
    func refreshSelected() { for id in selected { refresh(id) } }
    func refresh(_ id: QuotaProviderID, automatic: Bool = false) {
        let date = now()
        let mustWait: Bool
        if case .rateLimited = states[id]?.failure { mustWait = true } else { mustWait = automatic }
        guard providers[id] != nil, requests[id] == nil,
              date.timeIntervalSince(lastAttempt[id] ?? .distantPast) >= 10,
              !mustWait || date >= (states[id]?.nextAttemptAt ?? .distantPast) else { return }
        // Authentication is retried only on an explicit refresh, never by the polling loop.
        let generation = generations[id] ?? UUID()
        generations[id] = generation
        lastAttempt[id] = date
        states[id, default: QuotaProviderState()].isRefreshing = true
        let provider = providers[id]!
        requests[id] = Task { [weak self] in
            do {
                let snapshot = try await provider.fetch()
                guard let self, !Task.isCancelled, self.generations[id] == generation else { return }
                self.states[id] = QuotaProviderState(snapshot: snapshot)
                self.failureCount[id] = 0
            } catch {
                guard let self, !Task.isCancelled, self.generations[id] == generation else { return }
                let failure = (error as? QuotaFailure) ?? .unavailable
                self.failureCount[id, default: 0] += 1
                let backoff = min(3600, (id == .codex ? 60.0 : 300.0) * pow(2, Double(min(4, self.failureCount[id, default: 1] - 1))))
                var state = self.states[id] ?? QuotaProviderState()
                state.failure = failure
                state.isRefreshing = false
                state.nextAttemptAt = switch failure {
                case .rateLimited(let retry): max(retry, self.now().addingTimeInterval(backoff))
                default: self.now().addingTimeInterval(backoff)
                }
                self.states[id] = state
            }
            guard let self, self.generations[id] == generation else { return }
            self.requests[id] = nil
            self.updateRings()
        }
    }
    private func startLoop(_ id: QuotaProviderID) {
        guard loops[id] == nil else { return }
        if id == .openRouter && !hasOpenRouterKey {
            states[id] = QuotaProviderState(failure: .missingKey)
            return
        }
        loops[id] = Task { [weak self] in
            var nextRefresh = Date.distantPast
            while !Task.isCancelled {
                guard let self else { return }
                let state = self.states[id]
                if self.now() >= nextRefresh, state?.failure != .authentication, state?.failure != .missingKey {
                    self.refresh(id, automatic: true)
                    nextRefresh = self.now().addingTimeInterval(id == .codex ? 60 : 300)
                }
                self.updateRings()
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            }
        }
    }
    private func stop(_ id: QuotaProviderID) {
        loops.removeValue(forKey: id)?.cancel()
        requests.removeValue(forKey: id)?.cancel()
        generations[id] = UUID()
        states[id]?.isRefreshing = false
    }
    private func reset(_ id: QuotaProviderID) {
        stop(id)
        states[id] = QuotaProviderState()
        lastAttempt[id] = nil
        failureCount[id] = nil
        updateRings()
    }
    func connectOpenRouter(_ rawKey: String) throws {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.count <= 4096,
              key.unicodeScalars.allSatisfy({ $0.isASCII && $0.value > 32 && $0.value < 127 }) else {
            throw QuotaFailure.invalidResponse
        }
        try keyStore.save(key)
        reset(.openRouter)
        hasOpenRouterKey = true
        if selected.contains(.openRouter) { startLoop(.openRouter) }
        refresh(.openRouter)
    }
    func removeOpenRouterKey() throws {
        try keyStore.remove()
        reset(.openRouter)
        hasOpenRouterKey = false
        states[.openRouter] = QuotaProviderState(failure: .missingKey)
        updateRings()
    }
    func stopAll() {
        for id in QuotaProviderID.supported { stop(id) }
        selected = []
        updateRings()
    }
    var activeProviderIDs: Set<QuotaProviderID> { Set(loops.keys).union(requests.keys) }
    var toolTipText: String {
        let date = now()
        return rings.map { ring in
            let state = states[ring.provider]
            let heading = ring.fiveHour == nil ? ring.description : ring.provider.title
            let resetDate = ring.fiveHour == nil ? state?.snapshot?.menuWindow?.resetsAt : nil
            let reset = resetDate.map { " · 重置于 \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""
            let details: String
            if ring.provider == .codex, state?.failure == nil, let snapshot = state?.snapshot {
                let windows = snapshot.windows.map { window in
                    window.title + "：" + (state?.liveRemaining(for: window, now: date).map { "剩余 \($0)%" } ?? "暂无实时比例") +
                        (window.resetsAt.map { " · 重置于 \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "")
                }
                details = (windows + snapshot.notes).joined(separator: "\n")
            } else { details = "" }
            let updated = state?.snapshot.map { "\n更新时间：\($0.updatedAt.formatted(date: .abbreviated, time: .standard))" } ?? ""
            return heading + " · " + (state?.statusText ?? "尚未同步") + reset + updated + (details.isEmpty ? "" : "\n" + details)
        }.joined(separator: "\n")
    }
    private func updateRings() {
        rings = selected.map { (states[$0] ?? QuotaProviderState()).ring($0, now: now()) }
    }
}
