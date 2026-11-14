// Adapted from CodexBar openrouter.js resetWindowUsage/keyUsedForQuota (MIT).
// Copyright (c) 2026 Peter Steinberger. Commit d8e55d39a83756e862b0db13a6b87bb8a898199e.
// Swift port: reject invalid/negative amounts; never use lifetime consumption for a reset period.
// No plugin runtime, credits API, cookies, OAuth or activity imports. See ThirdPartyNotices.txt.
import Foundation

nonisolated struct OpenRouterKeyData: Decodable, Sendable {
    let limit: Double?
    let limit_remaining: Double?
    let limit_reset: String?
    let usage: Double?
    let usage_daily: Double?
    let usage_weekly: Double?
    let usage_monthly: Double?
    let expires_at: Date?
    let include_byok_in_limit: Bool?
    let byok_usage: Double?
    let byok_usage_daily: Double?
    let byok_usage_weekly: Double?
    let byok_usage_monthly: Double?

    private func valid(_ value: Double?) -> Double? {
        value.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
    }

    func snapshot(now: Date) -> QuotaSnapshot {
        let cap = valid(limit)
        var periodUsage: Double?
        switch limit_reset {
        case "daily": periodUsage = valid(usage_daily)
        case "weekly": periodUsage = valid(usage_weekly)
        case "monthly": periodUsage = valid(usage_monthly)
        case nil, "": periodUsage = valid(usage)
        default: periodUsage = nil
        }
        if include_byok_in_limit == true {
            let byok: Double? = switch limit_reset {
            case "daily": valid(byok_usage_daily)
            case "weekly": valid(byok_usage_weekly)
            case "monthly": valid(byok_usage_monthly)
            case nil, "": valid(byok_usage)
            default: nil
            }
            if let regular = periodUsage, let byok, (regular + byok).isFinite { periodUsage = regular + byok }
            else { periodUsage = nil }
        }
        let remaining: Double?
        let used: Double?
        if let cap, let reported = limit_remaining, reported.isFinite {
            remaining = min(cap, max(0, reported))
            used = cap - min(cap, max(0, reported))
        } else if let cap, let periodUsage {
            remaining = max(0, cap - periodUsage)
            used = periodUsage
        } else { remaining = nil; used = periodUsage }
        let percentage: Double? = cap.flatMap { cap in
            guard cap > 0, let remaining else { return nil }
            return (1 - remaining / cap) * 100
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.firstWeekday = 2
        let component: Calendar.Component? = switch limit_reset {
        case "daily": .day; case "weekly": .weekOfYear; case "monthly": .month; default: nil
        }
        // Official daily/weekly/monthly periods use UTC boundaries; expiry can invalidate earlier.
        let reset = component.flatMap { calendar.dateInterval(of: $0, for: now)?.end }
        let expiry = [reset, expires_at].compactMap { $0 }.min()
        let resetDescription = switch limit_reset {
        case "daily": "每日重置（UTC）"; case "weekly": "每周重置（UTC）";
        case "monthly": "每月重置（UTC）"; case nil, "": "不定期重置";
        default: "未知重置周期"
        }
        return QuotaSnapshot(provider: .openRouter, scope: "密钥预算（USD），并非账户余额",
                             windows: [QuotaWindow(id: "key", title: "密钥预算", usedPercent: percentage, resetsAt: expiry)],
                             updatedAt: now, usedAmount: cap == nil ? valid(usage) : used, remainingAmount: remaining,
                             limitAmount: cap, resetDescription: resetDescription,
                             notes: cap == nil ? ["未设置密钥预算上限，仅展示累计消耗。"] :
                                (percentage == nil ? ["当前周期数据不足，不生成剩余比例。"] : []))
    }
}
