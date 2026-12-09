import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var nutrition: NutritionStore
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
                Section {
                    Stepper(value: $nutrition.calorieGoal, in: 800...6000, step: 50) {
                        LabeledContent("Daily Calories", value: "\(nutrition.calorieGoal.formatted()) kcal")
                    }
                } header: {
                    Text("Nutrition")
                } footer: {
                    Text("Food search uses Open Food Facts, a free community database (ODbL). Searches send only what you type.")
                }
            }
            .navigationTitle("Settings")
        }
    }
}
