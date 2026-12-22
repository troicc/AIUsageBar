import Foundation

func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        fputs("Quota trend store regression failed: \(message)\n", stderr)
        exit(1)
    }
}

func sampledValues(_ source: String?) -> [Double] {
    guard let source = source,
          let data = source.data(using: String.Encoding.utf8),
          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let rows = root["localQuotaTrend"] as? [[String: Any]]
    else { return [] }
    return rows.compactMap { ($0["tokens"] as? NSNumber)?.doubleValue }
}

let directory = FileManager.default.temporaryDirectory
    .appendingPathComponent("AIUsageBar-five-hour-trend-\(UUID().uuidString)", isDirectory: true)
defer { try? FileManager.default.removeItem(at: directory) }

// Put the five-hour window in the secondary slot and give other windows larger
// percentages. The trend must follow the semantic 300-minute window (37%), not
// the maximum percentage (81%) and not the MCP/monthly quota (2%).
let snapshot = ProviderSnapshot(
    provider: "zai",
    version: nil,
    source: "api",
    status: nil,
    usage: UsageSnapshot(
        primary: RateWindow(usedPercent: 2, windowMinutes: 43200, resetsAt: nil),
        secondary: RateWindow(usedPercent: 37, windowMinutes: 300, resetsAt: nil),
        tertiary: RateWindow(usedPercent: 81, windowMinutes: 1440, resetsAt: nil),
        updatedAt: Date(),
        identity: nil,
        accountEmail: "first@example.com",
        accountOrganization: nil,
        loginMethod: nil),
    credits: nil,
    account: nil,
    plan: nil,
    error: nil,
    rawJSON: nil)

let secondAccountSnapshot = ProviderSnapshot(
    provider: "zai",
    version: nil,
    source: "api",
    status: nil,
    usage: UsageSnapshot(
        primary: RateWindow(usedPercent: 1, windowMinutes: 43200, resetsAt: nil),
        secondary: RateWindow(usedPercent: 64, windowMinutes: 300, resetsAt: nil),
        tertiary: nil,
        updatedAt: Date(),
        identity: nil,
        accountEmail: "second@example.com",
        accountOrganization: nil,
        loginMethod: nil),
    credits: nil,
    account: nil,
    plan: nil,
    error: nil,
    rawJSON: nil)

let start = Date(timeIntervalSince1970: 1_800_000_000)
let store = LocalQuotaTrendStore(storageDirectory: directory)
let first = store.record(snapshot: snapshot, now: start)
let secondAccountFirst = store.record(snapshot: secondAccountSnapshot, now: start)
let second = store.record(snapshot: snapshot, now: start.addingTimeInterval(600))
require(sampledValues(first) == [37], "first sample did not use the five-hour quota")
require(sampledValues(secondAccountFirst) == [64], "second provider account reused the first account trend")
require(sampledValues(second) == [37, 37], "spaced five-hour samples were not retained")
require(snapshot.id != secondAccountSnapshot.id, "account identity did not participate in snapshot ID")

let reloaded = LocalQuotaTrendStore(storageDirectory: directory)
let third = reloaded.record(snapshot: snapshot, now: start.addingTimeInterval(1200))
require(sampledValues(third) == [37, 37, 37], "persisted five-hour samples were not reloaded")
let outOfOrder = reloaded.record(snapshot: snapshot, now: start.addingTimeInterval(900))
require(sampledValues(outOfOrder) == [37, 37, 37], "out-of-order sample moved the trend backwards")
let secondAccountReloaded = reloaded.record(snapshot: secondAccountSnapshot, now: start.addingTimeInterval(1200))
require(sampledValues(secondAccountReloaded) == [64, 64], "reloaded trends leaked across provider accounts")

let historyURL = directory.appendingPathComponent("zai-five-hour-trend-v3.json")
let historyAttributes = try FileManager.default.attributesOfItem(atPath: historyURL.path)
if let permissions = historyAttributes[.posixPermissions] as? NSNumber {
    require(permissions.intValue & 0o777 == 0o600, "quota trend permissions are not 0600")
}

// Older payloads can omit windowMinutes. In that case only usage.primary is a
// valid fallback; secondary/MCP percentages must not take over the main trend.
let legacyDirectory = directory.appendingPathComponent("legacy", isDirectory: true)
let legacySnapshot = ProviderSnapshot(
    provider: "zai",
    version: nil,
    source: "api",
    status: nil,
    usage: UsageSnapshot(
        primary: RateWindow(usedPercent: 11, windowMinutes: nil, resetsAt: nil),
        secondary: RateWindow(usedPercent: 72, windowMinutes: nil, resetsAt: nil),
        tertiary: nil,
        updatedAt: Date(),
        identity: nil,
        accountEmail: nil,
        accountOrganization: nil,
        loginMethod: nil),
    credits: nil,
    account: nil,
    plan: nil,
    error: nil,
    rawJSON: nil)
