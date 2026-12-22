import Testing
import Foundation
@testable import llm_usage

struct UsageDatesTests {
    @Test func weekRangeFollowsLocalCalendar() {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        // Sunday 2026-12-20 15:30 New York — Sunday belongs to the week that
        // started Monday 2026-12-14.
        let now = cal.date(from: DateComponents(calendar: cal, timeZone: cal.timeZone,
                                                year: 2026, month: 12, day: 20,
                                                hour: 15, minute: 30))!
        let (weekStart, weekEnd) = UsageDates.weekRange(now: now, cal: cal)
        #expect(weekStart == cal.date(from: DateComponents(calendar: cal, timeZone: cal.timeZone,
                                                           year: 2026, month: 12, day: 14, hour: 0)))
        #expect(weekEnd == cal.date(from: DateComponents(calendar: cal, timeZone: cal.timeZone,
                                                         year: 2026, month: 12, day: 20, hour: 0)))
    }

    @Test func apiWindowNegativeOffset() {
        // Local week Mon 2026-12-21 .. Sun 2026-12-27 23:59:59 America/New_York
        // covers UTC days 2026-12-21 through 2026-12-28 (Sunday night EST
        // spills into Monday morning UTC).
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        let start = cal.date(from: DateComponents(calendar: cal, timeZone: cal.timeZone,
                                                  year: 2026, month: 12, day: 21, hour: 0))!
        let end = cal.date(from: DateComponents(calendar: cal, timeZone: cal.timeZone,
                                                year: 2026, month: 12, day: 27, hour: 0))!
        let window = UsageDates.apiWindow(start: start, end: end)
        #expect(window.start == "2026-12-21")
        #expect(window.end == "2026-12-28")
    }

    @Test func apiWindowPositiveOffset() {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let start = cal.date(from: DateComponents(calendar: cal, timeZone: cal.timeZone,
                                                  year: 2026, month: 12, day: 21, hour: 0))!
        let end = cal.date(from: DateComponents(calendar: cal, timeZone: cal.timeZone,
                                                year: 2026, month: 12, day: 27, hour: 0))!
        let window = UsageDates.apiWindow(start: start, end: end)
        #expect(window.start == "2026-12-20")
        #expect(window.end == "2026-12-27")
    }
}
