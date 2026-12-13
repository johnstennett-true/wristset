import Combine
import FirebaseCore
import SwiftUI
import UIKit

/// Owns the store so it exists even when iOS launches the app in the background for a Watch workout.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    let store = WorkoutStore()
    let nutrition: NutritionStore
    let goals: GoalStore
    private var reminders: AnyCancellable?
    let streak: StreakStore

    override init() {
        let nutrition = NutritionStore()
        self.nutrition = nutrition
        self.goals = GoalStore(nutrition: nutrition)
        self.streak = StreakStore(store: store, nutrition: nutrition)
        super.init()
        keepRemindersCurrent()
    }

    /// Lives here rather than in a view because a workout finished on the Watch can wake the app in the background.
    private func keepRemindersCurrent() {
        let center = NotificationCenter.default
        let settings = center.publisher(for: UserDefaults.didChangeNotification)
            .map { _ in [ReminderScheduler.isEnabled ? 1 : 0, ReminderScheduler.minutes] }
            .prepend([])
            .removeDuplicates()
            .map { _ in () }
        let triggers = settings.merge(with:
            center.publisher(for: UIApplication.didBecomeActiveNotification).map { _ in () },
            center.publisher(for: ReminderScheduler.refreshRequested).map { _ in () })
            .receive(on: DispatchQueue.main)
        // The publishers fire before the properties change, so use the values they pass in.
        reminders = Publishers.CombineLatest4(store.$schedule, store.$templates, store.$history, triggers)
            .sink { schedule, templates, history, _ in
                ReminderScheduler.refresh(schedule: schedule, templates: templates, history: history)
            }
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        guard Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") != nil else {
            NSLog("Firebase is not configured. Add GoogleService-Info.plist to the Wristset target.")
            return true
        }

        FirebaseApp.configure()
        return true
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
