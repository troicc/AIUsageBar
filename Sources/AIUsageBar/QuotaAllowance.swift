import Foundation

/// How much use the official limits hold, measured against the local cost of
/// each day. The ratio of the 5-hour to the weekly quota cannot show this: when
/// both limits grow alike it stays the same, and so do the percentages.
struct QuotaAllowance: Hashable {
    /// One day's local use against the 5-hour quota it took.
    struct Day: Hashable, Identifiable {
        let day: Date
        /// API-equivalent cost of Claude Code on this Mac.
        let cost: Double
        let fiveHourPoints: Double
        let weeklyPoints: Double
        /// How far the quota went: 1 as far as usual, 2 twice as far. Use on
        /// the web or another device takes quota without a local cost, so it
        /// only ever lowers this.
        let reach: Double
        /// Whether local use explains the quota taken that day.
        let isLocal: Bool

        var id: Date { day }
    }

    /// What a full 5-hour window holds in use of one model family.
    struct Family: Hashable, Identifiable {
        let id: String
        /// API-equivalent cost of a full 5-hour window at the usual rate.
        let windowValue: Double
        /// Days the figure rests on.
        let days: Int

        var title: String { id.prefix(1).uppercased() + id.dropFirst() }
    }

    struct Change: Hashable {
        let day: Date
        let before: Double
        let after: Double
        /// The main model changed too, which can account for part of it.
        let newModel: String?
    }

    let days: [Day]
    /// The families measured, the one used most first.
    let families: [Family]
    /// How far the quota goes now, against the usual.
    let reach: Double
    let change: Change?
    /// Full 5-hour windows a week holds.
    let windowsPerWeek: Double?
    /// Every stretch measured at another level, the present one last and open-ended.
    let levels: [QuotaLevel]

    var meter: QuotaMeter { QuotaMeter(levels: levels) }

    /// API-equivalent cost of a full 5-hour window now, in the family used most.
    var windowValue: Double? { families.first.map { $0.windowValue * reach } }
    var weekValue: Double? {
        guard let window = windowValue, let perWeek = windowsPerWeek else { return nil }
        return window * perWeek
    }

    /// Days with less 5-hour use than this are too coarse: readings are whole percentages.
    static let minimumPoints: Double = 20
    /// Days that must agree on the usual before anything is measured against it.
    static let settledDays = 6

    static func family(of model: String) -> String {
        let name = model.lowercased()
        return ["opus", "sonnet", "haiku", "fable", "mythos"].first(where: name.contains) ?? name
    }

    /// "claude-opus-5-6" as "Opus 5.6".
    static func title(ofModel model: String) -> String {
        let parts = model.lowercased().split(separator: "-").filter { $0 != "claude" }
        let version = parts.filter { $0.allSatisfy(\.isNumber) && $0.count < 4 }.joined(separator: ".")
        let name = parts.first { !$0.allSatisfy(\.isNumber) }.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? model
        return version.isEmpty ? name : "\(name) \(version)"
    }

