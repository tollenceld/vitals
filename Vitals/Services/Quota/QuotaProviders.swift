import Foundation
import Security
import LocalAuthentication

nonisolated struct CodexQuotaProvider: QuotaProvider {
    let id = QuotaProviderID.codex
    var executableURL: URL?
    func fetch() async throws -> QuotaSnapshot {
        do {
            let result = try await CodexAppServerQuotaClient(executableURL: executableURL).fetchSnapshot()
            try Task.checkCancellation()
            let windowLines = Set(result.menuBarGauges.filter { $0.remainingPercent != nil }.map(\.toolTipText))
            let notes = result.toolTipText.components(separatedBy: "\n").filter {
                !windowLines.contains($0) && !$0.hasPrefix("更新于 ")
            }
            return QuotaSnapshot(provider: .codex, scope: "订阅额度 · 官方本机 app-server",
                windows: result.windows.map {
                    QuotaWindow(id: String($0.windowDurationMins), title: $0.toolTipTitle,
                                usedPercent: Double($0.usedPercent), resetsAt: $0.resetsAt,
                                windowMinutes: $0.windowDurationMins)
                }, updatedAt: result.updatedAt, notes: notes)
        } catch CodexQuotaError.codexExecutableNotFound { throw QuotaFailure.missingCLI }
        catch CodexQuotaError.timeout { throw QuotaFailure.timeout }
        catch CodexQuotaError.rpc(let message) {
            let lower = message.lowercased()
            throw lower.contains("auth") || lower.contains("login") || lower.contains("logged in") || lower.contains("sign in") ? QuotaFailure.authentication : .unavailable
        }
    }
}

nonisolated protocol QuotaKeyStore: Sendable {
    func read() throws -> String?
    func save(_ key: String) throws
    func remove() throws
}

nonisolated struct OpenRouterKeyStore: QuotaKeyStore {
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.vitals.quota.openrouter",
         kSecAttrAccount as String: "api-key"]
    }
    func read() throws -> String? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        let context = LAContext()
        context.interactionNotAllowed = true
        request[kSecUseAuthenticationContext as String] = context
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data, let key = String(data: data, encoding: .utf8) else {
            throw QuotaFailure.authentication
        }
        return key
    }
    func save(_ key: String) throws {
        let data = Data(key.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw QuotaFailure.authentication }
        } else if status != errSecSuccess { throw QuotaFailure.authentication }
    }
    func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw QuotaFailure.authentication }
    }
}

nonisolated protocol OpenRouterTransport: Sendable {
    func response(key: String) async throws -> (Data, HTTPURLResponse)
}

nonisolated final class OpenRouterHTTPTransport: NSObject, OpenRouterTransport, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    func response(key: String) async throws -> (Data, HTTPURLResponse) {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 15
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/key")!)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse else { throw QuotaFailure.invalidResponse }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 131072 else { throw QuotaFailure.invalidResponse }
            data.append(byte)
        }
        return (data, response)
    }
}

nonisolated struct OpenRouterQuotaProvider: QuotaProvider {
    let id = QuotaProviderID.openRouter
    var keyStore: any QuotaKeyStore = OpenRouterKeyStore()
    var transport: any OpenRouterTransport = OpenRouterHTTPTransport()
    var now: @Sendable () -> Date = { Date() }

    func fetch() async throws -> QuotaSnapshot {
        guard let key = try keyStore.read(), !key.isEmpty else { throw QuotaFailure.missingKey }
        do {
            let (data, response) = try await transport.response(key: key)
            try Task.checkCancellation()
            switch response.statusCode {
            case 200: break
            case 401, 403: throw QuotaFailure.authentication
            case 429:
                throw QuotaFailure.rateLimited(Self.retryDate(response.value(forHTTPHeaderField: "Retry-After"), now: now()))
            default: throw QuotaFailure.unavailable
            }
            struct Envelope: Decodable { let data: OpenRouterKeyData }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .custom { decoder in
                let value = try decoder.singleValueContainer().decode(String.self)
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let date = formatter.date(from: value) { return date }
                formatter.formatOptions = [.withInternetDateTime]
                guard let date = formatter.date(from: value) else { throw QuotaFailure.invalidResponse }
                return date
            }
            do { return try decoder.decode(Envelope.self, from: data).data.snapshot(now: now()) }
            catch { throw QuotaFailure.invalidResponse }
        } catch let error as URLError {
            switch error.code {
            case .timedOut: throw QuotaFailure.timeout
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost: throw QuotaFailure.offline
            case .cancelled: throw CancellationError()
            default: throw QuotaFailure.unavailable
            }
        }
    }
    static func retryDate(_ header: String?, now: Date) -> Date {
        if let header, let seconds = Double(header), seconds.isFinite, seconds >= 0 {
            return now.addingTimeInterval(max(10, seconds))
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
        if let header, let date = formatter.date(from: header) { return max(now.addingTimeInterval(10), date) }
        return now.addingTimeInterval(300)
    }
}
