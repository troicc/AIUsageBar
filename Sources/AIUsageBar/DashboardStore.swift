@preconcurrency import AppKit
import Foundation
import SwiftUI

@MainActor
final class DashboardStore: ObservableObject {
    @Published private(set) var snapshots: [ProviderSnapshot] = []
    @Published private(set) var dashboards: [String: ProviderDashboard] = [:]
    @Published var selectedProviderID: String?
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastError: String?
    @Published private(set) var lastSuccessfulRefresh: Date?
    private(set) var lastRefreshStartedAt: Date?
    @Published private(set) var tokenHistoryRevision = 0
    /// How much each account was used lately, by snapshot ID; see `ProviderActivity`.
    @Published private(set) var activityScores: [String: Double] = [:]

    private let client: CLIClient
    var onOpenSettings: (() -> Void)?
    var onOpenAllDetails: (() -> Void)?
    var onOpenProviderDetails: ((String) -> Void)?
    var onQuit: (() -> Void)?
    var onRefreshStateChanged: (() -> Void)?
    var onRefreshCompleted: (([ProviderSnapshot]) -> Void)?
    /// Snapshot IDs whose quota window just started over.
    var onQuotaReset: ((Set<String>) -> Void)?
    /// Resets not yet shown in a menu; each plays its animation once.
    private var pendingResetCelebrations: Set<String> = []

    /// Accounts with a `cost` scan running, so overlapping triggers share one.
    private var scansInFlight: Set<String> = []
    private var supplementalJSONBySnapshot: [String: String] = [:]
    private var supplementalJSONByProvider: [String: String] = [:]
    private var presentationSupplementBySnapshot: [String: String] = [:]
    /// When each snapshot's `cost` supplement was last fetched. The scan reads
    /// local logs and can take minutes, so menu opens reuse a recent result.
    private var supplementFetchedAt: [String: Date] = [:]
    /// Local history outputs from the last time the stores recorded this
    /// snapshot, with the supplement they were computed from. Enrichment
    /// reuses them instead of recording the same refresh twice.
    private var localHistoryBySnapshot: [String: LocalHistoryOutputs] = [:]
    private var refreshPending = false

    private struct LocalHistoryOutputs {
        let supplement: String?
        let quota: String?
        let spend: String?
        let tokens: String?
    }

    /// Enrichment after a scheduled refresh: the refresh interval already
    /// paces it, so only skip a scan that has just finished.
    private static let refreshSupplementMaxAge: TimeInterval = 90
    /// Enrichment triggered by opening a menu or selecting a provider.
    private static let interactiveSupplementMaxAge: TimeInterval = 5 * 60
    private let quotaTrendStore = LocalQuotaTrendStore()
    private let claudeQuotaHistoryStore = ClaudeQuotaHistoryStore()
    private let antigravityQuotaHistoryStore = AntigravityQuotaHistoryStore()
    private let activityStore = ProviderActivityStore()
    /// Local Claude Code activity, used to split shared-quota consumption
    /// between Claude Code and web/desktop/other devices.
    private let claudeActivity = ClaudeCodeActivityLog()
    private var claudeActiveMinutes: Set<Int> = []
    /// Official account usage (per-product breakdown, included credit),
    /// read with Claude Code's own sign-in.
    private let claudeAccountClient = ClaudeAccountUsageClient()
    private var claudeAccountUsage: ClaudeAccountUsage?
    /// Whose usage that is.
    private var claudeUsageAccount: String?
    private let claudeCreditHistoryStore = ClaudeCreditHistoryStore()
    private let spendHistoryStore = LocalSpendHistoryStore()
    /// Why provider data was missing, kept locally for later diagnosis.
    private let diagnosticsLog = RefreshDiagnosticsLog()
    private let tokenHistoryStore: LocalTokenHistoryStore

    init(
        client: CLIClient,
        tokenHistoryStore: LocalTokenHistoryStore = LocalTokenHistoryStore()
    ) {
        self.client = client
        self.tokenHistoryStore = tokenHistoryStore
    }
    var selectedSnapshot: ProviderSnapshot? {
        guard let selectedProviderID = selectedProviderID else { return snapshots.first }
        return snapshots.first(where: { $0.id == selectedProviderID || $0.provider == selectedProviderID })
    }

