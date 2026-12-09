import Foundation
import HealthKit
import WatchConnectivity

/// The iPhone's use of HealthKit: opening the Watch app, exchanging data with its running workout,
/// and saving workouts the Watch didn't record. Only permission to save workouts is requested.
@MainActor
final class PhoneHealth: NSObject {
    private let store = HKHealthStore()
    private var mirrored: HKWorkoutSession?
    var onData: ((Data) -> Void)?

    override init() {
        super.init()
        guard HKHealthStore.isHealthDataAvailable() else { return }
        // Must be set at launch: iOS starts the app in the background when the Watch begins a workout.
        store.workoutSessionMirroringStartHandler = { [weak self] session in
            Task { @MainActor in
                guard let self else { return }
                session.delegate = self
                self.mirrored = session
            }
        }
    }

    private var configuration: HKWorkoutConfiguration {
        let c = HKWorkoutConfiguration()
        c.activityType = .traditionalStrengthTraining
        c.locationType = .indoor
        return c
    }

    private func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        try? await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [])
    }

    /// Returns why the Watch couldn't be opened, or nil on success.
    func openWatchApp() async -> String? {
        await requestAuthorization()
        let watch = WCSession.default
        NSLog("Wristset watch: paired=%d installed=%d reachable=%d", watch.isPaired, watch.isWatchAppInstalled, watch.isReachable)
        guard WCSession.isSupported(), watch.isPaired else { return "No Apple Watch paired" }
        guard watch.isWatchAppInstalled else { return "Wristset isn't installed on your Watch" }
        do {
            try await store.startWatchApp(toHandle: configuration)
            NSLog("Wristset watch: launch request accepted")
            return nil
        } catch {
            NSLog("Wristset watch: launch failed: %@", String(describing: error))
            return "Couldn't reach your Apple Watch"
        }
    }

    func send(_ data: Data) async {
        try? await mirrored?.sendToRemoteWorkoutSession(data: data)
    }

    /// For workouts logged without the Watch.
    func save(_ workout: WorkoutSession) async {
        guard store.authorizationStatus(for: .workoutType()) == .sharingAuthorized else { return }
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: workout.startDate)
            try await builder.addMetadata([HKMetadataKeyExternalUUID: workout.id.uuidString])
            try await builder.endCollection(at: workout.endDate ?? Date())
            _ = try await builder.finishWorkout()
        } catch {
            // The workout is already in Wristset's own history.
        }
    }
}

extension PhoneHealth: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ session: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended else { return }
        Task { @MainActor in if self.mirrored === session { self.mirrored = nil } }
    }

    nonisolated func workoutSession(_ session: HKWorkoutSession, didFailWithError error: Error) {}

    nonisolated func workoutSession(_ session: HKWorkoutSession, didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        Task { @MainActor in data.forEach { self.onData?($0) } }
    }

    nonisolated func workoutSession(_ session: HKWorkoutSession, didDisconnectFromRemoteDeviceWithError error: Error?) {
        Task { @MainActor in if self.mirrored === session { self.mirrored = nil } }
    }
}
