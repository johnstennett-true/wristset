import ActivityKit
import SwiftUI
import WidgetKit

@main
struct WorkoutLiveActivityBundle: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivityWidget()
        WeeklyTrainingWidget()
        LiftProgressWidget()
    }
}

struct WorkoutLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "dumbbell.fill")
                        .foregroundStyle(.red)
                    Text(context.attributes.workoutName)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(context.attributes.startDate, style: .timer)
                        .font(.system(.title3, design: .rounded).monospacedDigit())
                        .foregroundStyle(.red)
                }

                HStack {
                    Label(context.state.exerciseName, systemImage: "figure.strengthtraining.traditional")
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text("\(context.state.setCount) sets")
                        .monospacedDigit()
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .padding()
            .activityBackgroundTint(.black)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "dumbbell.fill")
                        .foregroundStyle(.red)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.attributes.startDate, style: .timer)
                        .font(.system(.title3, design: .rounded).monospacedDigit())
                        .foregroundStyle(.red)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(context.state.exerciseName)
                            .lineLimit(1)
                        Spacer()
                        Text("\(context.state.setCount) sets")
                            .monospacedDigit()
                    }
                    .font(.subheadline)
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill")
            } compactTrailing: {
                Text(context.attributes.startDate, style: .timer)
                    .monospacedDigit()
            } minimal: {
                Image(systemName: "dumbbell.fill")
            }
            .keylineTint(.red)
        }
    }
}
