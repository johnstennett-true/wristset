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

private struct PreviewID: Identifiable {
    let id = UUID()
    let preview: WorkoutImport.Preview
}

struct RootView: View {
    @EnvironmentObject var store: WorkoutStore
    @AppStorage("appearance") private var appearance = Appearance.system

    var body: some View {
        TabView {
            WorkoutsView()
                .tabItem { Label("Workouts", systemImage: "dumbbell.fill") }
            NutritionView()
                .tabItem { Label("Nutrition", systemImage: "fork.knife") }
            GoalsView()
                .tabItem { Label("Goals", systemImage: "target") }
            HistoryView()
                .tabItem { Label("History", systemImage: "clock.fill") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
        }
        .tint(Theme.accent)
        // Shown for workouts started here or on the Watch.
        .fullScreenCover(item: Binding(get: { store.live.map { LiveID(id: $0.id) } }, set: { _ in })) { _ in
            ActiveWorkoutView()
        }
        .onOpenURL { store.prepareImport(url: $0) }
        .sheet(item: Binding(get: { store.pendingImport.map(PreviewID.init) }, set: { if $0 == nil { store.pendingImport = nil } })) {
            ImportPreviewView(preview: $0.preview)
        }
        .alert("Couldn't import", isPresented: Binding(get: { store.importError != nil },
                                                      set: { if !$0 { store.importError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.importError ?? "") }
        .onAppear { appearance.apply() }
        .onChange(of: appearance) { _, new in new.apply() }
        .alert("Storage problem", isPresented: Binding(get: { store.lastError != nil },
                                                       set: { if !$0 { store.lastError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.lastError ?? "") }
    }
}
