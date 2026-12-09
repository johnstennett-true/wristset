import SwiftUI

struct WorkoutsView: View {
    @EnvironmentObject var store: WorkoutStore
    @State private var editing: WorkoutTemplate?
    @State private var creating = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        store.startWorkout(from: WorkoutTemplate(name: "Workout"))
                    } label: {
                        Label("Start Empty Workout", systemImage: "play.fill")
                    }
                }
                Section("Templates") {
                    ForEach(store.templates) { t in
                        Button { store.startWorkout(from: t) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(t.name).font(.headline)
                                Text(t.exercises.map(\.name).joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                        .foregroundStyle(.primary)
                        .swipeActions(edge: .leading) {
                            Button("Edit") { editing = t }.tint(.blue)
                        }
                    }
                    .onDelete { store.templates.remove(atOffsets: $0) }
                }
            }
            .navigationTitle("Workouts")
            .toolbar {
                Button { creating = true } label: { Image(systemName: "plus") }
            }
            .sheet(isPresented: $creating) {
                TemplateEditorView(template: WorkoutTemplate(name: "")) { store.templates.append($0) }
            }
            .sheet(item: $editing) { t in
                TemplateEditorView(template: t) { updated in
                    if let i = store.templates.firstIndex(where: { $0.id == updated.id }) {
                        store.templates[i] = updated
                    }
                }
            }
            // Bound to the SQLite-backed draft: an unfinished workout re-opens automatically after a relaunch.
            .fullScreenCover(item: $store.draft) { d in
                ActiveWorkoutView(draft: d)
            }
        }
    }
}
