import Foundation

/// The forecast's range and chance, and the measured size of the limits, on
/// made-up histories with known answers. Built without the view that shows a
/// provider's announcements, so none can take part in either.
@main
struct QuotaForecastRegression {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// A Thursday, 00:00 UTC.
    static let day0 = Date(timeIntervalSince1970: 1_790_812_800)

    /// Weekly windows from `day0` with `perDay(day)` points used evenly from
    /// 9:00 to 21:00, stopping at 100, with a 5-hour lane that moves seven times as much.
    static func history(days: Double, perDay: (Int) -> Double, factor: (Date) -> Double = { _ in 1 }) -> [ClaudeQuotaSeries] {
        var weekly: [ClaudeQuotaSample] = [], fiveHour: [ClaudeQuotaSample] = []
        var used = 0.0, short = 0.0
        for step in 0...Int(days * 48) {
            let time = day0.addingTimeInterval(Double(step) * 1800), hours = Double(step) / 2
            let week = Int(hours / 168), window = Int(hours / 5)
            if step > 0 {
                if Int((hours - 0.5) / 168) != week { used = 0 }
                if Int((hours - 0.5) / 5) != window { short = 0 }
                let hour = hours.truncatingRemainder(dividingBy: 24)
                if hour > 9, hour <= 21, used < 100 {
                    let points = perDay(Int((hours - 0.01) / 24)) / 24 * factor(time)
                    used = min(100, used + points)
                    short = min(100, short + points * 7)
                }
            }
            weekly.append(ClaudeQuotaSample(timestamp: time, usedPercent: used, resetsAt: day0.addingTimeInterval(Double(week + 1) * 604_800)))
            fiveHour.append(ClaudeQuotaSample(timestamp: time, usedPercent: short, resetsAt: day0.addingTimeInterval(Double(window + 1) * 18_000)))
        }
        return [ClaudeQuotaSeries(id: "five-hour", title: "5 hours", samples: fiveHour),
                ClaudeQuotaSeries(id: "weekly", title: "Weekly", samples: weekly)]
    }

