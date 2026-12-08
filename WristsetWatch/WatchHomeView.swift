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
                Button { selected = quickWorkout } label: {
                    HStack(spacing: 8) {
                        IconView(.lightning, size: 22)
                        Text("Quick Workout").font(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .listRowBackground(Theme.cardinal.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)))

                ForEach(store.templates) { t in
                    Button { selected = t } label: {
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
            .fullScreenCover(item: $selected) { t in
                WatchWorkoutView(template: t)
            }
            .task { try? await HealthKitManager.shared.requestAuthorization() }
        }
        .tint(Theme.accent)
    }
}
