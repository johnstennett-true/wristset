import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: WorkoutStore
    @AppStorage("appearance") private var appearance = Appearance.system

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(Appearance.allCases) { Text($0.rawValue.capitalized).tag($0) }
                    }
                    Picker("Weight Unit", selection: $store.unit) {
                        ForEach(WeightUnit.allCases) { Text($0.rawValue).tag($0) }
                    }
                }
            }
            .navigationTitle("Settings")
        }
    }
}
