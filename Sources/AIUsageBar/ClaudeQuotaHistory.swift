import Foundation

struct ClaudeQuotaSample: Codable, Hashable, Identifiable {
    let timestamp: Date
    let usedPercent: Double
    let resetsAt: Date?
    var id: Date { timestamp }
}

/// Where a rise in the shared quota most likely came from.
enum ClaudeQuotaSource: String, Hashable {
    /// Claude Code on this Mac was active during the rise.
    case claudeCode
    /// No local Claude Code activity: web, desktop or another machine.
    case otherDevices
}

struct ClaudeQuotaSeries: Hashable, Identifiable {
    let id: String
    let title: String
    let samples: [ClaudeQuotaSample]
    /// Source of each rising segment, keyed by the timestamp of the sample
    /// that ends it. Empty until `attributed(activeMinutes:)` runs.
    var sources: [Date: ClaudeQuotaSource] = [:]
    /// Percentage points of this window consumed in the series, by source.
    var claudeCodePoints: Double = 0
    var otherDevicePoints: Double = 0

    var attributedPoints: Double { claudeCodePoints + otherDevicePoints }

    var windowDuration: TimeInterval? {
        switch id {
        case "five-hour": return 5 * 3600
        case "weekly": return 7 * 86_400
        default: return nil
        }
    }

    /// When the window of the sample at `index` began: its reset time minus the
    /// window length, kept between the previous sample and this one. Falls back
    /// to the sample's own timestamp when the start cannot be derived.
    func windowStart(at index: Int) -> Date {
        let sample = samples[index]
        guard let resetsAt = sample.resetsAt, let duration = windowDuration else { return sample.timestamp }
        let start = resetsAt.addingTimeInterval(-duration)
        let earliest = index > 0 ? samples[index - 1].timestamp : .distantPast
        return min(max(start, earliest), sample.timestamp)
    }

    /// Splits quota consumption between local Claude Code and everything
    /// else, for rises after `since` (the span the activity log covers). A rise counts as Claude Code when Claude Code logged any usage
    /// between the two samples (with `slack` before the first, since the
    /// server reports usage with a short delay); otherwise it came from web,
    /// desktop or another device. Overlapping use is credited to Claude
    /// Code, so the other-device share is a lower bound.
    func attributed(activeMinutes: Set<Int>, since: Date = .distantPast, slack: TimeInterval = 180) -> ClaudeQuotaSeries {
        var result = self
        result.sources = [:]
        result.claudeCodePoints = 0
        result.otherDevicePoints = 0
        guard samples.count > 1 else { return result }
        for index in 1..<samples.count {
            let previous = samples[index - 1]
            let next = samples[index]
            let delta = next.usedPercent - previous.usedPercent
            guard previous.timestamp >= since, Self.connects(previous, next), delta > 0.05 else { continue }
            let first = Int(previous.timestamp.addingTimeInterval(-slack).timeIntervalSince1970 / 60)
            let last = Int(next.timestamp.timeIntervalSince1970 / 60)
            let local = first <= last && (first...last).contains { activeMinutes.contains($0) }
            result.sources[next.timestamp] = local ? .claudeCode : .otherDevices
            if local { result.claudeCodePoints += delta } else { result.otherDevicePoints += delta }
        }
        return result
    }

    /// Longest interval between two readings that still counts as observed.
    static let observedGap: TimeInterval = 3600

    /// Do not draw consumption through resets, corrections or an unobserved interval.
    static func connects(_ previous: ClaudeQuotaSample, _ next: ClaudeQuotaSample) -> Bool {
        next.timestamp > previous.timestamp &&
            next.timestamp.timeIntervalSince(previous.timestamp) <= observedGap &&
            sameWindow(previous, next) &&
            !(previous.resetsAt.map { $0 <= next.timestamp } ?? false) &&
            next.usedPercent >= previous.usedPercent
    }

    /// How the line passes between the readings at `index - 1` and `index`
    /// when they belong to different windows: it holds the old reading until
    /// `end` (the old window's reset), drops to zero, stays there until `start`
    /// (the new window's start) and rises from zero to the new reading. A new
    /// window always starts from zero, so it is never joined to the old one.
    /// Both times stay between the two readings; nil within one window.
    func reset(before index: Int) -> (end: Date, start: Date)? {
        guard index > 0, index < samples.count else { return nil }
        let previous = samples[index - 1], next = samples[index]
        guard next.timestamp > previous.timestamp else { return nil }
        if Self.sameWindow(previous, next, duration: windowDuration) {
            // Within one window only starting over early is a reset.
            let startedOver = previous.usedPercent - next.usedPercent >= Self.earlyResetDrop
            return startedOver ? (previous.timestamp, previous.timestamp) : nil
        }
        let start = windowStart(at: index)
        // A reading taken just after its own reset time still reports the old window.
        let end = min(max(previous.resetsAt ?? start, previous.timestamp), next.timestamp)
        return (end, max(start, end))
    }

