import SwiftUI

struct WatchHomeView: View {
    @EnvironmentObject var store: WorkoutStore
    @State private var selected: WorkoutTemplate?

    private var quickWorkout: WorkoutTemplate {
        var seen = Set<String>(); var list: [TemplateExercise] = []
        for e in store.templates.flatMap(\.exercises) where seen.insert(e.name).inserted { list.append(e) }
        return WorkoutTemplate(name: "Quick Workout", exercises: list)
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.templates) { t in
                    Button(t.name) { selected = t }
                }
                Button { selected = quickWorkout } label: { Label("Quick Workout", systemImage: "bolt.fill") }
                    .tint(.orange)
                if store.templates.isEmpty {
                    Text("Create templates on your iPhone — they sync here automatically.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Workouts")
            .fullScreenCover(item: $selected) { t in
                WatchWorkoutView(template: t)
            }
            .task { try? await HealthKitManager.shared.requestAuthorization() }
        }
    }
}
