import Foundation
import HealthKit

final class HealthKitManager {
    static let shared = HealthKitManager()
    let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var shareTypes: Set<HKSampleType> {
        [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned)]
    }
    private var readTypes: Set<HKObjectType> {
        [HKObjectType.workoutType(), HKQuantityType(.heartRate),
         HKQuantityType(.activeEnergyBurned), HKQuantityType(.bodyMass)]
    }

    func requestAuthorization() async throws {
        guard isAvailable else { return }
        try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
    }

    /// Writes a strength-training workout (used for workouts logged on the iPhone).
    func save(_ session: WorkoutSession) async throws {
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor

        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        let end = session.endDate ?? Date()
        try await builder.beginCollection(at: session.startDate)
        try await builder.addMetadata([
            HKMetadataKeyExternalUUID: session.id.uuidString,
            "WorkoutName": session.name,
            "TotalSets": session.sets.count,
            "TotalVolumeKg": session.totalVolumeKg,
        ])
        try await builder.endCollection(at: end)
        _ = try await builder.finishWorkout()
    }
}
