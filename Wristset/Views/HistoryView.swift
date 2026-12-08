import SwiftUI

struct HistoryView: View {
    @EnvironmentObject var store: WorkoutStore

    var body: some View {
        NavigationStack {
            Group {
                if store.history.isEmpty {
                    VStack(spacing: 16) {
                        IconBadge(icon: .trophy, size: 96)
                        Text("No workouts yet").font(.title2.bold())
                        Text("Finished workouts from your iPhone and Apple Watch appear here.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .padding(40)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        WeekChart(history: store.history, unit: store.unit).cardRow()
                        ForEach(store.history) { s in
                            row(s)
                                .background(NavigationLink(value: s) { EmptyView() }.opacity(0))
                                .cardRow()
                        }
                        .onDelete { store.history.remove(atOffsets: $0) }
                    }
                    .listStyle(.plain)
                }
            }
            .screenBackground()
            .navigationTitle("History")
            .navigationDestination(for: WorkoutSession.self) { SessionDetailView(session: $0) }
        }
    }

    private func row(_ s: WorkoutSession) -> some View {
        HStack(spacing: 14) {
            IconBadge(icon: .barbell, size: 48)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(s.name).font(.headline)
                    if s.savedToHealth {
                        IconView(.heart, size: 13).foregroundStyle(Theme.accent)
                            .accessibilityHidden(false).accessibilityLabel("Saved to Apple Health")
                    }
                }
                Text(s.startDate.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    metric(.stack, "\(s.sets.count) sets")
                    metric(.scales, store.unit.format(kg: s.totalVolumeKg))
                    metric(.timer, Duration.seconds(s.duration).formatted(.time(pattern: .minuteSecond)))
                }
            }
            Spacer(minLength: 0)
            IconView(.next, size: 14).foregroundStyle(.tertiary)
        }
        .card(padding: 14)
    }

    private func metric(_ icon: Icon, _ text: String) -> some View {
        HStack(spacing: 4) {
            IconView(icon, size: 14).foregroundStyle(Theme.accent)
            Text(text).font(.caption.weight(.medium)).monospacedDigit()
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
        ScrollView {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    StatTile(icon: .stack, value: "\(session.sets.count)", label: "Sets")
                    StatTile(icon: .scales, value: store.unit.format(kg: session.totalVolumeKg), label: "Volume")
                    StatTile(icon: .timer,
                             value: Duration.seconds(session.duration).formatted(.time(pattern: .minuteSecond)),
                             label: "Time")
                }
                ForEach(grouped, id: \.name) { g in
                    VStack(spacing: 10) {
                        HStack(spacing: 12) {
                            IconBadge(icon: .barbell, size: 36)
                            Text(g.name).font(.headline)
                            Spacer()
                        }
                        ForEach(Array(g.sets.enumerated()), id: \.element.id) { i, s in
                            HStack {
                                Text("Set \(i + 1)").foregroundStyle(.secondary)
                                Spacer()
                                Text("\(store.unit.format(kg: s.weightKg)) × \(s.reps)")
                                    .font(.body.weight(.semibold)).monospacedDigit()
                            }
                        }
                    }
                    .card()
                }
            }
            .padding(16)
        }
        .screenBackground()
        .navigationTitle(session.name)
    }
}
