import AppIntents
import SwiftUI
import WidgetKit

private struct WeeklyWorkoutEntry: TimelineEntry {
    var date: Date
    var snapshot: WorkoutWidgetSnapshot?
}

private struct WeeklyWorkoutProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeeklyWorkoutEntry {
        WeeklyWorkoutEntry(date: .now, snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (WeeklyWorkoutEntry) -> Void) {
        completion(WeeklyWorkoutEntry(date: .now, snapshot: WorkoutWidgetDataStore.load() ?? .preview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeeklyWorkoutEntry>) -> Void) {
        let now = Date()
        let entry = WeeklyWorkoutEntry(date: now, snapshot: WorkoutWidgetDataStore.load())
        completion(Timeline(entries: [entry], policy: .after(WidgetRefresh.nextDate(after: now))))
    }
}

struct WeeklyTrainingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WeeklyTrainingWidget", provider: WeeklyWorkoutProvider()) { entry in
            WeeklyTrainingWidgetView(entry: entry)
        }
        .configurationDisplayName("Weekly Training")
        .description("See your workouts this week, training days, and your next planned session.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct WeeklyTrainingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WeeklyWorkoutEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                switch family {
                case .systemSmall:
                    small(snapshot)
                case .systemLarge:
                    large(snapshot)
                default:
                    medium(snapshot)
                }
            } else {
                unavailable
            }
        }
        .padding()
        .containerBackground(.background, for: .widget)
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Weekly Training", systemImage: "dumbbell.fill")
                .font(.headline)
            Text("Open Wristset to load your training summary.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func small(_ snapshot: WorkoutWidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            eyebrow("THIS WEEK")
            progressMetric(snapshot)
            Spacer(minLength: 0)
            activityStrip(snapshot)
            nextWorkout(snapshot, compact: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func medium(_ snapshot: WorkoutWidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    eyebrow("THIS WEEK")
                    progressMetric(snapshot)
                }
                Spacer()
                Image(systemName: "dumbbell.fill")
                    .font(.title2)
                    .foregroundStyle(.red)
            }
            Spacer(minLength: 0)
            activityStrip(snapshot)
            nextWorkout(snapshot, compact: false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func large(_ snapshot: WorkoutWidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    eyebrow("THIS WEEK")
                    progressMetric(snapshot)
                }
                Spacer()
                Image(systemName: "dumbbell.fill")
                    .font(.title2)
                    .foregroundStyle(.red)
            }
            activityStrip(snapshot)
            nextWorkout(snapshot, compact: false)
            VolumeTrendView(snapshot: snapshot)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func progressMetric(_ snapshot: WorkoutWidgetSnapshot) -> some View {
        let count = snapshot.workoutsThisWeek(now: entry.date)
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(snapshot.weeklyWorkoutTarget.map { "\(count) of \($0)" } ?? "\(count)")
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(snapshot.weeklyWorkoutTarget == nil ? "workouts" : "this week")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(snapshot.weeklyWorkoutTarget.map { "\(count) of \($0) workouts this week" }
            ?? "\(count) workouts this week")
    }

    private func activityStrip(_ snapshot: WorkoutWidgetSnapshot) -> some View {
        HStack(spacing: 0) {
            ForEach(snapshot.weekDays(now: entry.date), id: \.id) { day in
                VStack(spacing: 5) {
                    Circle()
                        .fill(day.isActive ? Color.red : Color.secondary.opacity(0.22))
                        .frame(width: 8, height: 8)
                    Text(day.date.formatted(.dateTime.weekday(.narrow)))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide))
                                    + (day.isActive ? ", workout completed" : ", no workout"))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Training days this week")
    }

    private func nextWorkout(_ snapshot: WorkoutWidgetSnapshot, compact: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "calendar")
                .foregroundStyle(.red)
            if let next = snapshot.nextPlannedWorkout(now: entry.date) {
                Text(compact ? next.date.formatted(.dateTime.weekday(.abbreviated)) : next.date.formatted(.dateTime.weekday(.wide)))
                    .foregroundStyle(.secondary)
                Text(next.name)
                    .fontWeight(.medium)
                    .lineLimit(1)
            } else {
                Text("No upcoming workout planned")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func eyebrow(_ title: String) -> some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .tracking(0.8)
            .foregroundStyle(.secondary)
    }
}

private struct VolumeTrendView: View {
    let snapshot: WorkoutWidgetSnapshot

