import Foundation

/// A stretch in which the provider counts usage at another rate toward the
/// limits. The percentages keep their scale, so nothing in a reading shows it.
struct QuotaPromotion: Hashable, Identifiable {
    let id: String
    let interval: DateInterval
    /// How many times further the quota goes: at 2, use counts half.
    let multiplier: Double
    let source: URL

    /// 21 December 2026, 11:00 PT to 3 January 2027, 16:00 PT, for Pro, Max,
    /// Ultra and Team accounts created before it began. Anthropic may end it early.
    static let claudeHoliday2026 = QuotaPromotion(
        id: "claude-holiday-2026",
        interval: DateInterval(start: Date(timeIntervalSince1970: 1_797_879_600), end: Date(timeIntervalSince1970: 1_799_020_800)),
        multiplier: 2,
        source: URL(string: "https://support.claude.com/en/articles/19096155-holiday-2026-usage-promotion")!)
}

/// How usage counts toward the limits over time. Readings from inside and
/// outside a promotion compare only as work: points times the multiplier.
struct QuotaMeter: Hashable {
    var promotions: [QuotaPromotion] = []

    static let plain = QuotaMeter()

    /// The offers that apply to a Claude account with this history. An account
    /// already recorded when an offer began existed before it.
    static func claude(history: [ClaudeQuotaSeries],
                       offers: [QuotaPromotion] = [.claudeHoliday2026]) -> QuotaMeter
    {
        guard let first = history.compactMap({ $0.samples.first?.timestamp }).min() else { return .plain }
        return QuotaMeter(promotions: offers.filter { first < $0.interval.start })
    }

    func promotion(at date: Date) -> QuotaPromotion? {
        promotions.first { $0.interval.start <= date && date < $0.interval.end }
    }

    func multiplier(at date: Date) -> Double { promotion(at: date)?.multiplier ?? 1 }

    /// Whether the rate changes inside `interval`.
    func changes(in interval: DateInterval) -> Bool {
        promotions.contains { promotion in
            [promotion.interval.start, promotion.interval.end].contains { $0 > interval.start && $0 < interval.end }
        }
    }
}

/// Where a window may go from here: many possible courses, each put together
/// from how the quota was used before, and what they have in common.
struct QuotaOutlook: Hashable {
    /// The used share at `date` across the courses, capped at 100: a tenth
    /// stay under `low`, a quarter under `midLow`, half under `median`.
    struct Point: Hashable {
        let date: Date
        let low: Double
        let midLow: Double
        let median: Double
        let midHigh: Double
        let high: Double
        /// Share of the courses that have run out by then.
        var spent: Double = 0
    }

    let points: [Point]
    /// Share of the courses that reach the reset without running out.
    let lastsChance: Double
    /// When half of all courses have run out; nil when fewer ever do.
    let runsOutAt: Date?
    /// When the courses that run out do so: a tenth earlier than `start`, a
    /// tenth later than `end`. Nil when hardly any does.
    let runsOutBetween: DateInterval?
    /// How many past days (weekly) or windows (5-hour) the courses draw on.
    let basis: Int
    /// The part of the use still usual before the reset that falls on the rest of today (weekly).
    var todayShare: Double? = nil

    /// The range the used share ends in at the reset, a tenth of the courses on either side.
    var atReset: (low: Double, high: Double)? { points.last.map { ($0.low, $0.high) } }

    func point(at date: Date) -> Point? {
        guard let index = points.firstIndex(where: { $0.date >= date }) else { return points.last }
        guard index > 0 else { return points[0] }
        let before = points[index - 1], after = points[index]
        let span = after.date.timeIntervalSince(before.date)
        let part = span > 0 ? date.timeIntervalSince(before.date) / span : 1
        func mix(_ path: KeyPath<Point, Double>) -> Double { before[keyPath: path] + (after[keyPath: path] - before[keyPath: path]) * part }
        return Point(date: date, low: mix(\.low), midLow: mix(\.midLow), median: mix(\.median),
                     midHigh: mix(\.midHigh), high: mix(\.high), spent: mix(\.spent))
    }

