import AppKit
import Foundation
import Testing
@testable import Vitals

// The four window cases and server-remaining/reset-period fixtures are adapted from
// CodexBar CodexCLIWindowNormalizationTests / OpenRouterUsageStatsTests (MIT),
// d8e55d39a83756e862b0db13a6b87bb8a898199e, Copyright (c) 2026 Peter Steinberger.
// Changes: Vitals models/Swift transport; missing reset usage now stays unknown.
@MainActor
struct QuotaTests {
    let now = Date(timeIntervalSince1970: 1_787_079_600)
    private func budget(_ json: String) throws -> QuotaSnapshot {
        try JSONDecoder().decode(OpenRouterKeyData.self, from: Data(json.utf8)).snapshot(now: now)
    }
    private func window(_ minutes: Int, _ used: Double = 31) -> QuotaWindow {
        QuotaWindow(id: String(minutes), title: "window", usedPercent: used, resetsAt: nil, windowMinutes: minutes)
    }

    @Test func codexDiscoveryPrefersVendorLauncherAndRetainsLegacyLayouts() {
        let root = URL(fileURLWithPath: "/test/Applications")
        let paths = CodexAppServerQuotaClient.executableCandidates(applicationDirectories: [root]).map(\.path)
        #expect(paths.first == "/test/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex")
        #expect(paths.contains("/test/Applications/Codex.app/Contents/Resources/codex-cli/bin/codex"))
        #expect(paths.contains("/test/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"))
        #expect(paths.contains("/test/Applications/Codex.app/Contents/Resources/codex"))
        #expect(paths.suffix(2) == ["/opt/homebrew/bin/codex", "/usr/local/bin/codex"])
    }

