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
                Button { store.start(quickWorkout) } label: {
                    Label("Quick Workout", systemImage: "bolt.fill")
                        .font(.headline)
                        .foregroundStyle(Theme.accent)
                }

                Section("Templates") {
                    ForEach(store.templates) { t in
                        Button { store.start(t) } label: {
                            VStack(alignment: .leading) {
                                Text(t.name).font(.headline).lineLimit(2)
                                Text("\(t.exercises.count) exercises").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if store.templates.isEmpty {
                    Text("Create templates on your iPhone — they sync here automatically.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Wristset")
            .fullScreenCover(isPresented: Binding(get: { store.live != nil }, set: { _ in })) {
                WatchWorkoutView()
            }
            .task { await store.requestHealthAccess() }
        }
        .tint(Theme.accent)
    }
}
