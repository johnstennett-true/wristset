import Combine
import FirebaseCore
import SwiftUI
import UIKit
import WidgetKit

/// Owns the store so it exists even when iOS launches the app in the background for a Watch workout.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    let store = WorkoutStore()
    let nutrition: NutritionStore
    let goals: GoalStore
    private var reminders: AnyCancellable?
    private var widgetSnapshots: AnyCancellable?
    let streak: StreakStore
    let agents: AgentAccess
    private var agentUpdates: Set<AnyCancellable> = []

    override init() {
        let nutrition = NutritionStore()
        self.nutrition = nutrition
        let goals = GoalStore(nutrition: nutrition)
        self.goals = goals
        let streak = StreakStore(store: store, nutrition: nutrition)
        self.streak = streak
        self.agents = AgentAccess { [store] sharesFood in
            AgentExport.make(
                history: store.history,
                templates: store.templates,
                schedule: store.schedule,
                goals: goals.goals,
                current: { goals.progress($0, history: store.history).current },
                streak: streak.snapshot,
                unit: store.unit,
                body: sharesFood ? (weighIns: goals.weighIns, food: nutrition.entries) : nil
            )
        }
        super.init()
        keepAgentsCurrent()
        keepRemindersCurrent()
        keepWidgetSnapshotsCurrent()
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

    /// Sends a new copy to the server after a change, if the user shares with AI agents.
    private func keepAgentsCurrent() {
        let changes: [AnyPublisher<Void, Never>] = [
            store.$history.map { _ in }.eraseToAnyPublisher(),
            store.$templates.map { _ in }.eraseToAnyPublisher(),
            store.$schedule.map { _ in }.eraseToAnyPublisher(),
            store.$unit.map { _ in }.eraseToAnyPublisher(),
            goals.$goals.map { _ in }.eraseToAnyPublisher(),
            goals.$weighIns.map { _ in }.eraseToAnyPublisher(),
            nutrition.$entries.map { _ in }.eraseToAnyPublisher(),
            streak.$snapshot.map { _ in }.eraseToAnyPublisher(),
            NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
                .map { _ in }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(changes)
            .debounce(for: .seconds(5), scheduler: DispatchQueue.main)
            .merge(with: NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
                .map { _ in })
            .sink { [agents] in Task { await agents.update() } }
            .store(in: &agentUpdates)
    }

    private func keepWidgetSnapshotsCurrent() {
        widgetSnapshots = Publishers.CombineLatest4(store.$history, store.$schedule, store.$templates, goals.$goals)
            .combineLatest(store.$unit)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] workoutData, unit in
                let (history, schedule, templates, goals) = workoutData
                let target = goals.first { $0.kind == .weeklyWorkouts }.map { Int($0.target.rounded()) }
                let snapshot = WorkoutWidgetSnapshot.make(
                    history: history,
                    schedule: schedule,
                    templates: templates,
                    unit: unit,
                    weeklyWorkoutTarget: target
                )
                do {
                    try WorkoutWidgetDataStore.save(snapshot)
                    WidgetCenter.shared.reloadAllTimelines()
                } catch {
                    self?.store.lastError = "Couldn't update home screen widgets: \(error.localizedDescription)"
                }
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
                .environmentObject(delegate.agents)
        }
    }
}
