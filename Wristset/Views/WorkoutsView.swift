import SwiftUI

struct WorkoutsView: View {
    @EnvironmentObject var store: WorkoutStore
    @State private var editing: WorkoutTemplate?
    @State private var creating = false
    /// The day the schedule setup opens on.
    @State private var planning: PlanningDay?

    var body: some View {
        NavigationStack {
            List {
                hero.cardRow()

                ScheduleCard { planning = PlanningDay(day: $0) }.cardRow()

                HStack(spacing: 10) {
                    StatTile(icon: .calendar, value: "\(store.history.thisWeek.count)", label: "This week")
                    StatTile(icon: .scales,
                             value: store.unit.format(kg: store.history.thisWeek.reduce(0) { $0 + $1.totalVolumeKg }),
                             label: "Lifted")
                    StatTile(icon: .fire, value: "\(store.history.weekStreak)", label: "Week streak")
                }
                .cardRow()

                SectionTitle("Templates").padding(.top, 10).cardRow()

                ForEach(store.templates) { t in
                    templateCard(t)
                        .cardRow()
                        .swipeActions(edge: .leading) {
                            Button("Edit") { editing = t }.tint(.blue)
                        }
                }
                .onDelete { store.templates.remove(atOffsets: $0) }

                Button { creating = true } label: {
                    HStack(spacing: 8) {
                        IconView(.plus, size: 16)
                        Text("New Template").font(.headline)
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
            .navigationTitle("Wristset")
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

    private var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Ready to lift?").font(.system(.title, design: .rounded).bold())
            Text("Log as you go, here or from your wrist.").font(.subheadline).opacity(0.9)
            Button { store.start(WorkoutTemplate(name: "Workout")) } label: {
                HStack(spacing: 8) {
                    IconView(.play, size: 16)
                    Text("Start Empty Workout").font(.headline)
                }
                .foregroundStyle(Theme.razorbackRed)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(.white, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack(alignment: .topTrailing) {
                Theme.cardinal
                IconView(.barbell, size: 150).foregroundStyle(.white.opacity(0.2))
                    .rotationEffect(.degrees(-20)).offset(x: 30, y: -20)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func templateCard(_ t: WorkoutTemplate) -> some View {
        HStack(spacing: 8) {
            Button { store.start(t) } label: {
                HStack(spacing: 14) {
                    IconBadge(icon: .barbell, size: 52)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t.name).font(.headline)
                        Text(t.exercises.map(\.name).joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        HStack(spacing: 4) {
                            IconView(.stack, size: 14)
                            Text("\(t.exercises.reduce(0) { $0 + $1.targetSets }) sets")
                        }
                        .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button { editing = t } label: { Label { Text("Edit") } icon: { Icon.pencil.image } }
                Button(role: .destructive) {
                    store.templates.removeAll { $0.id == t.id }
                } label: { Label { Text("Delete") } icon: { Icon.trash.image } }
            } label: {
                IconView(.more, size: 20).foregroundStyle(.secondary)
                    .frame(width: 36, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Options for \(t.name)")
        }
        .card(padding: 14)
    }
}
