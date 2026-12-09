import SwiftUI

struct WatchHomeView: View {
    @EnvironmentObject var store: WorkoutStore

    private var quickWorkout: WorkoutTemplate {
        var seen = Set<String>(); var list: [TemplateExercise] = []
        for e in store.templates.flatMap(\.exercises) where seen.insert(e.name).inserted { list.append(e) }
        return WorkoutTemplate(name: "Quick Workout", exercises: list)
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.templates) { t in
                    Button(t.name) { store.startWorkout(from: t) }
                }
                Button { store.startWorkout(from: quickWorkout) } label: { Label("Quick Workout", systemImage: "bolt.fill") }
                    .tint(.orange)
                if store.templates.isEmpty {
                    Text("Create templates on your iPhone — they sync here automatically.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Workouts")
            // An unfinished workout (restored from SQLite after a restart) re-opens automatically.
            .fullScreenCover(item: $store.draft) { d in
                WatchWorkoutView(draft: d)
            }
            .task { try? await HealthKitManager.shared.requestAuthorization() }
        }
    }
}
