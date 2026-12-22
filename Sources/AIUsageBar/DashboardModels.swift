@preconcurrency import AppKit
import Foundation
import SwiftUI

struct DashboardMetric: Identifiable, Hashable {
    let id: String
    let title: String
    let value: String
    let subtitle: String?

    init(id: String? = nil, title: String, value: String, subtitle: String? = nil) {
        self.id = id ?? title
        self.title = title
        self.value = value
        self.subtitle = subtitle
    }
}
struct DashboardHistoryPoint: Identifiable, Hashable {
    let id: String
    let label: String
    let spend: Double?
    let tokens: Double?
    let requests: Double?
    let dayKey: String?
    let spendEstimate: CostEstimateSummary?

    init(label: String, spend: Double? = nil, tokens: Double? = nil, requests: Double? = nil,
         dayKey: String? = nil, spendEstimate: CostEstimateSummary? = nil) {
        self.id = dayKey ?? label
        self.label = label
        self.spend = spend
        self.tokens = tokens
        self.requests = requests
        self.dayKey = dayKey
        self.spendEstimate = spendEstimate
    }

    /// Preserve calendar spacing. Missing API samples are unknown unless the
    /// caller has a complete local-log scan and explicitly supplies zeroes.
    static func continuousDays(_ points: [Self], through: Date? = nil,
                               missingTokens: Double? = nil, missingSpend: Double? = nil,
                               limit: Int = 60) -> [Self] {
        let formatter = FlexibleDate.dayKey
        var dated: [Date: Self] = [:]
        for point in points {
            guard let key = point.dayKey, key.count == 10,
                  let date = formatter.date(from: key), formatter.string(from: date) == key,
                  dated[date] == nil else { return points }
            dated[date] = point
        }
        guard let first = dated.keys.min(), let last = dated.keys.max(), limit > 0 else { return points }
        let calendar = formatter.calendar!
        let end = max(last, through.map { calendar.startOfDay(for: $0) } ?? last)
        var day = max(first, calendar.date(byAdding: .day, value: 1 - limit, to: end) ?? first)
        var result: [Self] = []
        while day <= end {
            result.append(dated[day] ?? Self(label: FlexibleDate.label(day, style: .day), spend: missingSpend,
                tokens: missingTokens, dayKey: formatter.string(from: day)))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day), next > day else { break }
            day = next
        }
        return result
    }
}
extension ProviderDashboard {
    /// The subscription date to show: reported by the provider, entered for
    /// this account (moved on while the plan still has quota), or estimated
    /// from when the subscription started.
    func subscriptionTiming(manual: String, now: Date = Date()) -> SubscriptionTiming? {
        SubscriptionTiming.resolve(expires: subscriptionExpiresAt, renews: subscriptionRenewsAt, manual: manual,
                                   started: subscriptionStartedAt, active: !quotas.isEmpty, now: now)
    }
}

extension ProviderDashboard {
    /// The current subscription month, when a subscription date is known.
    func billingCycle(manual: String, now: Date = Date()) -> DateInterval? {
        guard let timing = subscriptionTiming(manual: manual, now: now) else { return nil }
        let anchor = timing.anchor ?? timing.date
        let cycle = ClaudeQuotaSeries.billingCycle(now: now, anchor: anchor)
        return cycle.end > now ? cycle : nil
    }
}

extension Array where Element == DashboardQuotaLane {
    /// The five-hour window when there is one, like the menu overview;
    /// otherwise the tightest window.
    var headline: DashboardQuotaLane? {
        first { $0.windowMinutes.map { abs($0 - 300) <= 1 } ?? false }
            ?? self.min { $0.remainingPercent < $1.remainingPercent }
    }
}

struct DashboardQuotaLane: Identifiable, Hashable {
    let id: String
    let title: String
    let usedPercent: Double
    let resetText: String?
    let resetsAt: Date?
    let windowMinutes: Double?

    init(
        id: String,
        title: String,
        usedPercent: Double,
        resetText: String?,
        resetsAt: Date? = nil,
        windowMinutes: Double? = nil
    ) {
        self.id = id
        self.title = title
        self.usedPercent = max(0, min(100, usedPercent))
        self.resetText = resetText
        self.resetsAt = resetsAt
        self.windowMinutes = windowMinutes
    }

    var remainingPercent: Double { max(0, 100 - usedPercent) }