    static func main() {
        // Ten points every day: 70 by the reset, whatever day is repeated.
        let steady = history(days: 23.5) { _ in 10 }
        let now = day0.addingTimeInterval(23.5 * 86_400)
        let pace = ClaudeQuotaInsights.weeklyPace(history: steady, now: now, calendar: utc)!
        let outlook = pace.outlook!
        let end = outlook.points.last!
        precondition(abs(end.median - 70) < 6 && end.low < end.midLow && end.midLow < end.median && end.median < end.midHigh
                     && end.midHigh < end.high, "steady use ends near 70, inside its range: \(end)")
        precondition(outlook.lastsChance > 0.8 && pace.runsOutAt == nil && pace.isMeasured, "and most likely lasts")
        precondition(zip(outlook.points, outlook.points.dropFirst()).allSatisfy {
            $0.median <= $1.median && $0.low <= $1.low && $0.high <= $1.high && $0.spent <= $1.spent
        }, "a used share never falls")
        let night = pace.projectedPercent(at: now.addingTimeInterval(20 * 3600), now: now) - pace.projectedPercent(at: now.addingTimeInterval(10 * 3600), now: now)
        precondition(abs(night) < 0.5, "nothing is expected overnight")
        precondition(ClaudeQuotaInsights.weeklyPace(history: steady, now: now, calendar: utc) == pace, "the same readings give the same forecast")
        let share = outlook.todayShare!
        precondition(abs(share - 0.75 / 4.75) < 0.03, "nine of today's twelve hours, of four and three quarter days ahead: \(share)")

        // Twenty a day runs out on the fifth day. The empty days after that
        // are not days without work: a new week is expected to go the same way.
        let heavy = history(days: 23.5) { _ in 20 }
        let hot = ClaudeQuotaInsights.weeklyPace(history: heavy, now: now, calendar: utc)!
        precondition(hot.outlook!.lastsChance < 0.35 && hot.runsOutAt != nil, "heavy use runs out: \(hot.outlook!.lastsChance)")
        let expected = day0.addingTimeInterval(25.875 * 86_400)
        precondition(abs(hot.runsOutAt!.timeIntervalSince(expected)) < 86_400, "about when it always does: \(hot.runsOutAt!)")
        precondition(hot.outlook!.runsOutBetween!.start <= hot.runsOutAt! && hot.runsOutAt! <= hot.outlook!.runsOutBetween!.end)
        precondition(hot.forecast.last?.percent == 100, "the middle course stops at 100")

        // Too little history falls back to the straight or rhythmic line.
        let short = history(days: 2.5) { _ in 10 }
        let early = ClaudeQuotaInsights.weeklyPace(history: short, now: day0.addingTimeInterval(2.5 * 86_400), calendar: utc)
        precondition(early != nil && early!.outlook == nil, "no range from two days")

        // The 5-hour window goes on as earlier ones did.
        let lane = steady[0], at = day0.addingTimeInterval(20 * 86_400 + 12 * 3600)
        let known = ClaudeQuotaSeries(id: lane.id, title: lane.title, samples: lane.samples.filter { $0.timestamp <= at })
        let inWindow = ClaudeQuotaInsights.fiveHourPace(known, cycles: known.cycles(), now: at)!
        precondition(inWindow.outlook != nil && inWindow.outlook!.points.last!.high <= 100, "5-hour range")
        print("PASS | Quota forecast: range, chance, run-out, quiet nights, closed days and fallback")

        // Measured to go twice as far since the 21st day: days before it are
        // put on that level, so 10 points of them count as 5 ahead.
        let began = day0.addingTimeInterval(21 * 86_400)
        let halved = history(days: 23.5, perDay: { _ in 10 }) { $0 > began ? 0.5 : 1 }
        let meter = QuotaMeter(levels: [QuotaLevel(interval: DateInterval(start: began, end: .distantFuture), reach: 2)])
        precondition(meter.multiplier(at: now) == 2 && meter.multiplier(at: began.addingTimeInterval(-1)) == 1, "a level's bounds")
        let ahead = ClaudeQuotaInsights.weeklyPace(history: halved, now: now, calendar: utc, meter: meter)!.outlook!
        precondition(abs(ahead.points.last!.median - 35) < 5, "half the points a day from here on: \(ahead.points.last!.median)")
        precondition(ClaudeQuotaInsights.paceChange(weekly: halved[1], now: now)! < -0.35, "the comparison with last week is of the quota as read")

        // The size of the limits. A dollar of Opus takes half a 5-hour point, a
        // dollar of Fable one and a quarter. The ratio of the limits stays 7 throughout.
        func costs(_ lanes: [ClaudeQuotaSeries], days: Int, model: (Int) -> String, goesFurther: (Int) -> Double = { _ in 1 },
                   local: (Int) -> Double = { _ in 1 }) -> [DailyModelCost] {
            var points: [Date: Double] = [:]
            for step in lanes[0].consumptionSteps() { points[utc.startOfDay(for: step.timestamp), default: 0] += step.points }
            return (0..<days).map { index in
                let day = day0.addingTimeInterval(Double(index) * 86_400), name = model(index)
                let perPoint = name.contains("fable") ? 0.8 : 2.0
                return DailyModelCost(day: day, costs: [name: (points[day] ?? 0) * perPoint * goesFurther(index) * local(index)])
            }
        }
        func measure(_ costs: [DailyModelCost], _ lanes: [ClaudeQuotaSeries]) -> QuotaAllowance {
            QuotaAllowance.make(costs: costs, fiveHour: lanes[0], weekly: lanes[1], now: now, calendar: utc)!
        }
        let mixed: (Int) -> String = { $0 % 5 == 4 ? "claude-fable-5-2" : "claude-opus-5-5" }
        // Every sixth day two thirds of the use is on another device.
        let elsewhere: (Int) -> Double = { $0 % 6 == 5 ? 0.33 : 1 }
        let usual = measure(costs(steady, days: 24, model: mixed, local: elsewhere), steady)
        precondition(usual.reach == 1 && usual.change == nil, "nothing changed")
        precondition(abs(usual.windowValue! - 200) < 2 && usual.families.map(\.id) == ["opus", "fable"]
                     && abs(usual.families[1].windowValue - 80) < 2, "a full window holds $200 of Opus, $80 of Fable")
        // The sixth, twelfth and eighteenth; the last has too little use by noon to count.
        precondition(usual.days.filter { !$0.isLocal }.count == 3 && usual.days.count == 23, "days with use elsewhere stand out")

        let doubled = measure(costs(halved, days: 24, model: { $0 < 21 ? mixed($0) : "claude-opus-5-6" }, goesFurther: { $0 >= 21 ? 2 : 1 }), halved)
        precondition(abs(doubled.reach - 2) < 0.05 && doubled.change?.day == began && doubled.levels.last?.interval.end == .distantFuture,
                     "two days are enough to see it: \(doubled.reach)")
        precondition(abs(doubled.windowValue! - 400) < 8 && doubled.change?.newModel == "claude-opus-5-6")
        precondition(abs(doubled.windowsPerWeek! - usual.windowsPerWeek!) < 0.5, "while the ratio of the two limits says nothing")
        precondition(doubled.meter.multiplier(at: now) == doubled.reach && doubled.meter.multiplier(at: day0) == 1)

        // Back to the usual: once two days show it, the level is over but still known for its days.
        let raised = 15..<20, rose = day0.addingTimeInterval(15 * 86_400), fell = day0.addingTimeInterval(20 * 86_400)
        let bygone = history(days: 23.5, perDay: { _ in 10 }) { $0 > rose && $0 <= fell ? 0.5 : 1 }
        let after = measure(costs(bygone, days: 24, model: { _ in "claude-opus-5-5" }, goesFurther: { raised.contains($0) ? 2 : 1 }), bygone)
        precondition(after.reach == 1 && after.change == nil && abs(after.windowValue! - 200) < 3, "the usual again: \(after.reach)")
        precondition(after.levels.count == 1 && after.levels[0].interval == DateInterval(start: rose, end: fell) && abs(after.levels[0].reach - 2) < 0.05,
                     "its days keep their level: \(after.levels)")

        func runs(_ reach: [Double], points: Double = 50, local: Bool = false) -> [Range<Int>] {
            QuotaAllowance.runs(reach.map { ($0, points) }, lastIsLocal: local)
        }
        precondition(runs([1, 1, 1.8], points: 80) == [2..<3] && runs([1, 1, 1.8]).isEmpty && runs([1, 1, 1.4], points: 80).isEmpty,
                     "one day counts only when busy and clear")
        precondition(runs([1, 1.8, 1.9, 1.0, 1.8]) == [1..<5], "one day with use elsewhere does not end it")
        precondition(runs([1, 1.8, 1.9, 1.0]) == [1..<4] && runs([1, 1.8, 1.9, 1.0], local: true) == [1..<3]
                     && runs([1, 1.8, 1.9, 1.0, 1.0]) == [1..<3], "it ends with two usual days, or one known to be local")
        precondition(runs([1, 1, 1, 0.5, 0.5]).isEmpty && runs([1, 1, 0.5, 0.52, 0.5, 0.49, 0.5]) == [2..<7]
                     && runs([1, 1, 0.1, 0.6, 0.3, 0.5, 0.2]).isEmpty, "shorter: five days at one level, not scattered use elsewhere")
        precondition(QuotaAllowance.make(costs: [], fiveHour: steady[0], weekly: steady[1]) == nil)
        precondition(QuotaAllowance.title(ofModel: "claude-opus-5-6") == "Opus 5.6" && QuotaAllowance.title(ofModel: "claude-haiku-4-5-20251001") == "Haiku 4.5")
        print("PASS | Quota size: usual level by model, use elsewhere, changes and their end, from readings alone")
    }
}
