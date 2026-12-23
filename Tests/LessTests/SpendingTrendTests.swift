import Foundation
import Testing
@testable import Less

@Suite struct SpendingTrendTests {

    // MARK: - Fixtures

    private static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private static let losAngeles = calendar("America/Los_Angeles")

    private static func date(
        _ year: Int, _ month: Int, _ day: Int,
        _ hour: Int = 12, _ minute: Int = 0,
        in calendar: Calendar = losAngeles
    ) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private static func item(_ amount: Double, on date: Date) -> LineItem {
        LineItem(description: "Test charge", amount: amount, date: date, rawText: "")
    }

    /// "Now" for most tests: partway through December 2026.
    private static let now = date(2026, 12, 21)

    /// "YYYY-MM" for a month's start in the given calendar.
    private static func ym(_ month: SpendingTrend.Month, in calendar: Calendar = losAngeles) -> String {
        let parts = calendar.dateComponents([.year, .month], from: month.start)
        return String(format: "%04d-%02d", parts.year!, parts.month!)
    }

    // MARK: - Window

    @Test func windowCoversCurrentMonthAndElevenBefore() {
        let window = SpendingTrend.window(now: Self.now, calendar: Self.losAngeles)
        #expect(window.start == Self.date(2026, 1, 1, 0))
        #expect(window.end == Self.date(2027, 1, 1, 0))
    }

    @Test func windowCrossesYearBoundary() {
        let window = SpendingTrend.window(now: Self.date(2026, 2, 10), calendar: Self.losAngeles)
        #expect(window.start == Self.date(2025, 3, 1, 0))
        #expect(window.end == Self.date(2026, 3, 1, 0))
    }

    // MARK: - Bucketing

    @Test func noChargesMeansNoMonths() {
        #expect(SpendingTrend.months(for: [], now: Self.now, calendar: Self.losAngeles).isEmpty)

        let creditsOnly = [Self.item(-50, on: Self.date(2026, 11, 3))]
        #expect(SpendingTrend.months(for: creditsOnly, now: Self.now, calendar: Self.losAngeles).isEmpty)
    }

    @Test func bucketsByLocalMonthNotUTC() {
        // 23:30 on Jan 31 in Los Angeles is already February in UTC.
        let lateJanuary = Self.date(2026, 1, 31, 23, 30)
        // 00:30 on Feb 1 in Tokyo is still January in UTC.
        let tokyo = Self.calendar("Asia/Tokyo")
        let earlyFebruaryTokyo = Self.date(2026, 2, 1, 0, 30, in: tokyo)
        let now = Self.date(2026, 2, 15)

        let la = SpendingTrend.months(for: [Self.item(10, on: lateJanuary)], now: now, calendar: Self.losAngeles)
        #expect(la.map { Self.ym($0) } == ["2026-01", "2026-02"])
        #expect(la.first?.charges == 10)

        let tk = SpendingTrend.months(for: [Self.item(20, on: earlyFebruaryTokyo)], now: now, calendar: tokyo)
        #expect(tk.count == 1)
        #expect(Self.ym(tk[0], in: tokyo) == "2026-02")
        #expect(tk[0].charges == 20)
    }

    @Test func includesEmptyMonthsBetweenData() {
        let items = [
            Self.item(100, on: Self.date(2026, 9, 5)),
            Self.item(40, on: Self.date(2026, 12, 2)),
        ]
        let months = SpendingTrend.months(for: items, now: Self.now, calendar: Self.losAngeles)

        #expect(months.map { Self.ym($0) } == ["2026-09", "2026-10", "2026-11", "2026-12"])
        #expect(months.map(\.chargeCount) == [1, 0, 0, 1])
        #expect(months.map(\.charges) == [100, 0, 0, 40])
        #expect(months.map(\.hasData) == [true, false, false, true])
    }

    @Test func runsFromFirstMonthWithDataToCurrentMonth() {
        let items = [Self.item(75, on: Self.date(2026, 9, 5))]
        let months = SpendingTrend.months(for: items, now: Self.now, calendar: Self.losAngeles)

        #expect(months.map { Self.ym($0) } == ["2026-09", "2026-10", "2026-11", "2026-12"])
        #expect(months.last?.hasData == false)
    }

