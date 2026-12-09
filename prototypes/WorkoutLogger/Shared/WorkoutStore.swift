import Foundation
import SwiftUI
#if os(watchOS)
import WidgetKit
#endif

/// App-wide state on iPhone and Watch. SQLite (Database.shared) is the source of truth:
/// every change is written immediately; the @Published values are just a cache for the UI.
@MainActor
final class WorkoutStore: ObservableObject {
    private let db = Database.shared

    @Published var templates: [WorkoutTemplate] = [] {
        didSet { do { try db.saveTemplates(templates) } catch { lastError = error.localizedDescription }; pushToWatch() }
    }
    @Published var unit: WeightUnit = .kg {
        didSet { db.setSetting("unit", unit.rawValue); pushToWatch() }
    }
    @Published var bodyMassKg: Double = 75 {
        didSet { db.setSetting("bodyMassKg", String(bodyMassKg)) }
    }
    @Published private(set) var history: [WorkoutSession] = []
    /// The in-progress workout. Restored from SQLite on launch, so a killed app resumes where it left off.
    @Published var draft: DraftWorkout?
    @Published var lastError: String?

    init() {
        lastError = db.openError
        templates = (try? db.loadTemplates()) ?? []
        unit = WeightUnit(rawValue: db.setting("unit") ?? "") ?? .kg
        bodyMassKg = Double(db.setting("bodyMassKg") ?? "") ?? 75
        history = (try? db.loadHistory()) ?? []
        draft = try? db.loadDraft()

        #if os(iOS)
        if templates.isEmpty && db.setting("seeded") == nil {
            db.setSetting("seeded", "1")
            templates = [Self.sampleTemplate]
            try? db.saveTemplates(templates)   // property observers don't fire inside init, so save explicitly
        }
        #endif

        let c = ConnectivityManager.shared
        c.onContext = { [weak self] ctx in Task { @MainActor in self?.apply(context: ctx) } }
        c.onSessionData = { [weak self] data in Task { @MainActor in self?.ingest(sessionData: data) } }
        c.onTransferFinished = { [weak self] data in Task { @MainActor in self?.transferFinished(data) } }
        c.onActivated = { [weak self] in Task { @MainActor in self?.pushToWatch(); self?.resendUnsynced() } }
        c.activate()
    }

    static let sampleTemplate = WorkoutTemplate(name: "Full Body A", exercises: [
        TemplateExercise(name: "Back Squat", targetSets: 3, targetReps: 5, startingWeightKg: 60),
        TemplateExercise(name: "Bench Press", targetSets: 3, targetReps: 5, startingWeightKg: 40),
        TemplateExercise(name: "Barbell Row", targetSets: 3, targetReps: 8, startingWeightKg: 40),
    ])

    func refreshHistory() { history = (try? db.loadHistory()) ?? [] }

    // MARK: Active workout (shared by phone & watch). Each step is written to SQLite immediately.

    func startWorkout(from template: WorkoutTemplate) {
        let d = DraftWorkout(session: WorkoutSession(name: template.name), exercises: template.exercises)
        do { try db.insertSession(d.session, exercises: d.exercises, draft: true, synced: false) }
        catch { lastError = error.localizedDescription }
        draft = d
    }

    func persist(set: LoggedSet, in sessionID: UUID) { do { try db.insertSet(set, sessionID: sessionID) } catch { lastError = error.localizedDescription } }
    func removeSet(id: UUID) { try? db.deleteSet(id: id) }
    func persist(exercise: TemplateExercise, in sessionID: UUID) { try? db.insertSessionExercise(exercise, sessionID: sessionID) }

    func discardDraft() {
        if let d = draft { try? db.deleteSession(id: d.session.id) }
        draft = nil
    }

    /// Dismiss the active-workout screen (after finish).
    func closeDraft() { draft = nil }

    // MARK: Finishing — iPhone