    /// Summarises weighted courses given as the used share at each of `dates`, uncapped.
    static func make(start: Point, dates: [Date], courses: [[Double]], weights: [Double], basis: Int) -> QuotaOutlook? {
        let total = weights.reduce(0, +)
        guard !dates.isEmpty, !courses.isEmpty, courses.count == weights.count, total > 0 else { return nil }
        func quantiles(_ values: [Double], _ weights: [Double], _ shares: [Double]) -> [Double] {
            let order = values.indices.sorted { values[$0] < values[$1] }
            let sum = weights.reduce(0, +)
            var result: [Double] = []
            var position = 0, below = 0.0
            for share in shares {
                while position < order.count - 1, below + weights[order[position]] < share * sum {
                    below += weights[order[position]]
                    position += 1
                }
                result.append(values[order[position]])
            }
            return result
        }
        var points = [start]
        for (step, date) in dates.enumerated() {
            let cut = quantiles(courses.map { min(100, $0[step]) }, weights, [0.1, 0.25, 0.5, 0.75, 0.9])
            let spent = zip(courses, weights).reduce(0.0) { $0 + ($1.0[step] >= 100 ? $1.1 : 0) } / total
            points.append(Point(date: date, low: cut[0], midLow: cut[1], median: cut[2], midHigh: cut[3], high: cut[4], spent: spent))
        }
        var runOuts: [Double] = [], runOutWeights: [Double] = []
        for (course, weight) in zip(courses, weights) {
            guard let step = course.firstIndex(where: { $0 >= 100 }) else { continue }
            let from = step > 0 ? dates[step - 1] : start.date, before = step > 0 ? course[step - 1] : start.median
            let part = course[step] > before ? (100 - before) / (course[step] - before) : 1
            runOuts.append(from.timeIntervalSince1970 + dates[step].timeIntervalSince(from) * part)
            runOutWeights.append(weight)
        }
        let spent = runOutWeights.reduce(0, +) / total
        var between: DateInterval?, middle: Date?
        if spent >= 0.5 {
            middle = quantiles(runOuts, runOutWeights, [0.5 / spent]).first.map { Date(timeIntervalSince1970: $0) }
        }
        if spent >= 0.05 {
            let cut = quantiles(runOuts, runOutWeights, [0.1, 0.9])
            between = DateInterval(start: Date(timeIntervalSince1970: cut[0]), end: Date(timeIntervalSince1970: max(cut[0], cut[1])))
        }
        return QuotaOutlook(points: points, lastsChance: max(0, 1 - spent), runsOutAt: middle, runsOutBetween: between, basis: basis)
    }
}

/// The same sequence on every run, so a forecast only moves when its readings do.
struct QuotaDice {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func roll() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }
}

/// Work done hour by hour, in points of a series at the plain rate.
struct QuotaWorkLog {
    /// The start of a clock hour.
    let start: Date
    /// Work per hour, and the share of each hour in which the quota could be used.
    private(set) var work: [Double]
    private(set) var open: [Double]