    @Test func onlyTheCurrentMonthIsPartial() {
        let items = [
            Self.item(1, on: Self.date(2026, 10, 1)),
            Self.item(1, on: Self.date(2026, 11, 1)),
            Self.item(1, on: Self.date(2026, 12, 1)),
        ]
        let months = SpendingTrend.months(for: items, now: Self.now, calendar: Self.losAngeles)
        #expect(months.map(\.isPartial) == [false, false, true])
    }

    @Test func ignoresItemsOutsideTheWindow() {
        let window = SpendingTrend.window(now: Self.now, calendar: Self.losAngeles)
        let items = [
            Self.item(1, on: window.start),                              // first instant: in
            Self.item(2, on: window.start.addingTimeInterval(-1)),       // a second before: out
            Self.item(4, on: window.end),                                // next month: out
            Self.item(8, on: Self.date(2027, 6, 1)),                     // future-dated: out
        ]
        let months = SpendingTrend.months(for: items, now: Self.now, calendar: Self.losAngeles)

        #expect(months.count == 12)
        #expect(months.map(\.charges).reduce(0, +) == 1)
        #expect(Self.ym(months[0]) == "2026-01")
        #expect(Self.ym(months[11]) == "2026-12")
    }

    @Test func countsChargesOnly() {
        let day = Self.date(2026, 11, 10)
        let items = [
            Self.item(30, on: day),
            Self.item(12.5, on: day),
            Self.item(-50, on: day),          // refund or income
            Self.item(0, on: day),
            Self.item(.nan, on: day),
            Self.item(.infinity, on: day),
        ]
        let months = SpendingTrend.months(for: items, now: Self.now, calendar: Self.losAngeles)

        #expect(months.first?.charges == 42.5)
        #expect(months.first?.chargeCount == 2)
    }

    @Test func monthsWithOnlyCreditsAreGaps() {
        let items = [
            Self.item(100, on: Self.date(2026, 10, 3)),
            Self.item(-100, on: Self.date(2026, 11, 3)),
            Self.item(100, on: Self.date(2026, 12, 3)),
        ]
        let months = SpendingTrend.months(for: items, now: Self.now, calendar: Self.losAngeles)
        #expect(months.map(\.hasData) == [true, false, true])
    }

    @Test func monthBoundariesAreLocalMidnightAcrossDaylightSaving() {
        let newYork = Self.calendar("America/New_York")
        let items = (1...12).map { Self.item(10, on: Self.date(2026, $0, 15, in: newYork)) }
        let months = SpendingTrend.months(for: items, now: Self.date(2026, 12, 20, in: newYork), calendar: newYork)

        #expect(months.count == 12)
        for (index, month) in months.enumerated() {
            let parts = newYork.dateComponents([.month, .day, .hour, .minute], from: month.start)
            #expect(parts.month == index + 1)
            #expect(parts.day == 1)
            #expect(parts.hour == 0)
            #expect(parts.minute == 0)
            #expect(month.end == (index < 11 ? months[index + 1].start : Self.date(2027, 1, 1, 0, in: newYork)))
        }
    }

    // MARK: - Trend

    private static func months(_ charges: [Double?], partial: Double? = nil) -> [SpendingTrend.Month] {
        var result: [SpendingTrend.Month] = []
        var start = date(2026, 1, 1, 0)
        var entries: [(value: Double?, isPartial: Bool)] = charges.map { ($0, false) }
        if let partial {
            entries.append((Optional(partial), true))
        }
        for (value, isPartial) in entries {
            let end = losAngeles.date(byAdding: .month, value: 1, to: start)!
            result.append(SpendingTrend.Month(
                start: start,
                end: end,
                charges: value ?? 0,
                chargeCount: value == nil ? 0 : 1,
                isPartial: isPartial
            ))
            start = end
        }
        return result
    }

    @Test func noTrendWithFewerThanThreeCompleteMonths() {
        #expect(SpendingTrend.trend(of: Self.months([100, 200], partial: 300)) == nil)
        #expect(SpendingTrend.trend(of: Self.months([100, nil, 200])) == nil)
    }

