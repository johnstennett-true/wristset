import SwiftUI

struct HistoryView: View {
    @EnvironmentObject var store: WorkoutStore

    /// Newest month first, keeping the history order inside each.
    private var months: [(month: Date, sessions: [WorkoutSession])] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: store.history) {
            cal.dateInterval(of: .month, for: $0.startDate)?.start ?? $0.startDate
        }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.history.isEmpty {
                    ContentUnavailableView("No Workouts", systemImage: "dumbbell",
                                           description: Text("Finished workouts from your iPhone and Apple Watch appear here."))
                } else {
                    List {
                        Section {
                            WeekChart(history: store.history, unit: store.unit)
                        }
                        ForEach(months, id: \.month) { group in
                            Section(group.month.formatted(.dateTime.month(.wide).year())) {
                                ForEach(group.sessions) { s in
                                    NavigationLink(value: s) { row(s) }
                                }
                                .onDelete { offsets in
                                    let ids = Set(offsets.map { group.sessions[$0].id })
                                    store.history.removeAll { ids.contains($0.id) }
                                }
                            }
                        }
                    }
                    .headerProminence(.increased)
                }
            }
            .navigationTitle("History")
            .navigationDestination(for: WorkoutSession.self) { SessionDetailView(session: $0) }
        }
    }

    private func row(_ s: WorkoutSession) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(s.name).font(.headline)
                Spacer()
                Text(s.startDate.formatted(.dateTime.month(.abbreviated).day()))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Text("\(s.sets.count) \(s.sets.count == 1 ? "set" : "sets") · \(store.unit.format(kg: s.totalVolumeKg)) · \(s.durationText)")
                .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.vertical, 2)
    }
}

struct SessionDetailView: View {
    @EnvironmentObject var store: WorkoutStore
    let session: WorkoutSession

    private var grouped: [(name: String, sets: [LoggedSet])] {
        var order: [String] = []
        for s in session.sets where !order.contains(s.exerciseName) { order.append(s.exerciseName) }
        return order.map { n in (n, session.sets.filter { $0.exerciseName == n }) }
    }

    var body: some View {
        List {
            Section {
                HStack {
                    StatView(value: "\(session.sets.count)", label: "Sets")
                    StatView(value: store.unit.format(kg: session.totalVolumeKg), label: "Volume")
                    StatView(value: session.durationText, label: "Time")
                }
                .padding(.vertical, 4)
            } footer: {
                Text(session.startDate.formatted(date: .complete, time: .shortened))
            }
            ForEach(grouped, id: \.name) { g in
                Section(g.name) {
                    ForEach(Array(g.sets.enumerated()), id: \.element.id) { i, s in
                        LabeledContent("Set \(i + 1)") {
                            Text("\(store.unit.format(kg: s.weightKg)) × \(s.reps)").monospacedDigit()
                        }
                    }
                }
            }
        }
        .headerProminence(.increased)
        .navigationTitle(session.name)
    }
}
