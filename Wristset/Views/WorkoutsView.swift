import SwiftUI

struct WorkoutsView: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var goals: GoalStore
    @State private var editing: WorkoutTemplate?
    @State private var creating = false
    /// The day the schedule setup opens on.
    @State private var planning: PlanningDay?

    var body: some View {
        NavigationStack {
            List {
                StreakSection()

                ScheduleSection { planning = PlanningDay(day: $0) }

                Section { startEmptyButton }

                Section("This Week") {
                    HStack {
                        StatView(value: "\(store.history.thisWeek.count)", label: "Workouts")
                        StatView(value: store.unit.format(kg: store.history.thisWeek.reduce(0) { $0 + $1.totalVolumeKg }),
                                 label: "Volume")
                    }
                    .padding(.vertical, 4)
                }

                let trainingGoals = goals.goals.filter { $0.kind == .lift || $0.kind == .weeklyWorkouts }
                if !trainingGoals.isEmpty {
                    Section("Goals") {
                        ForEach(trainingGoals) { GoalRow(goal: $0) }
                    }
                }

                Section("Templates") {
                    ForEach(store.templates) { t in
                        row(t)
                            .swipeActions {
                                Button("Delete", role: .destructive) { delete(t) }
                                Button("Edit") { editing = t }
                            }
                    }
                    Button("New Template", systemImage: "plus") { creating = true }
                    Button("Paste Workout from Clipboard", systemImage: "doc.on.clipboard") {
                        if let text = UIPasteboard.general.string {
                            store.prepareImport(data: Data(text.utf8))
                        } else {
                            store.importError = "The clipboard is empty."
                        }
                    }
                }
            }
            .headerProminence(.increased)
            .navigationTitle("Workouts")
            .sheet(item: $planning) { start in
                ScheduleSetupView(schedule: store.schedule, day: start.day)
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
        }
    }

    /// Under the schedule, so today's plan and starting without one sit together.
    private var startEmptyButton: some View {
        Button { store.start(WorkoutTemplate(name: "Workout")) } label: {
            HStack(spacing: 8) {
                Image(systemName: "play.fill")
                Text("Start Empty Workout").multilineTextAlignment(.center)
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .accessibilityLabel("Start Empty Workout")
        // The button fills the row, without a second box behind it.
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }

    private func row(_ t: WorkoutTemplate) -> some View {
        HStack(spacing: 12) {
            Button { store.start(t) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(t.name).font(.headline)
                    Text(t.exercises.map(\.name).joined(separator: ", "))
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Starts this workout")

            Menu {
                Button("Start", systemImage: "play") { store.start(t) }
                Button("Edit", systemImage: "pencil") { editing = t }
                Button("Delete", systemImage: "trash", role: .destructive) { delete(t) }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3)
                    .frame(width: 32, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Options for \(t.name)")
        }
    }

    private func delete(_ t: WorkoutTemplate) {
        store.templates.removeAll { $0.id == t.id }
    }
}
