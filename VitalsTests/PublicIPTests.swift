import Foundation
import Testing
@testable import Vitals

struct PublicIPTests {
    @Test(arguments: ["203.0.113.42", "2001:db8::42", "::ffff:192.0.2.1"])
    func acceptsNumericIPv4AndIPv6(_ address: String) throws {
        let data = try JSONSerialization.data(withJSONObject: ["ip": address])
        #expect(try PublicIPClient.decodeAddress(data) == address)
    }

    @Test(arguments: ["", "example.com", "https://203.0.113.42", "999.1.1.1", " 203.0.113.42", "203.0.113.42\n", "203.0.113.42\u{0}hidden", "<script>"])
    func rejectsNonNumericAndMalformedAddresses(_ address: String) throws {
        let data = try JSONSerialization.data(withJSONObject: ["ip": address])
        #expect(throws: PublicIPError.invalidAddress) { try PublicIPClient.decodeAddress(data) }
    }

    @Test func rejectsMalformedOrOversizedResponses() {
        for value in ["not json", "{}", "{\"ip\":42}"] {
            #expect(throws: PublicIPError.invalidResponse) { try PublicIPClient.decodeAddress(Data(value.utf8)) }
        }
        #expect(throws: PublicIPError.responseTooLarge) {
            try PublicIPClient.decodeAddress(Data(repeating: 32, count: PublicIPClient.maximumResponseBytes + 1))
        }
    }

    @MainActor @Test func doesNotFetchUntilExplicitlyRequestedAndSupportsRefresh() async throws {
        let client = ImmediateIPClient()
        let detector = PublicIPDetector(client: client)
        #expect(detector.state == .idle)
        #expect(await client.calls == 0)
        detector.detect()
        try await waitUntil { detector.state != .checking }
        guard case .detected(let address, _) = detector.state else { Issue.record("Expected a detected address"); return }
        #expect(address == "203.0.113.42")
        #expect(await client.calls == 1)
        detector.detect()
        try await waitUntil { detector.state != .checking }
        #expect(await client.calls == 2)
    }

    @MainActor @Test func presentsRecoverableFailureWithoutLeakingTransportDetails() async throws {
        let detector = PublicIPDetector(client: FailingIPClient())
        detector.detect()
        try await waitUntil { detector.state != .checking }
        #expect(detector.state == .failed(message: "检测超时，请检查网络或代理后重试。"))
    }

    @MainActor @Test func deduplicatesRequestsAndIgnoresCancelledResults() async throws {
        let client = DeferredIPClient()
        let detector = PublicIPDetector(client: client)
        detector.detect()
        detector.detect()
        try await waitUntil { await client.calls == 1 }
        detector.cancel()
        #expect(detector.state == .idle)
        await client.complete()
        // A completion after cancellation must not overwrite the reset state.
        for _ in 0..<10 { await Task.yield() }
        #expect(detector.state == .idle)
        #expect(await client.calls == 1)
    }

    @MainActor private func waitUntil(_ predicate: () async -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !(await predicate()) {
            if ContinuousClock.now >= deadline { throw WaitError.timedOut }
            await Task.yield()
        }
    }
}

private enum WaitError: Error { case timedOut }
private actor ImmediateIPClient: PublicIPFetching {
    private(set) var calls = 0
    func fetchAddress() async throws -> String { calls += 1; return "203.0.113.42" }
}
private struct FailingIPClient: PublicIPFetching {
    func fetchAddress() async throws -> String { throw URLError(.timedOut) }
}
private actor DeferredIPClient: PublicIPFetching {
    private(set) var calls = 0
    private var continuation: CheckedContinuation<String, Never>?
    func fetchAddress() async throws -> String {
        calls += 1
        return await withCheckedContinuation { continuation = $0 }
    }
    func complete() { continuation?.resume(returning: "203.0.113.42"); continuation = nil }
}
