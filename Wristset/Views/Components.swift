import Charts
import SwiftUI

/// A number over its caption, as in Apple's Fitness summaries.
struct StatView: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.system(.title2, design: .rounded).weight(.semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Total volume for each of the last seven days.
struct WeekChart: View {
    let history: [WorkoutSession]
    let unit: WeightUnit

    private var days: [(day: Date, volume: Double)] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        return (0..<7).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let kg = history.filter { cal.isDate($0.startDate, inSameDayAs: day) }
                .reduce(0) { $0 + $1.totalVolumeKg }
            return (day, unit.display(fromKg: kg))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            StatView(value: "\(Int(days.reduce(0) { $0 + $1.volume }.rounded()).formatted()) \(unit.rawValue)",
                     label: "Volume, last 7 days")
            Chart(days, id: \.day) { item in
                BarMark(x: .value("Day", item.day, unit: .day), y: .value("Volume", item.volume), width: .ratio(0.5))
                    .foregroundStyle(Theme.accent)
                    .cornerRadius(3)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true)
                }
            }
            .chartYScale(domain: 0...max(days.map(\.volume).max() ?? 0, 100))
            .frame(height: 140)
        }
        .padding(.vertical, 6)
    }
}

extension WorkoutSession {
    var durationText: String {
        Duration.seconds(duration).formatted(.time(pattern: duration < 3600 ? .minuteSecond : .hourMinuteSecond))
    }
}

extension Array where Element == WorkoutSession {
    var thisWeek: [WorkoutSession] {
        filter { Calendar.current.isDate($0.startDate, equalTo: .now, toGranularity: .weekOfYear) }
    }

    /// Consecutive weeks with at least one workout. An empty current week doesn't break the run yet.
    var weekStreak: Int {
        let cal = Calendar.current
        let weeks = Set(compactMap { cal.dateInterval(of: .weekOfYear, for: $0.startDate)?.start })
        guard var week = cal.dateInterval(of: .weekOfYear, for: .now)?.start else { return 0 }
        func previous(_ d: Date) -> Date { cal.date(byAdding: .weekOfYear, value: -1, to: d) ?? .distantPast }
        if !weeks.contains(week) { week = previous(week) }
        var count = 0
        while weeks.contains(week) { count += 1; week = previous(week) }
        return count
    }
}
