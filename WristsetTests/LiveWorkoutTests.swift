import XCTest

final class LiveWorkoutTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func set(_ offset: TimeInterval) -> LoggedSet {
        LoggedSet(exerciseName: "Bench Press", reps: 8, weightKg: 60, date: start + offset)
    }

    private func workout(sets: [LoggedSet] = [], at offset: TimeInterval = 0) -> LiveWorkout {
        LiveWorkout(name: "Push Day", startDate: start + offset, sets: sets)
    }

    func testMergeKeepsSetsFromBothDevicesInOrderWithoutDuplicates() {
        let first = set(1), second = set(2)
        var phone = workout(sets: [second])
        var watch = phone
        watch.sets = [first, second]
        phone = phone.merged(with: watch)
        XCTAssertEqual(phone.sets, [first, second])
        XCTAssertEqual(phone.merged(with: watch), phone, "A repeated message changes nothing")
    }

    func testDeletedSetIsNotRestoredByAStaleCopy() {
        let logged = set(1)
        var phone = workout(sets: [logged])
        let stale = phone
        phone.removeSet(logged.id)
        XCTAssertTrue(phone.merged(with: stale).sets.isEmpty)
        XCTAssertTrue(stale.merged(with: phone).sets.isEmpty)
    }

    func testFinishingBeatsDiscardingAndActive() {
        let active = workout()
        var discarded = active, finished = active
        discarded.status = .discarded
        finished.status = .finished
        XCTAssertEqual(active.merged(with: discarded).status, .discarded)
        XCTAssertEqual(discarded.merged(with: finished).status, .finished)
        XCTAssertEqual(finished.merged(with: active).status, .finished)
    }

    func testReceivingAFinishedCopyEndsTheCurrentWorkoutOnce() {
        var state = LiveState()
        _ = state.start(workout())
        var finished = state.current!
        finished.status = .finished
        finished.sets = [set(1)]

        let change = state.receive(finished)
        XCTAssertNil(state.current)
        XCTAssertEqual(change.ended.map(\.id), [finished.id])
        XCTAssertTrue(state.receive(finished).ended.isEmpty, "A repeated message doesn't end it again")
    }

    func testLateSetsAreAddedToAnEndedWorkout() {
        var state = LiveState()
        _ = state.start(workout())
        let behind = state.current!
        let ended = state.end(.finished, at: start + 60)!

        var late = behind
        late.sets = [set(1)]
        let change = state.receive(late)
        XCTAssertNil(state.current, "An old active copy doesn't reopen the workout")
        XCTAssertEqual(change.ended.first?.sets.count, 1)
        XCTAssertEqual(change.reply?.status, ended.status)
    }

    func testTheWorkoutStartedLastWins() {
        let older = workout(at: 0), newer = workout(at: 60)

        var state = LiveState()
        _ = state.start(newer)
        XCTAssertEqual(state.receive(older).reply?.id, newer.id)
        XCTAssertEqual(state.current?.id, newer.id)

        state = LiveState()
        _ = state.start(older)
        XCTAssertEqual(state.receive(newer).ended.map(\.id), [older.id])
        XCTAssertEqual(state.current?.id, newer.id)
    }
}