    private var volumes: [Double] { snapshot.weeklyVolumes() }
    private var maximum: Double { max(volumes.max() ?? 0, 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("TRAINING VOLUME · 6 WEEKS")
                .font(.caption2.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(volumes.enumerated()), id: \.offset) { index, value in
                    VStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(index == volumes.count - 1 ? Color.red : Color.red.opacity(0.3))
                            .frame(height: max(4, 42 * value / maximum))
                        Text(index == volumes.count - 1 ? "Now" : "-\(volumes.count - index - 1)w")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Week \(index + 1), \(snapshot.unit.format(kg: value)) volume")
                }
            }
            .frame(height: 58, alignment: .bottom)
            Text("Volume in \(snapshot.unit.rawValue)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }
}

private struct WorkoutExerciseEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Exercise")
    static var defaultQuery = WorkoutExerciseQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

private struct WorkoutExerciseQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [WorkoutExerciseEntity] {
        guard let snapshot = WorkoutWidgetDataStore.load() else { return [] }
        let requested = Set(identifiers)
        return snapshot.lifts
            .filter { requested.contains($0.id) }
            .map { WorkoutExerciseEntity(id: $0.id, name: $0.name) }
    }

    func suggestedEntities() async throws -> [WorkoutExerciseEntity] {
        WorkoutWidgetDataStore.load()?.lifts.map { WorkoutExerciseEntity(id: $0.id, name: $0.name) } ?? []
    }
}

private struct WorkoutExerciseOptionsProvider: DynamicOptionsProvider {
    func results() async throws -> [WorkoutExerciseEntity] {
        WorkoutWidgetDataStore.load()?.lifts.map { WorkoutExerciseEntity(id: $0.id, name: $0.name) } ?? []
    }
}

private struct WorkoutLiftWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Lift Progress"
    static var description = IntentDescription("Choose a lift to track your recent progress.")

    @Parameter(title: "Exercise", optionsProvider: WorkoutExerciseOptionsProvider())
    var exercise: WorkoutExerciseEntity?
}

private struct LiftWidgetEntry: TimelineEntry {
    var date: Date
    var snapshot: WorkoutWidgetSnapshot?
    var exerciseID: String?
    var exerciseName: String?
}

private struct LiftWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> LiftWidgetEntry {
        LiftWidgetEntry(date: .now, snapshot: .preview, exerciseID: "bench press", exerciseName: "Bench Press")
    }

    func snapshot(for configuration: WorkoutLiftWidgetIntent, in context: Context) async -> LiftWidgetEntry {
        makeEntry(for: configuration, snapshot: WorkoutWidgetDataStore.load() ?? .preview)
    }

    func timeline(for configuration: WorkoutLiftWidgetIntent, in context: Context) async -> Timeline<LiftWidgetEntry> {
        let now = Date()
        let entry = makeEntry(for: configuration, snapshot: WorkoutWidgetDataStore.load())
        return Timeline(entries: [entry], policy: .after(WidgetRefresh.nextDate(after: now)))
    }

    private func makeEntry(for configuration: WorkoutLiftWidgetIntent, snapshot: WorkoutWidgetSnapshot?) -> LiftWidgetEntry {
        let fallback = snapshot?.lifts.max {
            ($0.recentSessions.first?.date ?? .distantPast) < ($1.recentSessions.first?.date ?? .distantPast)
        }
        let name = configuration.exercise?.name ?? fallback?.name
        let id = configuration.exercise?.id ?? fallback?.id
        return LiftWidgetEntry(date: .now, snapshot: snapshot, exerciseID: id, exerciseName: name)
    }
}

