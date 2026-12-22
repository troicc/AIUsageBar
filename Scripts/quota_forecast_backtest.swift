import Foundation

/// Scores the forecasts against what then happened, on a copy of the real
/// quota history: at many moments of every past window, only the readings up
/// to then are used. Prints the older single-line forecast beside the current one.
///
///   quota_forecast_backtest [history.json] [weekly|five-hour] [fade-hours streak swing]
@main
struct QuotaForecastBacktest {
    struct Score {
        var error: [Double] = []
        var older: [Double] = []
        var inside = 0
        var bias: [Double] = []
        /// The window each entry belongs to: entries of one window rise and fall together.
        var window = 0
        var windows: [Int] = []
        mutating func add(actual: Double, point: QuotaOutlook.Point, older old: Double) {
            error.append(abs(point.median - actual))
            older.append(abs(old - actual))
            bias.append(point.median - actual)
            windows.append(window)
            if actual >= point.low - 0.5, actual <= point.high + 0.5 { inside += 1 }
        }
        func line(_ title: String) -> String {
            let n = Double(max(1, error.count))
            func mean(_ values: [Double]) -> Double { values.reduce(0, +) / n }
            // The gain and its standard error, over whole windows.
            var gains: [Int: Double] = [:]
            for index in error.indices { gains[windows[index], default: 0] += (older[index] - error[index]) / n }
            let spread = gains.values.reduce(0) { $0 + pow($1 - mean(zip(older, error).map { $0 - $1 }) / Double(gains.count), 2) }.squareRoot()
            return String(format: "%@ n %4d  error now %5.2f  older %5.2f  gain %+5.2f ± %.2f  bias %+5.2f  in the 80%% band %3.0f%%",
                          title, error.count, mean(error), mean(older), mean(older) - mean(error), spread, mean(bias), Double(inside) / n * 100)
        }
    }

    static func main() throws {
        let arguments = CommandLine.arguments
        let path = arguments.count > 1 ? arguments[1]
            : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("AIUsageBar/claude-quota-history-v1.json").path
        let accounts = try QuotaHistoryFile.decode(Data(contentsOf: URL(fileURLWithPath: path)))
        guard let lanes = accounts.values.max(by: { ($0["weekly"]?.count ?? 0) < ($1["weekly"]?.count ?? 0) }) else { return }
        let which = arguments.count > 2 ? arguments[2] : "both"
        if arguments.count > 5, let fade = Double(arguments[3]), let streak = Double(arguments[4]), let swing = Double(arguments[5]) {
            QuotaForecaster.fade = fade * 3600
            QuotaForecaster.streak = streak
            QuotaForecaster.swing = swing
        }
        let history = ["five-hour", "weekly"].compactMap { id in
            lanes[id].map { ClaudeQuotaSeries(id: id, title: id, samples: $0.sorted { $0.timestamp < $1.timestamp }) }
        }
        let meter = QuotaMeter.claude(history: history)
        if which != "five-hour" { weekly(history, meter) }
        if which != "weekly" { fiveHour(history, meter) }
    }

    static func until(_ date: Date, _ history: [ClaudeQuotaSeries]) -> [ClaudeQuotaSeries] {
        history.map { ClaudeQuotaSeries(id: $0.id, title: $0.title, samples: Array($0.samples.prefix { $0.timestamp <= date })) }
    }

    /// The used share at `date`, from the last reading of `cycle` before it.
    static func actual(_ series: ClaudeQuotaSeries, _ cycle: ClaudeQuotaSeries.Cycle, at date: Date) -> Double? {
        series.samples.last { $0.timestamp <= date && $0.timestamp >= cycle.interval.start }?.usedPercent
    }

