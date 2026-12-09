import SwiftUI

struct HistoryView: View {
    @EnvironmentObject var store: WorkoutStore
    @State private var pendingDelete: WorkoutSession?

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
                                    Text("\(s.sets.count) sets · \(store.unit.format(kg: s.totalVolumeKg)) · \(s.duration.clock)")
                                        .font(.caption)
                                }
                            }
                            .swipeActions {
                                Button("Delete", role: .destructive) { requestDelete(s) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("History")
            .navigationDestination(for: WorkoutSession.self) { SessionDetailView(session: $0) }
            .confirmationDialog("Delete workout?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                                titleVisibility: .visible, presenting: pendingDelete) { s in
                Button("Delete from App and Apple Health", role: .destructive) { remove(s, fromHealth: true) }
                Button("Delete from App Only") { remove(s, fromHealth: false) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in Text("This workout is also saved in Apple Health.") }
        }
    }

    private func requestDelete(_ s: WorkoutSession) {
        if s.healthUUID != nil { pendingDelete = s } else { remove(s, fromHealth: false) }
    }

    private func remove(_ s: WorkoutSession, fromHealth: Bool) {
        Task { await store.delete(s, fromHealth: fromHealth) }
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
                row("Duration", session.duration.clock)
                row("Volume", store.unit.format(kg: session.totalVolumeKg))
                if let kcal = session.energyKcal { row("Energy", "\(Int(kcal)) kcal") }
                if let hr = session.avgHeartRate { row("Avg heart rate", "\(Int(hr)) bpm") }
                row("Apple Health", session.savedToHealth ? "Saved" : "Not saved")
            }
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

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k); Spacer(); Text(v).foregroundStyle(.secondary) }
    }
}
