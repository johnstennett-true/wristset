import Charts
import SwiftUI

extension View {
    func card(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
    }

    /// Lets a card sit in a List (keeping swipe actions) without the default row chrome.
    func cardRow() -> some View {
        listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    func screenBackground() -> some View {
        scrollContentBackground(.hidden).background(Theme.canvas.ignoresSafeArea())
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Theme.cardinal, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.title3.bold()).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StatTile: View {
    let icon: Icon
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            IconView(icon, size: 26).foregroundStyle(Theme.accent)
            Text(value).font(.system(.title3, design: .rounded).bold()).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .card(padding: 14)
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
            HStack(spacing: 8) {
                IconView(.chart, size: 22).foregroundStyle(Theme.accent)
                Text("Volume, last 7 days").font(.headline)
                Spacer()
                Text(unit.rawValue).font(.caption).foregroundStyle(.secondary)
            }
            Chart(days, id: \.day) { item in
                BarMark(x: .value("Day", item.day, unit: .day), y: .value("Volume", item.volume), width: .ratio(0.55))
                    .foregroundStyle(Theme.cardinal)
                    .cornerRadius(5)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                }
            }
            .chartYScale(domain: 0...max(days.map(\.volume).max() ?? 0, 100))
            .frame(height: 130)
        }
        .card()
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