    /// A drop at least this large within one window is a reset, not a correction.
    static let earlyResetDrop: Double = 25

    /// A window that started over before its reset time, keeping that time:
    /// a reset card, or a reset granted by Anthropic.
    static func restartedEarly(_ previous: ClaudeQuotaSample, _ next: ClaudeQuotaSample) -> Bool {
        sameWindow(previous, next) && previous.usedPercent - next.usedPercent >= earlyResetDrop
    }

    /// A drop at least this large between two readings of one window is usage
    /// handed back, not the point or so the server's figure wavers by.
    static let refundDrop: Double = 5

    /// Usage handed back within a window, short of starting it over: what is
    /// used from here on is new consumption, counted from the lower reading.
    static func handedBack(_ previous: ClaudeQuotaSample, _ next: ClaudeQuotaSample) -> Bool {
        sameWindow(previous, next) && previous.usedPercent - next.usedPercent >= refundDrop
    }

    /// Whether a window ended between the readings at `index - 1` and `index`.
    /// An idle account reports no window, so starting one after that is not a reset.
    func hasReset(before index: Int) -> Bool {
        guard index > 0, index < samples.count else { return false }
        let previous = samples[index - 1]
        return (previous.resetsAt != nil || previous.usedPercent > 0) && reset(before: index) != nil
    }

    /// Readings inside `range`, plus the nearest one on each side so the line
    /// runs on to the edges of a scrolled view.
    func within(_ range: DateInterval) -> ClaudeQuotaSeries {
        // Samples are sorted; binary search keeps scrolling through long histories cheap.
        func firstIndex(after date: Date, inclusive: Bool) -> Int {
            var low = 0, high = samples.count
            while low < high {
                let mid = (low + high) / 2
                let time = samples[mid].timestamp
                if inclusive ? time < date : time <= date { low = mid + 1 } else { high = mid }
            }
            return low
        }
        let lower = max(0, firstIndex(after: range.start, inclusive: true) - 1)
        let upper = min(samples.count, firstIndex(after: range.end, inclusive: false) + 1)
        return ClaudeQuotaSeries(id: id, title: title, samples: lower < upper ? Array(samples[lower..<upper]) : [],
                                 sources: sources, claudeCodePoints: claudeCodePoints, otherDevicePoints: otherDevicePoints)
    }

    /// Gaps longer than this are drawn as unrecorded: an hour over a day, about
    /// 15 hours over a month, so only real breaks stand out at either scale.
    static func longGap(over range: DateInterval) -> TimeInterval {
        max(observedGap, range.duration / 48)
    }

    /// Stretches with a reading at least every `maxGap`. A lone reading is a zero-length span.
    func recordedSpans(maxGap: TimeInterval) -> [DateInterval] {
        var spans: [DateInterval] = []
        for sample in samples {
            if let last = spans.last, sample.timestamp.timeIntervalSince(last.end) <= maxGap {
                spans[spans.count - 1] = DateInterval(start: last.start, end: sample.timestamp)
            } else {
                spans.append(DateInterval(start: sample.timestamp, duration: 0))
            }
        }
        return spans
    }

    /// At most one reading per `bucket` seconds, for drawing a long range.
    /// Readings on either side of a reset, correction or gap are always kept,
    /// as is the latest one, so the shape and the breaks stay exact.
    func thinned(bucket: TimeInterval) -> ClaudeQuotaSeries {
        guard bucket > 0, samples.count > 2 else { return self }
        var kept: [ClaudeQuotaSample] = []
        for (index, sample) in samples.enumerated() {
            let isEdge = index == 0 || index == samples.count - 1 ||
                !Self.connects(samples[index - 1], sample) || !Self.connects(sample, samples[index + 1])
            if isEdge || kept.last.map({ sample.timestamp.timeIntervalSince($0.timestamp) >= bucket }) ?? true {
                kept.append(sample)
            }
        }
        return ClaudeQuotaSeries(id: id, title: title, samples: kept, sources: sources,
                                 claudeCodePoints: claudeCodePoints, otherDevicePoints: otherDevicePoints)
    }

    /// The subscription month that contains `now`, given any renewal or
    /// expiry date (rolled by whole months). Without one, the last 30 days.
    static func billingCycle(now: Date, anchor: Date?, calendar: Calendar = .current) -> DateInterval {
        guard var end = anchor else { return DateInterval(start: now.addingTimeInterval(-30 * 86_400), end: now) }
        for _ in 0..<600 where end <= now {
            guard let next = calendar.date(byAdding: .month, value: 1, to: end) else { break }
            end = next
        }
        for _ in 0..<600 {
            guard let previous = calendar.date(byAdding: .month, value: -1, to: end), previous > now else { break }
            end = previous
        }
        let start = calendar.date(byAdding: .month, value: -1, to: end) ?? end.addingTimeInterval(-30 * 86_400)
        guard end > now, start <= now else { return DateInterval(start: now.addingTimeInterval(-30 * 86_400), end: now) }
        return DateInterval(start: start, end: end)
    }

