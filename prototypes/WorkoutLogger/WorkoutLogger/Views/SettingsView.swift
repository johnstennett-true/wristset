import SwiftUI
import UIKit

struct ShareItem: Identifiable { let id = UUID(); let url: URL }

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct SettingsView: View {
    @EnvironmentObject var store: WorkoutStore
    @AppStorage("writeToHealth") private var writeToHealth = true
    @State private var message: String?
    @State private var share: ShareItem?

    var body: some View {
        NavigationStack {
            Form {
                Section("Units") {
                    Picker("Weight", selection: $store.unit) {
                        ForEach(WeightUnit.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    Toggle("Save workouts to Apple Health", isOn: $writeToHealth)
                    HStack {
                        Text("Body weight (\(store.unit.rawValue))")
                        Spacer()
                        TextField("75", value: bodyWeight, format: .number)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 80)
                    }
                    Button("Connect Apple Health") {
                        Task {
                            do { try await HealthKitManager.shared.requestAuthorization(); message = "Apple Health connected." }
                            catch { message = error.localizedDescription }
                        }
                    }
                } header: { Text("Apple Health") } footer: {
                    Text("Body weight is used to estimate calories for workouts logged on iPhone, only when Health has no weight on file. Watch workouts use the watch's own sensors.")
                }
                Section {
                    Button("Export workouts (CSV)") { if let u = store.exportCSV() { share = ShareItem(url: u) } }
                    Button("Back up database (SQLite)") { if let u = store.backupDatabase() { share = ShareItem(url: u) } }
                } header: { Text("Your data") } footer: {
                    Text("All workouts are stored in a SQLite database on this device. Save a backup to iCloud Drive or Files from the share sheet.")
                }
            }
            .navigationTitle("Settings")
            .sheet(item: $share) { ShareSheet(url: $0.url) }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            }
            .alert("Problem", isPresented: Binding(get: { store.lastError != nil }, set: { if !$0 { store.lastError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(store.lastError ?? "") }
        }
    }

    private var bodyWeight: Binding<Double> {
        Binding(get: { (store.unit.display(fromKg: store.bodyMassKg) * 10).rounded() / 10 },
                set: { store.bodyMassKg = store.unit.toKg($0) })
    }
}
