@preconcurrency import AppKit
import SwiftUI

/// Renders the app's real views with live provider data from the installed
/// engine, for design review. Read-only: it never records into the local
/// history stores. Usage: ui_gallery <output-dir> [en|zh-Hans]
///
/// AIUSAGEBAR_GALLERY_DEMO=1 renders for publishing (README screenshots):
/// account emails become you@example.com and live service status is skipped.
@main
enum UIGallery {
    @MainActor
    static func main() async {
        let arguments = CommandLine.arguments
        let output = URL(fileURLWithPath: arguments.count > 1 ? arguments[1] : "ui-gallery", isDirectory: true)
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        if arguments.count > 2, let language = AppLanguage(rawValue: arguments[2]) {
            L10n.language = language
        }
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        if ProcessInfo.processInfo.environment["AIUSAGEBAR_PROVIDER_ICONS"] == nil {
            print("note: set AIUSAGEBAR_PROVIDER_ICONS=<repo>/Resources/ProviderIcons to render official logos")
        }

        let appURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["AIUSAGEBAR_GALLERY_APP"]
            ?? "/Applications/AIUsageBar.app")
        let client = CLIClient(bundle: Bundle(url: appURL) ?? .main)
        let demo = ProcessInfo.processInfo.environment["AIUSAGEBAR_GALLERY_DEMO"] == "1"
        let fetched: [ProviderSnapshot]
        do {
            fetched = try await client.fetchEnabled(status: !demo)
        } catch {
            print("FAIL: could not fetch snapshots: \(error.localizedDescription)")
            exit(1)
        }
        // Claude quota history from a copy of the app's file, so the gallery
        // never writes to the running app's data.
        let historyCopy = FileManager.default.temporaryDirectory
            .appendingPathComponent("ui-gallery-quota-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: historyCopy, withIntermediateDirectories: true)
        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            for file in ["claude-quota-history-v1.json", "antigravity-quota-history-v1.json", "token-history-v1.json"] {
                try? FileManager.default.copyItem(
                    at: support.appendingPathComponent("AIUsageBar/\(file)"),
                    to: historyCopy.appendingPathComponent(file))
            }
        }
        let quotaHistory = ClaudeQuotaHistoryStore(storageDirectory: historyCopy)
        let antigravityQuotaHistory = AntigravityQuotaHistoryStore(storageDirectory: historyCopy)
        let tokenHistory = LocalTokenHistoryStore(storageDirectory: historyCopy)
        let activeMinutes = await ClaudeCodeActivityLog().activeMinutes()
        // History is keyed by the real identity, so it is looked up before anonymizing.
        let displayed = demo ? fetched.map(anonymized) : fetched
        var dashboards: [String: ProviderDashboard] = [:]
        var activityScores: [String: Double] = [:]
        var prepared: [ProviderSnapshot] = []
        for (original, unprepared) in zip(fetched, displayed) {
            var snapshot = unprepared
            let supplement = await client.dashboardSupplementJSON(provider: snapshot.provider)
            var dashboard = DashboardParser.dashboard(snapshot: snapshot, supplementalJSON: supplement)
            if snapshot.provider == "claude" {
                // Official account usage from a saved API response (the
                // gallery never reads the keychain itself).
                if let path = ProcessInfo.processInfo.environment["AIUSAGEBAR_GALLERY_CLAUDE_USAGE"],
                   let data = FileManager.default.contents(atPath: path),
                   let usage = ClaudeAccountUsage.parse(data)
                {
                    dashboard.claudeProductBreakdown = usage.breakdown
                    dashboard.claudeIncludedCredit = usage.includedCredit
                }
                dashboard.claudeQuotaHistory = quotaHistory.record(snapshot: original)
                    .map { $0.attributed(activeMinutes: activeMinutes, since: Date().addingTimeInterval(-86_400)) }
                if let fiveHour = dashboard.claudeQuotaHistory.first(where: { $0.id == "five-hour" }) {
                    dashboard.quotaAllowance = QuotaAllowance.make(
                        costs: tokenHistory.dailyModelCosts(for: original), fiveHour: fiveHour,
                        weekly: dashboard.claudeQuotaHistory.first { $0.id == "weekly" }, meter: dashboard.quotaMeter)
                }
                for series in dashboard.claudeQuotaHistory {
                    print(String(format: "%@: %d samples, Claude Code %.1f pts, other %.1f pts",
                                 series.id, series.samples.count, series.claudeCodePoints, series.otherDevicePoints))
                }
            } else if snapshot.provider == "antigravity" {
                dashboard.quotaTrendPools = antigravityQuotaHistory.record(snapshot: original)
                ProviderActivity.preferBusiestPool(snapshot: &snapshot, dashboard: &dashboard, now: Date())
                print("antigravity pools: \(ProviderActivity.poolScores(dashboard.quotaTrendPools, now: Date())), headline: \(snapshot.antigravityHeadline?.laneTitle ?? "-")")
            }
            activityScores[snapshot.id] = ProviderActivity.historyScore(snapshot: snapshot, dashboard: dashboard, now: Date())
            dashboards[snapshot.id] = dashboard
            prepared.append(snapshot)
        }
        // The app's order: used most lately first (no reading log here, so
        // accounts without a quota history count as unused).
        let snapshots = ProviderActivity.ranked(prepared, scores: activityScores)
        print("activity: \(activityScores)")
        print("snapshots: \(snapshots.map(\.provider).joined(separator: ", "))")