    /// Percentage points consumed between readings inside `range`: rises
    /// within a window above its high-water mark, plus each new window's
    /// reading counted from zero. Tracking the window high-water mark keeps
    /// minor server-side downward jitter from counting as repeated spending.
    func consumedPoints(in range: DateInterval) -> Double {
        let steps = windowConsumptions()
        guard steps.count > 1 else { return 0 }
        var total = 0.0
        for index in 1..<samples.count where samples[index - 1].timestamp >= range.start
            && samples[index].timestamp <= range.end
        {
            total += steps[index]
        }
        return total
    }

    /// Points consumed between the readings at `index - 1` and `index`.
    func consumed(before index: Int) -> Double {
        let previous = samples[index - 1], next = samples[index]
        return reset(before: index) != nil ? next.usedPercent : max(0, next.usedPercent - previous.usedPercent)
    }

    /// Net new points consumed at each sample index (`0` at index 0), ignoring
    /// rebounds from small downward server fluctuations within the same window.
    /// After usage is handed back the count goes on from the lower reading.
    func windowConsumptions() -> [Double] {
        guard let first = samples.first else { return [] }
        var result = Array(repeating: 0.0, count: samples.count)
        var highWater = first.usedPercent
        for index in 1..<samples.count {
            let current = samples[index].usedPercent
            if reset(before: index) != nil {
                result[index] = max(0, current)
                highWater = max(0, current)
            } else if current > highWater {
                result[index] = current - highWater
                highWater = current
            } else if Self.handedBack(samples[index - 1], samples[index]) {
                highWater = current
            }
        }
        return result
    }

    /// Each rise, timed at the reading that ends it, from `start` on.
    func consumptionSteps(since start: Date = .distantPast) -> [(timestamp: Date, points: Double)] {
        let steps = windowConsumptions()
        guard steps.count > 1 else { return [] }
        return (1..<samples.count).compactMap { index in
            guard samples[index - 1].timestamp >= start else { return nil }
            let points = steps[index]
            return points > 0 ? (samples[index].timestamp, points) : nil
        }
    }

    /// One window of this series, from its start to its reset, with the
    /// stretches it was used up and how much was used at the last reading.
    /// A window that started over early ends there, and the next one begins,
    /// so two windows that were used never share any time.
    struct Cycle: Hashable {
        /// The stretch this allowance ran for: shorter than the window when a
        /// reset card ended it early, or began it part-way through.
        let interval: DateInterval
        /// The whole window as the server counts it, start to reset time.
        let window: DateInterval
        let exhausted: [DateInterval]
        let usedPercent: Double
        var peakPercent: Double = 0

        /// Shares more than an instant with `range`; touching its edge is not enough.
        func overlaps(_ range: DateInterval) -> Bool {
            min(interval.end, range.end) > max(interval.start, range.start)
        }

        /// Where an even pace through this allowance stands when the cycle
        /// ends: 100 at the window's reset, less when it was cut short. The
        /// allowance was meant to last until the reset either way.
        var evenPercentAtEnd: Double {
            let whole = window.end.timeIntervalSince(interval.start)
            return whole > 0 ? min(100, max(0, interval.duration / whole * 100)) : 100
        }
    }

