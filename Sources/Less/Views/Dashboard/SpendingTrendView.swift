import Charts
import SwiftUI

/// Monthly charges as a line, with a dashed fitted trend line and a badge
/// saying which way spending is heading. Months with no data break the line;
/// the current month is shown as a faded point because it is not over yet.
struct SpendingTrendView: View {
    let months: [SpendingTrend.Month]
    let trend: SpendingTrend.Trend?

    private let type = ConsumptionType.money

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header
            HStack {
                Image(systemName: type.icon)
                    .foregroundStyle(type.color)

                Text("Spending Trend")
                    .font(.headline)

                Spacer()

                if let trend {
                    directionBadge(trend)
                }
            }

            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            chart
                .frame(height: 160)
        }
        .padding()
        .background(type.color.opacity(0.03), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(type.color.opacity(0.1), lineWidth: 1)
        )
    }

    // MARK: - Chart

    private var chart: some View {
        Chart {
            ForEach(Array(SpendingTrend.lineSegments(of: months).enumerated()), id: \.offset) { index, segment in
                ForEach(segment) { month in
                    LineMark(
                        x: .value("Month", month.start, unit: .month),
                        y: .value("Charges", month.charges),
                        series: .value("Series", "months-\(index)")
                    )
                    .foregroundStyle(type.color)
                }
            }

            ForEach(months.filter(\.hasData)) { month in
                PointMark(
                    x: .value("Month", month.start, unit: .month),
                    y: .value("Charges", month.charges)
                )
                .foregroundStyle(month.isPartial ? type.color.opacity(0.35) : type.color)
                .annotation(position: .top, spacing: 2) {
                    if month.isPartial {
                        Text("so far")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let trend {
                LineMark(
                    x: .value("Month", trend.startMonth, unit: .month),
                    y: .value("Charges", trend.startValue),
                    series: .value("Series", "trend")
                )
                .foregroundStyle(Color.secondary)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))

                LineMark(
                    x: .value("Month", trend.endMonth, unit: .month),
                    y: .value("Charges", trend.endValue),
                    series: .value("Series", "trend")
                )
                .foregroundStyle(Color.secondary)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .chartXScale(domain: xDomain)
        .chartXAxis {
            AxisMarks(values: .stride(by: .month)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(amount, format: .currency(code: "USD").precision(.fractionLength(0)))
                            .font(.caption2)
                    }
                }
            }
        }
    }

    private var xDomain: ClosedRange<Date> {
        guard let first = months.first, let last = months.last else {
            return Date.now...Date.now
        }
        return first.start...last.end
    }

    // MARK: - Text

    private var caption: String {
        var parts: [String] = []
        if let trend {
            parts.append("Trend over \(trend.monthsUsed) complete months.")
        } else {
            parts.append("Import a few more months of statements to see which way your spending is heading.")
        }
        parts.append("Charges only; refunds and credits are not counted.")
        if months.last?.isPartial == true {
            parts.append("This month is faded until it ends.")
        }
        return parts.joined(separator: " ")
    }

    private func directionBadge(_ trend: SpendingTrend.Trend) -> some View {
        let perMonth = abs(trend.changePerMonth)
            .formatted(.currency(code: "USD").precision(.fractionLength(0)))
        let (icon, label, color): (String, String, Color) = switch trend.direction {
        case .up: ("arrow.up.right", "Up about \(perMonth)/mo", .red)
        case .down: ("arrow.down.right", "Down about \(perMonth)/mo", .green)
        case .flat: ("arrow.right", "Holding steady", Color.secondary)
        }

        return HStack(spacing: 2) {
            Image(systemName: icon)
            Text(label)
        }
        .font(.caption)
        .foregroundStyle(color)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(color.opacity(0.1), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}