        for (mode, appearance) in [("light", NSAppearance(named: .aqua)!), ("dark", NSAppearance(named: .darkAqua)!)] {
            render(MenuMock(snapshots: snapshots, dashboards: dashboards),
                   appearance: appearance, output: output.appendingPathComponent("menu-overview-\(mode).png"))
            for snapshot in snapshots {
                let dashboard = dashboards[snapshot.id] ?? DashboardParser.dashboard(snapshot: snapshot)
                render(ProviderMenuMock(snapshot: snapshot, dashboard: dashboard), appearance: appearance,
                       output: output.appendingPathComponent("menu-\(snapshot.provider)-\(mode).png"))
                render(ProviderDetailPopoverView(dashboard: dashboard, isRefreshing: false,
                                                 refresh: {}, openDashboard: {}, openStatus: {}, openSettings: {}),
                       appearance: appearance, output: output.appendingPathComponent("detail-\(snapshot.provider)-\(mode).png"))
                render(ProviderDetailPopoverView(dashboard: dashboard, isRefreshing: false,
                                                 refresh: {}, openDashboard: {}, openStatus: {}, openSettings: {},
                                                 height: 3200),
                       appearance: appearance, output: output.appendingPathComponent("detail-full-\(snapshot.provider)-\(mode).png"))
            }
            if let claude = snapshots.first(where: { $0.provider == "claude" }), let dashboard = dashboards[claude.id] {
                for (window, back, pointer) in [("five-hour", 0.0, CGPoint?.none), ("weekly", 0, nil), ("five-hour", 86_400, nil),
                                                ("five-hour", 0, CGPoint(x: 262, y: 60)), ("weekly", 0, CGPoint(x: 226, y: 60))] {
                    for style in QuotaChartMode.allCases {
                        let suffix = style == .classic ? "-classic" : ""
                        let name = "quota-trend-\(window)\(back > 0 ? "-scrolled" : "")\(pointer != nil ? "-hover" : "")\(suffix)-\(mode).png"
                        render(ClaudeQuotaHistoryView(dashboard: dashboard, window: window, scrolledBack: back, pointer: pointer,
                                                      mode: style)
                                .padding(16).frame(width: 390)
                                .background(Color(nsColor: .windowBackgroundColor)),
                               appearance: appearance, output: output.appendingPathComponent(name))
                    }
                }
                // A day picked in the weekly view: yesterday as recorded, tomorrow as forecast.
                for (name, offset) in [("past", -1), ("future", 1)] {
                    let day = Calendar.current.date(byAdding: .day, value: offset, to: Date())!
                    render(ClaudeQuotaHistoryView(dashboard: dashboard, window: "weekly", mode: .insights, day: day)
                            .padding(16).frame(width: 390)
                            .background(Color(nsColor: .windowBackgroundColor)),
                           appearance: appearance, output: output.appendingPathComponent("quota-trend-weekly-day-\(name)-\(mode).png"))
                }
                render(ClaudeUsageInsightsCard(dashboard: dashboard, now: Date())
                        .padding(16).frame(width: 390)
                        .background(Color(nsColor: .windowBackgroundColor)),
                       appearance: appearance, output: output.appendingPathComponent("quota-insights-\(mode).png"))
            }
            // Antigravity: every pool in both windows.
            if let agy = snapshots.first(where: { $0.provider == "antigravity" }), let dashboard = dashboards[agy.id] {
                for pool in dashboard.quotaTrendPools {
                    for window in ["five-hour", "weekly"] {
                        render(ClaudeQuotaHistoryView(dashboard: dashboard, window: window, mode: .insights, pool: pool.id)
                                .padding(16).frame(width: 390)
                                .background(Color(nsColor: .windowBackgroundColor)),
                               appearance: appearance,
                               output: output.appendingPathComponent("agy-trend-\(pool.id)-\(window)-\(mode).png"))
                    }
                }
            }
            let entries = snapshots.map { AllProviderEntry(id: $0.id, dashboard: dashboards[$0.id] ?? DashboardParser.dashboard(snapshot: $0)) }
            render(AllProvidersContentView(entries: entries, isRefreshing: false, error: nil, refresh: {}, openSettings: {})
                    .frame(width: 620, height: 680),
                   appearance: appearance, output: output.appendingPathComponent("all-providers-\(mode).png"))

            let settingsStore = SettingsStore(client: client, updater: UpdaterController())
            await settingsStore.reloadProviders()
            for tab in SettingsStore.Tab.allCases {
                settingsStore.tab = tab
                render(SettingsRootView(store: settingsStore, dashboardStore: DashboardStore(client: client))
                        .frame(width: 980, height: 680),
                       appearance: appearance,
                       output: output.appendingPathComponent("settings-\(tab.rawValue.replacingOccurrences(of: " ", with: "-"))-\(mode).png"))
            }
        }
        // Status-item rings at real size on a menu-bar-like strip, scaled 4x.
        for (mode, appearance) in [("light", NSAppearance(named: .aqua)!), ("dark", NSAppearance(named: .darkAqua)!)] {
            render(HStack(spacing: 14) {
                ForEach([100.0, 72, 41, 18, 9], id: \.self) { remaining in
                    HStack(spacing: 3) {
                        Image(nsImage: MenuController.ringImage(remaining: remaining, failed: false))
                            .renderingMode(remaining < 15 ? .original : .template)
                        Text(String(format: "%.0f%%", remaining)).font(.system(size: 13))
                    }
                }
            }
            .padding(.horizontal, 12).frame(height: 24)
            .background(Color(nsColor: appearance.name == .darkAqua ? .black : .white).opacity(0.85))
            .scaleEffect(4).frame(width: 1400, height: 110),
            appearance: appearance, output: output.appendingPathComponent("status-items-\(mode).png"))
        }
        print("PASS | gallery written to \(output.path)")
        exit(0)
    }


    /// The snapshot with every email address replaced by a placeholder.
    static func anonymized(_ snapshot: ProviderSnapshot) -> ProviderSnapshot {
        let placeholder = "you@example.com"
        func scrub(_ text: String) -> String {
            text.replacingOccurrences(of: "[A-Z0-9._%+-]+@[A-Z0-9.-]+\\.[A-Z]{2,}", with: placeholder,
                                      options: [.regularExpression, .caseInsensitive])
        }
        guard let raw = snapshot.rawJSON, var copy = try? CLIClient.decodeSnapshots(scrub(raw)).first else { return snapshot }
        if let status = snapshot.cliAccountStatus {
            let fields: [String: Any?] = ["loggedIn": status.loggedIn, "authMethod": status.authMethod,
                                          "apiProvider": status.apiProvider, "email": status.email.map { _ in placeholder },
                                          "subscriptionType": status.subscriptionType]
            if let data = try? JSONSerialization.data(withJSONObject: fields.compactMapValues { $0 }) {
                copy.cliAccountStatus = try? JSONDecoder().decode(ClaudeCLIAccountStatus.self, from: data)
            }
        }
        if let status = snapshot.antigravityCLIAccountStatus {
            copy.antigravityCLIAccountStatus = AntigravityCLIAccountStatus(
                email: status.email.map { _ in placeholder },
                planTier: status.planTier,
                authMethod: status.authMethod,
                version: status.version)
        }
        return copy
    }
    @MainActor
    static func render<V: View>(_ view: V, appearance: NSAppearance, output: URL) {
        let host = NSHostingView(rootView: view
            .environment(\.colorScheme, appearance.name == .darkAqua ? .dark : .light))
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: NSSize(width: max(1, size.width), height: max(1, size.height)))
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.backgroundColor = appearance.name == .darkAqua
            ? NSColor(calibratedWhite: 0.16, alpha: 1) : NSColor(calibratedWhite: 0.93, alpha: 1)
        window.contentView = host
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.6))
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        appearance.performAsCurrentDrawingAppearance {
            host.cacheDisplay(in: host.bounds, to: bitmap)
        }
        try? bitmap.representation(using: .png, properties: [:])?.write(to: output)
        window.orderOut(nil)
    }
}