    /// The windows with a known reset time, oldest first.
    func cycles() -> [Cycle] {
        guard let duration = windowDuration else { return [] }
        var result: [Cycle] = []
        var group: [ClaudeQuotaSample] = []
        // When the current group began by starting over early.
        var restartedAt: Date?
        func flush(endingEarlyAt early: Date?) {
            guard let resetsAt = group.last?.resetsAt, let last = group.last else { return }
            let window = DateInterval(start: resetsAt.addingTimeInterval(-duration), end: resetsAt)
            let start = max(window.start, restartedAt ?? .distantPast)
            let end = max(start, early ?? resetsAt)
            // From the first reading at 100% to the next one below it, or the window's end.
            var exhausted: [DateInterval] = []
            var since: Date?
            for sample in group {
                if sample.usedPercent >= 100 {
                    if since == nil { since = sample.timestamp }
                } else if let first = since {
                    exhausted.append(DateInterval(start: first, end: max(first, sample.timestamp)))
                    since = nil
                }
            }
            if let first = since { exhausted.append(DateInterval(start: first, end: max(first, end))) }
            result.append(Cycle(interval: DateInterval(start: start, end: end), window: window, exhausted: exhausted,
                                usedPercent: last.usedPercent,
                                peakPercent: group.map(\.usedPercent).max() ?? last.usedPercent))
        }
        for sample in samples where sample.resetsAt != nil {
            if let last = group.last {
                if !Self.sameWindow(last.resetsAt, sample.resetsAt) {
                    // A reset card on the 5-hour window moves its reset time:
                    // the new window begins before the old one's reset and
                    // takes its place, no earlier than the last reading that
                    // still showed the old one. An unused window is left
                    // whole: its reset only rolls on while nothing is used.
                    var replacedAt: Date?
                    if let reset = last.resetsAt, let next = sample.resetsAt, group.contains(where: { $0.usedPercent > 0 }) {
                        let begins = next.addingTimeInterval(-duration)
                        if begins < reset { replacedAt = min(reset, max(last.timestamp, begins)) }
                    }
                    flush(endingEarlyAt: replacedAt)
                    group = []
                    restartedAt = replacedAt
                } else if Self.restartedEarly(last, sample) {
                    flush(endingEarlyAt: last.timestamp)
                    group = []
                    restartedAt = last.timestamp
                }
            }
            group.append(sample)
        }
        flush(endingEarlyAt: nil)
        return result
    }

    /// How many full five-hour windows one weekly window holds, from the most
    /// recent weekly window with at least `minimumWeekly` points used, and how
    /// many are left in the current one. Both lanes are read at the same
    /// times, so their consumption over a window compares directly.
    static func fiveHourWindowsPerWeek(fiveHour: ClaudeQuotaSeries, weekly: ClaudeQuotaSeries,
                                       now: Date = Date(), minimumWeekly: Double = 20)
        -> (perWeek: Double, remaining: Double, fromCurrent: Bool)?
    {
        let cycles = weekly.cycles()
        guard let current = cycles.last, let latest = weekly.samples.last else { return nil }
        for cycle in cycles.reversed() {
            let span = DateInterval(start: cycle.interval.start, end: min(cycle.interval.end, now))
            let weeklyPoints = weekly.consumedPoints(in: span)
            let fiveHourPoints = fiveHour.consumedPoints(in: span)
            guard weeklyPoints >= minimumWeekly, fiveHourPoints > 0 else { continue }
            let perWeek = fiveHourPoints / weeklyPoints
            // A window whose reset has passed with no newer reading is spent anew.
            let used = current.interval.end > now ? latest.usedPercent : 0
            return (perWeek, max(0, 100 - used) / 100 * perWeek, cycle == current)
        }
        return nil
    }

    /// The server reports a window's reset time with a few seconds of drift
    /// between requests; a real new window moves it by hours.
    static func sameWindow(_ left: Date?, _ right: Date?) -> Bool {
        switch (left, right) {
        case (nil, nil): return true
        case let (l?, r?): return abs(l.timeIntervalSince(r)) <= 300
        default: return false
        }
    }

    /// Whether two consecutive readings are of one window. An idle account
    /// reports no reset time and no usage; a reading with usage but no reset
    /// time is one whose reset time could not be read. It goes with its
    /// neighbor, unless the neighbor's window was over by then or, given the
    /// window's `duration`, had not begun yet. Without this the line would
    /// drop to zero and start over wherever the reset time comes or goes,
    /// and everything used so far would count as spent again.
    static func sameWindow(_ previous: ClaudeQuotaSample, _ next: ClaudeQuotaSample, duration: TimeInterval? = nil) -> Bool {
        switch (previous.resetsAt, next.resetsAt) {
        case let (reset?, nil) where next.usedPercent > 0:
            return next.timestamp < reset
        case let (nil, reset?) where previous.usedPercent > 0:
            return duration.map { previous.timestamp >= reset.addingTimeInterval(-$0) } ?? true
        default:
            return sameWindow(previous.resetsAt, next.resetsAt)
        }
    }
}

extension ProviderSnapshot {
    var claudeSharedQuotaWindows: [(id: String, title: String, window: RateWindow)] {
        guard provider == "claude", source?.lowercased().contains("admin") != true else { return [] }
        let windows = [usage?.primary, usage?.secondary, usage?.tertiary].compactMap { $0 }
        var result: [(id: String, title: String, window: RateWindow)] = []
        for (id, title, minutes, fallback) in [
            ("five-hour", L("5 hours"), 300.0, usage?.primary),
            ("weekly", L("Weekly"), 10080.0, usage?.secondary),
        ] {
            let window = windows.first { $0.windowMinutes == minutes }
                ?? (fallback?.windowMinutes == nil ? fallback : nil)
            if let window = window, let percent = window.usedPercent, percent.isFinite, (0...100).contains(percent) {
                result.append((id, title, window))
            }
        }
        return result
    }

