import Foundation
import HealthKit

/// Runs a live HKWorkoutSession (keeps the app alive, records heart rate/energy, saves to Health).
/// Every logged set is also written to SQLite straight away, so an app restart can resume the workout.
@MainActor
final class WatchWorkoutManager: NSObject, ObservableObject {
    @Published private(set) var heartRate: Double = 0
    @Published private(set) var workout: WorkoutSession

    private let healthStore = HKHealthStore()
    private var hkSession: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var started = false

    init(session: WorkoutSession) {
        workout = session
        super.init()
    }

    func start() async {
        guard !started else { return }
        started = true
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        do {
            let hk = try HKWorkoutSession(healthStore: healthStore, configuration: config)
            let b = hk.associatedWorkoutBuilder()
            b.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: config)
            hk.delegate = self
            b.delegate = self
            hkSession = hk; builder = b
            let date = Date()
            hk.startActivity(with: date)
            try await b.beginCollection(at: date)
        } catch {
            // Health unavailable/denied: logging still works, it just won't be written to Health.
            hkSession = nil; builder = nil
        }
    }

    func logSet(exercise: String, reps: Int, weightKg: Double) {
        let set = LoggedSet(exerciseName: exercise, reps: reps, weightKg: weightKg)
        workout.sets.append(set)
        try? Database.shared.insertSet(set, sessionID: workout.id)
    }

    func removeLastSet(exercise: String) {
        guard let i = workout.sets.lastIndex(where: { $0.exerciseName == exercise }) else { return }
        let removed = workout.sets.remove(at: i)
        try? Database.shared.deleteSet(id: removed.id)
    }

    /// Ends the workout. Returns nil if nothing was logged (workout is discarded).
    func finish() async -> WorkoutSession? {
        var result = workout
        let end = Date()
        result.endDate = end
        hkSession?.end()
        guard !result.sets.isEmpty else { builder?.discardWorkout(); return nil }
        if let b = builder {
            do {
                try await b.addMetadata([
                    HKMetadataKeyExternalUUID: result.id.uuidString,
                    "WorkoutName": result.name,
                    "TotalSets": result.sets.count,
                    "TotalVolumeKg": result.totalVolumeKg,
                ])
                try await b.endCollection(at: end)
                result.energyKcal = b.statistics(for: HKQuantityType(.activeEnergyBurned))?
                    .sumQuantity()?.doubleValue(for: .kilocalorie())
                result.avgHeartRate = b.statistics(for: HKQuantityType(.heartRate))?
                    .averageQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
                let hkWorkout = try await b.finishWorkout()
                result.healthUUID = hkWorkout?.uuid
                result.savedToHealth = hkWorkout != nil
            } catch {}
        }
        return result
    }
}

extension WatchWorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {}
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {}
}

extension WatchWorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let hrType = HKQuantityType(.heartRate)
        guard collectedTypes.contains(hrType) else { return }
        let unit = HKUnit.count().unitDivided(by: .minute())
        if let bpm = workoutBuilder.statistics(for: hrType)?.mostRecentQuantity()?.doubleValue(for: unit) {
            Task { @MainActor in self.heartRate = bpm }
        }
    }
}
