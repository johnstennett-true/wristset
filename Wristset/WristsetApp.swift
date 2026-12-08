import SwiftUI
import UIKit

/// Owns the store so it exists even when iOS launches the app in the background for a Watch workout.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    let store = WorkoutStore()
}

@main
struct WristsetApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(delegate.store)
        }
    }
}
