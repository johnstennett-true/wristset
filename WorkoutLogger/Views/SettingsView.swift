import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: WorkoutStore
    @AppStorage("writeToHealth") private var writeToHealth = true
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Units") {
                    Picker("Weight", selection: $store.unit) {
                        ForEach(WeightUnit.allCases) { Text($0.rawValue) .tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    Toggle("Save workouts to Apple Health", isOn: $writeToHealth)
                    Button("Connect Apple Health") {
                        Task {
                            do { try await HealthKitManager.shared.requestAuthorization(); message = "Apple Health connected." }
                            catch { message = error.localizedDescription }
                        }
                    }
                } header: { Text("Apple Health") } footer: {
                    Text("Workouts logged on your Apple Watch are saved to Health by the watch itself, so they are never duplicated.")
                }
            }
            .navigationTitle("Settings")
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            }
            .alert("Problem", isPresented: Binding(get: { store.lastError != nil }, set: { if !$0 { store.lastError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(store.lastError ?? "") }
        }
    }
}
