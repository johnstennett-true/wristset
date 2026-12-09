import SwiftUI

@main
struct WorkoutLoggerWatchApp: App {
    @StateObject private var store = WorkoutStore()

    var body: some Scene {
        WindowGroup {
            WatchHomeView().environmentObject(store)
        }
    }
}
