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

    /// MET-based estimate for strength training (Compendium of Physical Activities: ~5 METs, general effort).
    static func estimateEnergyKcal(duration: TimeInterval, bodyMassKg: Double) -> Double {
        (5.0 * bodyMassKg * duration / 3600).rounded()
    }

    /// Most recent body-mass sample from Health, if the user allowed reading it.
    func latestBodyMassKg() async -> Double? {
        guard isAvailable else { return nil }
        return await withCheckedContinuation { cont in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
            let q = HKSampleQuery(sampleType: HKQuantityType(.bodyMass), predicate: nil, limit: 1, sortDescriptors: [sort]) { _, samples, _ in
                let kg = (samples?.first as? HKQuantitySample)?.quantity.doubleValue(for: .gramUnit(with: .kilo))
                cont.resume(returning: kg)
            }
            store.execute(q)
        }
    }

    /// Writes a strength-training workout (+ estimated active energy) for phone-logged workouts.
    /// Returns the HKWorkout's UUID so it can be deleted later.
    @discardableResult
    func save(_ session: WorkoutSession) async throws -> UUID? {
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor

        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        let end = session.endDate ?? Date()
        try await builder.beginCollection(at: session.startDate)
        if let kcal = session.energyKcal, kcal > 0 {
            let sample = HKQuantitySample(type: HKQuantityType(.activeEnergyBurned),
                                          quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal),
                                          start: session.startDate, end: end)
            try await builder.addSamples([sample])
        }
        try await builder.addMetadata([
            HKMetadataKeyExternalUUID: session.id.uuidString,
            "WorkoutName": session.name,
            "TotalSets": session.sets.count,
            "TotalVolumeKg": session.totalVolumeKg,
        ])
        try await builder.endCollection(at: end)
        return try await builder.finishWorkout()?.uuid
    }

    /// Removes a workout (and its energy samples) that this app saved. Best effort: HealthKit only lets
    /// an app delete data it wrote itself.
    func deleteWorkout(uuid: UUID) async throws {
        let workouts: [HKSample] = try await withCheckedThrowingContinuation { cont in
            let q = HKSampleQuery(sampleType: HKObjectType.workoutType(), predicate: HKQuery.predicateForObject(with: uuid),
                                  limit: 1, sortDescriptors: nil) { _, samples, error in
                if let error { cont.resume(throwing: error) } else { cont.resume(returning: samples ?? []) }
            }
            store.execute(q)
        }
        guard let workout = workouts.first as? HKWorkout else { return }   // already gone from Health
        _ = try? await store.deleteObjects(of: HKQuantityType(.activeEnergyBurned),
                                           predicate: HKQuery.predicateForObjects(from: workout))
        try await store.delete(workout)
    }
}
