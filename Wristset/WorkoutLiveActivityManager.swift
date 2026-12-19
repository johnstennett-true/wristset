import ActivityKit
import Foundation

@MainActor
final class WorkoutLiveActivityManager {
    static let shared = WorkoutLiveActivityManager()

    private var latestWorkout: LiveWorkout?
    private var hasPendingSync = false
    private var isSyncing = false

    func sync(with workout: LiveWorkout?) async {
        latestWorkout = workout
        hasPendingSync = true
        guard !isSyncing else { return }

        isSyncing = true
        while hasPendingSync {
            hasPendingSync = false
            await reconcile(with: latestWorkout)
        }
        isSyncing = false
    }

    private func reconcile(with workout: LiveWorkout?) async {
        let activities = Activity<WorkoutActivityAttributes>.activities

        guard let workout, workout.status == .active else {
            for activity in activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            return
        }

        let workoutID = workout.id.uuidString
        for activity in activities where activity.attributes.workoutID != workoutID {
            await activity.end(nil, dismissalPolicy: .immediate)
        }

        let state = contentState(for: workout)
        let content = ActivityContent(state: state, staleDate: nil)
        if let activity = activities.first(where: { $0.attributes.workoutID == workoutID }) {
            await activity.update(content)
        } else {
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            let attributes = WorkoutActivityAttributes(
                workoutID: workoutID,
                workoutName: workout.name,
                startDate: workout.startDate
            )
            do {
                _ = try Activity.request(attributes: attributes, content: content, pushType: nil)
            } catch {
                NSLog("Couldn't start workout Live Activity: %@", error.localizedDescription)
            }
        }
    }

    private func contentState(for workout: LiveWorkout) -> WorkoutActivityAttributes.ContentState {
        let nextExercise = workout.exercises.first { exercise in
            workout.sets.filter { $0.exerciseName == exercise.name }.count < exercise.targetSets
        } ?? workout.exercises.last

        return WorkoutActivityAttributes.ContentState(
            exerciseName: nextExercise?.name ?? "Workout in progress",
            setCount: workout.sets.count
        )
    }
}
