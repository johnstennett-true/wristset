import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: WorkoutStore
    @AppStorage("writeToHealth") private var writeToHealth = true
    @AppStorage("appearance") private var appearance = Appearance.system
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $appearance) {
                        ForEach(Appearance.allCases) { Text($0.rawValue.capitalized).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowBackground(Theme.card)
                Section("Units") {
                    Picker("Weight", selection: $store.unit) {
                        ForEach(WeightUnit.allCases) { Text($0.rawValue) .tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowBackground(Theme.card)
                Section {
                    Toggle(isOn: $writeToHealth) { row(.heartbeat, "Save to Apple Health") }
                        .tint(Theme.accent)
                    Button {
                        Task {
                            do { try await HealthKitManager.shared.requestAuthorization(); message = "Apple Health connected." }
                            catch { message = error.localizedDescription }
                        }
                    } label: { row(.heart, "Connect Apple Health") }
                } header: { Text("Apple Health") } footer: {
                    Text("Workouts logged on your Apple Watch are saved to Health by the watch itself, so they are never duplicated.")
                }
                .listRowBackground(Theme.card)
            }
            .screenBackground()
            .navigationTitle("Settings")
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            }
            .alert("Problem", isPresented: Binding(get: { store.lastError != nil }, set: { if !$0 { store.lastError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(store.lastError ?? "") }
        }
    }

    private func row(_ icon: Icon, _ title: String) -> some View {
        HStack(spacing: 12) {
            IconBadge(icon: icon, size: 30)
            Text(title).foregroundStyle(.primary)
        }
    }
}
