import Foundation

// When the engine reports a window's reset text but no reset date, the App reads the date from the text.
// Claude Code 2.1.345 writes "Resets 1:30pm (Asia/Shanghai) · 37m of 5h", and the engine, which parses the
// whole line as a time, gave up on it: the 5-hour window lost its reset time and forecast.

private func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("Reset description regression failed: \(message)\n").utf8))
    exit(1)
}

private func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fail(message) }
}

private let iso = ISO8601DateFormatter()
private func date(_ text: String) -> Date { iso.date(from: text)! }

private func parsed(_ text: String, window: Double?, now: String) -> Date? {
    ResetDescriptionParser.resetDate(from: text, windowMinutes: window, now: date(now))
}

private func expect(_ text: String, window: Double?, now: String, _ expected: String?, _ label: String) {
    let actual = parsed(text, window: window, now: now)
    let wanted = expected.map(date)
    require(actual == wanted, "\(label): \(text) at \(now) gave \(actual.map(iso.string) ?? "nil"), want \(expected ?? "nil")")
}

// What the engine returned on 2026-12-11 (09:09 in Shanghai).
let now = "2026-12-11T01:09:49Z"
expect("Resets 1:30pm (Asia/Shanghai) · 37m of 5h", window: 300, now: now, "2026-12-11T05:30:00Z", "5-hour with note")
expect("Resets Dec 18, 7am (Asia/Shanghai) · day 1 of 7", window: 10080, now: now, "2026-12-17T23:00:00Z",
       "weekly with note")
// The forms before 2.1.345 still read the same.
expect("Resets 4:50pm (Asia/Shanghai)", window: 300, now: "2026-12-02T05:53:53Z", "2026-12-02T08:50:00Z", "plain time")
expect("Resets Dec 18, 7am (Asia/Shanghai)", window: 10080, now: now, "2026-12-17T23:00:00Z", "plain date")
expect("Resets Dec18,7am(Asia/Shanghai)", window: 10080, now: now, "2026-12-17T23:00:00Z", "squeezed date")
expect("Resets Dec 17 at 7:00 AM (UTC)", window: 10080, now: now, "2026-12-17T07:00:00Z", "spelled-out am")
expect("Resets Jan 2, 2027 at 9am (UTC)", window: 43200, now: now, "2027-01-02T09:00:00Z", "explicit year")
expect("Resets in 4h 21m", window: 300, now: now, "2026-12-11T05:30:49Z", "relative")
// A weekly reset in early January read in late December belongs to next year.
expect("Resets Jan 3, 7am (UTC)", window: 10080, now: "2026-12-29T00:00:00Z", "2027-01-03T07:00:00Z", "year turn")
// Past midnight in Shanghai, a 1am reset is the same calendar day.
expect("Resets 1am (Asia/Shanghai)", window: 300, now: "2026-12-10T15:30:00Z", "2026-12-10T17:00:00Z", "after midnight")
// A reset the CLI still shows a minute after it passed stays in the window that just ended.
expect("Resets 1:30pm (Asia/Shanghai)", window: 300, now: "2026-12-11T05:31:00Z", "2026-12-11T05:30:00Z",
       "just passed")
// Only the window's own length counts as "near": at 8pm, 1:30pm is neither the next 5-hour reset (tomorrow)
// nor one that just passed.
expect("Resets 1:30pm (Asia/Shanghai)", window: 300, now: "2026-12-11T12:00:00Z", nil, "out of window")
// Time zone abbreviations and the zone of the Mac when none is given.
expect("Resets 3pm (PST)", window: 300, now: "2026-12-11T20:00:00Z", "2026-12-11T23:00:00Z", "abbreviation")
// When the time cannot be read, "Nm of 5h" places the reset to the minute.
expect("Resets soon · 37m of 5h", window: 300, now: now, "2026-12-11T05:33:00Z", "elapsed fallback")
expect("Resets soon · 2h 5m of 5h", window: 300, now: now, "2026-12-11T04:05:00Z", "elapsed hours")
expect("Resets soon · 37m of 4h", window: 300, now: now, nil, "elapsed of another window")
expect("Resets soon · 37 of 5h", window: 300, now: now, nil, "elapsed without unit")
expect("Resets soon · day 1 of 7", window: 10080, now: now, nil, "day count is not a time")
// Text that is not a reset time.
expect("Monthly plan", window: 43200, now: now, nil, "no reset word")
expect("Resets", window: 300, now: now, nil, "nothing after the word")
expect("Resets monthly", window: 43200, now: now, nil, "no time")
require(ResetDescriptionParser.resetDate(from: nil, windowMinutes: 300) == nil, "nil text")

// Decoding: the date the engine sends wins; the text fills in only when the date is missing.
func window(_ json: String) -> RateWindow {
    try! JSONCoding.decoder.decode(RateWindow.self, from: Data(json.utf8))
}
let sent = window(#"{"usedPercent":22,"windowMinutes":300,"resetsAt":"2026-12-11T05:31:00Z","resetDescription":"Resets 1:30pm (Asia/Shanghai)"}"#)
require(sent.resetsAt == date("2026-12-11T05:31:00Z"), "engine date replaced")
let missing = window(#"{"usedPercent":22,"windowMinutes":300,"resetDescription":"Resets in 4h 21m · 37m of 5h"}"#)
require(missing.usedPercent == 22 && missing.windowMinutes == 300, "decoded fields")
let fourHoursTwentyOne: TimeInterval = 4 * 3600 + 21 * 60
let missingOffset: TimeInterval = missing.resetsAt?.timeIntervalSinceNow ?? 0
require(abs(missingOffset - fourHoursTwentyOne) < 60, "date from text when the engine sent none")
let none = window(#"{"usedPercent":0,"windowMinutes":300}"#)
require(none.resetsAt == nil, "no text, no date")
let snapshot = try! JSONCoding.decoder.decode(ProviderSnapshot.self, from: Data(#"""
{"provider":"claude","usage":{"primary":{"usedPercent":22,"windowMinutes":300,
"resetDescription":"Resets in 2h · 3h of 5h"},"secondary":{"usedPercent":3,"windowMinutes":10080,
"resetDescription":"Resets in 6d 21h · day 1 of 7"}}}
"""#.utf8))
require(snapshot.usage?.primary?.resetsAt != nil, "snapshot five-hour")
require(snapshot.usage?.secondary?.resetsAt != nil, "snapshot weekly")
// A malformed date the engine sends is still an error, as before.
require((try? JSONCoding.decoder.decode(RateWindow.self, from: Data(#"{"resetsAt":"soon"}"#.utf8))) == nil,
        "bad date accepted")

print("Reset description regression passed")
