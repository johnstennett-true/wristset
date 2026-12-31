import SwiftUI
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var nutrition: NutritionStore
    @EnvironmentObject var agents: AgentAccess
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage(ReminderScheduler.enabledKey) private var remindersOn = false
    @AppStorage(ReminderScheduler.minutesKey) private var reminderMinutes = ReminderScheduler.defaultMinutes
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var notificationsDenied = false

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
                remindersSection
                if AgentAccess.host != nil {
                    Section {
                        NavigationLink {
                            AgentAccessView()
                        } label: {
                            LabeledContent("AI Agents", value: agents.isOn ? "Sharing" : "Off")
                        }
                    }
                }
                Section {
                    LabeledContent("Daily Calories", value: "\(nutrition.calorieGoal.formatted()) kcal")
                } header: {
                    Text("Nutrition")
                } footer: {
                    Text("Change calorie, protein and other targets in the Goals tab. Food search uses USDA branded and survey foods, with Open Food Facts as a backup. Search terms and scanned product barcodes are sent to those databases, and nothing else is.")
                }
            }
            .navigationTitle("Settings")
        }
        .task { await checkPermission() }
        // The user may have just changed it in the iPhone's Settings app.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await checkPermission() } }
        }
        .onChange(of: remindersOn) { _, on in
            if on { Task { await requestPermission() } }
        }
    }

    private var remindersSection: some View {
        Section {
            Toggle("Workout Reminders", isOn: $remindersOn)
            if remindersOn {
                DatePicker("Time", selection: reminderTime, displayedComponents: .hourAndMinute)
                if notificationsDenied, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                    Button("Allow Notifications in Settings") { openURL(url) }
                }
            }
        } header: {
            Text("Reminders")
        } footer: {
            Text(remindersOn && notificationsDenied
                 ? "Notifications are turned off for Wristset, so reminders can't be delivered."
                 : "A reminder on each day with a planned workout, unless you've already finished one that day.")
        }
    }

    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: reminderMinutes / 60, minute: reminderMinutes % 60,
                                  second: 0, of: Date()) ?? Date()
        } set: {
            let time = Calendar.current.dateComponents([.hour, .minute], from: $0)
            reminderMinutes = (time.hour ?? 0) * 60 + (time.minute ?? 0)
        }
    }

    private func requestPermission() async {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        if granted { NotificationCenter.default.post(name: ReminderScheduler.refreshRequested, object: nil) }
        await checkPermission()
    }

    private func checkPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationsDenied = settings.authorizationStatus == .denied
    }
}
