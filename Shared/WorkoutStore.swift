import Foundation
import SwiftUI

/// Single source of truth on both iPhone and Watch. Persists to JSON and syncs via WatchConnectivity.
@MainActor
final class WorkoutStore: ObservableObject {
    @Published var templates: [WorkoutTemplate] = [] { didSet { persist(); pushToWatch() } }
    @Published var history: [WorkoutSession] = [] { didSet { persist() } }
    @Published var unit: WeightUnit = .kg { didSet { persist(); pushToWatch() } }
    @Published var lastError: String?

    private struct Snapshot: Codable {
        var templates: [WorkoutTemplate]
        var history: [WorkoutSession]
        var unit: WeightUnit
    }

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("workouts.json")
    }

    init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let snap = try? JSONDecoder().decode(Snapshot.self, from: data) {
            templates = snap.templates
            history = snap.history
            unit = snap.unit
        } else {
            #if os(iOS)
            templates = [Self.sampleTemplate]
            #endif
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

    private func persist() {
        let snap = Snapshot(templates: templates, history: history, unit: unit)
        if let data = try? JSONEncoder().encode(snap) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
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
        history.append(s)
        history.sort { $0.startDate > $1.startDate }
    }

    // MARK: Finishing a phone-logged workout

    func finish(_ session: WorkoutSession, writeToHealth: Bool) async {
        var s = session
        s.endDate = s.endDate ?? Date()
        history.insert(s, at: 0)
        guard writeToHealth, HealthKitManager.shared.isAvailable else { return }
        do {
            try await HealthKitManager.shared.save(s)
            if let i = history.firstIndex(where: { $0.id == s.id }) { history[i].savedToHealth = true }
        } catch {
            lastError = "Saved locally, but Apple Health failed: \(error.localizedDescription)"
        }
    }
}
