import ActivityKit
import Foundation

struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var exerciseName: String
        var setCount: Int
    }

    var workoutID: String
    var workoutName: String
    var startDate: Date
}