/// Approximates the native NSMenu around the hosted rows: menu material,
/// rounded corners and the standard text items below them.
private struct MenuChrome<Content: View>: View {
    let items: [(String, String?)]
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                if item.0 == "-" {
                    Divider().padding(.vertical, 5).padding(.horizontal, 10)
                } else {
                    HStack {
                        Text(item.0).font(.system(size: 13))
                        Spacer()
                        if let shortcut = item.1 {
                            Text(shortcut).font(.system(size: 13)).foregroundColor(.secondary)
                        }
                    }
                    .padding(.horizontal, 20)
                    .frame(height: 22)
                }
            }
        }
        .padding(.vertical, 5)
        .frame(width: NativeMenuLayout.width)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.96))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.12), lineWidth: 0.5))
        .padding(24)
    }
}

private struct MenuMock: View {
    let snapshots: [ProviderSnapshot]
    let dashboards: [String: ProviderDashboard]

    private var rows: [NativeMenuOverviewRow] {
        snapshots.map { snapshot -> NativeMenuOverviewRow in
            let dashboard = dashboards[snapshot.id] ?? DashboardParser.dashboard(snapshot: snapshot)
            let window = snapshot.headlineQuotaWindow
            let headline = dashboard.quotas.first { $0.title == snapshot.headlineQuotaLabel }
                ?? dashboard.quotas.first { $0.windowMinutes != nil && $0.windowMinutes == window?.windowMinutes }
                ?? dashboard.quotas.first
            return NativeMenuOverviewRow(id: snapshot.id, providerID: snapshot.provider, title: snapshot.displayName,
                                  account: snapshot.accountDisplayName, usedPercent: snapshot.headlineUsedPercent,
                                  quotaLabel: headline?.title ?? snapshot.headlineQuotaLabel, health: snapshot.serviceHealth,
                                  hasError: snapshot.error != nil, resetsAt: headline?.resetsAt,
                                  balanceText: dashboard.metrics.first { $0.id == "balance" && !DS.isPlaceholder($0) }?.value)
        }
    }