    /// Finalizes a phone-logged workout, estimates energy, writes it to Apple Health and
    /// returns any personal records it set.
    func finish(_ session: WorkoutSession, writeToHealth: Bool) async -> [PersonalRecord] {
        var s = session
        s.endDate = Date()
        let mass = await HealthKitManager.shared.latestBodyMassKg() ?? bodyMassKg
        s.energyKcal = HealthKitManager.estimateEnergyKcal(duration: s.duration, bodyMassKg: mass)
        do { try db.finalizeSession(s) } catch { lastError = error.localizedDescription }
        let records = (try? db.newPersonalRecords(for: s)) ?? []
        refreshHistory()

        if writeToHealth, HealthKitManager.shared.isAvailable {
            do {
                s.healthUUID = try await HealthKitManager.shared.save(s)
                s.savedToHealth = true
                try db.finalizeSession(s)
                refreshHistory()
            } catch {
                lastError = "Workout saved, but Apple Health failed: \(error.localizedDescription)"
            }
        }
        return records
    }

    // MARK: Finishing — Watch

    func completeWatchWorkout(_ s: WorkoutSession) {
        do { try db.finalizeSession(s, synced: false) } catch { lastError = error.localizedDescription }
        if let data = try? JSONEncoder().encode(s) { ConnectivityManager.shared.sendSession(data) }
        #if os(watchOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    // MARK: Deleting

    /// Deletes a workout from SQLite, and optionally from Apple Health too.
    func delete(_ s: WorkoutSession, fromHealth: Bool) async {
        if fromHealth, let uuid = s.healthUUID {
            do { try await HealthKitManager.shared.deleteWorkout(uuid: uuid) }
            catch { lastError = "Removed from the app, but not from Apple Health: \(error.localizedDescription)" }
        }
        try? db.deleteSession(id: s.id)
        refreshHistory()
    }

    // MARK: Progress / export (read-only helpers for views)

    func exerciseNames() -> [String] { (try? db.exerciseNames()) ?? [] }
    func progress(for exercise: String) -> [ProgressPoint] { (try? db.progress(for: exercise)) ?? [] }
    func weeklyVolumes() -> [WeekVolume] { (try? db.weeklyVolumes()) ?? [] }
    func exportCSV() -> URL? { try? db.exportCSV() }
    func backupDatabase() -> URL? { try? db.backupFile() }

    // MARK: Phone <-> Watch sync

    private func pushToWatch() {
        #if os(iOS)
        guard let data = try? JSONEncoder().encode(templates) else { return }
        ConnectivityManager.shared.pushContext(["templates": data, "unit": unit.rawValue])
        #endif
    }

    func apply(context: [String: Any]) {
        if let d = context["templates"] as? Data,
           let t = try? JSONDecoder().decode([WorkoutTemplate].self, from: d), t != templates { templates = t }
        if let u = context["unit"] as? String, let w = WeightUnit(rawValue: u), w != unit { unit = w }
    }

    /// Phone: a finished workout arrived from the watch.
    func ingest(sessionData: Data) {
        guard let s = try? JSONDecoder().decode(WorkoutSession.self, from: sessionData),
              !db.sessionExists(id: s.id) else { return }
        do {
            try db.insertSession(s, exercises: [], draft: false, synced: true)
            refreshHistory()
        } catch { lastError = error.localizedDescription }
    }

    /// Watch: the system confirmed delivery of a session to the phone.
    private func transferFinished(_ data: Data) {
        guard let s = try? JSONDecoder().decode(WorkoutSession.self, from: data) else { return }
        try? db.markSynced(id: s.id)
    }

    /// Watch: re-send anything the phone has not confirmed yet (phone dedupes by id).
    private func resendUnsynced() {
        #if os(watchOS)
        for s in (try? db.unsyncedSessions()) ?? [] {
            if let data = try? JSONEncoder().encode(s) { ConnectivityManager.shared.sendSession(data) }
        }
        #endif
    }
}
