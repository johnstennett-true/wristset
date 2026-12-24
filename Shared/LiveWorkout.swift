import Foundation

/// The workout in progress, held by both iPhone and Watch.
///
/// Devices exchange the whole value and merge it, so messages can arrive late, twice or out of order
/// (they travel over several channels) without losing or duplicating sets.
struct LiveWorkout: Codable, Identifiable, Equatable {
    /// Ordered so that merging keeps the stronger state: finishing beats discarding, both beat active.
    enum Status: Int, Codable, Comparable {
        case active, discarded, finished
        static func < (a: Status, b: Status) -> Bool { a.rawValue < b.rawValue }
    }

    var id = UUID()
    var name: String
    var startDate = Date()
    var endDate: Date?
    var exercises: [TemplateExercise] = []
    var sets: [LoggedSet] = []
    /// Deleted set ids, so a stale copy can't bring a set back.
    var removed: Set<UUID> = []
    var status = Status.active
    /// True once the Watch is recording it to Apple Health, so the iPhone doesn't also save it.
    var watchRecording = false

    var session: WorkoutSession {
        WorkoutSession(id: id, name: name, startDate: startDate, endDate: endDate, sets: sets)
    }

    mutating func removeSet(_ setID: UUID) {
        removed.insert(setID)
        sets.removeAll { $0.id == setID }
    }

    func merged(with other: LiveWorkout) -> LiveWorkout {
        var result = self
        result.removed.formUnion(other.removed)
        let known = Set(sets.map(\.id))
        result.sets += other.sets.filter { !known.contains($0.id) }
        result.sets.removeAll { result.removed.contains($0.id) }
        result.sets.sort { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
        let knownExercises = Set(exercises.map(\.id))
        result.exercises += other.exercises.filter { !knownExercises.contains($0.id) }
        result.startDate = min(startDate, other.startDate)
        result.endDate = endDate ?? other.endDate
        result.status = max(status, other.status)
        result.watchRecording = watchRecording || other.watchRecording
        return result
    }

    /// True if this copy already contains everything in `other`.
    func covers(_ other: LiveWorkout) -> Bool {
        Set(sets.map(\.id)).union(removed).isSuperset(of: other.sets.map(\.id))
            && removed.isSuperset(of: other.removed)
            && Set(exercises.map(\.id)).isSuperset(of: other.exercises.map(\.id))
            && status >= other.status
            && (watchRecording || !other.watchRecording)
    }
}

/// One device's view of the live workout, plus recently ended ones for late messages.
struct LiveState: Codable, Equatable {
    var current: LiveWorkout?
    private(set) var closed: [LiveWorkout] = []

    struct Change {
        /// Workouts that just ended, or ended ones that gained information.
        var ended: [LiveWorkout] = []
        /// Set when the sender is missing something this device knows.
        var reply: LiveWorkout?
    }

    mutating func start(_ workout: LiveWorkout) -> Change {
        var change = Change()
        if let old = current { change.ended = [retire(old)] }
        current = workout
        return change
    }

    /// Ends the current workout and returns it.
    mutating func end(_ status: LiveWorkout.Status, at date: Date = Date()) -> LiveWorkout? {
        guard var workout = current else { return nil }
        workout.status = status
        workout.endDate = date
        current = nil
        close(workout)
        return workout
    }

    mutating func receive(_ incoming: LiveWorkout) -> Change {
        var change = Change()
        if let i = closed.firstIndex(where: { $0.id == incoming.id }) {
            let merged = closed[i].merged(with: incoming)
            if !closed[i].covers(merged) { change.ended = [merged] }
            closed[i] = merged
            if !incoming.covers(merged) { change.reply = merged }
        } else if let mine = current, mine.id == incoming.id {
            let merged = mine.merged(with: incoming)
            if merged.status == .active {
                current = merged
            } else {
                current = nil
                close(merged)
                change.ended = [merged]
            }
            if !incoming.covers(merged) { change.reply = merged }
        } else if incoming.status != .active {
            close(incoming)
            change.ended = [incoming]
        } else if let mine = current, mine.startDate > incoming.startDate {
            // Two different workouts: the one started last wins everywhere.
            change.reply = mine
        } else {
            change = start(incoming)
        }
        return change
    }

    private mutating func retire(_ workout: LiveWorkout) -> LiveWorkout {
        var old = workout
        old.status = .finished
        old.endDate = old.sets.last?.date ?? old.startDate
        close(old)
        return old
    }

    private mutating func close(_ workout: LiveWorkout) {
        closed.append(workout)
        if closed.count > 20 { closed.removeFirst(closed.count - 20) }
    }
}

/// What a logged set achieved, from least to most, for picking how big a celebration to play.
enum SetCelebration: Int, Comparable {
    case set, exercise, goal, workout
    static func < (a: SetCelebration, b: SetCelebration) -> Bool { a.rawValue < b.rawValue }
}

extension LiveWorkout {
    /// What logging one more set of `exercise` would achieve. Only the set that reaches a target counts,
    /// so sets past it don't celebrate again.
    func celebration(forLogging exercise: String, reachesGoal: Bool = false) -> SetCelebration {
        func done(_ planned: TemplateExercise) -> Int { sets.filter { $0.exerciseName == planned.name }.count }
        let planned = exercises.filter { $0.targetSets > 0 }
        let finishesExercise = planned.contains { $0.name == exercise && done($0) + 1 == $0.targetSets }
        if finishesExercise, planned.allSatisfy({ $0.name == exercise || done($0) >= $0.targetSets }) {
            return .workout
        }
        if reachesGoal { return .goal }
        return finishesExercise ? .exercise : .set
    }
}

extension LiveWorkout {
    static let restDuration: TimeInterval = 90

    /// When the rest after the newest set ends, wherever that set was logged. The time may be in the past.
    /// Nil before the first set, or if the rest after that set was skipped.
    func restEnd(skipping skipped: UUID? = nil) -> Date? {
        guard let last = sets.last, last.id != skipped else { return nil }
        return last.date.addingTimeInterval(Self.restDuration)
    }
}
