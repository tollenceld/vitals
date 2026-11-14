import Combine
import Darwin
import Foundation

nonisolated protocol PublicIPFetching: Sendable {
    func fetchAddress() async throws -> String
}

nonisolated enum PublicIPError: Error, Equatable {
    case invalidResponse
    case httpStatus(Int)
    case responseTooLarge
    case invalidAddress

    var message: String {
        switch self {
        case .invalidResponse, .invalidAddress: "检测服务返回了无效结果，请稍后重试。"
        case .httpStatus: "检测服务暂时不可用，请稍后重试。"
        case .responseTooLarge: "检测服务的响应超出预期，已停止读取。"
        }
    }
}

nonisolated struct PublicIPClient: PublicIPFetching {
    static let endpoint = URL(string: "https://api64.ipify.org?format=json")!
    static let maximumResponseBytes = 4_096

    func fetchAddress() async throws -> String {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 10
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration, delegate: IPRedirectBlocker(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: Self.endpoint)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse else { throw PublicIPError.invalidResponse }
        guard response.statusCode == 200 else { throw PublicIPError.httpStatus(response.statusCode) }
        var data = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < Self.maximumResponseBytes else { throw PublicIPError.responseTooLarge }
            data.append(byte)
        }
        return try Self.decodeAddress(data)
    }

    static func decodeAddress(_ data: Data) throws -> String {
        guard data.count <= maximumResponseBytes else { throw PublicIPError.responseTooLarge }
        struct Payload: Decodable { let ip: String }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else {
            throw PublicIPError.invalidResponse
        }
        let value = payload.ip
        // Numeric-only validation: no DNS lookup, URLs, HTML or hostnames are accepted.
        var ipv4 = in_addr()
        var ipv6 = in6_addr()
        guard !value.isEmpty, !value.utf8.contains(0), value == value.trimmingCharacters(in: .whitespacesAndNewlines),
              value.withCString({ inet_pton(AF_INET, $0, &ipv4) }) == 1
                || value.withCString({ inet_pton(AF_INET6, $0, &ipv6) }) == 1 else {
            throw PublicIPError.invalidAddress
        }
        return value
    }
}

nonisolated private final class IPRedirectBlocker: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
final class PublicIPDetector: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case detected(address: String, checkedAt: Date)
        case failed(message: String)
    }

    @Published private(set) var state: State = .idle
    private let client: any PublicIPFetching
    private var request: Task<Void, Never>?

    init(client: any PublicIPFetching = PublicIPClient()) { self.client = client }

    deinit { request?.cancel() }

    func detect() {
        guard request == nil else { return }
        state = .checking
        let client = client
        request = Task { [weak self] in
            do {
                let address = try await client.fetchAddress()
                guard !Task.isCancelled else { return }
                self?.state = .detected(address: address, checkedAt: Date())
            } catch {
                guard !Task.isCancelled else { return }
                let message = (error as? PublicIPError)?.message
                    ?? ((error as? URLError)?.code == .timedOut
                        ? "检测超时，请检查网络或代理后重试。" : "无法连接检测服务，请检查网络或代理后重试。")
                self?.state = .failed(message: message)
            }
            self?.request = nil
        }
    }

    func cancel() {
        request?.cancel()
        request = nil
        if state == .checking { state = .idle }
    }
}
