import SwiftUI

struct WatchHomeView: View {
    @EnvironmentObject var store: WorkoutStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var today = Weekday.today

    private var quickWorkout: WorkoutTemplate {
        var seen = Set<String>(); var list: [TemplateExercise] = []
        for e in store.templates.flatMap(\.exercises) where seen.insert(e.name).inserted { list.append(e) }
        return WorkoutTemplate(name: "Quick Workout", exercises: list)
    }

    var body: some View {
        NavigationStack {
            List {
                if let planned = store.template(on: today) {
                    Button { store.start(planned) } label: {
                        VStack(alignment: .leading) {
                            Text("Today").font(.caption2).foregroundStyle(Theme.accent)
                            Text(planned.name).font(.headline).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                }

                Button { store.start(quickWorkout) } label: {
                    HStack(spacing: 8) {
                        IconView(.lightning, size: 22)
                        Text("Quick Workout").font(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .listRowBackground(Theme.cardinal.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)))

                ForEach(store.templates) { t in
                    Button { store.start(t) } label: {
                        HStack(spacing: 8) {
                            IconBadge(icon: .barbell, size: 32)
                            VStack(alignment: .leading) {
                                Text(t.name).font(.headline).lineLimit(2)
                                Text("\(t.exercises.count) exercises").font(.caption2).foregroundStyle(.secondary)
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
            .onChange(of: scenePhase) { today = Weekday.today }
        }
        .tint(Theme.accent)
    }
}
