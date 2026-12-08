import SwiftUI
import UIKit

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    private var style: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    /// Set on the window so open sheets and full-screen covers change too.
    func apply() {
        for scene in UIApplication.shared.connectedScenes {
            (scene as? UIWindowScene)?.windows.forEach { $0.overrideUserInterfaceStyle = style }
        }
    }
}

private struct LiveID: Identifiable {
    let id: UUID
}

struct RootView: View {
    @EnvironmentObject var store: WorkoutStore
    @AppStorage("appearance") private var appearance = Appearance.system

    var body: some View {
        TabView {
            WorkoutsView()
                .tabItem { Label { Text("Workouts") } icon: { Icon.barbellFill.image } }
            HistoryView()
                .tabItem { Label { Text("History") } icon: { Icon.history.image } }
            SettingsView()
                .tabItem { Label { Text("Settings") } icon: { Icon.gear.image } }
        }
        .tint(Theme.accent)
        // Shown for workouts started here or on the Watch.
        .fullScreenCover(item: Binding(get: { store.live.map { LiveID(id: $0.id) } }, set: { _ in })) { _ in
            ActiveWorkoutView()
        }
        .onAppear { appearance.apply() }
        .onChange(of: appearance) { _, new in new.apply() }
        .alert("Storage problem", isPresented: Binding(get: { store.lastError != nil },
                                                       set: { if !$0 { store.lastError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.lastError ?? "") }
    }
}
