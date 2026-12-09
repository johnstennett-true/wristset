import SwiftUI
import WatchKit

struct WatchWorkoutView: View {
    @EnvironmentObject var store: WorkoutStore
    @StateObject private var manager: WatchWorkoutManager
    private let exercises: [TemplateExercise]

    @State private var index = 0
    @State private var weight: Double = 0      // in the user's display unit; driven by the Digital Crown
    @State private var reps = 8
    @State private var restEnd: Date?
    @State private var confirmFinish = false

    private let restSeconds: TimeInterval = 90

    init(draft: DraftWorkout) {
        _manager = StateObject(wrappedValue: WatchWorkoutManager(session: draft.session))
        exercises = draft.exercises.isEmpty ? [TemplateExercise(name: "Exercise")] : draft.exercises
    }

    private var current: TemplateExercise { exercises[index] }
    private var setsDone: Int { manager.workout.sets.filter { $0.exerciseName == current.name }.count }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text(current.name).font(.headline).multilineTextAlignment(.center)
                HStack {
                    Text("Set \(setsDone + 1)/\(current.targetSets)")
                    if manager.heartRate > 0 {
                        Label("\(Int(manager.heartRate))", systemImage: "heart.fill").foregroundStyle(.red)
                    }
                }
                .font(.caption2).foregroundStyle(.secondary)

                // Turn the Digital Crown to change weight.
                Text("\(weight, specifier: "%g") \(store.unit.rawValue)")
                    .font(.title2.bold().monospacedDigit())
                    .foregroundStyle(.green)
                    .focusable()
                    .digitalCrownRotation($weight, from: 0, through: 1000, by: store.unit.step,
                                          sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)

                HStack {
                    Button { reps = max(1, reps - 1) } label: { Image(systemName: "minus") }
                    Text("\(reps) reps").frame(minWidth: 60).monospacedDigit()
                    Button { reps = min(100, reps + 1) } label: { Image(systemName: "plus") }
                }
                .buttonStyle(.bordered)

                Button(action: logSet) {
                    Label("Log Set", systemImage: "checkmark").frame(maxWidth: .infinity)
                }
                .tint(.green).buttonStyle(.borderedProminent)

                if let restEnd {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        if restEnd > ctx.date {
                            Text(timerInterval: ctx.date...restEnd, countsDown: true)
                                .font(.title3.monospacedDigit()).foregroundStyle(.orange)
                        }
                    }
                }

                HStack {
                    Button { move(-1) } label: { Image(systemName: "chevron.left") }.disabled(index == 0)
                    Button { move(1) } label: { Image(systemName: "chevron.right") }.disabled(index == exercises.count - 1)
                }
                .buttonStyle(.bordered)

                Button("Undo Last Set") { manager.removeLastSet(exercise: current.name) }
                    .font(.footnote).disabled(setsDone == 0)
                Button("Finish Workout", role: .destructive) { confirmFinish = true }
            }
        }
        .navigationBarBackButtonHidden()
        .task { await manager.start(); loadDefaults() }
        .confirmationDialog("End workout?", isPresented: $confirmFinish) {
            Button("Save & Finish") { finish() }
            Button("Keep Going", role: .cancel) {}
        }
    }

    private func loadDefaults() {
        let last = manager.workout.sets.last { $0.exerciseName == current.name }
        weight = store.unit.display(fromKg: last?.weightKg ?? current.startingWeightKg)
        reps = last?.reps ?? current.targetReps
    }

    private func move(_ delta: Int) {
        index = min(max(0, index + delta), exercises.count - 1)
        loadDefaults()
    }

    private func logSet() {
        manager.logSet(exercise: current.name, reps: reps, weightKg: store.unit.toKg(weight))
        WKInterfaceDevice.current().play(.success)
        restEnd = Date().addingTimeInterval(restSeconds)
    }

    private func finish() {
        Task {
            if let s = await manager.finish() {
                store.completeWatchWorkout(s)      // SQLite + Health already saved; queue to phone; refresh complication
                store.closeDraft()
            } else {
                store.discardDraft()               // nothing logged
            }
        }
    }
}
