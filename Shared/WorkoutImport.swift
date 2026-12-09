import Foundation

/// Reads workouts from the Wristset JSON format (see docs/workout-format.md).
///
/// This is how outside tools — Siri, Claude, a script, a friend — hand workouts to the app.
/// Nothing is saved here: `parse` returns a `Preview` that the user confirms first.
enum WorkoutImport {
    /// The newest format version this build understands.
    static let version = 1

    static let maxBytes = 256 * 1024
    static let maxWorkouts = 50
    static let maxExercisesPerWorkout = 40

    // MARK: Format

    private struct Document: Decodable {
        var wristset: Int
        var unit: WeightUnit?
        var workouts: [Workout]
    }

    private struct Workout: Decodable {
        var name: String
        var exercises: [Entry]
    }

    private struct Entry: Decodable {
        var name: String
        var sets: Int?
        var reps: Int?
        var weight: Double?
        /// Only used when the exercise isn't in the library yet.
        var group: String?
    }

    // MARK: Result

    struct Preview: Equatable {
        /// Ready to add. Names are unique against the existing templates.
        var templates: [WorkoutTemplate]
        /// Exercises not in the library; they're added as custom exercises on import.
        var newExercises: [NewExercise]
        /// Values that were adjusted or renamed, shown to the user.
        var warnings: [String]
    }

    struct NewExercise: Equatable {
        var name: String
        var group: MuscleGroup
    }

    enum Failure: LocalizedError {
        case tooLarge, notJSON, unsupportedVersion(Int), noWorkouts, tooMany, badURL

        var errorDescription: String? {
            switch self {
            case .tooLarge: "That file is too large to be a workout."
            case .notJSON: "That isn't a Wristset workout. Check the format and try again."
            case .unsupportedVersion(let v): "This workout uses format version \(v). Update Wristset to open it."
            case .noWorkouts: "That file doesn't contain any workouts."
            case .tooMany: "That file has too many workouts or exercises."
            case .badURL: "That link isn't a Wristset import link."
            }
        }
    }

    // MARK: Parsing

    /// Validates `data` against the library and the user's existing templates.
    static func parse(_ data: Data, exercises: [Exercise], templateNames: [String]) throws -> Preview {
        guard data.count <= maxBytes else { throw Failure.tooLarge }
        let doc: Document
        do { doc = try JSONDecoder().decode(Document.self, from: data) }
        catch { throw Failure.notJSON }
        guard doc.wristset <= version else { throw Failure.unsupportedVersion(doc.wristset) }
        guard !doc.workouts.isEmpty else { throw Failure.noWorkouts }
        guard doc.workouts.count <= maxWorkouts,
              doc.workouts.allSatisfy({ $0.exercises.count <= maxExercisesPerWorkout }) else { throw Failure.tooMany }

        let unit = doc.unit ?? .kg
        var library = Dictionary(exercises.map { (key($0.name), $0.name) }, uniquingKeysWith: { first, _ in first })
        var taken = Set(templateNames.map { $0.lowercased() })
        var newExercises: [NewExercise] = []
        var warnings: [String] = []
        var templates: [WorkoutTemplate] = []

        for workout in doc.workouts {
            var name = clean(workout.name, limit: 60)
            if name.isEmpty { name = "Imported Workout" }
            let unique = uniqueName(name, taken: taken)
            if unique != name { warnings.append("\u{201C}\(name)\u{201D} already exists, so it was added as \u{201C}\(unique)\u{201D}.") }
            taken.insert(unique.lowercased())

            var template = WorkoutTemplate(name: unique)
            for entry in workout.exercises {
                let typed = clean(entry.name, limit: 60)
                guard !typed.isEmpty else { continue }

                let resolved: String
                if let known = library[key(typed)] {
                    resolved = known
                } else {
                    let group = entry.group.flatMap { g in
                        MuscleGroup.allCases.first { $0.rawValue.caseInsensitiveCompare(g) == .orderedSame }
                    } ?? .other
                    newExercises.append(NewExercise(name: typed, group: group))
                    library[key(typed)] = typed
                    resolved = typed
                }

                let sets = clamp(entry.sets ?? 3, 1...20, "sets", resolved, &warnings)
                let reps = clamp(entry.reps ?? 8, 1...100, "reps", resolved, &warnings)
                var weightKg = unit.toKg(entry.weight ?? 0)
                if !weightKg.isFinite || weightKg < 0 {
                    warnings.append("\(resolved): weight was invalid, so it was set to 0.")
                    weightKg = 0
                }
                template.exercises.append(TemplateExercise(name: resolved, targetSets: sets, targetReps: reps,
                                                            startingWeightKg: (weightKg * 10).rounded() / 10))
            }
            templates.append(template)
        }
        return Preview(templates: templates, newExercises: newExercises, warnings: warnings)
    }

    // MARK: Delivery

    /// The JSON carried by a `wristset://import` link or a file.
    ///
    /// Links take either `?data=` (base64url JSON, best for tools) or `?json=` (percent-encoded JSON).
    static func data(from url: URL) throws -> Data {
        if url.isFileURL {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { throw Failure.notJSON }
            return data
        }
        guard url.scheme?.lowercased() == "wristset", url.host?.lowercased() == "import",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            throw Failure.badURL
        }
        if let encoded = items.first(where: { $0.name == "data" })?.value {
            guard let data = base64URLDecode(encoded) else { throw Failure.notJSON }
            return data
        }
        if let json = items.first(where: { $0.name == "json" })?.value { return Data(json.utf8) }
        throw Failure.badURL
    }

    // MARK: Helpers

    /// Matches names loosely: case, punctuation, accents and a trailing "s" don't matter,
    /// so "push ups" finds "Push-Up".
    static func key(_ name: String) -> String {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        var letters = folded.filter { $0.isLetter || $0.isNumber }
        if letters.count > 3, letters.hasSuffix("s") { letters.removeLast() }
        return letters
    }

    private static func clean(_ s: String, limit: Int) -> String {
        String(s.trimmingCharacters(in: .whitespacesAndNewlines).prefix(limit))
    }

    private static func uniqueName(_ name: String, taken: Set<String>) -> String {
        guard taken.contains(name.lowercased()) else { return name }
        var n = 2
        while taken.contains("\(name) \(n)".lowercased()) { n += 1 }
        return "\(name) \(n)"
    }

    private static func clamp(_ value: Int, _ range: ClosedRange<Int>, _ what: String, _ exercise: String,
                              _ warnings: inout [String]) -> Int {
        let limited = min(max(value, range.lowerBound), range.upperBound)
        if limited != value { warnings.append("\(exercise): \(what) changed from \(value) to \(limited).") }
        return limited
    }

    private static func base64URLDecode(_ s: String) -> Data? {
        var b64 = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        return Data(base64Encoded: b64)
    }
}
