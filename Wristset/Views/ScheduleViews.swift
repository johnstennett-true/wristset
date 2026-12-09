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
                            .font(.caption.weight(day == today ? .heavy : .medium))
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Circle().frame(width: 6, height: 6).opacity(planned.contains(day) ? 1 : 0)
                    }
                    .foregroundStyle(selected ? .white : day == today ? Theme.accent : .primary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(selected ? Theme.razorbackRed : .clear,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
struct ScheduleCard: View {
    @EnvironmentObject var store: WorkoutStore
    @Environment(\.scenePhase) private var scenePhase
    let onEdit: (Int) -> Void
    @State private var today = Weekday.today
    @State private var selection = Weekday.today

    var body: some View {
        Group {
            if store.schedule.isEmpty { invitation } else { week }
        }
        .card(padding: 14)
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

    private var invitation: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                IconBadge(icon: .calendar, size: 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Plan your week").font(.headline)
                    Text("Pick a workout for each day, then start it from here.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Button("Set Up Schedule") { onEdit(Weekday.ordered[0]) }
                .buttonStyle(PrimaryButtonStyle())
        }
    }

    private var week: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Schedule").font(.headline)
                Spacer()
                Button("Edit") { onEdit(selection) }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit schedule")
            }
            DayStrip(selection: $selection, planned: Set(store.schedule.keys), today: today)
            Divider()
            let dayName = selection == today ? "Today" : Weekday.name(selection)
            if let template = store.template(on: selection) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(dayName).font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                    Text(template.name).font(.title3.bold())
                    if !template.exercises.isEmpty {
                        Text(template.exercises.map(\.name).joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Button { store.start(template) } label: {
                    HStack(spacing: 8) {
                        IconView(.play, size: 16)
                        Text("Start \(template.name)").lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                }
                .buttonStyle(PrimaryButtonStyle())
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(dayName).font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                    Text("Rest day").font(.title3.bold())
                    Text("Nothing planned. Recover well.").font(.caption).foregroundStyle(.secondary)
                }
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
                DayStrip(selection: $day, planned: Set(draft.keys))
                    .card(padding: 8)
                    .cardRow()

                VStack(alignment: .leading, spacing: 2) {
                    Text(Weekday.name(day)).font(.system(.title, design: .rounded).bold())
                    Text("Day \(index + 1) of 7 · What are you training?")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.top, 6)
                .cardRow()

                choice("Rest day", detail: "No workout", selected: draft[day] == nil) {
                    draft[day] = nil
                }
                ForEach(store.templates) { t in
                    choice(t.name, detail: t.exercises.map(\.name).joined(separator: " · "),
                           selected: draft[day] == t.id) {
                        draft[day] = t.id
                    }
                }

                Button { creating = true } label: {
                    HStack(spacing: 8) {
                        IconView(.plus, size: 16)
                        Text("Create New Workout").font(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
                    .foregroundStyle(Theme.accent)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .cardRow()
            }
            .listStyle(.plain)
            .screenBackground()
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
                    .font(.headline)
                    .frame(minWidth: 90, minHeight: 52)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            Button(isLast ? "Save Schedule" : "Next") {
                if isLast { save() } else { day = Weekday.ordered[index + 1] }
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.canvas)
    }

    private func choice(_ title: String, detail: String, selected: Bool,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    if !detail.isEmpty {
                        Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if selected { IconView(.check, size: 20).foregroundStyle(Theme.accent) }
            }
            .card(padding: 14)
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(selected ? Theme.accent : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .cardRow()
    }

    private func save() {
        store.schedule = draft
        dismiss()
    }
}