    /// Each rise is spread evenly over the time between its two readings.
    /// Time in `closed`, when the quota was already used up, says nothing
    /// about how much would have been used.
    init?(series: ClaudeQuotaSeries, since: Date, until now: Date, meter: QuotaMeter, closed: [DateInterval],
          calendar: Calendar)
    {
        let recent = series.within(DateInterval(start: min(since, now), end: now))
        let samples = recent.samples
        guard let first = samples.first(where: { $0.timestamp >= since }), first.timestamp < now,
              let start = calendar.dateInterval(of: .hour, for: first.timestamp)?.start else { return nil }
        self.start = start
        let count = Int(now.timeIntervalSince(start) / 3600) + 1
        work = Array(repeating: 0, count: count)
        open = Array(repeating: 1, count: count)
        let steps = recent.windowConsumptions()
        for index in samples.indices.dropFirst() where samples[index - 1].timestamp >= first.timestamp && steps[index] > 0 {
            let end = samples[index].timestamp
            let from = min(end, recent.reset(before: index)?.start ?? samples[index - 1].timestamp)
            let span = DateInterval(start: from, end: end)
            guard span.duration >= 1 else {
                work[slot(end)] += steps[index] * meter.multiplier(at: end)
                continue
            }
            spread(over: span) { slot, share in
                work[slot] += steps[index] * share * meter.multiplier(at: start.addingTimeInterval((Double(slot) + 0.5) * 3600))
            }
        }
        open[0] = 1 - first.timestamp.timeIntervalSince(start) / 3600
        open[count - 1] = min(open[count - 1], now.timeIntervalSince(start) / 3600 - Double(count - 1))
        for interval in closed where interval.end > start && interval.start < now {
            let clipped = DateInterval(start: max(start, interval.start), end: min(now, interval.end))
            spread(over: clipped) { slot, share in open[slot] = max(0, open[slot] - share * clipped.duration / 3600) }
        }
    }

    private func slot(_ date: Date) -> Int { min(max(0, Int(date.timeIntervalSince(start) / 3600)), work.count - 1) }

    /// Calls `body` with each hour `interval` touches and the share of the interval in it.
    private func spread(over interval: DateInterval, _ body: (Int, Double) -> Void) {
        guard interval.duration > 0 else { return }
        for slot in slot(interval.start)...slot(interval.end) {
            let from = max(interval.start, start.addingTimeInterval(Double(slot) * 3600))
            let to = min(interval.end, start.addingTimeInterval(Double(slot + 1) * 3600))
            if to > from { body(slot, to.timeIntervalSince(from) / interval.duration) }
        }
    }

    var totalWork: Double { work.reduce(0, +) }

    /// Work and open time in the hour that starts at `date`; nil outside the log.
    func hour(at date: Date) -> (work: Double, open: Double)? {
        let index = Int((date.timeIntervalSince(start) / 3600).rounded(.down))
        return work.indices.contains(index) ? (work[index], open[index]) : nil
    }

    /// Work per hour by weekday (0 is Monday) and hour: a weekday's own
    /// average and the all-days average of that hour, half and half.
    func rhythm(calendar: Calendar) -> QuotaUsageRhythm? {
        var done = Array(repeating: Array(repeating: 0.0, count: 24), count: 7), seen = done
        for index in work.indices {
            let slot = QuotaUsageRhythm.slot(start.addingTimeInterval(Double(index) * 3600), calendar: calendar)
            done[slot.weekday][slot.hour] += work[index]
            seen[slot.weekday][slot.hour] += open[index]
        }
        return QuotaUsageRhythm(done: done, seen: seen, calendar: calendar)
    }
}

enum QuotaForecaster {
    /// How far back the courses draw from.
    static let days: Double = 28
    static let courses = 320
    // Set by `Scripts/quota_forecast_backtest.swift` on three months of real readings.
    /// How fast the last day's pace, against the usual one, fades from the hours ahead.
    static var fade: TimeInterval = 48 * 3600
    /// The chance that a course goes on to the day after the one it repeats:
    /// busy days come in runs, and without this the range is too narrow two days out.
    static var streak = 0.5
    /// How far whole courses differ in level (the standard deviation of the
    /// logarithm), for weeks unlike any of the last four.
    static var swing = 0.35

