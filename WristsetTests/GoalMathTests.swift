import XCTest

final class GoalMathTests: XCTestCase {
    private func progress(_ goal: Goal, history: [WorkoutSession] = [], entries: [FoodEntry] = [],
                          weighIns: [WeighIn] = []) -> GoalProgress {
        GoalMath.progress(goal, history: history, entries: entries, weighIns: weighIns)
    }

    func testLiftUsesTheHeaviestSetOfThatExercise() {
        let history = [WorkoutSession(name: "A", sets: [
            LoggedSet(exerciseName: "bench press", reps: 5, weightKg: 80),
            LoggedSet(exerciseName: "Squat", reps: 5, weightKg: 150),
        ])]
        let result = progress(Goal(kind: .lift, name: "Bench Press", target: 100, start: 60), history: history)
        XCTAssertEqual(result.current, 80)
        XCTAssertEqual(result.fraction, 0.5, accuracy: 0.001)
        XCTAssertFalse(result.isMet)
    }

    func testLosingWeightCountsDownwardUsingTheLatestWeighIn() {
        let goal = Goal(kind: .bodyWeight, target: 80, start: 90)
        let weighIns = [WeighIn(date: .now, kg: 85), WeighIn(date: .now - 86_400, kg: 88)]
        XCTAssertEqual(progress(goal, weighIns: weighIns).fraction, 0.5, accuracy: 0.001)
        XCTAssertTrue(progress(goal, weighIns: [WeighIn(kg: 79)]).isMet)
        XCTAssertEqual(progress(goal, weighIns: [WeighIn(kg: 95)]).fraction, 0, "Moving away isn't negative progress")
    }

    func testCaloriesAreABudgetAndOnlyCountToday() {
        let food = Food(name: "Rice", perServing: Nutrients(calories: 500, protein: 10))
        let entries = [FoodEntry(food: food, servings: 5), FoodEntry(date: .now - 3 * 86_400, food: food)]
        let result = progress(Goal(kind: .calories, target: 2000), entries: entries)
        XCTAssertEqual(result.current, 2500)
        XCTAssertEqual(result.fraction, 1)
        XCTAssertTrue(result.isBudget)
        XCTAssertFalse(result.isMet)
    }

    func testProteinIsReachedAtTheTarget() {
        let food = Food(name: "Shake", perServing: Nutrients(protein: 30))
        let result = progress(Goal(kind: .protein, target: 60), entries: [FoodEntry(food: food, servings: 2)])
        XCTAssertTrue(result.isMet)
    }

    func testWeeklyWorkoutsCountOnlyFinishedOnesThisWeek() {
        let history = [
            WorkoutSession(name: "Done", endDate: .now),
            WorkoutSession(name: "Unfinished"),
            WorkoutSession(name: "Old", startDate: .now - 14 * 86_400, endDate: .now - 14 * 86_400),
        ]
        let result = progress(Goal(kind: .weeklyWorkouts, target: 3), history: history)
        XCTAssertEqual(result.current, 1)
    }
}