    /// What the average pace of the window so far leaves at its reset, and what
    /// an even pace would have left by now. Nil early in the window, when an
    /// average says little, and for a window that is used up.
    func outlook(now: Date = Date()) -> (leftAtReset: Double, evenLeft: Double)? {
        guard let resetsAt = resetsAt, let minutes = windowMinutes, minutes > 0, resetsAt > now, usedPercent < 100 else { return nil }
        let elapsed = 1 - resetsAt.timeIntervalSince(now) / (minutes * 60)
        guard elapsed > 0.05, elapsed < 1 else { return nil }
        return (max(0, 100 - usedPercent / elapsed), (1 - elapsed) * 100)
    }

    /// Mirrors the useful part of upstream's pace display without relying on
    /// newer macOS-only APIs. A window is on pace when consumption is no faster
    /// than elapsed time; otherwise an estimated run-out is shown when possible.
    func paceDescription(now: Date = Date()) -> String? {
        guard let resetsAt = resetsAt,
              let windowMinutes = windowMinutes,
              windowMinutes > 0,
              resetsAt > now
        else { return nil }

        if usedPercent >= 100 { return L("Quota depleted") }
        let duration = windowMinutes * 60
        let startedAt = resetsAt.addingTimeInterval(-duration)
        let elapsed = max(0, now.timeIntervalSince(startedAt))
        guard elapsed > 60 else { return L("Window just started") }

        let expectedUsed = max(0, min(100, elapsed / duration * 100))
        let reserve = expectedUsed - usedPercent
        if reserve >= 5 {
            return L("%.0f%% reserve", reserve)
        }

        let rate = usedPercent / elapsed
        if rate > 0 {
            let secondsToEmpty = remainingPercent / rate
            if now.addingTimeInterval(secondsToEmpty) < resetsAt {
                return L("Runs out in %@", Self.compactDuration(secondsToEmpty))
            }
        }
        return reserve >= -5 ? L("On pace") : L("%.0f%% over pace", abs(reserve))
    }

    private static func compactDuration(_ interval: TimeInterval) -> String {
        L10n.duration(max(60, interval), units: interval >= 86_400 ? [.day, .hour] : [.hour, .minute]) ?? L("soon")
    }
}

struct DashboardHistorySummary: Hashable {
    let spend: Double?
    let tokens: Double?
    let requests: Double?
    let currencyCode: String?
    let spendIsEstimated: Bool

    init(
        spend: Double?,
        tokens: Double?,
        requests: Double?,
        currencyCode: String? = nil,
        spendIsEstimated: Bool = false
    ) {
        self.spend = spend
        self.tokens = tokens
        self.requests = requests
        self.currencyCode = currencyCode
        self.spendIsEstimated = spendIsEstimated
    }
}

enum DashboardHistoryContext: Hashable {
    case dailyUsage
    case hourlyUsage
    case dailySpend
    case fiveHourQuotaSamples
    case generic
}

struct ProviderDashboard: Identifiable, Hashable {
    let id: String
    let title: String
    let accountLabel: String?
    let source: String?
    let updatedText: String
    let metrics: [DashboardMetric]
    var quotas: [DashboardQuotaLane]
    let history: [DashboardHistoryPoint]
    let historyContext: DashboardHistoryContext
    let historySummary: DashboardHistorySummary?
    let topModel: String?
    let errorMessage: String?
    let serviceStatus: ProviderStatus?
    let dashboardURL: URL?
    let statusURL: URL?
    /// When the engine took the reading; nil when it could not.
    var updatedAt: Date? = nil
    var topModel10Days: String? = nil
    var topModelToday: String? = nil
    var planLabel: String? = nil
    var subscriptionPreferenceKey: String? = nil
    var subscriptionDatePreferenceKey: String? = nil
    var subscriptionExpiresAt: Date? = nil
    var subscriptionRenewsAt: Date? = nil
    /// When the account's subscription started, for estimating its renewals.
    var subscriptionStartedAt: Date? = nil
    var usageCostEstimate: CostEstimateSummary? = nil
    /// Daily local costs behind the usage value, so it can follow the billing cycle.
    var usageCostHistory: CostHistoryPayload? = nil
    var modelUsage: [ModelUsageSummary] = []
    var hasClaudeSharedQuota = false
    var claudeQuotaHistory: [ClaudeQuotaSeries] = []
    /// Grouped quota trend series for providers with multiple independent pools (such as Antigravity's Gemini and Claude/GPT pools).
    var quotaTrendPools: [QuotaTrendPool] = []
    /// How much use the limits hold, measured against local costs (Claude).
    var quotaAllowance: QuotaAllowance? = nil
    var claudeQuotaHistoryNotice: String? = nil
    /// Official per-product share of this week's usage, when available.
    var claudeProductBreakdown: ClaudeProductBreakdown? = nil
    var claudeIncludedCredit: ClaudeIncludedCredit? = nil
    /// Readings of the included credit, whose spending is cloud usage.
    var claudeCreditHistory: ClaudeCreditHistory? = nil