    /// The rest of a weekly window. Each course goes through the days ahead by
    /// repeating past days, hour for hour: recent ones, and ones that followed
    /// a day like the last, more often. Days on which the quota had run out count only while it
    /// lasted, and what a promotion made cheaper is priced for the hour it falls in.
    static func weekly(history: [ClaudeQuotaSeries], now: Date, meter: QuotaMeter = .plain,
                       calendar: Calendar = .current) -> (outlook: QuotaOutlook, rhythm: QuotaUsageRhythm)?
    {
        guard let weekly = history.first(where: { $0.id == "weekly" }),
              let cycle = weekly.cycles().last, cycle.interval.start <= now, cycle.interval.end > now,
              let latest = weekly.samples.last, latest.resetsAt != nil, latest.usedPercent < 100
        else { return nil }
        let closed = weekly.cycles().flatMap(\.exhausted)
        let since = now.addingTimeInterval(-days * 86_400)
        guard let log = QuotaWorkLog(series: weekly, since: since, until: now, meter: meter, closed: closed, calendar: calendar),
              log.totalWork > 0, now.timeIntervalSince(log.start) >= 3 * 86_400 else { return nil }
        // The 5-hour readings move seven times as much as the weekly ones, so
        // they time the work better; the weekly ones set how much it was.
        var shape = log, unit = 1.0
        if let fiveHour = history.first(where: { $0.id == "five-hour" }),
           let finer = QuotaWorkLog(series: fiveHour, since: since, until: now, meter: meter, closed: closed, calendar: calendar),
           finer.totalWork > 0
        {
            shape = finer
            unit = log.totalWork / finer.totalWork
        }
        guard let rhythm = shape.rhythm(calendar: calendar) else { return nil }

        // The days to repeat: those with at least a third of their usual work still possible.
        struct Donor { let day: Date; let weekday: Int; let weight: Double }
        /// Work in the 24 hours from `start`; time that was closed counts as usual.
        func dayOfWork(from start: Date) -> Double {
            (0..<24).reduce(0.0) { sum, hour in
                let date = start.addingTimeInterval(Double(hour) * 3600), usual = rhythm.rate(at: date)
                return sum + (shape.hour(at: date).map { $0.work + usual * (1 - $0.open) } ?? usual)
            }
        }
        let dayOfUse = rhythm.averageRate * 24
        let lastDay = dayOfWork(from: now.addingTimeInterval(-86_400))
        var donors: [Donor] = []
        var day = calendar.startOfDay(for: shape.start)
        while day < now {
            let weekday = QuotaUsageRhythm.slot(day, calendar: calendar).weekday
            var usual = 0.0, possible = 0.0
            for hour in 0..<24 {
                guard let entry = shape.hour(at: day.addingTimeInterval(Double(hour) * 3600)) else { continue }
                usual += rhythm.grid[weekday][hour]
                possible += rhythm.grid[weekday][hour] * entry.open
            }
            let whole = rhythm.grid[weekday].reduce(0, +)
            if whole > 0, usual > 0, possible >= whole / 3 {
                let unlike = (dayOfWork(from: day.addingTimeInterval(-86_400)) - lastDay) / (dayOfUse * 0.5)
                donors.append(Donor(day: day, weekday: weekday,
                                    weight: exp(-now.timeIntervalSince(day) / (30 * 86_400)) * (0.05 + exp(-unlike * unlike / 2))))
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        guard donors.count >= 4 else { return nil }

        // The last day's work against the usual for those hours.
        let lookback = max(cycle.interval.start, now.addingTimeInterval(-86_400))
        var recent = 0.0, usual = 0.0
        for piece in QuotaUsageRhythm.hours(in: DateInterval(start: lookback, end: now), calendar: calendar) {
            guard let entry = shape.hour(at: calendar.dateInterval(of: .hour, for: piece.start)?.start ?? piece.start) else { continue }
            recent += entry.work * piece.duration / 3600
            usual += rhythm.rate(at: piece.start) * piece.duration / 3600 * entry.open
        }
        // Too little usual use to compare with (a night, a new window) leaves the pace as it is.
        let level = usual > dayOfUse * 0.1 ? log2(min(4, max(0.25, (recent + dayOfUse * 0.1) / (usual + dayOfUse * 0.1)))) : 0

        // The hours ahead, with the calendar day each belongs to.
        let pieces = QuotaUsageRhythm.hours(in: DateInterval(start: now, end: cycle.interval.end), calendar: calendar)
        struct Hour { let day: Int; let hour: Int; let hours: Double; let factor: Double }
        var dayIndex: [Date: Int] = [:]
        let hours: [Hour] = pieces.map { piece in
            let slot = QuotaUsageRhythm.slot(piece.start, calendar: calendar)
            let day = calendar.startOfDay(for: piece.start)
            let index = dayIndex[day] ?? dayIndex.count
            dayIndex[day] = index
            let ahead = piece.start.timeIntervalSince(now)
            let factor = pow(2, level * exp(-ahead / fade)) * unit / meter.multiplier(at: piece.start)
            return Hour(day: index, hour: slot.hour, hours: piece.duration / 3600, factor: factor)
        }
        // What each donor adds in each hour of its day; hours it could not use follow the rhythm.
        let hourly: [[Double]] = donors.map { donor in
            (0..<24).map { hour in
                let usual = rhythm.grid[donor.weekday][hour]
                guard let entry = shape.hour(at: donor.day.addingTimeInterval(Double(hour) * 3600)) else { return usual }
                return entry.work + usual * (1 - entry.open)
            }
        }
        // Running totals of the donors' weights, to draw from.
        var sum = 0.0
        let running: [Double] = donors.map { donor in
            sum += donor.weight
            return sum
        }
        var dice = QuotaDice(seed: UInt64(max(0, cycle.interval.end.timeIntervalSince1970 / 3600)))
        let paths: [[Double]] = (0..<courses).map { _ in
            // Normally distributed around no change at all, so the middle course stays where it is.
            let swing = exp(self.swing * (-2 * Foundation.log(max(1e-12, dice.roll()))).squareRoot() * cos(2 * Double.pi * dice.roll()))
            var used = latest.usedPercent, picked = -1, donor = 0
            return hours.map { hour in
                if hour.day != picked {
                    picked = hour.day
                    let goesOn = dice.roll() < streak, target = dice.roll() * sum
                    if goesOn, hour.day > 0, donor + 1 < donors.count - 1 {
                        donor += 1
                    } else {
                        donor = running.firstIndex { $0 >= target } ?? running.count - 1
                    }
                }
                used += hourly[donor][hour.hour] * hour.hours * hour.factor * swing
                return used
            }
        }
        let start = QuotaOutlook.Point(date: now, low: latest.usedPercent, midLow: latest.usedPercent, median: latest.usedPercent,
                                       midHigh: latest.usedPercent, high: latest.usedPercent)
        guard var outlook = QuotaOutlook.make(start: start, dates: pieces.map(\.end), courses: paths,
                                              weights: Array(repeating: 1, count: paths.count), basis: donors.count)
        else { return nil }
        let usualAhead = pieces.map { rhythm.rate(at: $0.start) * $0.duration / meter.multiplier(at: $0.start) }
        let allAhead = usualAhead.reduce(0, +)
        if allAhead > 0 { outlook.todayShare = zip(hours, usualAhead).reduce(0.0) { $0 + ($1.0.day == 0 ? $1.1 : 0) } / allAhead }
        return (outlook, rhythm)
    }

    /// The rest of a 5-hour window, from how earlier windows went on from the
    /// same point: those used as fast over the last hour count the most.
    static func fiveHour(_ series: ClaudeQuotaSeries, cycles: [ClaudeQuotaSeries.Cycle], now: Date,
                         meter: QuotaMeter = .plain) -> QuotaOutlook?
    {
        guard let current = cycles.last, current.interval.start <= now, current.interval.end > now,
              let latest = series.samples.last, latest.resetsAt != nil, latest.usedPercent < 100 else { return nil }
        let elapsed = now.timeIntervalSince(current.interval.start)
        let left = current.interval.end.timeIntervalSince(now)
        guard elapsed >= 900, left >= 60 else { return nil }
        let step: TimeInterval = 600
        let count = max(1, Int((left / step).rounded(.up)))
        let offsets = (1...count).map { min(left, Double($0) * step) }
        let look = min(3600, elapsed)

        /// The used share of a past window at `date`, from its start at zero.
        func used(_ samples: ArraySlice<ClaudeQuotaSample>, _ cycle: ClaudeQuotaSeries.Cycle, at date: Date) -> Double {
            var low = samples.startIndex, high = samples.endIndex
            while low < high {
                let middle = (low + high) / 2
                if samples[middle].timestamp <= date { low = middle + 1 } else { high = middle }
            }
            guard low < samples.endIndex else { return samples.last?.usedPercent ?? 0 }
            let next = samples[low]
            let from = low > samples.startIndex ? samples[low - 1].timestamp : cycle.interval.start
            let before = low > samples.startIndex ? samples[low - 1].usedPercent : 0
            let span = next.timestamp.timeIntervalSince(from)
            return before + (next.usedPercent - before) * (span > 0 ? max(0, date.timeIntervalSince(from)) / span : 1)
        }
        func slice(_ cycle: ClaudeQuotaSeries.Cycle) -> ArraySlice<ClaudeQuotaSample> {
            func index(_ date: Date) -> Int {
                var low = 0, high = series.samples.count
                while low < high {
                    let middle = (low + high) / 2
                    if series.samples[middle].timestamp <= date { low = middle + 1 } else { high = middle }
                }
                return low
            }
            let from = index(cycle.interval.start), to = index(cycle.interval.end.addingTimeInterval(-1))
            return series.samples[from..<max(from, to)]
        }

        let here = slice(current)
        guard !here.isEmpty else { return nil }
        let rate = (latest.usedPercent - used(here, current, at: now.addingTimeInterval(-look))) * meter.multiplier(at: now)
        var paths: [[Double]] = [], weights: [Double] = []
        for cycle in cycles.dropLast() where cycle.peakPercent > 0 && cycle.interval.duration > elapsed + 60
            && cycle.interval.end > now.addingTimeInterval(-60 * 86_400)
        {
            let samples = slice(cycle)
            let at = cycle.interval.start.addingTimeInterval(elapsed)
            // A window needs a reading after this point to say how it went on.
            guard let last = samples.last, last.timestamp > at else { continue }
            let base = used(samples, cycle, at: at)
            guard base < 100 else { continue }
            let scale = meter.multiplier(at: at)
            let pace = (base - used(samples, cycle, at: at.addingTimeInterval(-look))) * scale
            let distance = (pace - rate) / max(6, 0.3 * max(rate, pace))
            let weight = exp(-distance * distance / 2) * exp(-now.timeIntervalSince(cycle.interval.start) / (45 * 86_400))
            guard weight > 0.01 else { continue }
            // Once a past window had run out, it goes on at the speed it ran out with.
            let spent = cycle.exhausted.first?.start
            let speed = spent.map { max(0, 100 - used(samples, cycle, at: $0.addingTimeInterval(-3600))) / 3600 } ?? 0
            paths.append(offsets.map { offset in
                let date = at.addingTimeInterval(offset)
                let beyond = spent.map { max(0, date.timeIntervalSince($0)) * speed } ?? 0
                let gained = max(0, used(samples, cycle, at: min(date, spent ?? date)) - base) + beyond
                return latest.usedPercent + gained * scale / meter.multiplier(at: now.addingTimeInterval(offset))
            })
            weights.append(weight)
        }
        // How many windows' worth the weights amount to.
        let sum = weights.reduce(0, +), squares = weights.reduce(0) { $0 + $1 * $1 }
        guard squares > 0, sum * sum / squares >= 8 else { return nil }
        let start = QuotaOutlook.Point(date: now, low: latest.usedPercent, midLow: latest.usedPercent, median: latest.usedPercent,
                                       midHigh: latest.usedPercent, high: latest.usedPercent)
        return QuotaOutlook.make(start: start, dates: offsets.map { now.addingTimeInterval($0) }, courses: paths,
                                 weights: weights, basis: paths.count)
    }
}
