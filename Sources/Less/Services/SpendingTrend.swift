import Foundation

/// Monthly spending totals and their overall direction, for the dashboard
/// trend chart.
///
/// Pure: callers pass the line items, the current date and a calendar (which
/// carries the time zone), so month bucketing can be tested without a
/// database or the system clock.
///
/// Only charges (positive amounts) count as spending. In this app negative
/// amounts are refunds, credits and income, and income in particular would
/// swing a net total around with paydays rather than with spending.
enum SpendingTrend {

    struct Month: Equatable, Identifiable {
        /// First instant of the month in the calendar's time zone.
        let start: Date
        /// First instant of the following month.
        let end: Date
        /// Sum of positive amounts dated in this month.
        let charges: Double
        /// Number of positive-amount line items in this month. Zero means no
        /// spending data for the month (usually nothing imported yet), which
        /// is not the same as spending nothing.
        let chargeCount: Int
        /// The month containing "now", which is still in progress.
        let isPartial: Bool

        var id: Date { start }
        var hasData: Bool { chargeCount > 0 }
    }

    enum Direction: Equatable {
        case up, down, flat
    }

    /// Least-squares fit through complete months that have data.
    struct Trend: Equatable {
        let direction: Direction
        /// Slope of the fitted line, in currency units per month.
        let changePerMonth: Double
        /// Mean monthly charges over the months used.
        let averageMonthlyCharges: Double
        /// Number of complete months with data that the fit used.
        let monthsUsed: Int
        /// End points of the fitted line, for drawing.
        let startMonth: Date
        let startValue: Double
        let endMonth: Date
        let endValue: Double
    }

    /// The chart covers the current month and up to this many minus one before it.
    static let defaultMonthCount = 12

    /// Fewer complete months than this and no direction is reported.
    static let minimumMonthsForTrend = 3

    /// A slope smaller than this fraction of average monthly charges counts
    /// as flat, so ordinary month-to-month noise does not read as a trend.
    static let flatThreshold = 0.02

    // MARK: - Months

    /// The date range the chart covers: from the start of the month
    /// `monthCount - 1` months before `now` to the end of the current month.
    static func window(now: Date, calendar: Calendar, monthCount: Int = defaultMonthCount) -> DateInterval {
        guard let current = calendar.dateInterval(of: .month, for: now),
              let earlier = calendar.date(byAdding: .month, value: -(max(monthCount, 1) - 1), to: current.start),
              let first = calendar.dateInterval(of: .month, for: earlier)
        else {
            return DateInterval(start: now, duration: 0)
        }
        return DateInterval(start: first.start, end: current.end)
    }

    /// One entry per calendar month, from the first month in the window that
    /// has a charge through the current month. Months in between with no
    /// charges are included with `chargeCount == 0`. Items outside the
    /// window, including future-dated ones, are ignored.
    static func months(
        for items: [LineItem],
        now: Date,
        calendar: Calendar,
        monthCount: Int = defaultMonthCount
    ) -> [Month] {
        let window = window(now: now, calendar: calendar, monthCount: monthCount)
        guard let currentStart = calendar.dateInterval(of: .month, for: now)?.start else { return [] }

        var buckets: [Date: (charges: Double, count: Int)] = [:]
        for item in items {
            guard item.amount.isFinite, item.amount > 0,
                  item.date >= window.start, item.date < window.end,
                  let monthStart = calendar.dateInterval(of: .month, for: item.date)?.start
            else { continue }
            buckets[monthStart, default: (charges: 0, count: 0)].charges += item.amount
            buckets[monthStart, default: (charges: 0, count: 0)].count += 1
        }

        guard let firstStart = buckets.keys.min() else { return [] }

        var months: [Month] = []
        var cursor = firstStart
        while cursor <= currentStart, months.count < monthCount {
            guard let interval = calendar.dateInterval(of: .month, for: cursor) else { break }
            let bucket = buckets[interval.start]
            months.append(Month(
                start: interval.start,
                end: interval.end,
                charges: bucket?.charges ?? 0,
                chargeCount: bucket?.count ?? 0,
                isPartial: interval.start == currentStart
            ))
            cursor = interval.end
        }
        return months
    }

    // MARK: - Direction

    /// Fit a straight line through the complete months that have data, using
    /// each month's position in `months` so gaps keep their real spacing.
    /// The partial current month is left out because it would always look
    /// like a drop. Returns nil when there are too few months to say.
    static func trend(of months: [Month]) -> Trend? {
        let points = months.enumerated().filter { $0.element.hasData && !$0.element.isPartial }
        guard points.count >= minimumMonthsForTrend,
              let first = points.first, let last = points.last
        else { return nil }

        let n = Double(points.count)
        let xs = points.map { Double($0.offset) }
        let ys = points.map { $0.element.charges }
        let meanX = xs.reduce(0, +) / n
        let meanY = ys.reduce(0, +) / n
        guard meanY > 0 else { return nil }

        var sxy = 0.0
        var sxx = 0.0
        for (x, y) in zip(xs, ys) {
            sxy += (x - meanX) * (y - meanY)
            sxx += (x - meanX) * (x - meanX)
        }
        guard sxx > 0 else { return nil }
        let slope = sxy / sxx

        let direction: Direction
        if abs(slope) < flatThreshold * meanY {
            direction = .flat
        } else {
            direction = slope > 0 ? .up : .down
        }

        return Trend(
            direction: direction,
            changePerMonth: slope,
            averageMonthlyCharges: meanY,
            monthsUsed: points.count,
            startMonth: first.element.start,
            startValue: meanY + slope * (Double(first.offset) - meanX),
            endMonth: last.element.start,
            endValue: meanY + slope * (Double(last.offset) - meanX)
        )
    }

    // MARK: - Drawing

    /// Runs of consecutive complete months with data. The chart draws one
    /// line per run, so a month without data shows as a break instead of a
    /// dip to zero, and the partial month is never joined to the line.
    static func lineSegments(of months: [Month]) -> [[Month]] {
        var segments: [[Month]] = []
        var current: [Month] = []
        for month in months {
            if month.hasData && !month.isPartial {
                current.append(month)
            } else if !current.isEmpty {
                segments.append(current)
                current = []
            }
        }
        if !current.isEmpty {
            segments.append(current)
        }
        return segments
    }
}
