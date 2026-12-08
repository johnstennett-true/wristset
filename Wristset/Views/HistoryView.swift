import SwiftUI

struct HistoryView: View {
    @EnvironmentObject var store: WorkoutStore

    var body: some View {
        NavigationStack {
            Group {
                if store.history.isEmpty {
                    ContentUnavailableView("No workouts yet", systemImage: "dumbbell",
                                           description: Text("Finished workouts from your iPhone and Apple Watch appear here."))
                } else {
                    List {
                        ForEach(store.history) { s in
                            NavigationLink(value: s) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(s.name).font(.headline)
                                        if s.savedToHealth {
                                            Image(systemName: "heart.fill").foregroundStyle(.red).font(.caption)
                                        }
                                    }
                                    Text(s.startDate.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption).foregroundStyle(.secondary)
                                    Text("\(s.sets.count) sets · \(store.unit.format(kg: s.totalVolumeKg)) · \(Duration.seconds(s.duration).formatted(.time(pattern: .minuteSecond)))")
                                        .font(.caption)
                                }
                            }
                        }
                        .onDelete { store.history.remove(atOffsets: $0) }
                    }
                }
            }
            .navigationTitle("History")
            .navigationDestination(for: WorkoutSession.self) { SessionDetailView(session: $0) }
        }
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
            ForEach(grouped, id: \.name) { g in
                Section(g.name) {
                    ForEach(Array(g.sets.enumerated()), id: \.element.id) { i, s in
                        HStack {
                            Text("Set \(i + 1)").foregroundStyle(.secondary)
                            Spacer()
                            Text("\(store.unit.format(kg: s.weightKg)) × \(s.reps)").monospacedDigit()
                        }
                    }
                }
            }
        }
        .navigationTitle(session.name)
    }
}