    // New quota history can use the CLI display identity without migrating token/cost ledgers.
    var claudeQuotaAccountKey: String? {
        let email = [usage?.identity?.accountEmail, usage?.accountEmail, account, cliAccountStatus?.email]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .first { !$0.isEmpty }
        guard provider == "claude", let email = email else { return nil }
        let org = (usage?.identity?.accountOrganization ?? usage?.accountOrganization ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return StableIdentifier.hash("claude::\(email)::\(org)")
    }
}

/// Reads and writes the quota history files (`[account: [lane: [reading]]]`).
///
/// The files are the JSON `JSONEncoder` has written from the start (ISO-8601
/// times to the second, sorted keys) and stay that, so every build reads
/// them. The coders are slow at it, though: about 2 s to read a few months of
/// readings and 0.2 s to write them, on the main thread, at launch and on
/// every new reading, and growing with a history that is kept for good. The
/// readings in their plain form are therefore read and written directly here.
/// Anything else (another date form, an odd value) goes through the coders as
/// before, so what is accepted, refused and written does not change.
enum QuotaHistoryFile {
    typealias Accounts = [String: [String: [ClaudeQuotaSample]]]

    static func decode(_ data: Data) throws -> Accounts {
        if let accounts = plainDecode(data) { return accounts }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Accounts.self, from: data)
    }

    static func encode(_ accounts: Accounts) throws -> Data {
        if let data = plainEncode(accounts) { return data }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(accounts)
    }

