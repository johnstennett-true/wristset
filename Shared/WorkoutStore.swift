import Foundation
import SwiftUI

/// Single source of truth on both iPhone and Watch. Persists to SQLite and syncs via WatchConnectivity.
@MainActor
final class WorkoutStore: ObservableObject {
    @Published var templates: [WorkoutTemplate] = [] {
        didSet {
            save { try $0.saveTemplates(templates) }
            pushToWatch()
        }
    }
    @Published var history: [WorkoutSession] = [] {
        didSet { save { try $0.saveHistory(history, replacing: oldValue) } }
    }
    @Published var unit: WeightUnit = .kg {
        didSet {
            save { try $0.saveUnit(unit) }
            pushToWatch()
        }
    }
    @Published var lastError: String?

    private var database: Database?

    private static var databaseURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("wristset.sqlite")
    }

    init() {
        // Property observers don't run during init, so loading doesn't write everything back.
        do {
            let db = try Database(url: Self.databaseURL)
            #if os(iOS)
            if db.isNew { try db.saveTemplates([Self.sampleTemplate]) }
            #endif
            templates = try db.loadTemplates()
            history = try db.loadHistory()
            unit = try db.loadUnit()
            database = db
        } catch {
            lastError = "Couldn't open saved workouts: \(error.localizedDescription)"
        }

        let c = ConnectivityManager.shared
        c.onContext = { [weak self] ctx in Task { @MainActor in self?.apply(context: ctx) } }
        c.onSessionData = { [weak self] data in Task { @MainActor in self?.ingest(sessionData: data) } }
        c.onActivated = { [weak self] in Task { @MainActor in self?.pushToWatch() } }
        c.activate()
    }

    static let sampleTemplate = WorkoutTemplate(name: "Full Body A", exercises: [
        TemplateExercise(name: "Back Squat", targetSets: 3, targetReps: 5, startingWeightKg: 60),
        TemplateExercise(name: "Bench Press", targetSets: 3, targetReps: 5, startingWeightKg: 40),
        TemplateExercise(name: "Barbell Row", targetSets: 3, targetReps: 8, startingWeightKg: 40),
    ])

    private func save(_ write: (Database) throws -> Void) {
        guard let database else { return }
        do { try write(database) }
        catch { lastError = "Couldn't save: \(error.localizedDescription)" }
    }

    // MARK: Phone -> Watch

    private func pushToWatch() {
        #if os(iOS)
        guard let data = try? JSONEncoder().encode(templates) else { return }
        ConnectivityManager.shared.pushContext(["templates": data, "unit": unit.rawValue])
        #endif
    }

    // MARK: Watch side: receive templates/unit

    func apply(context: [String: Any]) {
        if let d = context["templates"] as? Data,
           let t = try? JSONDecoder().decode([WorkoutTemplate].self, from: d) { templates = t }
        if let u = context["unit"] as? String, let w = WeightUnit(rawValue: u) { unit = w }
    }

    // MARK: Phone side: receive finished watch workout

    func ingest(sessionData: Data) {
        guard let s = try? JSONDecoder().decode(WorkoutSession.self, from: sessionData),
              !history.contains(where: { $0.id == s.id }) else { return }
        history = (history + [s]).sorted { $0.startDate > $1.startDate }
    }

    // MARK: Finishing a phone-logged workout

    func finish(_ session: WorkoutSession) {
        var s = session
        s.endDate = s.endDate ?? Date()
        history.insert(s, at: 0)
    }
}
