import Foundation
import HealthKit

/// Runs the HealthKit workout session on the Watch. It keeps the app on screen during rests,
/// mirrors to the iPhone and saves the workout. Nothing is read from Health.
@MainActor
final class WatchHealth: NSObject {
    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var starting = false
    var onData: ((Data) -> Void)?

    var isRecording: Bool { session != nil }

    func requestAuthorization() async {
        try? await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [])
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
        new.delegate = self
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
        recovered.delegate = self
        session = recovered
        builder = recovered.associatedWorkoutBuilder()
        try? await recovered.startMirroringToCompanionDevice()
        return true
    }

    func send(_ data: Data) async {
        try? await session?.sendToRemoteWorkoutSession(data: data)
    }

    /// Saves a finished workout with sets to Health; otherwise discards the recording.
    func end(_ workout: LiveWorkout?) async {
        guard let session, let builder else { return }
        self.session = nil
        self.builder = nil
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
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        Task { @MainActor in data.forEach { self.onData?($0) } }
    }
}
