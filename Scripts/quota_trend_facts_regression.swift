import Foundation

/// The quota trend's facts, worked out once per history instead of on every
/// frame: they must match what the readings give directly, and the cache must
/// rebuild whenever the history, window, style or time moves on.
@main
struct QuotaTrendFactsRegression {
    static func main() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        let hours = 10 * 24
        // A reading every 10 minutes: 5-hour windows back to back, two weekly windows.
        var fiveHour: [ClaudeQuotaSample] = []
        var weekly: [ClaudeQuotaSample] = []
        for step in 0..<(hours * 6) {
            let time = start.addingTimeInterval(Double(step) * 600)
            let elapsed = time.timeIntervalSince(start)
            let window = floor(elapsed / 18_000)
            let inWindow = elapsed - window * 18_000
            fiveHour.append(ClaudeQuotaSample(timestamp: time, usedPercent: min(100, inWindow / 18_000 * 120),
                                              resetsAt: start.addingTimeInterval((window + 1) * 18_000)))
            let week = floor(elapsed / (7 * 86_400))
            let inWeek = elapsed - week * 7 * 86_400
            weekly.append(ClaudeQuotaSample(timestamp: time, usedPercent: min(100, inWeek / 3600 * 0.6),
                                            resetsAt: start.addingTimeInterval((week + 1) * 7 * 86_400)))
        }
        let history = [ClaudeQuotaSeries(id: "five-hour", title: "5 hours", samples: fiveHour),
                       ClaudeQuotaSeries(id: "weekly", title: "Weekly", samples: weekly)]
        let now = start.addingTimeInterval(Double(hours) * 3600 - 300)

        // Weekly, insights: the current weekly window, the pace the trend used to work out itself.
        let week = QuotaTrendFacts(history: history, selected: "weekly", insights: true, subscriptionDate: nil, now: now)
        let weeklyCycles = history[1].cycles()
        precondition(week.isWeekly && week.laneCycles == weeklyCycles && week.weeklyCycles == weeklyCycles
                     && week.fiveHourCycles == history[0].cycles(), "cycles of each lane")
        precondition(week.currentRange == weeklyCycles.last!.interval, "insights weekly view spans the current week")
        precondition(week.pace == ClaudeQuotaInsights.weeklyPace(history: history, now: now), "weekly pace")
        precondition(week.quiet == (week.pace?.quietRuns(now: now) ?? []), "quiet stretches")
        precondition(week.maxPan == week.currentRange.start.timeIntervalSince(start), "scrolls back to the first reading")
        precondition(week.drawnLane == history[1].thinned(bucket: week.currentRange.duration / 400) && week.drawnCompanion == nil,
                     "the drawn lane is thinned once for the whole history")
        let back = week.range(pan: 86_400)
        precondition(back.duration == week.currentRange.duration && back.end == week.currentRange.end.addingTimeInterval(-86_400))

        // 5 hours, insights: the day runs on to the window's reset; the allowance comes from the quota size.
        let day = QuotaTrendFacts(history: history, selected: "five-hour", insights: true, subscriptionDate: nil, now: now)
        let windowEnd = history[0].cycles().last!.interval.end
        precondition(day.currentRange.end == min(windowEnd, now.addingTimeInterval(5 * 3600)) && day.currentRange.duration == 86_400)
        precondition(day.pace == ClaudeQuotaInsights.fiveHourPace(history[0], cycles: history[0].cycles(), now: now), "5-hour pace")
        precondition(day.windowsPerWeek == ClaudeQuotaInsights.scaleTrend(fiveHour: history[0], weekly: history[1]).current
                     && day.allowance == nil)
        precondition(day.weeklyUsed == history[1].pace(now: now, lookback: 86_400)?.usedPercent)
        precondition(day.drawnCompanion == history[1].thinned(bucket: 86_400 / 400), "weekly line under the 5-hour one")

