import Foundation

@main
struct ClaudeQuotaHistoryRegression {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        let store = ClaudeQuotaHistoryStore(storageDirectory: directory)
        func snapshot(_ percent: Double, time: Date?, account: String? = "a@example.com", reset: Date? = nil,
                      source: String = "oauth", error: Bool = false, minutes: Double? = 300) -> ProviderSnapshot {
            ProviderSnapshot(provider: "claude", version: nil, source: source, status: nil,
                usage: UsageSnapshot(primary: RateWindow(usedPercent: percent, windowMinutes: minutes, resetsAt: reset),
                    secondary: RateWindow(usedPercent: 50, windowMinutes: 10080, resetsAt: nil), tertiary: nil,
                    updatedAt: time, identity: nil, accountEmail: account, accountOrganization: nil, loginMethod: nil),
                credits: nil, account: nil, plan: nil, error: error ? ProviderError(message: "offline") : nil, rawJSON: nil)
        }
        let end = start.addingTimeInterval(7200)
        let first = snapshot(20, time: start, reset: end)
        precondition(store.record(snapshot: first, now: start).count == 2)
        let secondTime = start.addingTimeInterval(600)
        let second = snapshot(30, time: secondTime, reset: end)
        let secondSeries = store.record(snapshot: second, now: secondTime)
        precondition(secondSeries[0].samples.count == 2)
        precondition(ClaudeQuotaSeries.connects(secondSeries[0].samples[0], secondSeries[0].samples[1]))
        precondition(store.record(snapshot: second, now: secondTime)[0].samples.count == 2, "repeat/enrichment must not sample twice")
        precondition(store.record(snapshot: first, now: secondTime)[0].samples.count == 2, "old response ignored")
        precondition(store.record(snapshot: snapshot(80, time: secondTime.addingTimeInterval(60), error: true), now: secondTime.addingTimeInterval(60))[0].samples.count == 2)
        precondition(store.record(snapshot: snapshot(80, time: nil), now: secondTime)[0].samples.count == 2)
        precondition(store.record(snapshot: snapshot(80, time: end), now: secondTime)[0].samples.count == 2, "future measurement ignored")
        precondition(store.record(snapshot: snapshot(80, time: secondTime, account: nil), now: secondTime).isEmpty)
        precondition(store.record(snapshot: snapshot(80, time: secondTime, account: "b@example.com"), now: secondTime)[0].samples.count == 1)
        precondition(store.record(snapshot: snapshot(80, time: secondTime, source: "web"), now: secondTime)[0].samples.count == 2, "same account across sources shares quota history")
        let reloaded = ClaudeQuotaHistoryStore(storageDirectory: directory)
        precondition(reloaded.record(snapshot: second, now: secondTime)[0].samples == secondSeries[0].samples)
        let fractionalTime = secondTime.addingTimeInterval(300.125)
        let fractional = snapshot(40, time: fractionalTime, reset: end.addingTimeInterval(0.125))
        let saved = reloaded.record(snapshot: fractional, now: fractionalTime)
        let again = ClaudeQuotaHistoryStore(storageDirectory: directory).record(snapshot: fractional, now: fractionalTime)
        precondition(saved == again && again[0].samples.count == 3, "fractional measurement deduplicates after reload")
        let file = directory.appendingPathComponent("claude-quota-history-v1.json")
        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        precondition((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        let data = try Data(contentsOf: file)
        let text = String(decoding: data, as: UTF8.self)
        precondition(!text.contains("example.com") && !text.contains("tokens") && !text.contains("cost"))
        precondition(snapshot(20, time: start, source: "admin-api").claudeSharedQuotaWindows.isEmpty)
        precondition(snapshot(20, time: start, minutes: 10080).claudeSharedQuotaWindows.count == 1, "weekly primary is never labeled 5 hours")
        precondition(snapshot(.infinity, time: start).claudeSharedQuotaWindows.count == 1)
        let before = secondSeries[0].samples.last!
        for after in [
            ClaudeQuotaSample(timestamp: secondTime.addingTimeInterval(60), usedPercent: 1, resetsAt: end),
            ClaudeQuotaSample(timestamp: secondTime.addingTimeInterval(60), usedPercent: 40, resetsAt: end.addingTimeInterval(3600)),
            ClaudeQuotaSample(timestamp: secondTime.addingTimeInterval(4000), usedPercent: 40, resetsAt: end),
            ClaudeQuotaSample(timestamp: end, usedPercent: 40, resetsAt: end),
        ] { precondition(!ClaudeQuotaSeries.connects(before, after), "reset/decrease/missing interval must break chart") }
        // Across a reset the chart drops at the old window's reset time and
        // rises from zero once the new window starts.
        func pair(_ next: ClaudeQuotaSample, after first: ClaudeQuotaSample = before) -> ClaudeQuotaSeries {
            ClaudeQuotaSeries(id: "five-hour", title: "5 hours", samples: [first, next])
        }
        let crossed = pair(ClaudeQuotaSample(timestamp: end.addingTimeInterval(4000), usedPercent: 5,
                                             resetsAt: end.addingTimeInterval(18400)))
        precondition(crossed.reset(before: 1)?.end == end && crossed.reset(before: 1)?.start == end.addingTimeInterval(400)
                     && crossed.hasReset(before: 1), "drop at the old reset, rise from the new window's start")
        precondition(pair(ClaudeQuotaSample(timestamp: secondTime.addingTimeInterval(4000), usedPercent: 40, resetsAt: end))
            .reset(before: 1) == nil, "same window has no reset")
        // A reading taken seconds after its own reset still shows the old
        // window; the next window must still start from zero, not join it.
        let stale = ClaudeQuotaSample(timestamp: end.addingTimeInterval(25), usedPercent: 67, resetsAt: end)
        let afterStale = pair(ClaudeQuotaSample(timestamp: end.addingTimeInterval(2800), usedPercent: 10,
                                                resetsAt: end.addingTimeInterval(18000)), after: stale)
        precondition(afterStale.reset(before: 1)?.end == stale.timestamp && afterStale.reset(before: 1)?.start == stale.timestamp
                     && afterStale.hasReset(before: 1), "a stale reading is followed by a drop to zero")
        // An idle account reports no window; a window starting after that
        // stays at zero until it starts, and is not marked as a reset.
        let idle = ClaudeQuotaSample(timestamp: end, usedPercent: 0, resetsAt: nil)
        let woke = pair(ClaudeQuotaSample(timestamp: end.addingTimeInterval(7200), usedPercent: 4,
                                          resetsAt: end.addingTimeInterval(7200 + 16200)), after: idle)
        precondition(woke.reset(before: 1)?.start == end.addingTimeInterval(5400) && !woke.hasReset(before: 1),
                     "a window after idle rises from its own start without a reset marker")
        let gapSeries = ClaudeQuotaSeries(id: "weekly", title: "Weekly", samples: [
            ClaudeQuotaSample(timestamp: secondTime, usedPercent: 50, resetsAt: end),
            ClaudeQuotaSample(timestamp: secondTime.addingTimeInterval(1800), usedPercent: 51, resetsAt: end),
            ClaudeQuotaSample(timestamp: secondTime.addingTimeInterval(20000), usedPercent: 55, resetsAt: end),
        ])
        precondition(gapSeries.recordedSpans(maxGap: 3600) == [
            DateInterval(start: secondTime, end: secondTime.addingTimeInterval(1800)),
            DateInterval(start: secondTime.addingTimeInterval(20000), duration: 0),
        ], "recorded stretches split at gaps over an hour")
        precondition(gapSeries.recordedSpans(maxGap: 86400).count == 1, "a month view only splits at long gaps")
        precondition(gapSeries.within(DateInterval(start: secondTime.addingTimeInterval(1000), duration: 1000)).samples == gapSeries.samples,
                     "a scrolled range keeps the nearest reading on each side")
        precondition(gapSeries.within(DateInterval(start: secondTime.addingTimeInterval(1800), duration: 60)).samples
                     == Array(gapSeries.samples[0...2]) &&
                     gapSeries.within(DateInterval(start: secondTime.addingTimeInterval(30000), duration: 60)).samples
                     == [gapSeries.samples[2]], "range edges are inclusive; past the end keeps the last reading")
        precondition(ClaudeQuotaSeries.longGap(over: DateInterval(start: secondTime, duration: 86400)) == 3600 &&
                     ClaudeQuotaSeries.longGap(over: DateInterval(start: secondTime, duration: 30 * 86400)) == 15 * 3600)
        let dense = ClaudeQuotaSeries(id: "weekly", title: "Weekly", samples: (0..<100).map {
            ClaudeQuotaSample(timestamp: secondTime.addingTimeInterval(Double($0) * 60), usedPercent: Double($0) / 4, resetsAt: end)
        })
        let thin = dense.thinned(bucket: 600)
        precondition(thin.samples.count == 11 && thin.samples.last == dense.samples.last, "thinning keeps one per bucket and the latest")
        // Billing cycle: the subscription month containing now, rolled from any anchor.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        func day(_ text: String) -> Date { ISO8601DateFormatter().date(from: text + "T00:00:00Z")! }
        let today = day("2026-10-12").addingTimeInterval(3600)
        for anchor in ["2026-10-14", "2026-08-14", "2027-01-14"] {
            precondition(ClaudeQuotaSeries.billingCycle(now: today, anchor: day(anchor), calendar: utc)
                == DateInterval(start: day("2026-09-14"), end: day("2026-10-14")), "cycle from \(anchor)")
        }
        // From the 31st: each month's last day, never drifting to the 28th.
        func at(_ year: Int, _ month: Int, _ day: Int) -> Date { utc.date(from: DateComponents(year: year, month: month, day: day))! }
        for (now, from, to) in [(at(2027, 2, 10), at(2027, 1, 31), at(2027, 2, 28)), (at(2027, 3, 29), at(2027, 2, 28), at(2027, 3, 31)),
                                (at(2027, 4, 30), at(2027, 4, 30), at(2027, 5, 31)), (at(2026, 11, 15), at(2026, 10, 31), at(2026, 11, 30))] {
            precondition(ClaudeQuotaSeries.billingCycle(now: now, anchor: at(2027, 1, 31), calendar: utc) == DateInterval(start: from, end: to),
                         "a subscription on the 31st, as of \(now)")
        }
        precondition(ClaudeQuotaSeries.billingCycle(now: today, anchor: nil, calendar: utc)
            == DateInterval(start: today.addingTimeInterval(-30 * 86400), end: today), "no subscription date: last 30 days")
        let yearLater = reloaded.record(snapshot: second, now: start.addingTimeInterval(400 * 86400))
        precondition(yearLater.map(\.id) == ["five-hour", "weekly"] && yearLater[0].samples == saved[0].samples,
                     "history is kept indefinitely; the view picks the range")
        // Corrupt storage must remain recoverable, not overwritten by new observations.
        try Data("broken".utf8).write(to: file)
        let broken = ClaudeQuotaHistoryStore(storageDirectory: directory)
        _ = broken.record(snapshot: first, now: start)
        precondition(broken.persistenceError != nil && (try! Data(contentsOf: file)) == Data("broken".utf8))
        // The history files are read and written directly instead of through the
        // JSON coders; they must stay the same files. Each side reads what the
        // other writes, across leap days, month ends and odd keys and values.
        func legacyEncode(_ accounts: QuotaHistoryFile.Accounts) throws -> Data {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys]
            return try encoder.encode(accounts)
        }
        func legacyDecode(_ data: Data) throws -> QuotaHistoryFile.Accounts {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(QuotaHistoryFile.Accounts.self, from: data)
        }
        var times: [TimeInterval] = [0, 1, 59, 86_399, 86_400, 951_782_399, 951_782_400, 951_868_800, 1_078_012_800,
                                     1_709_164_800, 1_709_251_199, 1_735_689_599, 1_735_689_600, 4_107_542_399,
                                     253_402_300_799]
        for step in 0..<1500 { times.append(Double(step) * 2_750_003 + Double(step % 7) * 86_400) }
        let percents: [Double] = [0, 1, 12, 37.5, 12.3, 0.1 + 0.2, 1e-5, 99.99, 100, 5.1288783550262451, 0.0088393688201904297]
        var manyLanes: [String: [ClaudeQuotaSample]] = [:]
        manyLanes["five-hour"] = times.enumerated().map { index, time in
            ClaudeQuotaSample(timestamp: Date(timeIntervalSince1970: time), usedPercent: percents[index % percents.count],
                              resetsAt: index % 3 == 0 ? nil : Date(timeIntervalSince1970: min(time + 18_000, 253_402_300_799)))
        }
        manyLanes["gemini/pro::weekly"] = [ClaudeQuotaSample(timestamp: start, usedPercent: 5, resetsAt: nil)]
        manyLanes["empty"] = []
        let manyAccounts: QuotaHistoryFile.Accounts = ["a1": manyLanes, "引号\"和\\斜杠": ["weekly": manyLanes["five-hour"]!], "none": [:]]
        let written = QuotaHistoryFile.plainEncode(manyAccounts)!
        precondition(try! legacyDecode(written) == manyAccounts, "earlier builds read the files written now")
        precondition(QuotaHistoryFile.plainDecode(try! legacyEncode(manyAccounts)) == manyAccounts,
                     "the files earlier builds wrote are read the same")
        precondition(QuotaHistoryFile.plainDecode(written) == manyAccounts && (try! QuotaHistoryFile.decode(written)) == manyAccounts
                     && (try! QuotaHistoryFile.encode(manyAccounts)) == written)
        precondition(QuotaHistoryFile.plainEncode([:]) == Data("{}".utf8) && QuotaHistoryFile.plainDecode(Data("{}".utf8)) == [:])
        // Anything not in the plain form is left to the coders: read, or refused, exactly as before.
        func entry(_ fields: String) -> Data { Data("{\"a\":{\"weekly\":[{\(fields)}]}}".utf8) }
        let notPlain = [
            entry("\"timestamp\":\"2026-12-01T05:37:38.500Z\",\"usedPercent\":1"),
            entry("\"timestamp\":\"2026-12-01T13:37:38+08:00\",\"usedPercent\":1"),
            entry("\"timestamp\":\"2026-02-30T00:00:00Z\",\"usedPercent\":1"),
            entry("\"timestamp\":\"2026-12-01T24:00:00Z\",\"usedPercent\":1"),
            entry("\"timestamp\":\"1969-12-31T23:59:59Z\",\"usedPercent\":1"),
            entry("\"timestamp\":\"2026-12-01T05:37:38Z\",\"usedPercent\":1,\"resetsAt\":null"),
            entry("\"timestamp\":\"2026-12-01T05:37:38Z\",\"usedPercent\":true"),
            entry("\"timestamp\":\"2026-12-01T05:37:38Z\",\"usedPercent\":\"1\""),
            entry("\"timestamp\":\"2026-12-01T05:37:38Z\""),
            entry("\"usedPercent\":1"),
            entry("\"timestamp\":786_000_000,\"usedPercent\":1".replacingOccurrences(of: "_", with: "")),
            Data("{\"a\":{\"weekly\":{}}}".utf8), Data("{\"a\":[]}".utf8), Data("[]".utf8), Data("broken".utf8), Data(),
        ]
        for data in notPlain {
            precondition(QuotaHistoryFile.plainDecode(data) == nil, "not plain: \(String(decoding: data, as: UTF8.self))")
            precondition((try? QuotaHistoryFile.decode(data)) == (try? legacyDecode(data)),
                         "read or refused as before: \(String(decoding: data, as: UTF8.self))")
        }
        precondition(notPlain.contains { (try? QuotaHistoryFile.decode($0)) != nil }
                     && notPlain.contains { (try? QuotaHistoryFile.decode($0)) == nil }, "both kinds are covered")
        let halfSecond: QuotaHistoryFile.Accounts = ["a": ["weekly": [
            ClaudeQuotaSample(timestamp: Date(timeIntervalSince1970: 1_800_000_000.5), usedPercent: 1, resetsAt: nil)]]]
        precondition(QuotaHistoryFile.plainEncode(halfSecond) == nil
                     && (try! QuotaHistoryFile.encode(halfSecond)) == (try! legacyEncode(halfSecond)))
        let notANumber: QuotaHistoryFile.Accounts = ["a": ["weekly": [
            ClaudeQuotaSample(timestamp: start, usedPercent: .nan, resetsAt: nil)]]]
        precondition(QuotaHistoryFile.plainEncode(notANumber) == nil && (try? QuotaHistoryFile.encode(notANumber)) == nil
                     && (try? legacyEncode(notANumber)) == nil, "a value JSON cannot hold is refused as before")
        print("PASS | Quota history files: read and written directly, the same files as the JSON coders'")
        // Attribution: rises during local Claude Code activity count as
        // Claude Code; rises with no local activity count as other devices.
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let reset = t0.addingTimeInterval(4 * 3600)
        let attributionSeries = ClaudeQuotaSeries(id: "five-hour", title: "5 hours", samples: [
            ClaudeQuotaSample(timestamp: t0, usedPercent: 10, resetsAt: reset),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(600), usedPercent: 25, resetsAt: reset),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(1200), usedPercent: 31, resetsAt: reset),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(1800), usedPercent: 31, resetsAt: reset),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(9000), usedPercent: 50, resetsAt: reset),
        ])
        let activeMinute = Int(t0.addingTimeInterval(300).timeIntervalSince1970 / 60)
        let attributed = attributionSeries.attributed(activeMinutes: [activeMinute])
        precondition(abs(attributed.claudeCodePoints - 15) < 0.001, "rise with local activity is Claude Code")
        precondition(abs(attributed.otherDevicePoints - 6) < 0.001, "rise without local activity is other devices")
        precondition(attributed.sources[t0.addingTimeInterval(600)] == .claudeCode)
        precondition(attributed.sources[t0.addingTimeInterval(1200)] == .otherDevices)
        precondition(attributed.sources[t0.addingTimeInterval(9000)] == nil, "gaps over an hour are not attributed")
        let slackMinute = Int(t0.addingTimeInterval(1200 - 120).timeIntervalSince1970 / 60)
        precondition(attributionSeries.attributed(activeMinutes: [slackMinute])
            .sources[t0.addingTimeInterval(1800)] == nil, "flat intervals are not attributed")
        print("PASS | Claude shared quota: identity/source isolation, timestamps, resets, gaps, persistence and token separation")
        let drifted = ClaudeQuotaSample(timestamp: t0.addingTimeInterval(600), usedPercent: 12, resetsAt: reset.addingTimeInterval(37))
        precondition(ClaudeQuotaSeries.connects(attributionSeries.samples[0], drifted), "seconds of reset drift stay one window")
        // Reset markers sit at the new window's start (reset time minus the
        // window length), not at the first sample observed after the reset.
        let newReset = t0.addingTimeInterval(12 * 3600)
        let resetSeries = ClaudeQuotaSeries(id: "five-hour", title: "5 hours", samples: [
            ClaudeQuotaSample(timestamp: t0, usedPercent: 40, resetsAt: reset),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(8 * 3600), usedPercent: 3, resetsAt: newReset),
        ])
        precondition(resetSeries.windowStart(at: 1) == t0.addingTimeInterval(7 * 3600), "window start is reset minus 5 h")
        let earlySample = ClaudeQuotaSeries(id: "five-hour", title: "5 hours", samples: [
            ClaudeQuotaSample(timestamp: t0, usedPercent: 40, resetsAt: reset),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(600), usedPercent: 3, resetsAt: newReset),
        ])
        precondition(earlySample.windowStart(at: 1) == t0.addingTimeInterval(600), "window start never follows its sample")
        let lateReset = ClaudeQuotaSeries(id: "five-hour", title: "5 hours", samples: [
            ClaudeQuotaSample(timestamp: t0, usedPercent: 40, resetsAt: reset),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(3600), usedPercent: 3, resetsAt: t0.addingTimeInterval(2 * 3600)),
        ])
        precondition(lateReset.windowStart(at: 1) == t0, "window start never precedes the previous sample")
        precondition(ClaudeQuotaSeries(id: "other", title: "Other", samples: resetSeries.samples)
            .windowStart(at: 1) == resetSeries.samples[1].timestamp, "unknown window falls back to the sample")
        // Weekly windows and how many full 5-hour windows one holds. Both
        // lanes are read at the same times.
        let weekEnd = t0.addingTimeInterval(7 * 86400)
        var fiveHourSamples: [ClaudeQuotaSample] = [], weeklySamples: [ClaudeQuotaSample] = []
        for hour in 0..<20 {
            // Each 5-hour window is used up (0 → 100) and adds 25 weekly points.
            let time = t0.addingTimeInterval(Double(hour) * 3600)
            let window = Double(hour / 5), step = Double(hour % 5)
            fiveHourSamples.append(ClaudeQuotaSample(timestamp: time, usedPercent: step * 25,
                                                     resetsAt: t0.addingTimeInterval((window + 1) * 5 * 3600)))
            weeklySamples.append(ClaudeQuotaSample(timestamp: time, usedPercent: min(100, window * 25 + step * 6.25),
                                                   resetsAt: weekEnd))
        }
        let fiveHourLane = ClaudeQuotaSeries(id: "five-hour", title: "5 hours", samples: fiveHourSamples)
        let weeklyLane = ClaudeQuotaSeries(id: "weekly", title: "Weekly", samples: weeklySamples)
        let weekCycles = weeklyLane.cycles()
        precondition(weekCycles.count == 1 && weekCycles[0].interval == DateInterval(start: t0, end: weekEnd)
                     && weekCycles[0].exhausted == [DateInterval(start: t0.addingTimeInterval(19 * 3600), end: weekEnd)],
                     "one weekly window, used up from its 20th hour to its reset")
        // A reset card starts the week over with the same reset time: the
        // line drops to zero there and a new weekly window begins.
        let card = ClaudeQuotaSeries(id: "weekly", title: "Weekly", samples: [
            ClaudeQuotaSample(timestamp: t0, usedPercent: 100, resetsAt: weekEnd),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(120), usedPercent: 0, resetsAt: weekEnd.addingTimeInterval(60)),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(3600), usedPercent: 13, resetsAt: weekEnd),
        ])
        precondition(card.reset(before: 1).map { $0.end == t0 && $0.start == t0 } == true && card.hasReset(before: 1)
                     && card.reset(before: 2) == nil, "a reset card is a reset at the last full reading")
        precondition(card.consumedPoints(in: DateInterval(start: t0, end: weekEnd)) == 13, "consumption restarts from zero")
        let cardCycles = card.cycles()
        precondition(cardCycles.map(\.interval) == [DateInterval(start: weekEnd.addingTimeInterval(-7 * 86400), end: t0),
                                                    DateInterval(start: t0, end: weekEnd)]
                     && cardCycles[0].exhausted == [DateInterval(start: t0, duration: 0)] && cardCycles[1].exhausted.isEmpty,
                     "the card ends one weekly window and begins the next")
        // Both halves still belong to the one week the server counts: the
        // week shown is that whole window, not the days since the card.
        let wholeWeek = DateInterval(start: weekEnd.addingTimeInterval(-7 * 86400), end: weekEnd)
        precondition(cardCycles.allSatisfy { $0.window == wholeWeek }, "a card does not change the window the cycles lie in")
        precondition(weekCycles[0].window == weekCycles[0].interval && weekCycles[0].evenPercentAtEnd == 100,
                     "without a card a cycle is its whole window")
        // A card used 5 days in: an even pace through the first allowance had
        // reached 5/7 when it was cut short; the second runs from zero to 100.
        let lateCard = ClaudeQuotaSeries(id: "weekly", title: "Weekly", samples: [
            ClaudeQuotaSample(timestamp: t0, usedPercent: 10, resetsAt: weekEnd),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(5 * 86400), usedPercent: 100, resetsAt: weekEnd),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(5 * 86400 + 300), usedPercent: 0, resetsAt: weekEnd),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(5 * 86400 + 3600), usedPercent: 4, resetsAt: weekEnd),
        ]).cycles()
        precondition(lateCard.count == 2 && abs(lateCard[0].evenPercentAtEnd - 500.0 / 7) < 1e-9
                     && lateCard[1].evenPercentAtEnd == 100 && lateCard[1].window == DateInterval(start: t0, end: weekEnd),
                     "the even pace of a cut-short cycle aims at the window's reset")
        // A reset card on the 5-hour window moves its reset time instead: the
        // new window is said to begin before the old one's reset, even a
        // little before the last reading that still showed the old one
        // (12/1: 75% at 13:32 with a reset at 14:09, then 2% at 13:37 with a
        // reset at 18:19). The old window ends where the new one takes over,
        // so the two share no time and the old one is as wide as it lasted.
        func minute(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }
        let moved = ClaudeQuotaSeries(id: "five-hour", title: "5 hours", samples: [
            ClaudeQuotaSample(timestamp: minute(40), usedPercent: 1, resetsAt: minute(300)),
            ClaudeQuotaSample(timestamp: minute(264), usedPercent: 75, resetsAt: minute(300)),
            // A card: begins at 252, before the reading at 264.
            ClaudeQuotaSample(timestamp: minute(270), usedPercent: 2, resetsAt: minute(552)),
            ClaudeQuotaSample(timestamp: minute(438), usedPercent: 100, resetsAt: minute(552)),
            // Another: begins at 450, between the two readings.
            ClaudeQuotaSample(timestamp: minute(456), usedPercent: 0, resetsAt: minute(750)),
            ClaudeQuotaSample(timestamp: minute(600), usedPercent: 40, resetsAt: minute(750)),
            // Still read after its reset, and the next begins a minute "before" it.
            ClaudeQuotaSample(timestamp: minute(756), usedPercent: 40, resetsAt: minute(750)),
            ClaudeQuotaSample(timestamp: minute(762), usedPercent: 1, resetsAt: minute(1049)),
        ]).cycles()
        precondition(moved.map(\.interval) == [DateInterval(start: minute(0), end: minute(264)),
                                               DateInterval(start: minute(264), end: minute(450)),
                                               DateInterval(start: minute(450), end: minute(750)),
                                               DateInterval(start: minute(750), end: minute(1049))],
                     "a 5-hour window replaced by a reset card ends where the next begins")
        precondition(moved.map(\.window) == [DateInterval(start: minute(0), end: minute(300)),
                                             DateInterval(start: minute(252), end: minute(552)),
                                             DateInterval(start: minute(450), end: minute(750)),
                                             DateInterval(start: minute(749), end: minute(1049))]
                     && moved.map(\.peakPercent) == [75, 100, 40, 1]
                     && moved[1].exhausted == [DateInterval(start: minute(438), end: minute(450))]
                     && moved[2].exhausted.isEmpty,
                     "the windows keep their own reset times, and a used-up stretch stops with its window")
        // An unused window's reset rolls on with every reading (Antigravity):
        // nothing was replaced, so each is left whole.
        let rolling = ClaudeQuotaSeries(id: "five-hour", title: "5 hours", samples: [
            ClaudeQuotaSample(timestamp: minute(0), usedPercent: 0, resetsAt: minute(300)),
            ClaudeQuotaSample(timestamp: minute(30), usedPercent: 0, resetsAt: minute(330)),
            ClaudeQuotaSample(timestamp: minute(60), usedPercent: 3, resetsAt: minute(354)),
        ]).cycles()
        precondition(rolling.map(\.interval) == [DateInterval(start: minute(0), end: minute(300)),
                                                 DateInterval(start: minute(30), end: minute(330)),
                                                 DateInterval(start: minute(54), end: minute(354))],
                     "an unused window with a rolling reset is not cut short")
        // Readings whose reset time could not be read: usage, but no reset
        // time (an idle account reports neither). They go with their
        // neighbors: when the reset time is read again the line carries on
        // instead of dropping to zero and starting over, and what was used
        // is not counted a second time.
        let unread = ClaudeQuotaSeries(id: "five-hour", title: "5 hours", samples: [
            ClaudeQuotaSample(timestamp: minute(0), usedPercent: 0, resetsAt: nil),
            ClaudeQuotaSample(timestamp: minute(30), usedPercent: 40, resetsAt: nil),
            ClaudeQuotaSample(timestamp: minute(60), usedPercent: 100, resetsAt: nil),
            ClaudeQuotaSample(timestamp: minute(90), usedPercent: 8, resetsAt: nil),
            ClaudeQuotaSample(timestamp: minute(120), usedPercent: 65, resetsAt: nil),
            ClaudeQuotaSample(timestamp: minute(130), usedPercent: 67, resetsAt: minute(370)),
            ClaudeQuotaSample(timestamp: minute(140), usedPercent: 70, resetsAt: nil),
            ClaudeQuotaSample(timestamp: minute(150), usedPercent: 72, resetsAt: minute(370)),
        ])
        precondition([1, 2, 4, 5, 6, 7].allSatisfy { unread.reset(before: $0) == nil && !unread.hasReset(before: $0) },
                     "the line carries on where the reset time comes and goes")
        precondition(unread.reset(before: 3).map { $0.end == minute(60) && $0.start == minute(60) } == true && unread.hasReset(before: 3),
                     "starting over is still a reset, and marked as one")
        precondition(ClaudeQuotaSeries.connects(unread.samples[4], unread.samples[5])
                     && ClaudeQuotaSeries.connects(unread.samples[5], unread.samples[6]), "consumption is drawn across")
        precondition(unread.windowConsumptions() == [0, 40, 60, 8, 57, 2, 3, 2]
                     && unread.consumedPoints(in: DateInterval(start: minute(0), end: minute(150))) == 172,
                     "nothing is counted twice")
        precondition(unread.cycles().map(\.interval) == [DateInterval(start: minute(70), end: minute(370))]
                     && unread.cycles()[0].usedPercent == 72, "the window is known from the readings that have its reset time")
        // The neighbor's window decides when it can: a reading taken before
        // that window began, or after it ended, was of another one.
        let tooEarly = ClaudeQuotaSeries(id: "five-hour", title: "5 hours", samples: [
            ClaudeQuotaSample(timestamp: minute(0), usedPercent: 10, resetsAt: nil),
            ClaudeQuotaSample(timestamp: minute(20), usedPercent: 12, resetsAt: minute(310)),
        ])
        precondition(tooEarly.reset(before: 1).map { $0.end == minute(10) && $0.start == minute(10) } == true
                     && tooEarly.hasReset(before: 1) && tooEarly.windowConsumptions() == [0, 12],
                     "a reading from before the window began belongs to the one before")
        let tooLate = ClaudeQuotaSeries(id: "five-hour", title: "5 hours", samples: [
            ClaudeQuotaSample(timestamp: minute(0), usedPercent: 50, resetsAt: minute(10)),
            ClaudeQuotaSample(timestamp: minute(20), usedPercent: 55, resetsAt: nil),
        ])
        precondition(tooLate.reset(before: 1).map { $0.end == minute(10) && $0.start == minute(20) } == true
                     && tooLate.windowConsumptions() == [0, 55], "a reading after the window ended belongs to the next")
        let inside = ClaudeQuotaSeries(id: "five-hour", title: "5 hours", samples: [
            ClaudeQuotaSample(timestamp: minute(0), usedPercent: 50, resetsAt: minute(100)),
            ClaudeQuotaSample(timestamp: minute(20), usedPercent: 55, resetsAt: nil),
            ClaudeQuotaSample(timestamp: minute(40), usedPercent: 0, resetsAt: nil),
        ])
        precondition(inside.reset(before: 1) == nil && inside.reset(before: 2) != nil && inside.windowConsumptions() == [0, 5, 0],
                     "inside the window it carries on; an idle reading (no usage, no reset time) still ends it")
        let corrected = ClaudeQuotaSeries(id: "weekly", title: "Weekly", samples: [
            ClaudeQuotaSample(timestamp: t0, usedPercent: 40, resetsAt: weekEnd),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(120), usedPercent: 38, resetsAt: weekEnd),
        ])
        precondition(corrected.reset(before: 1) == nil && corrected.cycles().count == 1, "a small correction is not a reset")
        // Usage handed back within a window (14% → 2%, the reset time
        // unchanged): not a reset, but what is used afterwards is new
        // consumption. A point of wavering still counts nothing.
        let refunded = ClaudeQuotaSeries(id: "weekly", title: "Weekly", samples: [
            ClaudeQuotaSample(timestamp: t0, usedPercent: 0, resetsAt: weekEnd),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(600), usedPercent: 14, resetsAt: weekEnd),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(1200), usedPercent: 13, resetsAt: weekEnd.addingTimeInterval(-60)),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(1800), usedPercent: 2, resetsAt: weekEnd),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(2400), usedPercent: 9, resetsAt: weekEnd),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(3000), usedPercent: 8, resetsAt: weekEnd),
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(3600), usedPercent: 15, resetsAt: weekEnd),
        ])
        precondition(refunded.windowConsumptions() == [0, 14, 0, 0, 7, 0, 6], "consumption counts on from the refunded level")
        precondition(refunded.consumedPoints(in: DateInterval(start: t0, end: weekEnd)) == 27
                     && (1..<refunded.samples.count).allSatisfy { refunded.reset(before: $0) == nil }
                     && refunded.cycles().count == 1, "a refund is neither a reset nor a new cycle")
        precondition(ClaudeQuotaSeries.handedBack(refunded.samples[2], refunded.samples[3])
                     && !ClaudeQuotaSeries.handedBack(refunded.samples[1], refunded.samples[2])
                     && !ClaudeQuotaSeries.restartedEarly(refunded.samples[2], refunded.samples[3]))
        let allowance = ClaudeQuotaSeries.fiveHourWindowsPerWeek(fiveHour: fiveHourLane, weekly: weeklyLane,
                                                                 now: t0.addingTimeInterval(20 * 3600))!
        let lastWeekly = weeklySamples.last!.usedPercent
        precondition(abs(allowance.perWeek - (fiveHourLane.consumedPoints(in: weekCycles[0].interval) / lastWeekly)) < 0.001
                     && allowance.fromCurrent, "per week compares the two lanes' consumption")
        precondition(abs(allowance.remaining - (100 - lastWeekly) / 100 * allowance.perWeek) < 0.001)
        precondition(ClaudeQuotaSeries.fiveHourWindowsPerWeek(fiveHour: fiveHourLane, weekly: ClaudeQuotaSeries(
            id: "weekly", title: "Weekly", samples: Array(weeklySamples.prefix(3))), now: t0.addingTimeInterval(3 * 3600)) == nil,
                     "too little weekly use gives no estimate")
        // Insights: pace against an even pace and the projected run-out.
        let paceWeekEnd = t0.addingTimeInterval(7 * 86400)
        let paced = ClaudeQuotaSeries(id: "weekly", title: "Weekly", samples: (0...24).map {
            ClaudeQuotaSample(timestamp: t0.addingTimeInterval(Double($0) * 3600), usedPercent: Double($0), resetsAt: paceWeekEnd)
        })
        let paceNow = t0.addingTimeInterval(24 * 3600)
        let pace = paced.pace(now: paceNow, lookback: 86400)!
        precondition(abs(pace.ratePerHour - 1) < 0.001 && abs(pace.evenPercent - 100.0 / 7) < 0.001 && abs(pace.ahead - (24 - 100.0 / 7)) < 0.001,
                     "one point an hour is ahead of an even week")
        precondition(pace.runsOutAt == paceNow.addingTimeInterval(76 * 3600) && pace.isMeasured, "runs out 76 hours later")
        precondition(paced.pace(now: t0.addingTimeInterval(3600), lookback: 86400)?.isMeasured == false,
                     "an hour-old window is too young to project")
        // Quota size: a clear drop in 5-hour windows per week is found where it happened.
        var calendarUTC = Calendar(identifier: .gregorian)
        calendarUTC.timeZone = TimeZone(identifier: "UTC")!
        let points = (0..<10).map { day in
            QuotaScaleTrend.Point(day: t0.addingTimeInterval(Double(day) * 86400), windowsPerWeek: day < 5 ? 12 : 4.5)
        }
        let found = ClaudeQuotaInsights.shift(in: points)!
        precondition(found.day == points[5].day && found.before == 12 && found.after == 4.5 && found.change < -0.6)
        precondition(ClaudeQuotaInsights.shift(in: points.map {
            QuotaScaleTrend.Point(day: $0.day, windowsPerWeek: 5 + ($0.day.timeIntervalSince(t0) / 86400).truncatingRemainder(dividingBy: 2) * 0.4)
        }) == nil, "noise is not a change")
        let trend = ClaudeQuotaInsights.scaleTrend(fiveHour: fiveHourLane, weekly: weeklyLane, calendar: calendarUTC)
        precondition(trend.points.count == 2 && trend.points.allSatisfy { abs($0.windowsPerWeek - 4) < 0.001 },
                     "daily windows per week, split at midnight")
        // Habits: busiest hours and how long a full 5-hour window lasts.
        let habits = ClaudeQuotaInsights.habits(fiveHour: fiveHourLane, now: t0.addingTimeInterval(20 * 3600), calendar: calendarUTC)
        precondition(abs(habits.grid.flatMap { $0 }.reduce(0, +) - 400) < 0.001, "every point lands in the grid")
        precondition(habits.windowsUsed == 4 && habits.windowsUsedUp == 4 && habits.drainTime == 4 * 3600,
                     "each window was used up four hours in")
        precondition(habits.peakHours.count == 2, "two busiest hours")
        // Rhythm: a point an hour from 9:00 to 21:00, nothing overnight. The
        // forecast stays flat through the night and runs out that evening,
        // not at the next midnight as the straight day-rate line would.
        let day0 = calendarUTC.startOfDay(for: t0)
        let rhythmWeekEnd = day0.addingTimeInterval(7 * 86400)
        let daytime = ClaudeQuotaSeries(id: "weekly", title: "Weekly", samples: (0...96).map { hour in
            let done = (0..<hour).filter { (9..<21).contains($0 % 24) }.count
            return ClaudeQuotaSample(timestamp: day0.addingTimeInterval(Double(hour) * 3600),
                                     usedPercent: 40 + Double(done), resetsAt: rhythmWeekEnd)
        })
        let rhythmNow = day0.addingTimeInterval(4 * 86400)
        let rhythm = QuotaUsageRhythm.make(from: daytime, now: rhythmNow, calendar: calendarUTC)!
        precondition(rhythm.isQuiet(at: day0.addingTimeInterval(4 * 3600)) && !rhythm.isQuiet(at: day0.addingTimeInterval(12 * 3600))
                     && abs(rhythm.rate(at: day0.addingTimeInterval(12.5 * 3600)) - 1) < 0.001, "nights are quiet, days a point an hour")
        precondition(QuotaUsageRhythm.make(from: daytime, now: day0.addingTimeInterval(2 * 86400), calendar: calendarUTC) == nil,
                     "two days are too few for a rhythm")
        let shaped = daytime.pace(now: rhythmNow, lookback: 86400, rhythm: rhythm)!
        precondition(shaped.followsRhythm && abs(shaped.rhythmScale - 1) < 0.001, "the last day matches the rhythm")
        precondition(shaped.forecast.first { $0.date == rhythmNow.addingTimeInterval(9 * 3600) }.map { abs($0.percent - 88) < 0.001 } == true,
                     "flat through the night")
        precondition(shaped.runsOutAt == rhythmNow.addingTimeInterval(21 * 3600) && shaped.forecast.last?.percent == 100,
                     "runs out at 21:00, after twelve daytime hours")
        precondition(daytime.pace(now: rhythmNow, lookback: 86400)?.runsOutAt == rhythmNow.addingTimeInterval(24 * 3600),
                     "the straight line spreads the day's rate over the night")
        precondition(abs(shaped.projectedPercent(at: rhythmNow.addingTimeInterval(9 * 3600), now: rhythmNow) - 88) < 0.001
                     && abs(shaped.projectedPercent(at: rhythmNow.addingTimeInterval(9.5 * 3600), now: rhythmNow) - 88.5) < 0.001
                     && shaped.projectedPercent(at: rhythmWeekEnd, now: rhythmNow) == 100, "nothing expected overnight")
        // Official account usage: per-product weekly breakdown and the
        // included credit (the window that carries dollar amounts).
        let accountJSON = Data("""
        {"five_hour":{"utilization":91.0,"limit_dollars":null,"resets_at":"2026-10-09T13:20:00Z"},
         "iguana_necktie":{"limit_dollars":250,"remaining_dollars":250.0,"used_dollars":0.0,"resets_at":"2026-11-05T07:59:00+00:00"},
         "seven_day_breakdown":{"as_of":"2026-10-09T12:49:13.754853+00:00","window_started_at":"2026-10-08T23:00:00+00:00",
           "rows":[{"display_name":"Claude Code","key":"claude_code","percent":24},{"display_name":"Chats","key":"chat","percent":2},
                   {"display_name":"Cowork","key":"cowork","percent":74},{"display_name":"Other","key":"other","percent":0}]}}
        """.utf8)
        let account = ClaudeAccountUsage.parse(accountJSON)
        precondition(account?.breakdown?.rows.map(\.key) == ["claude_code", "chat", "cowork", "other"])
        precondition(account?.breakdown?.rows.first { $0.key == "cowork" }?.percent == 74)
        precondition(account?.breakdown?.windowStartedAt != nil && account?.breakdown?.asOf != nil)
        let profile = Data(#"{"organization":{"billing_type":"stripe_subscription","subscription_created_at":"2026-01-05T08:15:30.250000Z"}}"#.utf8)
        let profileStart = ClaudeAccountUsage.subscriptionStart(fromProfile: profile)
        precondition(profileStart.map { abs($0.timeIntervalSince(ISO8601DateFormatter().date(from: "2026-01-05T08:15:30Z")!)) < 1 } == true,
                     "profile subscription start")
        precondition(ClaudeAccountUsage.subscriptionStart(fromProfile: Data(#"{"organization":{"subscription_created_at":null}}"#.utf8)) == nil)
        precondition(account?.includedCredit == ClaudeIncludedCredit(limitDollars: 250, remainingDollars: 250,
            expiresAt: FlexibleDate.iso8601("2026-11-05T07:59:00+00:00")))
        precondition(ClaudeAccountUsage.parse(Data("{\"five_hour\":{\"utilization\":1}}".utf8)) == nil)
        precondition(ClaudeAccountUsage.parse(Data("not json".utf8)) == nil)
        print("PASS | Claude quota attribution: local Claude Code vs other devices, gaps and flat intervals")
        // Included (cloud) credit: spending is the balance drop between readings.
        let creditStore = ClaudeCreditHistoryStore(storageDirectory: directory)
        let grantEnd = FlexibleDate.iso8601("2026-11-05T07:59:00+00:00")
        func credit(_ remaining: Double, limit: Double = 250, expires: Date? = grantEnd) -> ClaudeIncludedCredit {
            ClaudeIncludedCredit(limitDollars: limit, remainingDollars: remaining, expiresAt: expires)
        }
        let c0 = start
        precondition(creditStore.record(credit(240), account: "acct", now: c0)?.samples.count == 1)
        precondition(creditStore.record(credit(240), account: "acct", now: c0.addingTimeInterval(900))?.samples.count == 1,
                     "an unchanged balance is not stored again")
        precondition(creditStore.record(nil, account: "acct", now: c0.addingTimeInterval(1000))?.samples.count == 1)
        creditStore.record(credit(225.5), account: "acct", now: c0.addingTimeInterval(3600))
        creditStore.record(credit(225.5), account: "acct", now: c0.addingTimeInterval(1800))
        let creditHistory = creditStore.record(credit(200), account: "acct", now: c0.addingTimeInterval(7200))!
        precondition(creditHistory.samples.count == 3, "an older reading is ignored")
        let all = creditHistory.spent(since: c0.addingTimeInterval(-60))
        precondition(abs(all.dollars - 50) < 0.001 && abs(all.untrackedDollars - 10) < 0.001,
                     "first reading counts what was already used; later readings add the drop")
        let later = creditHistory.spent(since: c0.addingTimeInterval(3600))
        precondition(abs(later.dollars - 40) < 0.001 && later.untrackedDollars == 0, "only readings in the range")
        // A new grant starts from its own usage; it never subtracts.
        let renewed = creditStore.record(credit(245, limit: 300, expires: grantEnd?.addingTimeInterval(30 * 86400)),
                                         account: "acct", now: c0.addingTimeInterval(9000))!
        precondition(abs(renewed.spent(since: c0.addingTimeInterval(8000)).dollars - 55) < 0.001, "new grant")
        precondition(ClaudeCreditHistoryStore(storageDirectory: directory).history(account: "acct")?.samples.count == 4,
                     "readings persist")
        print("PASS | Claude account usage: official product breakdown and included credit")
        print("PASS | Claude cloud credit: balance drops between refreshes, first reading, new grant")
    }
}