struct LiftProgressWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "LiftProgressWidget", intent: WorkoutLiftWidgetIntent.self, provider: LiftWidgetProvider()) { entry in
            LiftProgressWidgetView(entry: entry)
        }
        .configurationDisplayName("Lift Progress")
        .description("See your latest weight, recent trend, and best for a selected exercise.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct LiftProgressWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LiftWidgetEntry

    private var lift: WidgetLiftSummary? {
        guard let snapshot = entry.snapshot else { return nil }
        if let exerciseID = entry.exerciseID,
           let selected = snapshot.lifts.first(where: { $0.id == exerciseID }) {
            return selected
        }
        return entry.exerciseID == nil ? snapshot.lifts.max {
            ($0.recentSessions.first?.date ?? .distantPast) < ($1.recentSessions.first?.date ?? .distantPast)
        } : nil
    }

    var body: some View {
        Group {
            if let snapshot = entry.snapshot, let lift {
                content(lift, unit: snapshot.unit)
            } else {
                empty
            }
        }
        .padding()
        .containerBackground(.background, for: .widget)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(entry.exerciseName ?? "Lift Progress", systemImage: "dumbbell.fill")
                .font(.headline)
                .lineLimit(2)
            Text(entry.snapshot == nil ? "Open Wristset to load your lift history." : "Log a workout to see lift progress here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func content(_ lift: WidgetLiftSummary, unit: WeightUnit) -> some View {
        switch family {
        case .systemSmall:
            VStack(alignment: .leading, spacing: 8) {
                title(lift.name)
                Spacer(minLength: 0)
                latestWeight(lift, unit: unit, size: 30)
                comparison(lift, unit: unit)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .systemLarge:
            VStack(alignment: .leading, spacing: 12) {
                title(lift.name)
                latestWeight(lift, unit: unit, size: 38)
                comparison(lift, unit: unit)
                liftTrend(lift, unit: unit)
                best(lift, unit: unit)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 10) {
                title(lift.name)
                HStack(alignment: .bottom) {
                    latestWeight(lift, unit: unit, size: 34)
                    Spacer(minLength: 8)
                    best(lift, unit: unit)
                }
                comparison(lift, unit: unit)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func title(_ name: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "dumbbell.fill")
                .foregroundStyle(.red)
            Text(name)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func latestWeight(_ lift: WidgetLiftSummary, unit: WeightUnit, size: CGFloat) -> some View {
        if let latest = lift.recentSessions.first {
            VStack(alignment: .leading, spacing: 2) {
                Text(unit.format(kg: latest.weightKg))
                    .font(.system(size: size, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text("LATEST · \(latest.date.formatted(.dateTime.month(.abbreviated).day()))")
                    .font(.caption2.weight(.medium))
                    .tracking(0.5)
                    .foregroundStyle(.secondary)
            }
        } else {
            Text("No recent sets")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func comparison(_ lift: WidgetLiftSummary, unit: WeightUnit) -> some View {
        let points = lift.recentSessions
        return Group {
            if points.count > 1 {
                let change = points[0].weightKg - points[1].weightKg
                Label {
                    Text(change == 0 ? "Same as last session" : "\(change > 0 ? "Up" : "Down") \(unit.format(kg: abs(change))) vs last session")
                } icon: {
                    Image(systemName: change == 0 ? "equal" : (change > 0 ? "arrow.up.right" : "arrow.down.right"))
                }
                .foregroundStyle(change < 0 ? Color.secondary : Color.green)
            } else {
                Text("First recorded session")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private func best(_ lift: WidgetLiftSummary, unit: WeightUnit) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("BEST")
                .font(.caption2.weight(.medium))
                .tracking(0.5)
                .foregroundStyle(.secondary)
            Text(unit.format(kg: lift.bestKg))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func liftTrend(_ lift: WidgetLiftSummary, unit: WeightUnit) -> some View {
        let points = lift.recentSessions.reversed()
        let maximum = max(lift.bestKg, 1)
        return VStack(alignment: .leading, spacing: 6) {
            Text("RECENT SESSIONS")
                .font(.caption2.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(index == points.count - 1 ? Color.red : Color.red.opacity(0.3))
                            .frame(height: max(5, 36 * point.weightKg / maximum))
                        Text(point.date.formatted(.dateTime.month(.abbreviated).day()))
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("\(point.date.formatted(date: .abbreviated, time: .omitted)), \(unit.format(kg: point.weightKg))")
                }
            }
            .frame(height: 52, alignment: .bottom)
        }
    }
}

private enum WidgetRefresh {
    static func nextDate(after date: Date) -> Date {
        Calendar.current.nextDate(
            after: date,
            matching: DateComponents(hour: 0, minute: 15),
            matchingPolicy: .nextTime
        ) ?? date.addingTimeInterval(3_600)
    }
}

private extension WorkoutWidgetSnapshot {
    static var preview: WorkoutWidgetSnapshot {
        let now = Date()
        let calendar = Calendar.current
        let sessions = [0, 2, 4].compactMap { offset -> WorkoutSession? in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: now) else { return nil }
            return WorkoutSession(
                name: "Workout",
                startDate: date,
                endDate: date,
                sets: [LoggedSet(exerciseName: "Bench Press", reps: 8, weightKg: 60 + Double(offset))]
            )
        }
        let template = WorkoutTemplate(name: "Upper Body")
        let nextDay = calendar.component(.weekday, from: calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        return WorkoutWidgetSnapshot.make(
            history: sessions,
            schedule: [nextDay: template.id],
            templates: [template],
            unit: .kg,
            weeklyWorkoutTarget: 4,
            now: now,
            calendar: calendar
        )
    }
}