    var effectiveQuotaTrendPools: [QuotaTrendPool] {
        if !quotaTrendPools.isEmpty { return quotaTrendPools }
        if !claudeQuotaHistory.isEmpty {
            return [QuotaTrendPool(id: "claude", title: title, series: claudeQuotaHistory)]
        }
        return []
    }

    /// How usage counts toward this account's limits over time.
    var quotaMeter: QuotaMeter { id == "claude" ? .claude(history: claudeQuotaHistory) : .plain }

    var quotaSectionTitle: String { hasClaudeSharedQuota ? L("Subscription quota · all devices") : L("Quotas") }
    var summarySectionTitle: String { (id == "claude" || id == "antigravity") ? L("Local usage") : L("Summary") }
    var historySectionTitle: String { (id == "claude" || id == "antigravity") ? L("Local usage history") : L("History") }

    var showsTopModels: Bool {
        topModel10Days != nil || topModelToday != nil || ["claude", "codex", "zai", "antigravity"].contains(id)
    }

    static func loading(providerID: String, title: String) -> ProviderDashboard {
        ProviderDashboard(
            id: providerID,
            title: title,
            accountLabel: nil,
            source: nil,
            updatedText: L("Refreshing…"),
            metrics: [],
            quotas: [],
            history: [],
            historyContext: .generic,
            historySummary: nil,
            topModel: nil,
            errorMessage: nil,
            serviceStatus: nil,
            dashboardURL: ProviderCatalog.dashboardURL(for: providerID),
            statusURL: ProviderCatalog.statusURL(for: providerID))
    }
}
enum ProviderBrand {
    static func symbol(for id: String) -> String {
        switch id {
        case "codex": return "terminal.fill"
        case "openai": return "sparkles"
        case "claude": return "sun.max.fill"
        case "cursor": return "cursorarrow.rays"
        case "gemini": return "diamond.fill"
        case "antigravity": return "asterisk"
        case "factory": return "shippingbox.fill"
        case "copilot": return "person.crop.circle.badge.checkmark"
        case "zai": return "z.circle.fill"
        case "minimax": return "waveform.path.ecg"
        case "openrouter": return "arrow.triangle.branch"
        case "kiro": return "k.circle.fill"
        case "grok": return "x.circle.fill"
        case "deepseek": return "scope"
        case "moonshot", "kimi": return "moon.stars.fill"
        case "mimo": return "m.circle.fill"
        case "mistral": return "wind"
        case "bedrock": return "cloud.fill"
        default: return "circle.grid.2x2.fill"
        }
    }
    static func nsColor(for id: String) -> NSColor {
        let fixed: [String: NSColor] = [
            "codex": NSColor(calibratedRed: 0.84, green: 0.32, blue: 0.93, alpha: 1),
            "openai": NSColor(calibratedRed: 0.35, green: 0.48, blue: 0.98, alpha: 1),
            "claude": NSColor(calibratedRed: 0.851, green: 0.467, blue: 0.341, alpha: 1),
            "deepseek": NSColor(calibratedRed: 0.302, green: 0.420, blue: 0.996, alpha: 1),
            "cursor": NSColor(calibratedWhite: 0.88, alpha: 1),
            "gemini": NSColor(calibratedRed: 0.32, green: 0.64, blue: 0.98, alpha: 1),
            "factory": NSColor(calibratedRed: 0.58, green: 0.49, blue: 0.95, alpha: 1),
            "zai": NSColor(calibratedRed: 0.73, green: 0.35, blue: 0.94, alpha: 1),
            "minimax": NSColor(calibratedRed: 0.38, green: 0.82, blue: 0.94, alpha: 1),
            "moonshot": NSColor(calibratedRed: 0.13, green: 0.36, blue: 0.92, alpha: 1),
            "kimi": NSColor(calibratedRed: 0.13, green: 0.36, blue: 0.92, alpha: 1),
            "mimo": NSColor(calibratedRed: 0.98, green: 0.42, blue: 0.18, alpha: 1),
        ]
        return fixed[id] ?? NSColor.providerColor(id: id)
    }
    static func color(for id: String) -> Color {
        Color(nsColor: nsColor(for: id))
    }
}