    @Test func codexDiscoveryRejectsDirectoriesAndRemovedExplicitCLI() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("quota-discovery-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(!CodexAppServerQuotaClient.isUsableExecutable(root))
        let removed = root.appendingPathComponent("removed-codex")
        do {
            _ = try await CodexAppServerQuotaClient(executableURL: removed).fetchSnapshot()
            Issue.record("Removed CLI must report missing executable")
        } catch CodexQuotaError.codexExecutableNotFound {}
        let fake = root.appendingPathComponent("codex")
        try "fixture".write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fake.path)
        #expect(!CodexAppServerQuotaClient.isUsableExecutable(fake))
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fake.path)
        #expect(CodexAppServerQuotaClient.isUsableExecutable(fake))
    }

    @Test func upstreamWindowNormalization() {
        let weekly = window(10080, 5), session = window(300), unknown = window(540, 17)
        let loneWeekly = CodexRateWindowNormalizer.normalize(primary: weekly, secondary: nil)
        #expect(loneWeekly.primary == nil && loneWeekly.secondary == weekly)
        let loneSession = CodexRateWindowNormalizer.normalize(primary: session, secondary: nil)
        #expect(loneSession.primary == session && loneSession.secondary == nil)
        let ordered = CodexRateWindowNormalizer.normalize(primary: session, secondary: weekly)
        #expect(ordered.primary == session && ordered.secondary == weekly)
        let reversed = CodexRateWindowNormalizer.normalize(primary: weekly, secondary: unknown)
        #expect(reversed.primary == unknown && reversed.secondary == weekly)
    }
    @Test func serverRemainingWinsAndCapsStayIndependent() throws {
        let snapshot = try budget(#"{"limit":500,"limit_remaining":454.542594979,"limit_reset":"monthly","usage":800,"usage_monthly":45.457405021}"#)
        #expect(snapshot.remainingAmount == 454.542594979)
        #expect(snapshot.menuWindow?.remainingPercent == 91)
        #expect(try budget(#"{"limit":30,"limit_remaining":-5,"usage_monthly":2}"#).menuWindow?.remainingPercent == 0)
        #expect(try budget(#"{"limit":30,"limit_remaining":90}"#).menuWindow?.remainingPercent == 100)
    }
    @Test func onlyMatchingResetUsageIsUsed() throws {
        for (period, remaining) in [("daily", 80), ("weekly", 60), ("monthly", 40)] {
            let snapshot = try budget("{\"limit\":30,\"limit_reset\":\"\(period)\",\"usage\":900,\"usage_daily\":6,\"usage_weekly\":12,\"usage_monthly\":18}")
            #expect(snapshot.menuWindow?.remainingPercent == remaining)
            let missing = try budget("{\"limit\":30,\"limit_reset\":\"\(period)\",\"usage\":900}")
            #expect(missing.menuWindow?.remainingPercent == nil)
            #expect(missing.usedAmount == nil)
        }
        #expect(try budget(#"{"limit":30,"usage":6}"#).menuWindow?.remainingPercent == 80)
    }
    @Test func unlimitedZeroAndInvalidBudgetsNeverInventRatios() throws {
        for json in [#"{"usage":2}"#, #"{"limit":null,"usage":2}"#, #"{"limit":0,"usage":2}"#, #"{"limit":-1,"usage":2}"#, #"{"limit":10,"usage":-2}"#] {
            #expect(try budget(json).menuWindow?.remainingPercent == nil)
        }
        #expect(try budget(#"{"usage":2}"#).usedAmount == 2)
        #expect(window(300, .nan).remainingPercent == nil)
        #expect(window(300, .infinity).remainingPercent == nil)
    }
    @Test func byokRequiresCorrespondingPeriod() throws {
        #expect(try budget(#"{"limit":30,"limit_reset":"daily","usage_daily":6,"include_byok_in_limit":true}"#).menuWindow?.remainingPercent == nil)
        #expect(try budget(#"{"limit":30,"limit_reset":"daily","usage_daily":6,"include_byok_in_limit":true,"byok_usage_daily":6}"#).menuWindow?.remainingPercent == 60)
    }
    @Test func resetExpiryFailureAndAgeInvalidateRingWithoutChangingSnapshot() throws {
        let snapshot = try budget(#"{"limit":30,"limit_remaining":15,"limit_reset":"daily"}"#)
        let state = QuotaProviderState(snapshot: snapshot)
        #expect(state.ring(.openRouter, now: now).remainingPercent == 50)
        #expect(state.ring(.openRouter, now: now.addingTimeInterval(661)).remainingPercent == nil)
        #expect(state.ring(.openRouter, now: snapshot.menuWindow!.resetsAt!).remainingPercent == nil)
        let failed = QuotaProviderState(snapshot: snapshot, failure: .offline)
        #expect(failed.ring(.openRouter, now: now).remainingPercent == nil)
        #expect(failed.snapshot?.updatedAt == now)
    }
    @Test func codexFiveHourWindowUsesItsOwnResetAndKeepsTheLongTermReading() {
        var short = window(300, 100)
        short.resetsAt = now.addingTimeInterval(10)
        let weekly = window(10080, 33)
        let snapshot = QuotaSnapshot(provider: .codex, scope: "test", windows: [weekly, short], updatedAt: now)
        let state = QuotaProviderState(snapshot: snapshot)
        let live = state.ring(.codex, now: now)
        #expect(live.fiveHour?.remainingPercent == 0)
        #expect(live.remainingPercent == 67)
        let afterReset = state.ring(.codex, now: now.addingTimeInterval(10))
        #expect(afterReset.fiveHour != nil && afterReset.fiveHour?.remainingPercent == nil)
        #expect(afterReset.remainingPercent == 67)
        let stale = state.ring(.codex, now: now.addingTimeInterval(150))
        #expect(stale.fiveHour != nil && stale.fiveHour?.remainingPercent == nil)
        #expect(stale.remainingPercent == nil)
        let failed = QuotaProviderState(snapshot: snapshot, failure: .offline).ring(.codex, now: now)
        #expect(failed.fiveHour != nil && failed.fiveHour?.remainingPercent == nil)
        #expect(failed.remainingPercent == nil)
    }
    @Test func onlyACodexFiveHourWindowEnablesTheSplitRing() {
        let weekly = window(10080, 33)
        for windows in [[weekly], [window(60), weekly], [window(60)]] {
            let snapshot = QuotaSnapshot(provider: .codex, scope: "test", windows: windows, updatedAt: now)
            let ring = QuotaProviderState(snapshot: snapshot).ring(.codex, now: now)
            #expect(ring.fiveHour == nil)
            #expect(ring.remainingPercent == (windows.contains(weekly) ? 67 : nil))
        }
        let session = window(300, 12)
        let codex = QuotaSnapshot(provider: .codex, scope: "test", windows: [session], updatedAt: now)
        let codexRing = QuotaProviderState(snapshot: codex).ring(.codex, now: now)
        #expect(codexRing.fiveHour?.remainingPercent == 88 && codexRing.remainingPercent == nil)
        let openRouter = QuotaSnapshot(provider: .openRouter, scope: "test", windows: [session], updatedAt: now)
        let openRouterRing = QuotaProviderState(snapshot: openRouter).ring(.openRouter, now: now)
        #expect(openRouterRing.fiveHour == nil && openRouterRing.remainingPercent == 88)
    }
    @Test func httpFailuresAndRetryAfterAreTyped() async throws {
        for (code, expected) in [(401, QuotaFailure.authentication), (403, .authentication), (500, .unavailable), (429, .rateLimited(now.addingTimeInterval(123)))] {
            let provider = OpenRouterQuotaProvider(keyStore: TestKeyStore(), transport: FixtureTransport(status: code, retryAfter: "123"), now: { self.now })
            do { _ = try await provider.fetch(); Issue.record("Expected HTTP failure") }
            catch let failure as QuotaFailure { #expect(failure == expected) }
        }
        let provider = OpenRouterQuotaProvider(keyStore: TestKeyStore(), transport: FixtureTransport(status: 200), now: { self.now })
        #expect(try await provider.fetch().menuWindow?.remainingPercent == 100)
        #expect(OpenRouterQuotaProvider.retryDate("bad", now: now) == now.addingTimeInterval(300))
        #expect(OpenRouterQuotaProvider.retryDate("Wed, 21 Oct 2037 07:28:00 GMT", now: now) > now)
        for (code, expected) in [(URLError.timedOut, QuotaFailure.timeout), (.notConnectedToInternet, .offline)] {
            let p = OpenRouterQuotaProvider(keyStore: TestKeyStore(), transport: ErrorTransport(code: code))
            do { _ = try await p.fetch(); Issue.record("Expected transport failure") }
            catch let failure as QuotaFailure { #expect(failure == expected) }
        }
    }
    @Test func preferenceMigrationRetainsDefaultButAcceptsExplicitNone() {
        #expect(QuotaProviderID.migratedSelection(nil) == [.codex])
        #expect(QuotaProviderID.migratedSelection(["bogus", "claude"]) == [.codex])
        #expect(QuotaProviderID.migratedSelection([] as [String]).isEmpty)
        let name = "quota.tests.\(UUID())", defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(false, forKey: "settings.codex.showQuotaInMenuBar")
        let settings = MonitorSettings(defaults: defaults)
        #expect(settings.quotaProviderSelection == [.codex])
        settings.quotaProviderSelection = [.openRouter, .codex]
        #expect(MonitorSettings(defaults: defaults).quotaProviderSelection == [.codex, .openRouter])
        settings.quotaProviderSelection = []
        #expect(MonitorSettings(defaults: defaults).quotaProviderSelection.isEmpty)
    }
    @Test func ringRenderingKeepsWidthAndSystemOnlyState() {
        let metrics = MenuBarSystemMetrics(cpuUsagePercent: 0, gpuUsagePercent: 20, memoryUsagePercent: 30)
        for count in 0...2 {
            let rings = Array([QuotaRing(provider: .codex, remainingPercent: 0), QuotaRing(provider: .openRouter, remainingPercent: nil)].prefix(count))
            for dark in [true, false] {
                let image = MenuBarStatusItemIcon.image(darkMode: dark, systemMetrics: metrics, quotaRings: rings)
                #expect(image.size.width == (count == 0 ? 24 : 52))
                #expect(image.size.height == 22)
            }
        }
    }
    @Test func fiveHourArcChangesTheRenderedImageAtTheExistingWidth() throws {
        let metrics = MenuBarSystemMetrics(cpuUsagePercent: 0, gpuUsagePercent: 20, memoryUsagePercent: 30)
        let weekly = QuotaRing(provider: .codex, remainingPercent: 67)
        let empty = QuotaRing(provider: .codex, remainingPercent: 67, fiveHour: .init(remainingPercent: 0))
        let full = QuotaRing(provider: .codex, remainingPercent: 67, fiveHour: .init(remainingPercent: 100))
        let separatelyMetered = QuotaRing(provider: .openRouter, remainingPercent: 70)
        for otherRings in [[], [separatelyMetered]] {
            let images = [weekly, empty, full].map {
                MenuBarStatusItemIcon.image(darkMode: true, systemMetrics: metrics, quotaRings: [$0] + otherRings)
            }
            #expect(images.allSatisfy { $0.size == NSSize(width: 52, height: 22) })
            let weeklyData = try #require(images[0].tiffRepresentation)
            let emptyData = try #require(images[1].tiffRepresentation)
            let fullData = try #require(images[2].tiffRepresentation)
            #expect(weeklyData != emptyData)
            #expect(emptyData != fullData)
        }
    }
    @Test func disablingOrRemovingKeyCancelsPendingWorkAndDropsLateResults() async throws {
        let provider = WaitingProvider(id: .openRouter)
        let keys = TestKeyStore()
        let coordinator = QuotaCoordinator(providers: [provider], keyStore: keys)
        try coordinator.connectOpenRouter("fixture-key")
        coordinator.setSelection([.openRouter])
        for _ in 0..<50 { if await provider.started { break }; await Task.yield() }
        #expect(await provider.started)
        try coordinator.removeOpenRouterKey()
        #expect(coordinator.activeProviderIDs.isEmpty)
        #expect(coordinator.rings.first?.remainingPercent == nil)
        #expect(!coordinator.hasOpenRouterKey)
        coordinator.setSelection([])
        #expect(coordinator.rings.isEmpty)
        for _ in 0..<50 { await Task.yield() }
        #expect(await provider.cancelled)
        #expect(coordinator.states[.openRouter]?.snapshot == nil)
    }
    @Test func mockKeyConnectionReplacementRemovalAndRateLimitState() async throws {
        let keys = MemoryQuotaKeyStore()
        let transport = KeyFixtureTransport()
        let coordinator = QuotaCoordinator(providers: [OpenRouterQuotaProvider(keyStore: keys, transport: transport)], keyStore: keys)
        try coordinator.connectOpenRouter("first-fixture")
        for _ in 0..<100 {
            if coordinator.states[.openRouter]?.snapshot != nil { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(coordinator.states[.openRouter]?.snapshot?.menuWindow?.remainingPercent == 20)
        try coordinator.connectOpenRouter("second-fixture")
        #expect(coordinator.states[.openRouter]?.snapshot == nil)
        for _ in 0..<100 {
            if coordinator.states[.openRouter]?.snapshot != nil { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(coordinator.states[.openRouter]?.snapshot?.menuWindow?.remainingPercent == 80)
        #expect(await transport.keys == ["first-fixture", "second-fixture"])
        try coordinator.removeOpenRouterKey()
        #expect(try keys.read() == nil)
        #expect(coordinator.states[.openRouter]?.snapshot == nil)
        #expect(coordinator.activeProviderIDs.isEmpty)

        let clock = QuotaTestClock(now)
        let limited = RateLimitedProvider(retryAt: now.addingTimeInterval(1200))
        let rateCoordinator = QuotaCoordinator(providers: [limited], keyStore: keys, now: { clock.value })
        rateCoordinator.refresh(.openRouter)
        for _ in 0..<100 {
            if rateCoordinator.states[.openRouter]?.failure != nil { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        clock.value = now.addingTimeInterval(600)
        rateCoordinator.refresh(.openRouter)
        #expect(await limited.calls == 1)
        #expect(rateCoordinator.states[.openRouter]?.nextAttemptAt == now.addingTimeInterval(1200))
        clock.value = now.addingTimeInterval(1201)
        rateCoordinator.refresh(.openRouter)
        for _ in 0..<100 {
            if await limited.calls == 2 { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(await limited.calls == 2)
        rateCoordinator.stopAll()
    }
    @Test func codexCancellationStopsOwnedHelperPromptly() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("quota-cancel-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = directory.appendingPathComponent("codex")
        let pidFile = directory.appendingPathComponent("pid")
        try "#!/bin/zsh\nprint -r -- $$ > '\(pidFile.path)'\nwhile true; do read -t 1 line; done\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        let task = Task { try await CodexAppServerQuotaClient(executableURL: script, timeout: 10).fetchSnapshot() }
        for _ in 0..<100 {
            if FileManager.default.fileExists(atPath: pidFile.path) { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let pid = try #require(Int32(String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
        let start = ContinuousClock.now
        task.cancel()
        do { _ = try await task.value; Issue.record("Expected cancellation") }
        catch is CancellationError {}
        #expect(ContinuousClock.now - start < .seconds(2))
        #expect(kill(pid, 0) != 0)
    }
    @Test func manualCooldownAndOneRequestAtATime() async throws {
        let provider = CountingProvider(id: .codex, snapshot: QuotaSnapshot(provider: .codex, scope: "test", windows: [window(10080)], updatedAt: now))
        let coordinator = QuotaCoordinator(providers: [provider], keyStore: TestKeyStore())
        coordinator.refresh(.codex)
        coordinator.refresh(.codex)
        for _ in 0..<100 { await Task.yield() }
        coordinator.refresh(.codex)
        #expect(await provider.calls == 1)
        #expect(coordinator.states[.codex]?.isRefreshing == false)
        #expect(coordinator.states[.codex]?.snapshot != nil)
        coordinator.stopAll()
    }
}

private nonisolated struct TestKeyStore: QuotaKeyStore {
    func read() throws -> String? { "fixture-key" }
    func save(_ key: String) throws {}
    func remove() throws {}
}
private nonisolated struct FixtureTransport: OpenRouterTransport {
    let status: Int
    var retryAfter: String? = nil
    func response(key: String) async throws -> (Data, HTTPURLResponse) {
        #expect(key == "fixture-key")
        return (Data(#"{"data":{"limit":30,"limit_remaining":30,"limit_reset":"monthly","usage":0,"usage_monthly":0}}"#.utf8),
                HTTPURLResponse(url: URL(string: "https://openrouter.ai/api/v1/key")!, statusCode: status, httpVersion: nil,
                                headerFields: retryAfter.map { ["Retry-After": $0] })!)
    }
}
private nonisolated struct ErrorTransport: OpenRouterTransport {
    let code: URLError.Code
    func response(key: String) async throws -> (Data, HTTPURLResponse) { throw URLError(code) }
}
private actor WaitingProvider: QuotaProvider {
    nonisolated let id: QuotaProviderID
    var started = false
    var cancelled = false
    init(id: QuotaProviderID) { self.id = id }
    func fetch() async throws -> QuotaSnapshot {
        started = true
        do { try await Task.sleep(for: .seconds(60)) }
        catch { cancelled = true; throw error }
        throw QuotaFailure.unavailable
    }
}
private actor CountingProvider: QuotaProvider {
    nonisolated let id: QuotaProviderID
    let snapshot: QuotaSnapshot
    var calls = 0
    init(id: QuotaProviderID, snapshot: QuotaSnapshot) { self.id = id; self.snapshot = snapshot }
    func fetch() async throws -> QuotaSnapshot { calls += 1; return snapshot }
}

private nonisolated final class MemoryQuotaKeyStore: QuotaKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var key: String?
    func read() throws -> String? { lock.lock(); defer { lock.unlock() }; return key }
    func save(_ key: String) throws { lock.lock(); defer { lock.unlock() }; self.key = key }
    func remove() throws { lock.lock(); defer { lock.unlock() }; key = nil }
}
private actor KeyFixtureTransport: OpenRouterTransport {
    var keys: [String] = []
    func response(key: String) async throws -> (Data, HTTPURLResponse) {
        keys.append(key)
        let remaining = key == "first-fixture" ? 2 : 8
        return (Data("{\"data\":{\"limit\":10,\"limit_remaining\":\(remaining)}}".utf8),
                HTTPURLResponse(url: URL(string: "https://openrouter.ai/api/v1/key")!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
@MainActor private final class QuotaTestClock {
    var value: Date
    init(_ value: Date) { self.value = value }
}
private actor RateLimitedProvider: QuotaProvider {
    nonisolated let id = QuotaProviderID.openRouter
    let retryAt: Date
    var calls = 0
    init(retryAt: Date) { self.retryAt = retryAt }
    func fetch() async throws -> QuotaSnapshot { calls += 1; throw QuotaFailure.rateLimited(retryAt) }
}