    /// Nil unless every reading is in the plain form.
    static func plainDecode(_ data: Data) -> Accounts? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? NSDictionary else { return nil }
        var accounts: Accounts = [:]
        var scratch = [UInt8](repeating: 0, count: timeLength)
        for (account, lanes) in root {
            guard let account = account as? String, let lanes = lanes as? NSDictionary else { return nil }
            var decoded: [String: [ClaudeQuotaSample]] = [:]
            for (lane, entries) in lanes {
                guard let lane = lane as? String, let entries = entries as? NSArray else { return nil }
                var samples: [ClaudeQuotaSample] = []
                samples.reserveCapacity(entries.count)
                for entry in entries {
                    guard let fields = entry as? NSDictionary,
                          let timestamp = (fields["timestamp"] as? NSString).flatMap({ time($0, scratch: &scratch) }),
                          let used = (fields["usedPercent"] as? NSNumber).flatMap(percent)
                    else { return nil }
                    var resetsAt: Date?
                    if let value = fields["resetsAt"] {
                        guard let text = value as? NSString, let date = time(text, scratch: &scratch) else { return nil }
                        resetsAt = date
                    }
                    samples.append(ClaudeQuotaSample(timestamp: timestamp, usedPercent: used, resetsAt: resetsAt))
                }
                decoded[lane] = samples
            }
            accounts[account] = decoded
        }
        return accounts
    }

    /// Nil unless every reading can be written in the plain form.
    static func plainEncode(_ accounts: Accounts) -> Data? {
        var out: [UInt8] = []
        let readings = accounts.values.reduce(0) { $0 + $1.values.reduce(0) { $0 + $1.count } }
        out.reserveCapacity(readings * 96 + 1024)
        out.append(UInt8(ascii: "{"))
        for (index, account) in accounts.keys.sorted().enumerated() {
            if index > 0 { out.append(UInt8(ascii: ",")) }
            guard appendKey(account, to: &out) else { return nil }
            out.append(UInt8(ascii: "{"))
            let lanes = accounts[account] ?? [:]
            for (index, lane) in lanes.keys.sorted().enumerated() {
                if index > 0 { out.append(UInt8(ascii: ",")) }
                guard appendKey(lane, to: &out) else { return nil }
                out.append(UInt8(ascii: "["))
                for (index, sample) in (lanes[lane] ?? []).enumerated() {
                    if index > 0 { out.append(UInt8(ascii: ",")) }
                    out.append(UInt8(ascii: "{"))
                    if let resetsAt = sample.resetsAt {
                        out.append(contentsOf: resetsKey)
                        guard appendTime(resetsAt, to: &out) else { return nil }
                        out.append(UInt8(ascii: ","))
                    }
                    out.append(contentsOf: timestampKey)
                    guard appendTime(sample.timestamp, to: &out), sample.usedPercent.isFinite else { return nil }
                    out.append(contentsOf: usedKey)
                    let used = sample.usedPercent
                    if used == used.rounded(), abs(used) < 1e15 {
                        out.append(contentsOf: String(Int64(used)).utf8)
                    } else {
                        // Seventeen digits, as the coder writes a fraction: always enough to read the same value back.
                        out.append(contentsOf: String(format: "%.17g", used).utf8)
                    }
                    out.append(UInt8(ascii: "}"))
                }
                out.append(UInt8(ascii: "]"))
            }
            out.append(UInt8(ascii: "}"))
        }
        out.append(UInt8(ascii: "}"))
        return Data(out)
    }

    private static let resetsKey = Array("\"resetsAt\":".utf8)
    private static let timestampKey = Array("\"timestamp\":".utf8)
    private static let usedKey = Array(",\"usedPercent\":".utf8)
    /// `2026-12-01T05:37:38Z`
    private static let timeLength = 20
    /// The first second of the year 10000, past what four digits can say.
    private static let endOfYears: TimeInterval = 253_402_300_800

    /// A JSON number as the value the coders read from it. Fractions with
    /// more digits than a `Double` holds arrive as decimals; they count only
    /// when rounding them leaves no doubt.
    private static func percent(_ number: NSNumber) -> Double? {
        guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        if let decimal = number as? NSDecimalNumber {
            guard let exact = Double(decimal.stringValue), exact == decimal.doubleValue else { return nil }
            return exact
        }
        return number.doubleValue
    }

    /// `"key":`, escaped as JSON.
    private static func appendKey(_ key: String, to out: inout [UInt8]) -> Bool {
        guard let quoted = try? JSONSerialization.data(withJSONObject: [key]), quoted.count >= 4 else { return false }
        out.append(contentsOf: quoted.dropFirst().dropLast())
        out.append(UInt8(ascii: ":"))
        return true
    }

    /// A whole second from 1970 up to the year 9999, as `"yyyy-MM-ddTHH:mm:ssZ"`.
    private static func appendTime(_ date: Date, to out: inout [UInt8]) -> Bool {
        let seconds = date.timeIntervalSince1970
        guard seconds >= 0, seconds < endOfYears, seconds == seconds.rounded(.down) else { return false }
        let total = Int(seconds)
        let (year, month, day) = civil(daysSince1970: total / 86_400)
        let inDay = total % 86_400
        func digits(_ value: Int, _ count: Int) {
            var divisor = 1
            for _ in 1..<count { divisor *= 10 }
            var rest = value
            for _ in 0..<count {
                out.append(UInt8(ascii: "0") + UInt8(rest / divisor))
                rest %= divisor
                divisor /= 10
            }
        }
        out.append(UInt8(ascii: "\""))
        digits(year, 4); out.append(UInt8(ascii: "-")); digits(month, 2); out.append(UInt8(ascii: "-")); digits(day, 2)
        out.append(UInt8(ascii: "T"))
        digits(inDay / 3600, 2); out.append(UInt8(ascii: ":")); digits(inDay % 3600 / 60, 2)
        out.append(UInt8(ascii: ":")); digits(inDay % 60, 2)
        out.append(UInt8(ascii: "Z")); out.append(UInt8(ascii: "\""))
        return true
    }

    /// Exactly `yyyy-MM-ddTHH:mm:ssZ` from 1970 on, naming a real day and time.
    private static func time(_ text: NSString, scratch: inout [UInt8]) -> Date? {
        guard text.length == timeLength else { return nil }
        var used = 0
        guard text.getBytes(&scratch, maxLength: timeLength, usedLength: &used, encoding: String.Encoding.ascii.rawValue,
                            options: [], range: NSRange(location: 0, length: timeLength), remaining: nil),
              used == timeLength
        else { return nil }
        func number(_ start: Int, _ count: Int) -> Int? {
            var value = 0
            for index in start..<(start + count) {
                let digit = Int(scratch[index]) - 48
                guard (0...9).contains(digit) else { return nil }
                value = value * 10 + digit
            }
            return value
        }
        guard scratch[4] == UInt8(ascii: "-"), scratch[7] == UInt8(ascii: "-"), scratch[10] == UInt8(ascii: "T"),
              scratch[13] == UInt8(ascii: ":"), scratch[16] == UInt8(ascii: ":"), scratch[19] == UInt8(ascii: "Z"),
              let year = number(0, 4), let month = number(5, 2), let day = number(8, 2),
              let hour = number(11, 2), let minute = number(14, 2), let second = number(17, 2),
              year >= 1970, (1...12).contains(month), hour < 24, minute < 60, second < 60
        else { return nil }
        let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard day >= 1, day <= lengths[month - 1] else { return nil }
        let days = daysSince1970(year: year, month: month, day: day)
        return Date(timeIntervalSince1970: TimeInterval(days * 86_400 + hour * 3600 + minute * 60 + second))
    }

    // The Gregorian calendar by arithmetic (days in 400-year eras, March first).
    private static func daysSince1970(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = y / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    private static func civil(daysSince1970 days: Int) -> (year: Int, month: Int, day: Int) {
        let z = days + 719_468
        let era = z / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shifted = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * shifted + 2) / 5 + 1
        let month = shifted < 10 ? shifted + 3 : shifted - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, day)
    }
}