let legacyStore = LocalQuotaTrendStore(storageDirectory: legacyDirectory)
require(sampledValues(legacyStore.record(snapshot: legacySnapshot, now: start)) == [11],
        "legacy payload did not fall back to the primary window")

print("Local z.ai five-hour quota trend regression tests passed.")

// Adaptive refresh runs every two minutes. The series must keep growing
// (anchors every ~5 minutes) while the newest point stays current.
let frequentDirectory = directory.appendingPathComponent("frequent", isDirectory: true)
let frequent = LocalQuotaTrendStore(storageDirectory: frequentDirectory)
var latest: String?
for step in 0...10 {
    latest = frequent.record(snapshot: snapshot, now: start.addingTimeInterval(TimeInterval(step * 120)))
}
let frequentCount = sampledValues(latest).count
require(frequentCount >= 4, "two-minute refreshes collapsed the trend to \(frequentCount) point(s)")
print("Quota trend store frequent-refresh regression passed.")

// Reset detection: a window that moves to a new reset time with lower usage
// counts as a reset; drift or rising usage does not.
func zaiSnapshot(_ used: Double, reset: Date?) -> ProviderSnapshot {
    ProviderSnapshot(provider: "zai", version: nil, source: "api", status: nil,
        usage: UsageSnapshot(primary: RateWindow(usedPercent: used, windowMinutes: 300, resetsAt: reset),
            secondary: nil, tertiary: nil, updatedAt: start, identity: nil,
            accountEmail: "first@example.com", accountOrganization: nil, loginMethod: nil),
        credits: nil, account: nil, plan: nil, error: nil, rawJSON: nil)
}
let windowEnd = start.addingTimeInterval(3600)
require(ProviderSnapshot.quotaDidReset(from: zaiSnapshot(92, reset: windowEnd),
                                       to: zaiSnapshot(3, reset: windowEnd.addingTimeInterval(5 * 3600))),
        "a new window with lower usage was not detected as a reset")
require(!ProviderSnapshot.quotaDidReset(from: zaiSnapshot(40, reset: windowEnd),
                                        to: zaiSnapshot(45, reset: windowEnd.addingTimeInterval(30))),
        "reset-time drift with rising usage was treated as a reset")
require(!ProviderSnapshot.quotaDidReset(from: zaiSnapshot(40, reset: windowEnd),
                                        to: zaiSnapshot(38, reset: windowEnd)),
        "a small correction inside the same window was treated as a reset")
require(ProviderSnapshot.quotaDidReset(from: zaiSnapshot(80, reset: nil), to: zaiSnapshot(10, reset: nil)),
        "a sharp drop without reset times was not detected")
require(ProviderSnapshot.quotaDidReset(from: zaiSnapshot(100, reset: windowEnd), to: zaiSnapshot(0, reset: windowEnd)),
        "a reset card (same reset time, usage back to zero) was not detected")
print("Quota reset detection regression passed.")

// Several windows of one length: each is compared with the one in its own place.
func pools(_ first: Double, _ second: Double, firstReset: Date, error: Bool = false) -> ProviderSnapshot {
    ProviderSnapshot(provider: "gemini", version: nil, source: "api", status: nil,
        usage: error ? nil : UsageSnapshot(primary: RateWindow(usedPercent: first, windowMinutes: 1440, resetsAt: firstReset),
            secondary: RateWindow(usedPercent: second, windowMinutes: 1440, resetsAt: windowEnd), tertiary: nil, updatedAt: start,
            identity: nil, accountEmail: "first@example.com", accountOrganization: nil, loginMethod: nil),
        credits: nil, account: nil, plan: nil, error: error ? ProviderError(message: "offline") : nil, rawJSON: nil)
}
let quiet = pools(60, 5, firstReset: windowEnd)
require(!ProviderSnapshot.quotaDidReset(from: quiet, to: quiet), "two unchanged windows of one length read as a reset")
require(ProviderSnapshot.quotaDidReset(from: quiet, to: pools(0, 5, firstReset: windowEnd.addingTimeInterval(86_400))),
        "a reset of one of two equal windows was missed")

// A failed reading names no account; the only one there is keeps its ID.
let failed = pools(0, 0, firstReset: windowEnd, error: true)
require(failed.id != quiet.id, "a failed reading has no account of its own")
require(ProviderSnapshot.keepingIdentity(of: [quiet], in: [failed])[0].id == quiet.id, "the account's ID was lost with a failed reading")
let otherAccount = ProviderSnapshot(provider: "gemini", version: nil, source: "api", status: nil, usage: nil, credits: nil,
    account: "second@example.com", plan: nil, error: nil, rawJSON: nil)
require(ProviderSnapshot.keepingIdentity(of: [quiet, otherAccount], in: [failed])[0].id == failed.id, "an ID was guessed between two accounts")
print("Equal-length windows and account identity regression passed.")
