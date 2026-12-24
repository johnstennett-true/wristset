import Foundation
import HealthKit

private let heartRateType = HKQuantityType(.heartRate)

/// Runs the HealthKit workout session on the Watch. It keeps the app on screen during rests,
/// mirrors to the iPhone and saves the workout. Heart rate is the only thing read from Health.
@MainActor
final class WatchHealth: NSObject {
    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var starting = false
    var onData: ((Data) -> Void)?
    /// Each new reading while recording, and nil when the recording is over.
    var onHeartRate: ((HeartRate?) -> Void)?

    var isRecording: Bool { session != nil }

    func requestAuthorization() async {
        try? await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [heartRateType])
    }

    /// Starts recording unless already doing so. Fails quietly if Health access is declined.
    func begin(at date: Date) async {
        guard session == nil, !starting else { return }
        starting = true
        defer { starting = false }
        await requestAuthorization()
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        guard let new = try? HKWorkoutSession(healthStore: store, configuration: configuration) else { return }
        let newBuilder = new.associatedWorkoutBuilder()
        observe(new, newBuilder, configuration)
        new.startActivity(with: date)
        do {
            try await newBuilder.beginCollection(at: date)
        } catch {
            new.end()
            return
        }
        session = new
        builder = newBuilder
        try? await new.startMirroringToCompanionDevice()
    }

    /// Picks up the session again if watchOS relaunched the app mid-workout.
    /// Returns true if there was one.
    func recover() async -> Bool {
        guard session == nil, let recovered = try? await store.recoverActiveWorkoutSession() else { return false }
        let recoveredBuilder = recovered.associatedWorkoutBuilder()
        // A recovered session comes back without its delegates and data source.
        observe(recovered, recoveredBuilder, recovered.workoutConfiguration)
        session = recovered
        builder = recoveredBuilder
        try? await recovered.startMirroringToCompanionDevice()
        return true
    }

    private func observe(_ session: HKWorkoutSession, _ builder: HKLiveWorkoutBuilder,
                         _ configuration: HKWorkoutConfiguration) {
        session.delegate = self
        builder.delegate = self
        let source = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
        for type in source.typesToCollect where type != heartRateType { source.disableCollection(for: type) }
        builder.dataSource = source
    }

    func send(_ data: Data) async {
        try? await session?.sendToRemoteWorkoutSession(data: data)
    }

    /// Saves a finished workout with sets to Health; otherwise discards the recording.
    func end(_ workout: LiveWorkout?) async {
        guard let session, let builder else { return }
        self.session = nil
        self.builder = nil
        onHeartRate?(nil)
        let date = workout?.endDate ?? Date()
        session.stopActivity(with: date)
        if let workout, workout.status == .finished, !workout.sets.isEmpty {
            do {
                try await builder.addMetadata([HKMetadataKeyExternalUUID: workout.id.uuidString])
                try await builder.endCollection(at: date)
                _ = try await builder.finishWorkout()
            } catch {}
        } else {
            builder.discardWorkout()
        }
        session.end()
    }
}

extension WatchHealth: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {}

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            guard self.session === workoutSession else { return }
            self.session = nil
            self.builder = nil
            self.onHeartRate?(nil)
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        Task { @MainActor in data.forEach { self.onData?($0) } }
    }
}

extension WatchHealth: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder,
                                    didCollectDataOf collectedTypes: Set<HKSampleType>) {
        // Without permission to read heart rate there are no statistics, so nothing is reported.
        guard collectedTypes.contains(heartRateType),
              let statistics = workoutBuilder.statistics(for: heartRateType),
              let quantity = statistics.mostRecentQuantity() else { return }
        let reading = HeartRate(bpm: quantity.doubleValue(for: .count().unitDivided(by: .minute())),
                                date: statistics.mostRecentQuantityDateInterval()?.end ?? Date())
        Task { @MainActor in
            guard self.builder === workoutBuilder else { return }
            self.onHeartRate?(reading)
        }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
