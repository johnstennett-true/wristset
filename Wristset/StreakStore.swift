import Combine
import SwiftUI
import UIKit

/// Works out the streak whenever something is logged and decides when to celebrate.
/// It watches the other stores, so no button has to remember to tell it.
@MainActor
final class StreakStore: ObservableObject {
    @Published private(set) var snapshot = StreakSnapshot()
    @Published private(set) var memory: StreakMemory?

    private let store: WorkoutStore
    private var database: Database?
    private var subscriptions: Set<AnyCancellable> = []
    private var presentation: Task<Void, Never>?

    init(store: WorkoutStore, nutrition: NutritionStore) {
        self.store = store
        database = try? Database(url: WorkoutStore.databaseURL)
        memory = (try? database?.loadStreakMemory()) ?? nil
        refresh()
        // Seeded before anything can be logged, so the first thing a new user logs is celebrated.
        if memory == nil { save(Streak.event(snapshot, memory: nil).memory) }

        let center = NotificationCenter.default
        let triggers: [AnyPublisher<Void, Never>] = [
            store.$history.map { _ in }.eraseToAnyPublisher(),
            store.$schedule.map { _ in }.eraseToAnyPublisher(),
            store.$liveState.map { _ in }.eraseToAnyPublisher(),
            nutrition.$entries.map { _ in }.eraseToAnyPublisher(),
            center.publisher(for: UIApplication.didBecomeActiveNotification).map { _ in }.eraseToAnyPublisher(),
            center.publisher(for: .NSCalendarDayChanged).map { _ in }.eraseToAnyPublisher(),
            center.publisher(for: .NSSystemTimeZoneDidChange).map { _ in }.eraseToAnyPublisher(),
        ]
        // Delivered on the next turn of the main queue, after the stores have written to the database.
        Publishers.MergeMany(triggers)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.refresh() }
            .store(in: &subscriptions)
    }

    func refresh() {
        guard let database, let days = try? database.loadActivityDays(),
              let eras = try? database.loadScheduleHistory() else { return }
        let today = Streak.dayNumber(Date())
        let new = Streak.evaluate(active: days, eras: eras, today: today, firstWeekday: Calendar.current.firstWeekday)
        if new != snapshot {
            snapshot = new
            sendToWatch(required: Streak.mask(on: new.today, eras: eras))
        }
        schedulePresentation()
    }

    /// The streak card has shown that a run ended.
    func acknowledgeBreak() {
        guard var memory, let day = snapshot.broken?.day else { return }
        memory.brokenShown = day
        save(memory)
    }

    private func save(_ new: StreakMemory) {
        guard new != memory else { return }
        memory = new
        try? database?.saveStreakMemory(new)
    }

    private func sendToWatch(required: Int) {
        guard let data = try? JSONEncoder().encode(StreakSummary(snapshot, required: required)) else { return }
        ConnectivityManager.shared.updateContext(["streak": data])
    }

    /// Waits a moment so a closing sheet or workout screen is out of the way.
    private func schedulePresentation() {
        presentation?.cancel()
        presentation = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.present()
        }
    }

    private func present() {
        // A Watch workout can arrive in the background; it is celebrated the next time the app opens.
        guard UIApplication.shared.applicationState == .active, store.live == nil,
              !CelebrationWindow.isShowing else { return }
        #if DEBUG
        if presentDemo() { return }
        #endif
        let result = Streak.event(snapshot, memory: memory)
        if let event = result.event {
            guard CelebrationWindow.show(event, week: snapshot.week, onDismiss: { [weak self] in
                self?.schedulePresentation()
            }) else { return }
        }
        save(result.memory)
    }

    #if DEBUG
    private var demoShown = false

    /// `-streakDemo 30` plays the celebration for a 30-day streak without touching any data.
    private func presentDemo() -> Bool {
        let count = UserDefaults.standard.integer(forKey: "streakDemo")
        guard count > 0, !demoShown else { return false }
        let milestone = Streak.milestone(upTo: count) == count
        let week = Streak.evaluate(active: Set(snapshot.today - min(count, 7) + 1...snapshot.today),
                                   eras: [], today: snapshot.today, firstWeekday: Calendar.current.firstWeekday).week
        demoShown = CelebrationWindow.show(milestone ? .milestone(count, count: count) : .tick(count: count),
                                           week: week, onDismiss: {})
        return demoShown
    }
    #endif
}