    var body: some View {
        MenuChrome(items: [
            ("-", nil), (L("Open All Provider Details…"), nil), ("-", nil),
            (L("Refresh Now"), "⌘R"), (L("Settings…"), "⌘,"), (L("Check for Updates…"), nil), ("-", nil),
            (L("Quit AIUsageBar"), "⌘Q"),
        ]) {
            NativeMenuHeaderView(title: "AIUsageBar", subtitle: L("Updated %@ · %d enabled", "18:05", snapshots.count),
                                 providerID: nil, health: snapshots.map(\.serviceHealth).max(), refreshing: false)
            Divider().padding(.vertical, 5).padding(.horizontal, 10)
            // The first row as it looks under the pointer.
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                NativeMenuProviderRowView(row: row, quotaPresentation: .remaining, showAccount: true,
                                          showStatus: true, highlighted: index == 0)
                    .background(index == 0
                                ? RoundedRectangle(cornerRadius: 4).fill(Color.accentColor).padding(.horizontal, 5)
                                : nil)
            }
        }
    }
}

private struct ProviderMenuMock: View {
    let snapshot: ProviderSnapshot
    let dashboard: ProviderDashboard

    var body: some View {
        MenuChrome(items: [
            ("-", nil), (L("Open Detailed Dashboard…"), nil), (L("Usage Dashboard"), nil), (L("Status Page"), nil),
            (L("Authentication & Accounts…"), nil), ("-", nil), (L("Refresh Now"), "⌘R"), (L("Settings…"), "⌘,"),
        ]) {
            NativeMenuHeaderView(title: snapshot.displayName,
                                 subtitle: [snapshot.accountDisplayName, dashboard.freshness()].compactMap { $0 }.joined(separator: " · "),
                                 providerID: snapshot.provider,
                                 health: snapshot.serviceHealth.isIncident ? nil : snapshot.serviceHealth, refreshing: false,
                                 planLabel: dashboard.planLabel ?? snapshot.planDisplayName)
            NativeMenuProviderCardView(snapshot: snapshot, dashboard: dashboard, showAccount: true, showMetrics: true,
                                       showResetTime: true, showStatus: true, quotaPresentation: .remaining)
        }
    }
}
