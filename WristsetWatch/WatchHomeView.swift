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
                if let count = store.streakSummary?.current(on: Streak.dayNumber(Date())) {
                    HStack(spacing: 6) {
                        Image(systemName: "flame.fill").foregroundStyle(.orange)
                        Text("\(count) day streak").font(.headline).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }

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
            // One cover for both, so the celebration takes over from the workout without a dismiss in between.
            .fullScreenCover(isPresented: Binding(get: { store.live != nil || store.celebration != nil },
                                                  set: { if !$0 { store.celebration = nil } })) {
                if store.live == nil, let celebration = store.celebration {
                    StreakCelebrationView(celebration: celebration) { store.celebration = nil }
                } else {
                    WatchWorkoutView()
                }
            }
            .task {
                #if DEBUG
                // `-streakDemo 7` previews the celebration without a workout.
                let demo = UserDefaults.standard.integer(forKey: "streakDemo")
                if demo > 0 { return store.celebration = WatchCelebration(count: demo, isNewDay: true) }
                #endif
                await store.requestHealthAccess()
            }
            .onChange(of: scenePhase) { today = Weekday.today }
        }
        .tint(Theme.accent)
    }
}