/// Account quota percentages stay separate from token and estimated-cost history.
/// History is kept indefinitely: about 15 KB a day on disk.
final class ClaudeQuotaHistoryStore {
    private let fileURL: URL
    private var accounts: [String: [String: [ClaudeQuotaSample]]] = [:]
    private var canSave = true
    private(set) var persistenceError: String?

    init(storageDirectory: URL? = nil) {
        let root = storageDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AIUsageBar", isDirectory: true)
        fileURL = root.appendingPathComponent("claude-quota-history-v1.json")
        if FileManager.default.fileExists(atPath: fileURL.path) {
            do {
                accounts = try QuotaHistoryFile.decode(Data(contentsOf: fileURL))
            } catch {
                canSave = false
                persistenceError = L("Quota history could not be read; the original file is preserved.")
            }
        }
    }

    func record(snapshot: ProviderSnapshot, now: Date = Date()) -> [ClaudeQuotaSeries] {
        guard let key = snapshot.claudeQuotaAccountKey else { return [] }
        // Only upstream measurement times can create samples. Enrichment, currency changes,
        // errors and repeated cached responses must never fabricate fresh observations.
        if snapshot.error == nil, let reportedTime = snapshot.usage?.updatedAt,
           reportedTime <= now {
            // ISO-8601 persistence uses seconds; keep in-memory identity at the same precision.
            let measured = Date(timeIntervalSince1970: floor(reportedTime.timeIntervalSince1970))
            var changed = false
            for lane in snapshot.claudeSharedQuotaWindows {
                var samples = accounts[key]?[lane.id] ?? []
                guard samples.last.map({ measured > $0.timestamp }) ?? true else { continue }
                samples.append(ClaudeQuotaSample(timestamp: measured, usedPercent: lane.window.usedPercent!,
                    resetsAt: lane.window.resetsAt.map { Date(timeIntervalSince1970: floor($0.timeIntervalSince1970)) }))
                accounts[key, default: [:]][lane.id] = samples
                changed = true
            }
            if changed {
                for account in Array(accounts.keys) {
                    var lanes = accounts[account] ?? [:]
                    for (lane, samples) in lanes {
                        lanes[lane] = samples.filter {
                            $0.timestamp <= now && $0.usedPercent.isFinite && (0...100).contains($0.usedPercent)
                        }.sorted { $0.timestamp < $1.timestamp }
                    }
                    accounts[account] = lanes.values.allSatisfy({ $0.isEmpty }) ? nil : lanes
                }
                save()
            }
        }
        // The whole history; the view shows a range of it and can be scrolled back.
        return [("five-hour", L("5 hours")), ("weekly", L("Weekly"))].compactMap { id, title in
            let samples = (accounts[key]?[id] ?? []).filter {
                $0.timestamp <= now && $0.usedPercent.isFinite && (0...100).contains($0.usedPercent)
            }.sorted { $0.timestamp < $1.timestamp }
            return samples.isEmpty ? nil : ClaudeQuotaSeries(id: id, title: title, samples: samples)
        }
    }

    private func save() {
        guard canSave else { return }
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            try QuotaHistoryFile.encode(accounts).write(to: fileURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            persistenceError = nil
        } catch {
            persistenceError = L("Quota history could not be saved. Current quotas are still available.")
        }
    }
}

/// One independent quota pool (for example Antigravity's Gemini pool vs its
/// Claude/GPT pool), holding its 5-hour and weekly series together so pace,
/// companion curves and weekly-to-5h ratios compare matching windows.
struct QuotaTrendPool: Hashable, Identifiable {
    let id: String
    let title: String
    let series: [ClaudeQuotaSeries]
}

/// Persists Antigravity quota percentages per pool (Gemini, Claude/GPT) and
/// window (5-hour, weekly) in `antigravity-quota-history-v1.json`.
final class AntigravityQuotaHistoryStore {
    private let fileURL: URL
    private var accounts: [String: [String: [ClaudeQuotaSample]]] = [:]
    private var canSave = true
    private(set) var persistenceError: String?

    init(storageDirectory: URL? = nil) {
        let root = storageDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AIUsageBar", isDirectory: true)
        fileURL = root.appendingPathComponent("antigravity-quota-history-v1.json")
        if FileManager.default.fileExists(atPath: fileURL.path) {
            do {
                accounts = try QuotaHistoryFile.decode(Data(contentsOf: fileURL))
            } catch {
                canSave = false
                persistenceError = L("Quota history could not be read; the original file is preserved.")
            }
        }
    }

