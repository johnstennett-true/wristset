import WidgetKit
import SwiftUI

struct WorkoutEntry: TimelineEntry {
    let date: Date
    let weekCount: Int
    let lastName: String?
    let lastDate: Date?
}

struct WorkoutProvider: TimelineProvider {
    func placeholder(in context: Context) -> WorkoutEntry {
        WorkoutEntry(date: .now, weekCount: 3, lastName: "Full Body A", lastDate: .now)
    }
    func getSnapshot(in context: Context, completion: @escaping (WorkoutEntry) -> Void) { completion(load()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<WorkoutEntry>) -> Void) {
        completion(Timeline(entries: [load()], policy: .after(Date().addingTimeInterval(30 * 60))))
    }

    /// Reads the watch app's SQLite database (shared via the app group).
    private func load() -> WorkoutEntry {
        let db = Database(url: Database.fileURL)
        let history = (try? db.loadHistory()) ?? []
        let weekStart = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        return WorkoutEntry(date: .now,
                            weekCount: history.filter { $0.startDate >= weekStart }.count,
                            lastName: history.first?.name, lastDate: history.first?.startDate)
    }
}

struct WorkoutComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WorkoutEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "dumbbell.fill").font(.caption)
                    Text("\(entry.weekCount)").font(.title3.bold())
                }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Label("\(entry.weekCount) this week", systemImage: "dumbbell.fill").font(.headline)
                if let n = entry.lastName, let d = entry.lastDate {
                    Text("Last: \(n)").font(.caption)
                    Text(d, style: .relative).font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text("No workouts yet").font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryCorner:
            Image(systemName: "dumbbell.fill")
                .widgetLabel("\(entry.weekCount) this week")
        default:
            Text("\(entry.weekCount) workouts this week")
        }
    }
}

@main
struct WorkoutComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WorkoutComplication", provider: WorkoutProvider()) { entry in
            WorkoutComplicationView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Workouts")
        .description("Workouts logged on your watch this week.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryCorner, .accessoryInline])
    }
}
