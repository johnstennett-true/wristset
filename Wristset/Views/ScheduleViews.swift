import SwiftUI

struct PlanningDay: Identifiable {
    let day: Int
    var id: Int { day }
}

/// Seven tappable days. A dot marks the days with a workout planned.
private struct DayStrip: View {
    @Binding var selection: Int
    let planned: Set<Int>
    var today = Weekday.today

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Weekday.ordered, id: \.self) { day in
                let selected = day == selection
                Button { selection = day } label: {
                    VStack(spacing: 5) {
                        Text(Weekday.shortName(day))
                            .font(.caption.weight(day == today ? .bold : .medium))
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Circle().frame(width: 5, height: 5).opacity(planned.contains(day) ? 1 : 0)
                    }
                    .foregroundStyle(selected ? Color.white : day == today ? Theme.accent : Color.primary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(selected ? Theme.accent : .clear,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Weekday.name(day) + (day == today ? ", today" : ""))
                .accessibilityValue(planned.contains(day) ? "Workout planned" : "Rest day")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

/// The week on the main screen: opens on today, and any day's workout can be started.
struct ScheduleSection: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var streak: StreakStore
    @Environment(\.scenePhase) private var scenePhase
    let onEdit: (Int) -> Void
    @State private var today = Weekday.today
    @State private var selection = Weekday.today

    var body: some View {
        Section {
            if store.schedule.isEmpty { invitation } else { week }
        } header: {
            HStack {
                Text("Schedule")
                Spacer()
                if !store.schedule.isEmpty {
                    Button("Edit") { onEdit(selection) }
                        .textCase(nil)
                        .accessibilityLabel("Edit schedule")
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
            .receive(on: RunLoop.main)) { _ in refresh() }
    }

    /// Moves to the new day if the date has changed, otherwise leaves the picked day alone.
    private func refresh() {
        guard today != Weekday.today else { return }
        today = Weekday.today
        selection = today
    }

    /// The holiday on the picked day of this week.
    private var holiday: String? {
        streak.snapshot.week.first { $0.weekday == selection }.flatMap { Holidays.name(on: $0.day) }
    }

    private var invitation: some View {
        Button { onEdit(Weekday.ordered[0]) } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Plan Your Week").font(.headline)
                    Text("Pick a workout for each day, then start it from here.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "calendar")
            }
        }
        .foregroundStyle(.primary)
    }

    @ViewBuilder private var week: some View {
        DayStrip(selection: $selection, planned: Set(store.schedule.keys), today: today)
        let dayName = [selection == today ? "Today" : Weekday.name(selection), holiday]
            .compactMap { $0 }.joined(separator: " · ")
        if let template = store.template(on: selection) {
            Button { store.start(template) } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(dayName).font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                        Text(template.name).font(.headline)
                        if !template.exercises.isEmpty {
                            Text(template.exercises.map(\.name).joined(separator: ", "))
                                .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Theme.accent)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Starts this workout")
        } else {
            VStack(alignment: .leading, spacing: 3) {
                Text(dayName).font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                Text("Rest Day").font(.headline)
                Text("Nothing planned.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

/// Walks through the week, one day at a time. Nothing changes until it's saved.
struct ScheduleSetupView: View {
    @EnvironmentObject var store: WorkoutStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: WeeklySchedule
    @State private var day: Int
    @State private var creating = false
    /// An existing schedule can be saved from any day; a new one is saved at the end.
    private let isEditing: Bool

    init(schedule: WeeklySchedule, day: Int) {
        _draft = State(initialValue: schedule)
        _day = State(initialValue: day)
        isEditing = !schedule.isEmpty
    }

    private var index: Int { Weekday.ordered.firstIndex(of: day) ?? 0 }
    private var isLast: Bool { index == Weekday.ordered.count - 1 }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    DayStrip(selection: $day, planned: Set(draft.keys))
                }

                Section {
                    choice("Rest Day", detail: "No workout", selected: draft[day] == nil) {
                        draft[day] = nil
                    }
                    ForEach(store.templates) { t in
                        choice(t.name, detail: t.exercises.map(\.name).joined(separator: ", "),
                               selected: draft[day] == t.id) {
                            draft[day] = t.id
                        }
                    }
                    Button("Create New Workout", systemImage: "plus") { creating = true }
                } header: {
                    Text("\(Weekday.name(day)) · Day \(index + 1) of 7")
                } footer: {
                    Text("What are you training?")
                }
            }
            .headerProminence(.increased)
            .safeAreaInset(edge: .bottom) { footer }
            .navigationTitle("Weekly Schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if isEditing {
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
                }
            }
            .sheet(isPresented: $creating) {
                TemplateEditorView(template: WorkoutTemplate(name: "")) {
                    store.templates.append($0)
                    draft[day] = $0.id
                }
            }
        }
        .tint(Theme.accent)
        // So a swipe can't throw away a half-planned week.
        .interactiveDismissDisabled(draft != store.schedule)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if index > 0 {
                Button("Back") { day = Weekday.ordered[index - 1] }
                    .buttonStyle(.bordered)
            }
            Button(isLast ? "Save Schedule" : "Next") {
                if isLast { save() } else { day = Weekday.ordered[index + 1] }
            }
            .buttonStyle(.borderedProminent)
            .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func choice(_ title: String, detail: String, selected: Bool,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    if !detail.isEmpty {
                        Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Theme.accent : Color.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func save() {
        store.schedule = draft
        dismiss()
    }
}
