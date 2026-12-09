import SwiftUI
import Charts

/// Named ProgressTabView to avoid clashing with SwiftUI's ProgressView.
struct ProgressTabView: View {
    @EnvironmentObject var store: WorkoutStore
    @State private var names: [String] = []
    @State private var selected = ""
    @State private var points: [ProgressPoint] = []
    @State private var weeks: [WeekVolume] = []

    var body: some View {
        NavigationStack {
            Group {
                if names.isEmpty {
                    ContentUnavailableView("No data yet", systemImage: "chart.line.uptrend.xyaxis",
                                           description: Text("Finish a workout to see your progress."))
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            weeklyChart
                            Picker("Exercise", selection: $selected) {
                                ForEach(names, id: \.self) { Text($0).tag($0) }
                            }
                            .pickerStyle(.menu)
                            .onChange(of: selected) { _, _ in loadPoints() }
                            if !points.isEmpty { recordCards; e1rmChart }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Progress")
        }
        .task(id: store.history.count) { reload() }
    }

    private var weeklyChart: some View {
        VStack(alignment: .leading) {
            Text("Weekly volume").font(.headline)
            Chart(weeks) { w in
                BarMark(x: .value("Week", w.weekStart, unit: .weekOfYear),
                        y: .value("Volume", store.unit.display(fromKg: w.volumeKg)))
                .foregroundStyle(.tint)
            }
            .chartYAxisLabel(store.unit.rawValue)
            .frame(height: 160)
        }
    }

    private var e1rmChart: some View {
        VStack(alignment: .leading) {
            Text("Estimated 1RM — \(selected)").font(.headline)
            Chart(points) { p in
                LineMark(x: .value("Date", p.date), y: .value("e1RM", store.unit.display(fromKg: p.e1rmKg)))
                PointMark(x: .value("Date", p.date), y: .value("e1RM", store.unit.display(fromKg: p.e1rmKg)))
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxisLabel(store.unit.rawValue)
            .frame(height: 200)
            Text("Epley formula: weight × (1 + reps ÷ 30), best set per workout.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var recordCards: some View {
        let heaviest = points.max { $0.topWeightKg < $1.topWeightKg }
        let best1RM = points.max { $0.e1rmKg < $1.e1rmKg }
        let bestVolume = points.max { $0.volumeKg < $1.volumeKg }
        return HStack(spacing: 12) {
            card("Heaviest", heaviest.map { store.unit.format(kg: $0.topWeightKg) }, heaviest?.date)
            card("Best e1RM", best1RM.map { store.unit.format(kg: $0.e1rmKg) }, best1RM?.date)
            card("Best volume", bestVolume.map { store.unit.format(kg: $0.volumeKg) }, bestVolume?.date)
        }
    }

    private func card(_ title: String, _ value: String?, _ date: Date?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: "trophy.fill").font(.caption2).foregroundStyle(.orange)
            Text(value ?? "–").font(.subheadline.bold())
            if let date { Text(date.formatted(date: .abbreviated, time: .omitted)).font(.caption2).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }

    private func reload() {
        names = store.exerciseNames()
        weeks = store.weeklyVolumes()
        if !names.contains(selected) { selected = names.first ?? "" }
        loadPoints()
    }
    private func loadPoints() { points = selected.isEmpty ? [] : store.progress(for: selected) }
}
