import Foundation

nonisolated struct CodexSessionQuotaClient: CodexQuotaFetching {
    private let sessionsURL: URL
    private let state: State

    nonisolated init(
        sessionsURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/sessions", isDirectory: true)
    ) {
        self.sessionsURL = sessionsURL
        state = State()
    }

    nonisolated func fetchSnapshot() async throws -> CodexQuotaSnapshot {
        try await Task.detached(priority: .utility) {
            try state.snapshot(in: sessionsURL)
        }.value
    }
}

private extension CodexSessionQuotaClient {
    nonisolated final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var currentFileURL: URL?
        private var currentFileSignature: FileSignature?
        private var lastDiscoveryDate = Date.distantPast
        private var cachedSnapshot: CodexQuotaSnapshot?

        func snapshot(in sessionsURL: URL) throws -> CodexQuotaSnapshot {
            lock.lock()
            defer { lock.unlock() }

            let now = Date()
            if currentFileURL == nil || now.timeIntervalSince(lastDiscoveryDate) >= 30 {
                currentFileURL = try newestSessionFile(in: sessionsURL)
                lastDiscoveryDate = now
            }

            guard let currentFileURL else {
                throw CodexQuotaError.emptyResponse
            }

            let attributes = try FileManager.default.attributesOfItem(atPath: currentFileURL.path)
            let signature = FileSignature(
                modificationDate: attributes[.modificationDate] as? Date,
                size: (attributes[.size] as? NSNumber)?.uint64Value
            )

            if signature == currentFileSignature, let cachedSnapshot {
                return cachedSnapshot
            }

            let snapshot = try Self.readLatestSnapshot(from: currentFileURL)
            currentFileSignature = signature
            cachedSnapshot = snapshot
            return snapshot
        }

        private func newestSessionFile(in sessionsURL: URL) throws -> URL? {
            guard let enumerator = FileManager.default.enumerator(
                at: sessionsURL,
                includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else {
                throw CodexQuotaError.emptyResponse
            }

            var newestURL: URL?
            var newestDate = Date.distantPast

            for case let fileURL as URL in enumerator where fileURL.pathExtension == "jsonl" {
                let values = try? fileURL.resourceValues(
                    forKeys: [.isRegularFileKey, .contentModificationDateKey]
                )
                guard values?.isRegularFile == true, let date = values?.contentModificationDate else {
                    continue
                }
                if date > newestDate {
                    newestDate = date
                    newestURL = fileURL
                }
            }

            return newestURL
        }

        private static func readLatestSnapshot(from fileURL: URL) throws -> CodexQuotaSnapshot {
            let handle = try FileHandle(forReadingFrom: fileURL)
            defer { try? handle.close() }

            let fileSize = try handle.seekToEnd()
            let maximumTailSize: UInt64 = 512 * 1_024
            let offset = fileSize > maximumTailSize ? fileSize - maximumTailSize : 0
            try handle.seek(toOffset: offset)

            guard let data = try handle.readToEnd(), !data.isEmpty else {
                throw CodexQuotaError.emptyResponse
            }

            var lines = data.split(separator: 10, omittingEmptySubsequences: true)
            if offset > 0, !lines.isEmpty {
                lines.removeFirst()
            }

            let decoder = JSONDecoder()
            for line in lines.reversed() {
                guard let event = try? decoder.decode(SessionEvent.self, from: line),
                      event.type == "event_msg",
                      event.payload.type == "token_count",
                      let rateLimits = event.payload.rateLimits else {
                    continue
                }

                let response = CodexRateLimitsResponse(
                    rateLimits: rateLimits.appServerValue,
                    rateLimitsByLimitId: nil,
                    rateLimitResetCredits: nil
                )
                return CodexQuotaSnapshot(
                    response: response,
                    updatedAt: event.timestamp.flatMap(Self.parseTimestamp) ?? Date()
                )
            }

            throw CodexQuotaError.emptyResponse
        }

        private static func parseTimestamp(_ value: String) -> Date? {
            let fractionalFormatter = ISO8601DateFormatter()
            fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractionalFormatter.date(from: value) {
                return date
            }

            return ISO8601DateFormatter().date(from: value)
        }
    }

    nonisolated struct SessionEvent: Decodable {
        let timestamp: String?
        let type: String
        let payload: SessionPayload
    }

    nonisolated struct SessionPayload: Decodable {
        let type: String
        let rateLimits: SessionRateLimit?

        enum CodingKeys: String, CodingKey {
            case type
            case rateLimits = "rate_limits"
        }
    }

    nonisolated struct SessionRateLimit: Decodable {
        let limitId: String?
        let limitName: String?
        let primary: SessionWindow?
        let secondary: SessionWindow?
        let planType: String?
        let credits: SessionCredits?
        let individualLimit: SessionSpendControlLimit?
        let rateLimitReachedType: String?
        let spendControlReached: Bool?

        enum CodingKeys: String, CodingKey {
            case limitId = "limit_id"
            case limitName = "limit_name"
            case primary
            case secondary
            case planType = "plan_type"
            case credits
            case individualLimit = "individual_limit"
            case rateLimitReachedType = "rate_limit_reached_type"
            case spendControlReached = "spend_control_reached"
        }

        var appServerValue: CodexQuotaLimitResponse {
            CodexQuotaLimitResponse(
                limitId: limitId,
                limitName: limitName,
                primary: primary?.appServerValue,
                secondary: secondary?.appServerValue,
                planType: planType,
                credits: credits?.appServerValue,
                individualLimit: individualLimit?.appServerValue,
                rateLimitReachedType: rateLimitReachedType,
                spendControlReached: spendControlReached
            )
        }
    }

    nonisolated struct SessionCredits: Decodable {
        let hasCredits: Bool
        let unlimited: Bool
        let balance: String?

        enum CodingKeys: String, CodingKey {
            case hasCredits = "has_credits"
            case unlimited
            case balance
        }

        var appServerValue: CodexCreditsSnapshot {
            CodexCreditsSnapshot(
                hasCredits: hasCredits,
                unlimited: unlimited,
                balance: balance
            )
        }
    }

    nonisolated struct SessionSpendControlLimit: Decodable {
        let limit: String
        let remainingPercent: Int
        let resetsAt: TimeInterval
        let used: String

        enum CodingKeys: String, CodingKey {
            case limit
            case remainingPercent = "remaining_percent"
            case resetsAt = "resets_at"
            case used
        }

        var appServerValue: CodexSpendControlLimitSnapshot {
            CodexSpendControlLimitSnapshot(
                limit: limit,
                remainingPercent: remainingPercent,
                resetsAt: resetsAt,
                used: used
            )
        }
    }

    nonisolated struct SessionWindow: Decodable {
        let usedPercent: Double
        let windowMinutes: Int?
        let resetsAt: TimeInterval?

        enum CodingKeys: String, CodingKey {
            case usedPercent = "used_percent"
            case windowMinutes = "window_minutes"
            case resetsAt = "resets_at"
        }

        var appServerValue: CodexQuotaWindowMetrics {
            CodexQuotaWindowMetrics(
                usedPercent: usedPercent,
                windowDurationMins: windowMinutes,
                resetsAt: resetsAt
            )
        }
    }

    nonisolated struct FileSignature: Equatable {
        let modificationDate: Date?
        let size: UInt64?
    }
}
