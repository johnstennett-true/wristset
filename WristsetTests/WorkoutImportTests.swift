import XCTest

final class WorkoutImportTests: XCTestCase {
    private let library = [Exercise(name: "Push-Up", group: .chest, equipment: "Bodyweight")]

    private func parse(_ json: String, templateNames: [String] = []) throws -> WorkoutImport.Preview {
        try WorkoutImport.parse(Data(json.utf8), exercises: library, templateNames: templateNames)
    }

    private func assertFails(_ json: String, with expected: String, line: UInt = #line) {
        XCTAssertThrowsError(try parse(json), line: line) { error in
            XCTAssertEqual(String(describing: error), expected, line: line)
        }
    }

    func testMatchesLibraryNamesLooselyAndConvertsPounds() throws {
        let preview = try parse(#"{"wristset":1,"unit":"lb","workouts":[{"name":"Push","exercises":[{"name":"push ups","weight":135}]}]}"#)
        let exercise = try XCTUnwrap(preview.templates.first?.exercises.first)
        XCTAssertEqual(exercise.name, "Push-Up")
        XCTAssertEqual(exercise.targetSets, 3)
        XCTAssertEqual(exercise.targetReps, 8)
        XCTAssertEqual(exercise.startingWeightKg, 61.2, accuracy: 0.001)
        XCTAssertTrue(preview.newExercises.isEmpty)
    }

    func testUnknownExerciseIsAddedWithItsGroup() throws {
        let preview = try parse(#"{"wristset":1,"workouts":[{"name":"Legs","exercises":[{"name":"Sled Drag","group":"legs"}]}]}"#)
        XCTAssertEqual(preview.newExercises, [WorkoutImport.NewExercise(name: "Sled Drag", group: .legs)])
    }

    func testTakenTemplateNamesGetANumber() throws {
        let preview = try parse(#"{"wristset":1,"workouts":[{"name":"Push Day","exercises":[]}]}"#,
                                templateNames: ["push day"])
        XCTAssertEqual(preview.templates.map(\.name), ["Push Day 2"])
        XCTAssertEqual(preview.warnings.count, 1)
    }

    func testOutOfRangeValuesAreAdjustedWithWarnings() throws {
        let preview = try parse(#"{"wristset":1,"workouts":[{"name":"A","exercises":[{"name":"Push-Up","sets":99,"reps":0,"weight":-5}]}]}"#)
        let exercise = try XCTUnwrap(preview.templates.first?.exercises.first)
        XCTAssertEqual(exercise.targetSets, 20)
        XCTAssertEqual(exercise.targetReps, 1)
        XCTAssertEqual(exercise.startingWeightKg, 0)
        XCTAssertEqual(preview.warnings.count, 3)
    }

    func testRejectsBadFiles() {
        assertFails("not json", with: "notJSON")
        assertFails(#"{"wristset":2,"workouts":[]}"#, with: "unsupportedVersion(2)")
        assertFails(#"{"wristset":1,"workouts":[]}"#, with: "noWorkouts")
        assertFails(String(repeating: " ", count: WorkoutImport.maxBytes + 1), with: "tooLarge")
    }

    func testReadsBase64URLImportLinks() throws {
        let json = #"{"wristset":1,"workouts":[{"name":"Día ??>","exercises":[]}]}"#
        let encoded = Data(json.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let url = try XCTUnwrap(URL(string: "wristset://import?data=\(encoded)"))
        XCTAssertEqual(try WorkoutImport.data(from: url), Data(json.utf8))
        XCTAssertThrowsError(try WorkoutImport.data(from: URL(string: "wristset://other?data=\(encoded)")!))
    }
}