    static func weekly(_ history: [ClaudeQuotaSeries], _ meter: QuotaMeter) {
        let lane = history.first { $0.id == "weekly" }!
        var day = Score(), twoDays = Score(), reset = Score()
        var brier = 0.0, brierOlder = 0.0, base = 0.0, count = 0.0, lasted = 0.0
        let began = Date()
        var slowest = 0.0
        for (index, cycle) in lane.cycles().dropLast().enumerated() where cycle.interval.start > lane.samples[0].timestamp.addingTimeInterval(10 * 86_400) {
            day.window = index; twoDays.window = index; reset.window = index
            var now = cycle.interval.start.addingTimeInterval(8 * 3600)
            while now < cycle.interval.end.addingTimeInterval(-6 * 3600) {
                defer { now = now.addingTimeInterval(8 * 3600) }
                let known = until(now, history)
                let weekly = known.first { $0.id == "weekly" }!
                guard let last = weekly.samples.last, last.usedPercent < 100, now.timeIntervalSince(last.timestamp) < 3 * 3600,
                      let older = weekly.pace(now: now, lookback: 86_400, rhythm: QuotaUsageRhythm.make(from: known[0], now: now)),
                      older.isMeasured, older.cycle.end == cycle.window.end || abs(older.cycle.end.timeIntervalSince(cycle.window.end)) < 600
                else { continue }
                let clock = Date()
                guard let outlook = QuotaForecaster.weekly(history: known, now: now, meter: meter)?.outlook else { continue }
                slowest = max(slowest, Date().timeIntervalSince(clock))
                for (hours, add) in [(24.0, { (a: Double, p: QuotaOutlook.Point, o: Double) in day.add(actual: a, point: p, older: o) }),
                                     (48.0, { twoDays.add(actual: $0, point: $1, older: $2) })] {
                    let date = now.addingTimeInterval(hours * 3600)
                    guard date <= cycle.interval.end, let truth = actual(lane, cycle, at: date), let point = outlook.point(at: date) else { continue }
                    add(truth, point, older.projectedPercent(at: date, now: now))
                }
                // Only windows that ran their full time say how they ended.
                guard cycle.interval.end == cycle.window.end || !cycle.exhausted.isEmpty, let end = outlook.points.last else { continue }
                reset.add(actual: cycle.peakPercent, point: end, older: older.projectedAtReset(now: now))
                let lasts = cycle.exhausted.isEmpty ? 1.0 : 0.0
                brier += pow(outlook.lastsChance - lasts, 2)
                brierOlder += pow((older.runsOutAt == nil ? 1 : 0) - lasts, 2)
                lasted += lasts
                count += 1
            }
        }
        base = lasted / max(1, count)
        print("WEEKLY  fade \(QuotaForecaster.fade / 3600) h streak \(QuotaForecaster.streak) swing \(QuotaForecaster.swing)")
        print(day.line("  after 24 h "))
        print(twoDays.line("  after 48 h "))
        print(reset.line("  at reset   "))
        print(String(format: "  lasts to the reset: Brier now %.3f, older yes/no %.3f, base rate %.3f (%.0f%% lasted, n %.0f)",
                     brier / max(1, count), brierOlder / max(1, count), base * (1 - base), base * 100, count))
        print(String(format: "  %.1f s in all, slowest forecast %.0f ms", Date().timeIntervalSince(began), slowest * 1000))
    }

    static func fiveHour(_ history: [ClaudeQuotaSeries], _ meter: QuotaMeter) {
        let lane = history.first { $0.id == "five-hour" }!
        let cycles = lane.cycles()
        var hour = Score(), reset = Score()
        var brier = 0.0, brierOlder = 0.0, lasted = 0.0, count = 0.0
        let began = Date()
        for (index, cycle) in cycles.enumerated().dropFirst(40) where index < cycles.count - 1 && cycle.peakPercent >= 5 {
            hour.window = index; reset.window = index
            for elapsed in [1.0, 2, 3, 4] {
                let now = cycle.interval.start.addingTimeInterval(elapsed * 3600)
                guard now < cycle.interval.end.addingTimeInterval(-600) else { continue }
                let known = ClaudeQuotaSeries(id: lane.id, title: lane.title, samples: Array(lane.samples.prefix { $0.timestamp <= now }))
                guard let last = known.samples.last, last.timestamp >= cycle.interval.start, last.usedPercent < 100,
                      now.timeIntervalSince(last.timestamp) < 1200, let older = known.pace(now: now, lookback: 3600),
                      let outlook = QuotaForecaster.fiveHour(known, cycles: known.cycles(), now: now, meter: meter) else { continue }
                let date = now.addingTimeInterval(3600)
                if date <= cycle.interval.end, let truth = actual(lane, cycle, at: date), let point = outlook.point(at: date) {
                    hour.add(actual: truth, point: point, older: older.projectedPercent(at: date, now: now))
                }
                guard let end = outlook.points.last else { continue }
                reset.add(actual: cycle.peakPercent, point: end, older: older.projectedAtReset(now: now))
                let lasts = cycle.exhausted.isEmpty ? 1.0 : 0.0
                brier += pow(outlook.lastsChance - lasts, 2)
                brierOlder += pow((older.runsOutAt == nil ? 1 : 0) - lasts, 2)
                lasted += lasts
                count += 1
            }
        }
        let base = lasted / max(1, count)
        print("5 HOURS")
        print(hour.line("  after 1 h  "))
        print(reset.line("  at reset   "))
        print(String(format: "  lasts to the reset: Brier now %.3f, older yes/no %.3f, base rate %.3f (%.0f%% lasted, n %.0f)",
                     brier / max(1, count), brierOlder / max(1, count), base * (1 - base), base * 100, count))
        print(String(format: "  %.1f s in all", Date().timeIntervalSince(began)))
    }
}
