import SwiftUI
import UIKit

/// Owns the store so it exists even when iOS launches the app in the background for a Watch workout.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    let store = WorkoutStore()
    let nutrition: NutritionStore
    let goals: GoalStore
    let streak: StreakStore

    override init() {
        let nutrition = NutritionStore()
        self.nutrition = nutrition
        self.goals = GoalStore(nutrition: nutrition)
        self.streak = StreakStore(store: store, nutrition: nutrition)
        super.init()
    }
}

@main
struct WristsetApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(delegate.store)
                .environmentObject(delegate.nutrition)
                .environmentObject(delegate.goals)
                .environmentObject(delegate.streak)
        }
    }
}
