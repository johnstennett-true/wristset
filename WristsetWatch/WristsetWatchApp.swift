import HealthKit
import SwiftUI
import WatchKit

@MainActor
final class AppDelegate: NSObject, WKApplicationDelegate {
    let store = WorkoutStore()

    /// Called when the iPhone opens this app to start a workout.
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { await store.startedFromPhone() }
    }
}

@main
struct WristsetWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            WatchHomeView().environmentObject(delegate.store)
        }
        .onChange(of: scenePhase) { _, phase in
            // A recording can only be started while the app is on screen.
            if phase == .active { Task { await delegate.store.record() } }
        }
    }
}