    static func make(costs: [DailyModelCost], fiveHour: ClaudeQuotaSeries, weekly: ClaudeQuotaSeries?,
                     now: Date = Date(), calendar: Calendar = .current) -> QuotaAllowance?
    {
        func daily(_ series: ClaudeQuotaSeries?) -> [Date: Double] {
            var result: [Date: Double] = [:]
            for step in series?.consumptionSteps() ?? [] { result[calendar.startOfDay(for: step.timestamp), default: 0] += step.points }
            return result
        }
        let points = daily(fiveHour), weeklyPoints = daily(weekly)
        struct Entry { let day: Date; let points: Double; let total: Double; let families: [String: Double]; let model: String }
        let entries: [Entry] = costs.compactMap { cost in
            let day = calendar.startOfDay(for: cost.day)
            let total = cost.costs.values.reduce(0, +)
            guard let used = points[day], used >= minimumPoints, total > 0,
                  let model = cost.costs.max(by: { $0.value < $1.value })?.key else { return nil }
            var families: [String: Double] = [:]
            for (model, value) in cost.costs { families[family(of: model), default: 0] += value }
            return Entry(day: day, points: used, total: total, families: families, model: model)
        }.sorted { $0.day < $1.day }
        guard entries.count >= 4 else { return nil }

        // Quota points one dollar of each family takes. Other devices only add
        // points, so what a family itself takes is where its days crowd
        // together, not their average.
        var use: [String: Double] = [:]
        for entry in entries { for (family, cost) in entry.families { use[family, default: 0] += cost } }
        let order = use.keys.sorted { use[$0]! == use[$1]! ? $0 < $1 : use[$0]! > use[$1]! }
        guard let main = order.first else { return nil }
        var rates: [String: (rate: Double, days: Int)] = [:]
        let pure = { (family: String) in entries.filter { ($0.families[family] ?? 0) >= $0.total * 0.9 } }
        guard let first = crowded(pure(main).map { ($0.total / $0.points, $0.points) }), first.value > 0 else { return nil }
        rates[main] = (1 / first.value, first.count)
        for family in order.dropFirst() {
            // What is left of a mixed day's points once the families known so far are taken off.
            let values = entries.compactMap { entry -> (Double, Double)? in
                let own = entry.families[family] ?? 0
                guard own >= entry.total * 0.25 else { return nil }
                let others = entry.families.reduce(0.0) { $1.key == family ? $0 : $0 + $1.value * (rates[$1.key]?.rate ?? 1 / first.value) }
                let left = entry.points - others
                return left > entry.points * 0.15 ? (own / left, left) : nil
            }
            // A family far off the main one by this measure was mixed with something else.
            guard let found = crowded(values), found.value > first.value / 6, found.value < first.value * 6 else { continue }
            rates[family] = (1 / found.value, found.count)
        }
        let days = entries.map { entry -> (entry: Entry, reach: Double) in
            let usual = entry.families.reduce(0.0) { $0 + $1.value * (rates[$1.key]?.rate ?? 1 / first.value) }
            return (entry, usual / entry.points)
        }

        // Where days in a row went further than usual, or lately fell short of it.
        // Against a usual that only a few days agree on, a change means nothing yet.
        let runs = first.count < settledDays ? [] : Self.runs(days.map { ($0.reach, $0.entry.points) }, lastIsLocal: isLocal(fiveHour))
        let levels: [(first: Int, end: Int, reach: Double)] = runs.compactMap { run in
            guard let level = crowded(days[run].filter { ($0.reach >= 1) == (days[run.lowerBound].reach >= 1) }
                                        .map { ($0.reach, $0.entry.points) })?.value, abs(level - 1) >= 0.2 else { return nil }
            return (run.lowerBound, run.upperBound, level)
        }
        let current = levels.last.flatMap { $0.end == days.count ? $0 : nil }
        let change = current.map { level -> Change in
            let before = days[..<level.first].suffix(7).max { $0.entry.points < $1.entry.points }?.entry.model
            let after = days[level.first...].max { $0.entry.points < $1.entry.points }?.entry.model
            return Change(day: days[level.first].entry.day, before: 1, after: level.reach, newModel: before == after ? nil : after)
        }
        let list = days.enumerated().map { index, day -> Day in
            let expected = levels.first { $0.first <= index && index < $0.end }?.reach ?? 1
            return Day(day: day.entry.day, cost: day.entry.total, fiveHourPoints: day.entry.points,
                       weeklyPoints: weeklyPoints[day.entry.day] ?? 0, reach: day.reach, isLocal: day.reach >= expected * 0.8)
        }
        let families = order.compactMap { family in rates[family].map { Family(id: family, windowValue: 100 / $0.rate, days: $0.days) } }
        return QuotaAllowance(
            days: list, families: families, reach: change?.after ?? 1, change: change,
            windowsPerWeek: weekly.flatMap { ClaudeQuotaInsights.scaleTrend(fiveHour: fiveHour, weekly: $0, calendar: calendar).current },
            levels: levels.map { level in
                QuotaLevel(interval: DateInterval(start: days[level.first].entry.day,
                                                  end: level.end < days.count ? days[level.end].entry.day : .distantFuture),
                           reach: level.reach)
            })
    }

    /// Whether nearly all the quota taken in the last day was taken while
    /// Claude Code ran here, so that the last day speaks for itself.
    private static func isLocal(_ series: ClaudeQuotaSeries) -> Bool {
        series.attributedPoints >= minimumPoints && series.claudeCodePoints >= series.attributedPoints * 0.9
    }

    /// The value most of the weight lies close to (within an eighth), and how
    /// many values that is. Of two equally crowded places the higher one
    /// counts, since other devices only ever pull a day down.
    static func crowded(_ values: [(value: Double, weight: Double)]) -> (value: Double, count: Int)? {
        let values = values.filter { $0.value > 0 && $0.value.isFinite && $0.weight > 0 }
        var best: (weight: Double, members: [Double])?
        for center in values.map({ $0.value }).sorted(by: >) {
            let near = values.filter { $0.value >= center / 1.125 && $0.value <= center * 1.125 }
            let weight = near.reduce(0) { $0 + $1.weight }
            if weight > (best?.weight ?? 0) + 1e-9 { best = (weight, near.map { $0.value }) }
        }
        return best.map { (ClaudeQuotaInsights.median($0.members), $0.members.count) }
    }

    /// Runs of days off the usual level, from the measured days alone.
    ///
    /// Further: at least 30%, on two days, or on one busy day at 50%, since
    /// nothing else can cause that. One lower day does not end such a run, as
    /// use elsewhere lowers a day too; two do, or a last day known to be local.
    ///
    /// Shorter: the latest five days or more, all 30% short at one steady level.
    static func runs(_ days: [(reach: Double, points: Double)], lastIsLocal: Bool = false) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var index = 0
        while index < days.count {
            guard days[index].reach >= 1.3 else { index += 1; continue }
            var last = index
            while true {
                if last + 1 < days.count, days[last + 1].reach >= 1.3 { last += 1; continue }
                if last + 2 < days.count, days[last + 2].reach >= 1.3 { last += 2; continue }
                break
            }
            let high = days[index...last].filter { $0.reach >= 1.3 }
            if high.count >= 2 || high.contains(where: { $0.reach >= 1.5 && $0.points >= 60 }) {
                // One lower day at the very end is not enough to call it over.
                let isOpen = last + 2 == days.count && !lastIsLocal
                result.append(index..<(isOpen ? days.count : last + 1))
            }
            index = last + 1
        }
        let shorter = days.reversed().prefix { $0.reach <= 0.7 }.count
        if shorter >= 5, shorter < days.count,
           let level = crowded(days.suffix(shorter).map { ($0.reach, 1) }), level.count * 5 >= shorter * 4
        {
            result.append((days.count - shorter)..<days.count)
        }
        return result
    }
}
