import SwiftUI
import WatchKit

struct WatchWorkoutView: View {
    @EnvironmentObject var store: WorkoutStore

    @State private var index = 0
    @State private var weight: Double = 0      // in the user's display unit
    @State private var reps = 8
    @State private var confirmFinish = false
    @State private var confirmDiscard = false
    @State private var bursts: [ConfettiBurst] = []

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

                VStack(spacing: 4) {
                    Text("\(weight, specifier: "%g") \(store.unit.rawValue)")
                        .font(.system(.title2, design: .rounded).bold().monospacedDigit())
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .focusable()
                        .digitalCrownRotation($weight, from: 0, through: 1000, by: store.unit.step,
                                              sensitivity: .medium, isContinuous: false,
                                              isHapticFeedbackEnabled: true)

                    HStack {
                        Button { adjustWeight(by: -store.unit.step) } label: {
                            Label("\(store.unit.step, specifier: "%g")", systemImage: "minus")
                                .frame(maxWidth: .infinity, minHeight: 36)
                        }
                        .accessibilityLabel("Decrease weight")

                        Button { adjustWeight(by: store.unit.step) } label: {
                            Label("\(store.unit.step, specifier: "%g")", systemImage: "plus")
                                .frame(maxWidth: .infinity, minHeight: 36)
                        }
                        .accessibilityLabel("Increase weight")
                    }
                }
                .buttonStyle(.bordered)
                .padding(4)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                HStack {
                    Button { reps = max(1, reps - 1) } label: { Image(systemName: "minus") }
                        .accessibilityLabel("Fewer reps")
                    Text("\(reps) reps").frame(minWidth: 60).monospacedDigit()
                    Button { reps = min(100, reps + 1) } label: { Image(systemName: "plus") }
                        .accessibilityLabel("More reps")
                }
                .buttonStyle(.bordered)

                Button(action: logSet) {
                    Text("Log Set").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)

                if let restEnd {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        if restEnd > ctx.date {
                            VStack(spacing: 4) {
                                HStack(spacing: 6) {
                                    Image(systemName: "timer")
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
                    Button { move(-1) } label: { Image(systemName: "chevron.left") }
                        .disabled(index == 0).accessibilityLabel("Previous exercise")
                    Button { move(1) } label: { Image(systemName: "chevron.right") }
                        .disabled(index == exercises.count - 1).accessibilityLabel("Next exercise")
                }
                .buttonStyle(.bordered)

                Button { removeLastSet() } label: {
                    Label("Undo Last Set", systemImage: "arrow.uturn.backward")
                }
                .font(.footnote).disabled(setsDone == 0)
                } else {
                    Image(systemName: "dumbbell.fill").font(.title).foregroundStyle(Theme.accent)
                    Text("Add exercises on your iPhone").font(.footnote).multilineTextAlignment(.center)
                }
                Button(role: .destructive) { confirmFinish = true } label: {
                    Label("Finish Workout", systemImage: "flag.checkered")
                }
                Button(role: .destructive) { confirmDiscard = true } label: {
                    Label("Discard Workout", systemImage: "trash")
                }
            }
        }
        .overlay { ConfettiLayer(bursts: $bursts).ignoresSafeArea() }
        .navigationBarBackButtonHidden()
        .onAppear(perform: loadDefaults)
        .onChange(of: current?.id) { loadDefaults() }
        .onChange(of: sets.map(\.id)) { loadDefaults() }
        .confirmationDialog("End workout?", isPresented: $confirmFinish) {
            Button("Save & Finish") { store.finishWorkout() }
            Button("Discard", role: .destructive) { store.discardWorkout() }
            Button("Keep Going", role: .cancel) {}
        }
        .confirmationDialog("Discard workout? Logged sets won't be saved.", isPresented: $confirmDiscard) {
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

    private func adjustWeight(by amount: Double) {
        weight = min(1000, max(0, weight + amount))
    }

    private func logSet() {
        guard let current else { return }
        let kind = store.live?.celebration(forLogging: current.name) ?? .set
        store.logSet(exercise: current.name, reps: reps, weightKg: store.unit.toKg(weight))
        bursts.append(ConfettiBurst(kind: kind))
        WKInterfaceDevice.current().play(kind == .set ? .success : .notification)
    }

    private func removeLastSet() {
        if let set = sets.last(where: { $0.exerciseName == current?.name }) { store.removeSet(set.id) }
    }
}
