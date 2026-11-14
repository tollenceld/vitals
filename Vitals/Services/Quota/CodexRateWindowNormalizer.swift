// Adapted from CodexBar, Copyright (c) 2026 Peter Steinberger (MIT).
// Commit d8e55d39a83756e862b0db13a6b87bb8a898199e.
// Change: use Vitals QuotaWindow; independent normalizer only. See ThirdPartyNotices.txt.
import Foundation

nonisolated enum CodexRateWindowNormalizer {
    static func normalize(
        primary: QuotaWindow?,
        secondary: QuotaWindow?)
        -> (primary: QuotaWindow?, secondary: QuotaWindow?)
    {
        switch (primary, secondary) {
        case let (.some(primaryWindow), .some(secondaryWindow)):
            switch (self.role(for: primaryWindow), self.role(for: secondaryWindow)) {
            case (.session, .weekly), (.session, .unknown), (.unknown, .weekly):
                (primaryWindow, secondaryWindow)
            case (.weekly, .session), (.weekly, .unknown):
                (secondaryWindow, primaryWindow)
            default:
                (primaryWindow, secondaryWindow)
            }
        case let (.some(primaryWindow), .none):
            switch role(for: primaryWindow) {
            case .weekly:
                (nil, primaryWindow)
            case .session, .unknown:
                (primaryWindow, nil)
            }
        case let (.none, .some(secondaryWindow)):
            switch self.role(for: secondaryWindow) {
            case .session, .unknown:
                (secondaryWindow, nil)
            case .weekly:
                (nil, secondaryWindow)
            }
        case (.none, .none):
            (nil, nil)
        }
    }

    private enum WindowRole {
        case session
        case weekly
        case unknown
    }

    private static func role(for window: QuotaWindow) -> WindowRole {
        switch window.windowMinutes {
        case 300:
            .session
        case 10080:
            .weekly
        default:
            .unknown
        }
    }
}