        // Classic: the 5-hour day ends now; the weekly view spans the subscription month.
        let classicDay = QuotaTrendFacts(history: history, selected: "five-hour", insights: false, subscriptionDate: nil, now: now)
        precondition(classicDay.currentRange.end == now && classicDay.pace == nil && classicDay.windowsPerWeek == nil)
        let estimate = ClaudeQuotaSeries.fiveHourWindowsPerWeek(fiveHour: history[0], weekly: history[1], now: now)
        precondition(classicDay.allowance?.perWeek == estimate?.perWeek && classicDay.allowance?.remaining == estimate?.remaining)
        let renews = now.addingTimeInterval(12 * 86_400)
        let month = QuotaTrendFacts(history: history, selected: "weekly", insights: false, subscriptionDate: renews, now: now)
        precondition(month.currentRange == ClaudeQuotaSeries.billingCycle(now: now, anchor: renews), "billing cycle")
        let unknown = QuotaTrendFacts(history: history, selected: "missing", insights: true, subscriptionDate: nil, now: now)
        precondition(unknown.lane?.id == "five-hour", "an unknown window falls back to the first lane")

        // A reset card in the second week (used up, then back to zero with the
        // same reset time): the weekly view still spans the whole week, so its
        // days keep their width and the days before the card stay in view. The
        // pace is that of the new allowance, from the card to the reset.
        let cardAt = start.addingTimeInterval(9 * 86_400)
        let carded = weekly.map { sample -> ClaudeQuotaSample in
            let sinceCard = sample.timestamp.timeIntervalSince(cardAt)
            guard sample.timestamp >= start.addingTimeInterval(7 * 86_400) else { return sample }
            let used = sinceCard < 0 ? min(100, (sinceCard + 2 * 86_400) / 3600 * 2.5) : sinceCard / 3600 * 0.5
            return ClaudeQuotaSample(timestamp: sample.timestamp, usedPercent: used, resetsAt: sample.resetsAt)
        }
        let cardHistory = [history[0], ClaudeQuotaSeries(id: "weekly", title: "Weekly", samples: carded)]
        let cardWeek = QuotaTrendFacts(history: cardHistory, selected: "weekly", insights: true, subscriptionDate: nil, now: now)
        let secondWeek = DateInterval(start: start.addingTimeInterval(7 * 86_400), end: start.addingTimeInterval(14 * 86_400))
        let restarted = cardHistory[1].samples.last { $0.timestamp < cardAt }!.timestamp
        precondition(cardWeek.laneCycles.count == 3 && cardWeek.laneCycles[2].interval == DateInterval(start: restarted, end: secondWeek.end),
                     "the card begins a new cycle")
        precondition(cardWeek.currentRange == secondWeek, "the weekly view spans the whole week after a reset card")
        precondition(cardWeek.pace?.cycle == cardWeek.laneCycles[2].interval, "the pace is the new allowance's")
        precondition(cardWeek.laneCycles.filter { $0.overlaps(cardWeek.currentRange) }.count == 2,
                     "both allowances of the week are drawn")
        print("PASS | Quota trend facts: ranges, cycles, pace, allowance and thinning match the readings")

        // The cache hands back the same facts until something they depend on changes.
        let cache = QuotaTrendCache()
        let key = QuotaTrendCache.Key(history: history, selected: "weekly", insights: true, subscriptionDate: nil)
        let built = cache.facts(for: key, now: now)
        precondition(cache.facts(for: key, now: now.addingTimeInterval(10)).now == built.now, "kept between frames")
        precondition(cache.facts(for: key, now: now.addingTimeInterval(45)).now == now.addingTimeInterval(45),
                     "rebuilt once time moves on")
        let other = QuotaTrendCache.Key(history: history, selected: "five-hour", insights: true, subscriptionDate: nil)
        precondition(cache.facts(for: other, now: now.addingTimeInterval(45)).lane?.id == "five-hour", "rebuilt for another window")
        let classic = QuotaTrendCache.Key(history: history, selected: "five-hour", insights: false, subscriptionDate: nil)
        precondition(cache.facts(for: classic, now: now.addingTimeInterval(45)).pace == nil, "rebuilt for another style")
        var newer = history
        let next = ClaudeQuotaSample(timestamp: now.addingTimeInterval(60), usedPercent: 99, resetsAt: windowEnd)
        newer[0] = ClaudeQuotaSeries(id: "five-hour", title: "5 hours", samples: fiveHour + [next])
        let refreshed = cache.facts(for: QuotaTrendCache.Key(history: newer, selected: "five-hour", insights: false,
                                                             subscriptionDate: nil),
                                    now: now.addingTimeInterval(50))
        precondition(refreshed.lane?.samples.last == next, "rebuilt when a refresh adds a reading")
        print("PASS | Quota trend cache: reused between frames, rebuilt on new readings, window, style or time")
    }
}
