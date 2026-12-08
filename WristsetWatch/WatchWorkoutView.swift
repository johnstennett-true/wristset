import SwiftUI
import WatchKit

struct WatchWorkoutView: View {
    @EnvironmentObject var store: WorkoutStore

    @State private var index = 0
    @State private var weight: Double = 0      // in the user's display unit; driven by the Digital Crown
    @State private var reps = 8
    @State private var confirmFinish = false

    private let restSeconds: TimeInterval = 90

    private var sets: [LoggedSet] { store.live?.sets ?? [] }
    private var exercises: [TemplateExercise] { store.live?.exercises ?? [] }
    private var current: TemplateExercise? {
        exercises.indices.contains(index) ? exercises[index] : exercises.last
    }
    private var setsDone: Int { sets.filter { $0.exerciseName == current?.name }.count }
    /// Follows the newest set, wherever it was logged.
    private var restEnd: Date? { sets.last?.date.addingTimeInterval(restSeconds) }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                if let current {
                Text(current.name).font(.headline).multilineTextAlignment(.center)
                Text("Set \(setsDone + 1)/\(current.targetSets)")
                    .font(.caption2).foregroundStyle(.secondary)

                // Turn the Digital Crown to change weight.
                Text("\(weight, specifier: "%g") \(store.unit.rawValue)")
                    .font(.system(.title, design: .rounded).bold().monospacedDigit())
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .focusable()
                    .digitalCrownRotation($weight, from: 0, through: 1000, by: store.unit.step,
                                          sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)

                HStack {
                    Button { reps = max(1, reps - 1) } label: { IconView(.minus, size: 16) }
                        .accessibilityLabel("Fewer reps")
                    Text("\(reps) reps").frame(minWidth: 60).monospacedDigit()
                    Button { reps = min(100, reps + 1) } label: { IconView(.plus, size: 16) }
                        .accessibilityLabel("More reps")
                }
                .buttonStyle(.bordered)

                Button(action: logSet) {
                    HStack(spacing: 6) {
                        IconView(.check, size: 16)
                        Text("Log Set").font(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Theme.cardinal, in: Capsule())
                }
                .buttonStyle(.plain)

                if let restEnd {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        if restEnd > ctx.date {
                            VStack(spacing: 4) {
                                HStack(spacing: 6) {
                                    IconView(.timer, size: 20)
                                    Text(timerInterval: ctx.date...restEnd, countsDown: true)
                                        .font(.system(.title3, design: .rounded).monospacedDigit())
                                }
                                ProgressView(value: min(1, restEnd.timeIntervalSince(ctx.date) / restSeconds))
                            }
                            .foregroundStyle(Theme.accent)
                            .tint(Theme.accent)
                        }
                    }
                }

                HStack {
                    Button { move(-1) } label: { IconView(.previous, size: 16) }
                        .disabled(index == 0).accessibilityLabel("Previous exercise")
                    Button { move(1) } label: { IconView(.next, size: 16) }
                        .disabled(index == exercises.count - 1).accessibilityLabel("Next exercise")
                }
                .buttonStyle(.bordered)

                Button { removeLastSet() } label: {
                    HStack(spacing: 6) { IconView(.undo, size: 14); Text("Undo Last Set") }
                }
                .font(.footnote).disabled(setsDone == 0)
                } else {
                    IconView(.barbell, size: 40).foregroundStyle(Theme.accent)
                    Text("Add exercises on your iPhone").font(.footnote).multilineTextAlignment(.center)
                }
                Button(role: .destructive) { confirmFinish = true } label: {
                    HStack(spacing: 6) { IconView(.flag, size: 16); Text("Finish Workout") }
                }
            }
        }
        .navigationBarBackButtonHidden()
        .onAppear(perform: loadDefaults)
        .onChange(of: current?.id) { loadDefaults() }
        .onChange(of: sets.map(\.id)) { loadDefaults() }
        .confirmationDialog("End workout?", isPresented: $confirmFinish) {
            Button("Save & Finish") { store.finishWorkout() }
            Button("Discard", role: .destructive) { store.discardWorkout() }
            Button("Keep Going", role: .cancel) {}
        }
    }

    private func loadDefaults() {
        guard let current else { return }
        let last = sets.last { $0.exerciseName == current.name }
        weight = store.unit.display(fromKg: last?.weightKg ?? current.startingWeightKg)
        reps = last?.reps ?? current.targetReps
    }

    private func move(_ delta: Int) {
        index = min(max(0, index + delta), exercises.count - 1)
    }

    private func logSet() {
        guard let current else { return }
        store.logSet(exercise: current.name, reps: reps, weightKg: store.unit.toKg(weight))
        WKInterfaceDevice.current().play(.success)
    }

    private func removeLastSet() {
        if let set = sets.last(where: { $0.exerciseName == current?.name }) { store.removeSet(set.id) }
    }
}
