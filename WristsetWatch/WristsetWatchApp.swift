import SwiftUI

@main
struct WristsetWatchApp: App {
    @StateObject private var store = WorkoutStore()

    var body: some Scene {
        WindowGroup {
            WatchHomeView().environmentObject(store)
        }
    }
}