    func record(snapshot: ProviderSnapshot, now: Date = Date()) -> [QuotaTrendPool] {
        guard let key = snapshot.antigravityQuotaAccountKey else { return [] }
        var customTitles: [String: String] = [:]
        for lane in snapshot.antigravityQuotaWindows {
            customTitles[lane.poolID] = lane.poolTitle
        }
        if snapshot.error == nil, let reportedTime = snapshot.usage?.updatedAt,
           reportedTime <= now
        {
            let measured = Date(timeIntervalSince1970: floor(reportedTime.timeIntervalSince1970))
            var changed = false
            for lane in snapshot.antigravityQuotaWindows {
                let composite = "\(lane.poolID)::\(lane.windowID)"
                var samples = accounts[key]?[composite] ?? []
                guard samples.last.map({ measured > $0.timestamp }) ?? true else { continue }
                samples.append(ClaudeQuotaSample(
                    timestamp: measured,
                    usedPercent: lane.window.usedPercent!,
                    resetsAt: lane.window.resetsAt.map { Date(timeIntervalSince1970: floor($0.timeIntervalSince1970)) }))
                accounts[key, default: [:]][composite] = samples
                changed = true
            }
            if changed {
                for account in Array(accounts.keys) {
                    var lanes = accounts[account] ?? [:]
                    for (lane, samples) in lanes {
                        lanes[lane] = samples.filter {
                            $0.timestamp <= now && $0.usedPercent.isFinite && (0...100).contains($0.usedPercent)
                        }.sorted { $0.timestamp < $1.timestamp }
                    }
                    accounts[account] = lanes.values.allSatisfy({ $0.isEmpty }) ? nil : lanes
                }
                save()
            }
        }

        let storedLanes = accounts[key] ?? [:]
        var poolIDs = Set<String>()
        for composite in storedLanes.keys {
            if let range = composite.range(of: "::") {
                poolIDs.insert(String(composite[..<range.lowerBound]))
            }
        }
        let orderedPools = poolIDs.sorted { lhs, rhs in
            let leftRank = Self.poolRank(lhs), rightRank = Self.poolRank(rhs)
            return leftRank != rightRank ? leftRank < rightRank : lhs < rhs
        }
        return orderedPools.compactMap { poolID in
            let series: [ClaudeQuotaSeries] = [("five-hour", L("5 hours")), ("weekly", L("Weekly"))].compactMap { id, title in
                let composite = "\(poolID)::\(id)"
                let samples = (storedLanes[composite] ?? []).filter {
                    $0.timestamp <= now && $0.usedPercent.isFinite && (0...100).contains($0.usedPercent)
                }.sorted { $0.timestamp < $1.timestamp }
                guard !samples.isEmpty else { return nil }
                let raw = ClaudeQuotaSeries(id: id, title: title, samples: samples)
                return ClaudeQuotaSeries(id: id, title: title,
                                         samples: Self.withoutIdleWindows(samples, duration: raw.windowDuration))
            }
            guard !series.isEmpty else { return nil }
            let title = Self.poolTitle(for: poolID, fallback: customTitles[poolID])
            return QuotaTrendPool(id: poolID, title: title, series: series)
        }
    }

    /// Antigravity keeps reporting a window that has not started: usage 0 and
    /// a reset time one full window after the reading, moving on with every
    /// refresh. Those readings get no reset time, as for an idle Claude account,
    /// so an idle stretch is one flat line instead of a new window, and a
    /// "reset", at every refresh.
    static func withoutIdleWindows(_ samples: [ClaudeQuotaSample], duration: TimeInterval?) -> [ClaudeQuotaSample] {
        guard let duration = duration else { return samples }
        return samples.map { sample in
            guard let resetsAt = sample.resetsAt, sample.usedPercent < 0.01,
                  abs(resetsAt.timeIntervalSince(sample.timestamp) - duration) <= 180
            else { return sample }
            return ClaudeQuotaSample(timestamp: sample.timestamp, usedPercent: sample.usedPercent, resetsAt: nil)
        }
    }

    private static func poolRank(_ id: String) -> Int {
        switch id {
        case "gemini": return 0
        case "claude-gpt": return 1
        case "gemini-argon": return 2
        default: return 3
        }
    }

    private static func poolTitle(for id: String, fallback: String?) -> String {
        switch id {
        case "gemini": return L("Gemini")
        case "claude-gpt": return L("Claude/GPT")
        case "gemini-argon": return L("Gemini Argon")
        default:
            if let fallback = fallback, !fallback.isEmpty { return fallback }
            return id.replacingOccurrences(of: "-", with: " ").capitalized
        }
    }

    private func save() {
        guard canSave else { return }
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            try QuotaHistoryFile.encode(accounts).write(to: fileURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            persistenceError = nil
        } catch {
            persistenceError = L("Quota history could not be saved. Current quotas are still available.")
        }
    }
}