    /// Accounts used lately first, busiest first; then the rest, tightest quota first.
    var rankedSnapshots: [ProviderSnapshot] {
        ProviderActivity.ranked(snapshots, scores: activityScores)
    }

    /// The account the merged menu-bar icon stands for: the busiest one that has a quota.
    var primarySnapshot: ProviderSnapshot? {
        rankedSnapshots.first { $0.headlineUsedPercent != nil }
    }

    var selectedDashboard: ProviderDashboard? {
        guard let snapshot = selectedSnapshot else { return nil }
        return dashboards[snapshot.id]
    }
    func refresh() async {
        if isRefreshing {
            refreshPending = true
            return
        }
        isRefreshing = true
        onRefreshStateChanged?()
        repeat {
            refreshPending = false
            await performRefresh()
        } while refreshPending
        isRefreshing = false
        onRefreshStateChanged?()
    }

    private func performRefresh() async {
        lastRefreshStartedAt = Date()
        // Reads Claude Code logs on the actor's executor while the usage
        // engine runs; incremental scans take a few milliseconds.
        async let activity = claudeActivity.activeMinutes()
        do {
            let fetched = try await client.fetchEnabled(status: true)
            diagnosticsLog.record(snapshots: fetched)
            let loaded = ProviderSnapshot.keepingIdentity(of: snapshots, in: fetched)
            claudeActiveMinutes = await activity
            // Only one Claude account can be matched to Claude Code's sign-in.
            // Background refreshes reuse the last official usage and never
            // request it; see loadClaudeAccountUsageIfNeeded().
            if loaded.filter({ $0.provider == "claude" }).count != 1 {
                claudeAccountUsage = nil
            }
            // Nor may one account's official usage show, or be recorded, under the next.
            let claudeAccount = loaded.first { $0.provider == "claude" && $0.error == nil }?.claudeQuotaAccountKey
            if let account = claudeAccount, account != claudeUsageAccount {
                if claudeUsageAccount != nil { claudeAccountUsage = nil }
                claudeUsageAccount = account
            }
            let previousByID = Dictionary(snapshots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let resetIDs = Set(loaded.compactMap { next -> String? in
                guard let previous = previousByID[next.id],
                      ProviderSnapshot.quotaDidReset(from: previous, to: next)
                else { return nil }
                return next.id
            })
            snapshots = loaded.sorted { left, right in
                let providerOrder = left.displayName.localizedCaseInsensitiveCompare(right.displayName)
                if providerOrder != .orderedSame { return providerOrder == .orderedAscending }
                let accountOrder = (left.accountDisplayName ?? "")
                    .localizedCaseInsensitiveCompare(right.accountDisplayName ?? "")
                if accountOrder != .orderedSame { return accountOrder == .orderedAscending }
                return left.id < right.id
            }
            let currentSnapshotIDs = Set(snapshots.map(\.id))
            let currentProviderIDs = Set(snapshots.map(\.provider))
            supplementalJSONBySnapshot = supplementalJSONBySnapshot.filter {
                currentSnapshotIDs.contains($0.key)
            }
            presentationSupplementBySnapshot = presentationSupplementBySnapshot.filter { currentSnapshotIDs.contains($0.key) }
            supplementFetchedAt = supplementFetchedAt.filter { currentSnapshotIDs.contains($0.key) }
            localHistoryBySnapshot = [:]
            supplementalJSONByProvider = supplementalJSONByProvider.filter {
                currentProviderIDs.contains($0.key)
            }
            let tokenRevisionBeforeRefresh = tokenHistoryStore.revision
            var rebuilt: [String: ProviderDashboard] = [:]
            var prepared: [ProviderSnapshot] = []
            var scores: [String: Double] = [:]
            let now = Date()
            for var snapshot in snapshots {
                let cachedSupplement = cachedSupplement(for: snapshot)
                let local = recordLocalHistory(for: snapshot, supplement: cachedSupplement)
                let combinedSupplement = Self.combinedSupplementalJSON(
                    cachedSupplement,
                    local.quota,
                    local.spend,
                    local.tokens)
                var dashboard = DashboardParser.dashboard(
                    snapshot: snapshot,
                    supplementalJSON: combinedSupplement)
                attachClaudeQuotaHistory(to: &dashboard, snapshot: &snapshot)
                scores[snapshot.id] = activityScore(snapshot: snapshot, dashboard: dashboard, now: now)
                presentationSupplementBySnapshot[snapshot.id] = combinedSupplement
                rebuilt[snapshot.id] = dashboard
                prepared.append(snapshot)
            }
            snapshots = prepared
            activityScores = scores
            if tokenHistoryStore.revision != tokenRevisionBeforeRefresh {
                tokenHistoryRevision = tokenHistoryStore.revision
            }
            dashboards = rebuilt
            if let selectedProviderID = selectedProviderID,
               snapshots.contains(where: { $0.id == selectedProviderID || $0.provider == selectedProviderID }) == false
            {
                self.selectedProviderID = snapshots.first?.id
            } else if self.selectedProviderID == nil {
                self.selectedProviderID = snapshots.first?.id
            }
            lastError = nil
            lastSuccessfulRefresh = Date()
            onRefreshCompleted?(snapshots)
            if !resetIDs.isEmpty {
                pendingResetCelebrations.formUnion(resetIDs)
                onQuotaReset?(resetIDs)
            }

            // Codex and Claude expose dated token components through the local
            // cost scanner rather than the enabled-provider payload. Enrich
            // both after every successful refresh so long-term retention does
            // not depend on which provider the user happened to open. The
            // scans run concurrently and outside the refresh, so "Refreshing…"
            // ends as soon as the usage itself has loaded.
            var enrichTargets = snapshots.filter {
                $0.provider == "codex" || $0.provider == "claude" || $0.provider == "antigravity"
            }
            if let snapshot = selectedSnapshot,
               !enrichTargets.contains(where: { $0.id == snapshot.id })
            {
                enrichTargets.append(snapshot)
            }
            // Deliberately not cancelled by the next refresh: a scan can
            // outlast a two-minute interval, and in-flight scans are shared.
            let maxAge = Self.refreshSupplementMaxAge
            for snapshot in enrichTargets {
                Task { [weak self] in
                    await self?.enrichDashboard(for: snapshot, maxAge: maxAge)
                }
            }
        } catch {
            lastError = error.localizedDescription
            NSLog("Dashboard refresh failed: %@", error.localizedDescription)
            diagnosticsLog.recordRefreshFailure(error.localizedDescription)
        }
        onRefreshStateChanged?()
    }
    /// Fetches the official Claude account usage when the user opens a view
    /// of Claude. The client caches it for 15 minutes, so repeated opens do
    /// not send more requests.
    func loadClaudeAccountUsageIfNeeded() {
        let claude = snapshots.filter { $0.provider == "claude" }
        guard claude.count == 1, let snapshotID = claude.first?.id else { return }
        let account = claude.first?.claudeQuotaAccountKey
        Task { [weak self] in
            guard let self = self else { return }
            let usage = await self.claudeAccountClient.usage(account: account)
            let current = self.snapshots.filter { $0.provider == "claude" }
            guard current.count == 1, current[0].id == snapshotID, current[0].claudeQuotaAccountKey == account else { return }
            self.claudeAccountUsage = usage
            self.dashboards[snapshotID]?.claudeProductBreakdown = usage?.breakdown
            self.dashboards[snapshotID]?.claudeIncludedCredit = usage?.includedCredit
            if let account = account {
                self.dashboards[snapshotID]?.claudeCreditHistory =
                    self.claudeCreditHistoryStore.record(usage?.includedCredit, account: account)
            }
            self.dashboards[snapshotID]?.subscriptionStartedAt = usage?.subscriptionStartedAt
        }
    }

    /// Pending reset animations for the next menu that shows these
    /// providers; consumed so each reset plays once.
    func takeResetCelebrations() -> Set<String> {
        defer { pendingResetCelebrations.removeAll() }
        return pendingResetCelebrations
    }

    /// Queues the reset animation for every provider with a quota gauge.
    func previewResetCelebration() -> Set<String> {
        let ids = Set(snapshots.filter { $0.headlineUsedPercent != nil }.map(\.id))
        pendingResetCelebrations.formUnion(ids)
        return ids
    }

    func select(_ snapshot: ProviderSnapshot) {
        if snapshot.provider == "claude" { loadClaudeAccountUsageIfNeeded() }
        selectedProviderID = snapshot.id
        Task { await enrichDashboard(for: snapshot, maxAge: Self.interactiveSupplementMaxAge) }
    }

    func selectProviderID(_ id: String) {
        guard let snapshot = snapshots.first(where: { $0.id == id || $0.provider == id }) else { return }
        select(snapshot)
    }

    func enrichSelectedDashboard() async {
        guard let snapshot = selectedSnapshot else { return }
        await enrichDashboard(for: snapshot, maxAge: Self.interactiveSupplementMaxAge)
    }
    func enrich(_ snapshot: ProviderSnapshot) async {
        await enrichDashboard(for: snapshot, maxAge: Self.interactiveSupplementMaxAge)
    }
    private func enrichDashboard(for requestedSnapshot: ProviderSnapshot, maxAge: TimeInterval) async {
        let key = requestedSnapshot.id
        guard let snapshot = snapshots.first(where: { $0.id == key }),
              !scansInFlight.contains(key)
        else { return }
        if let fetchedAt = supplementFetchedAt[key],
           Date().timeIntervalSince(fetchedAt) < maxAge,
           dashboards[key] != nil
        {
            return
        }
        scansInFlight.insert(key)
        defer { scansInFlight.remove(key) }
        // The upstream cost command accepts a provider ID but no account ID.
        // Showing that aggregate under every account would be misleading, so
        // suppress provider-level enrichment when multiple accounts are visible.
        let fetchedSupplement: String?
        if providerAccountCount(snapshot.provider) <= 1 {
            fetchedSupplement = await client.dashboardSupplementJSON(provider: snapshot.provider)
        } else {
            fetchedSupplement = nil
        }
        // A refresh may have finished while the scan ran. Apply the result to
        // the account's current snapshot, and re-check the multi-account guard
        // against the current list rather than the one the scan started with.
        guard var current = snapshots.first(where: { $0.id == key }) else { return }
        let accountCount = providerAccountCount(current.provider)
        supplementFetchedAt[key] = Date()
        if let fetchedSupplement = fetchedSupplement, accountCount <= 1 {
            supplementalJSONBySnapshot[key] = fetchedSupplement
            supplementalJSONByProvider[current.provider] = fetchedSupplement
        } else if accountCount > 1 {
            supplementalJSONBySnapshot[key] = nil
            supplementalJSONByProvider[current.provider] = nil
        }
        let cachedSupplement = cachedSupplement(for: current)
        let tokenRevisionBeforeEnrichment = tokenHistoryStore.revision
        let local = recordLocalHistory(for: current, supplement: cachedSupplement)
        if tokenHistoryStore.revision != tokenRevisionBeforeEnrichment {
            tokenHistoryRevision = tokenHistoryStore.revision
        }
        let resolvedSupplement = Self.combinedSupplementalJSON(
            cachedSupplement,
            local.quota,
            local.spend,
            local.tokens)
        var dashboard = DashboardParser.dashboard(
            snapshot: current,
            supplementalJSON: resolvedSupplement)
        attachClaudeQuotaHistory(to: &dashboard, snapshot: &current)
        if let index = snapshots.firstIndex(where: { $0.id == key }), snapshots[index] != current {
            snapshots[index] = current
        }
        dashboards[key] = dashboard
        presentationSupplementBySnapshot[key] = resolvedSupplement
    }

    private func providerAccountCount(_ provider: String) -> Int {
        snapshots.filter { $0.provider == provider }.count
    }

    /// Records the snapshot into the local history stores once per refresh.
    /// Later enrichment with an unchanged supplement reuses the outputs; a new
    /// supplement re-records spend and tokens but never adds a second quota
    /// sample for the same refresh.
    private func recordLocalHistory(for snapshot: ProviderSnapshot, supplement: String?) -> LocalHistoryOutputs {
        if let existing = localHistoryBySnapshot[snapshot.id] {
            guard existing.supplement != supplement else { return existing }
            let updated = LocalHistoryOutputs(
                supplement: supplement,
                quota: existing.quota,
                spend: spendHistoryStore.record(snapshot: snapshot, supplementalJSON: supplement),
                tokens: tokenHistoryStore.record(snapshot: snapshot, supplementalJSON: Self.attributable(supplement, to: snapshot)))
            localHistoryBySnapshot[snapshot.id] = updated
            return updated
        }
        let outputs = LocalHistoryOutputs(
            supplement: supplement,
            quota: quotaTrendStore.record(snapshot: snapshot),
            spend: spendHistoryStore.record(snapshot: snapshot, supplementalJSON: supplement),
            tokens: tokenHistoryStore.record(snapshot: snapshot, supplementalJSON: Self.attributable(supplement, to: snapshot)))
        localHistoryBySnapshot[snapshot.id] = outputs
        return outputs
    }

    /// A failed reading may not name its account; local costs are not filed under a guess.
    private static func attributable(_ supplement: String?, to snapshot: ProviderSnapshot) -> String? {
        snapshot.error != nil && snapshot.accountDisplayName == nil ? nil : supplement
    }

    /// How much the account was used lately: from its quota history where it
    /// has one, otherwise from the readings `activityStore` keeps.
    private func activityScore(snapshot: ProviderSnapshot, dashboard: ProviderDashboard, now: Date) -> Double {
        ProviderActivity.historyScore(snapshot: snapshot, dashboard: dashboard, now: now)
            ?? ProviderActivity.score(activityStore.record(snapshot: snapshot, now: now), now: now)
    }

    private func attachClaudeQuotaHistory(to dashboard: inout ProviderDashboard, snapshot: inout ProviderSnapshot) {
        if snapshot.provider == "antigravity" {
            dashboard.quotaTrendPools = antigravityQuotaHistoryStore.record(snapshot: snapshot)
            ProviderActivity.preferBusiestPool(snapshot: &snapshot, dashboard: &dashboard, now: Date())
            dashboard.claudeQuotaHistoryNotice = snapshot.antigravityQuotaAccountKey == nil
                ? L("Account identity unavailable. History starts after this account can be identified.")
                : antigravityQuotaHistoryStore.persistenceError
            return
        }
        guard snapshot.provider == "claude" else { return }
        dashboard.claudeQuotaHistory = claudeQuotaHistoryStore.record(snapshot: snapshot)
            // The activity log only covers about a day; older rises stay unattributed.
            .map { $0.attributed(activeMinutes: claudeActiveMinutes, since: Date().addingTimeInterval(-86_400)) }
        dashboard.quotaAllowance = allowance(of: dashboard, snapshot: snapshot)
        dashboard.claudeProductBreakdown = claudeAccountUsage?.breakdown
        dashboard.claudeIncludedCredit = claudeAccountUsage?.includedCredit
        dashboard.claudeCreditHistory = snapshot.claudeQuotaAccountKey.flatMap(claudeCreditHistoryStore.history(account:))
        dashboard.subscriptionStartedAt = claudeAccountUsage?.subscriptionStartedAt
        dashboard.claudeQuotaHistoryNotice = snapshot.claudeQuotaAccountKey == nil
            ? L("Account identity unavailable. History starts after this account can be identified.")
            : claudeQuotaHistoryStore.persistenceError
    }

    private struct AllowanceKey: Equatable {
        let account: String?
        let costs: [DailyModelCost]
        let promotion: QuotaPromotion?
    }
    private var measuredAllowance: (key: AllowanceKey, value: QuotaAllowance?)?

    /// Worked out again when the local costs change, not when only a reading is
    /// new: a refresh brings the quota at once and the costs a scan later, and
    /// in between the newest use would look as if it had no cost.
    private func allowance(of dashboard: ProviderDashboard, snapshot: ProviderSnapshot) -> QuotaAllowance? {
        guard let fiveHour = dashboard.claudeQuotaHistory.first(where: { $0.id == "five-hour" }) else { return nil }
        let now = Date(), meter = dashboard.quotaMeter
        let key = AllowanceKey(account: snapshot.claudeQuotaAccountKey, costs: tokenHistoryStore.dailyModelCosts(for: snapshot),
                               promotion: meter.promotion(at: now))
        if let kept = measuredAllowance, kept.key == key, kept.value != nil { return kept.value }
        let value = QuotaAllowance.make(costs: key.costs, fiveHour: fiveHour,
                                        weekly: dashboard.claudeQuotaHistory.first { $0.id == "weekly" }, meter: meter, now: now)
        measuredAllowance = (key, value)
        return value
    }

    func rebuildCurrencyPresentation() {
        var rebuilt: [String: ProviderDashboard] = [:]
        for snapshot in snapshots {
            rebuilt[snapshot.id] = DashboardParser.dashboard(snapshot: snapshot,
                supplementalJSON: presentationSupplementBySnapshot[snapshot.id])
            if snapshot.provider == "antigravity", var dashboard = rebuilt[snapshot.id] {
                ProviderActivity.applyPreferredPool(snapshot.antigravityHeadline?.poolID, to: &dashboard)
                rebuilt[snapshot.id] = dashboard
            }
            rebuilt[snapshot.id]?.claudeQuotaHistory = dashboards[snapshot.id]?.claudeQuotaHistory ?? []
            rebuilt[snapshot.id]?.quotaTrendPools = dashboards[snapshot.id]?.quotaTrendPools ?? []
            rebuilt[snapshot.id]?.quotaAllowance = dashboards[snapshot.id]?.quotaAllowance
            rebuilt[snapshot.id]?.claudeQuotaHistoryNotice = dashboards[snapshot.id]?.claudeQuotaHistoryNotice
            rebuilt[snapshot.id]?.claudeProductBreakdown = dashboards[snapshot.id]?.claudeProductBreakdown
            rebuilt[snapshot.id]?.claudeIncludedCredit = dashboards[snapshot.id]?.claudeIncludedCredit
            rebuilt[snapshot.id]?.claudeCreditHistory = dashboards[snapshot.id]?.claudeCreditHistory
            rebuilt[snapshot.id]?.subscriptionStartedAt = dashboards[snapshot.id]?.subscriptionStartedAt
        }
        dashboards = rebuilt
        onRefreshStateChanged?()
    }
    func dashboard(for snapshot: ProviderSnapshot) -> ProviderDashboard {
        dashboards[snapshot.id] ?? DashboardParser.dashboard(snapshot: snapshot)
    }

    func openDashboardURL() {
        guard let url = selectedDashboard?.dashboardURL else { return }
        NSWorkspace.shared.open(url)
    }

    func openStatusURL() {
        guard let url = selectedDashboard?.statusURL else { return }
        NSWorkspace.shared.open(url)
    }

    var tokenHistoryAccounts: [TokenHistoryAccount] {
        tokenHistoryStore.accounts()
    }

    var tokenHistoryStorageURL: URL {
        tokenHistoryStore.fileURL
    }

    var tokenHistoryPersistenceError: String? {
        tokenHistoryStore.persistenceError
    }

    func tokenHistoryReport(
        accountID: String?,
        range: TokenHistoryRange
    ) -> TokenHistoryReport {
        tokenHistoryStore.report(accountID: accountID, range: range)
    }

    func tokenHistoryCSV(
        accountID: String?,
        range: TokenHistoryRange?
    ) -> String {
        tokenHistoryStore.exportCSV(accountID: accountID, range: range)
    }

    func tokenHistoryJSON(
        accountID: String?,
        range: TokenHistoryRange?
    ) throws -> Data {
        try tokenHistoryStore.exportJSON(accountID: accountID, range: range)
    }
    private func cachedSupplement(for snapshot: ProviderSnapshot) -> String? {
        // Provider-level fallback is safe only when that provider has a single
        // account. This prevents one account's supplemental history from being
        // displayed under another account with the same provider ID.
        let accountCount = snapshots.filter { $0.provider == snapshot.provider }.count
        guard accountCount <= 1 else { return nil }
        if let exact = supplementalJSONBySnapshot[snapshot.id] { return exact }
        return supplementalJSONByProvider[snapshot.provider]
    }

    private static func combinedSupplementalJSON(_ sources: String?...) -> String? {
        let sources = sources.compactMap { $0 }.filter { !$0.isEmpty }
        guard !sources.isEmpty else { return nil }
        if sources.count == 1 { return sources[0] }
        let objects = sources.compactMap { source -> Any? in
            guard let data = source.data(using: .utf8) else { return nil }
            return try? JSONSerialization.jsonObject(with: data)
        }
        guard !objects.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: objects, options: [.sortedKeys])
        else { return sources[0] }
        return String(decoding: data, as: UTF8.self)
    }
}