    @Test func risingSpendIsUpWithExactFit() throws {
        let trend = try #require(SpendingTrend.trend(of: Self.months([100, 200, 300], partial: 5)))
        #expect(trend.direction == .up)
        #expect(trend.changePerMonth == 100)
        #expect(trend.averageMonthlyCharges == 200)
        #expect(trend.monthsUsed == 3)
        #expect(trend.startValue == 100)
        #expect(trend.endValue == 300)
        #expect(trend.startMonth == Self.date(2026, 1, 1, 0))
        #expect(trend.endMonth == Self.date(2026, 3, 1, 0))
    }

    @Test func fallingSpendIsDown() throws {
        let trend = try #require(SpendingTrend.trend(of: Self.months([900, 600, 300])))
        #expect(trend.direction == .down)
        #expect(trend.changePerMonth == -300)
    }

    @Test func partialMonthDoesNotDragTheTrendDown() throws {
        // A few days into the month the total is tiny; it must not count.
        let trend = try #require(SpendingTrend.trend(of: Self.months([500, 500, 500], partial: 20)))
        #expect(trend.direction == .flat)
        #expect(trend.changePerMonth == 0)
        #expect(trend.monthsUsed == 3)
    }

    @Test func gapsKeepTheirRealSpacing() throws {
        // Data at month offsets 0, 1 and 4. Treating them as consecutive
        // would give a slope of 250; with real spacing it is 3500 / 26.
        let trend = try #require(SpendingTrend.trend(of: Self.months([100, 100, nil, nil, 600])))
        #expect(abs(trend.changePerMonth - 3500.0 / 26.0) < 1e-9)
        #expect(trend.monthsUsed == 3)
        #expect(trend.endMonth == Self.date(2026, 5, 1, 0))
    }

    @Test func smallSlopesCountAsFlat() throws {
        // Slope 10 against an average of 1010: under the 2% threshold.
        let gentle = try #require(SpendingTrend.trend(of: Self.months([1000, 1010, 1020])))
        #expect(gentle.direction == .flat)

        // Slope 30 against an average of 1030: over it.
        let steeper = try #require(SpendingTrend.trend(of: Self.months([1000, 1030, 1060])))
        #expect(steeper.direction == .up)
    }

    // MARK: - Line segments

    @Test func lineBreaksAtGapsAndSkipsPartialMonth() {
        let months = Self.months([100, 200, nil, 300, 400, nil, 500], partial: 50)
        let segments = SpendingTrend.lineSegments(of: months)
        #expect(segments.map { $0.map(\.charges) } == [[100, 200], [300, 400], [500]])
    }

    // MARK: - Through the database

    /// Dates go through GRDB's stored format and the existing date-range
    /// query, then get bucketed; a temp, unencrypted database with made-up data.
    @Test func bucketsItemsReadBackFromTheDatabase() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LessTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = try AppDatabase(url: directory.appendingPathComponent("test.sqlite"))

        // Berlin midnight on the 1st is still the previous day in UTC, which
        // is how imported statement dates are stored for users there.
        let berlin = Self.calendar("Europe/Berlin")
        let now = Self.date(2026, 3, 20, in: berlin)
        try database.saveLineItems([
            Self.item(10, on: Self.date(2026, 1, 31, 0, in: berlin)),
            Self.item(20, on: Self.date(2026, 2, 1, 0, in: berlin)),
            Self.item(40, on: Self.date(2026, 3, 1, 0, in: berlin)),
            Self.item(80, on: Self.date(2025, 2, 28, 0, in: berlin)),   // before the window
        ])

        let window = SpendingTrend.window(now: now, calendar: berlin)
        let fetched = try database.lineItems(from: window.start, to: window.end)
        let months = SpendingTrend.months(for: fetched, now: now, calendar: berlin)

        #expect(months.map { Self.ym($0, in: berlin) } == ["2026-01", "2026-02", "2026-03"])
        #expect(months.map(\.charges) == [10, 20, 40])
        #expect(months.map(\.isPartial) == [false, false, true])
    }
}
