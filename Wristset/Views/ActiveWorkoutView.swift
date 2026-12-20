import SwiftUI

struct ActiveWorkoutView: View {
    @EnvironmentObject var store: WorkoutStore

    @State private var addingExercise = false
    @State private var confirmDiscard = false
    @State private var bursts: [ConfettiBurst] = []

    private var exercises: [TemplateExercise] { store.live?.exercises ?? [] }
    private var session: WorkoutSession { store.live?.session ?? WorkoutSession(name: "") }

    private var targetSets: Int { exercises.reduce(0) { $0 + $1.targetSets } }
    private var progress: Double {
        guard targetSets > 0 else { return 0 }
        let done = exercises.reduce(0) { total, ex in
            total + min(ex.targetSets, session.sets.filter { $0.exerciseName == ex.name }.count)
        }
        return Double(done) / Double(targetSets)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    summary
                    watchStatus
                }
                ForEach(exercises) { ex in
                    ExerciseSection(exercise: ex, sets: session.sets.filter { $0.exerciseName == ex.name },
                                    onLog: { w, r, from, goal in log(ex, weightKg: w, reps: r, from: from, reachesGoal: goal) },
                                    onDelete: { id in store.removeSet(id) })
                }
                Section {
                    Button("Add Exercise", systemImage: "plus") { addingExercise = true }
                }
            }
            .headerProminence(.increased)
            .scrollDismissesKeyboard(.interactively)
            .animation(.snappy, value: session.sets)
            .sensoryFeedback(.success, trigger: session.sets.count) { old, new in new > old }
            // The bigger moments get a heavier thud on top.
            .sensoryFeedback(trigger: bursts.last?.id) { _, _ in
                (bursts.last?.kind ?? .set) > .set ? .impact(weight: .heavy, intensity: 1) : nil
            }
            .navigationTitle(session.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Discard", role: .destructive) {
                        session.sets.isEmpty ? store.discardWorkout() : (confirmDiscard = true)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Finish") { store.finishWorkout() }.bold()
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                        to: nil, from: nil, for: nil)
                    }
                }
            }
            .sheet(isPresented: $addingExercise) {
                ExercisePickerView(alreadyAdded: Set(exercises.map(\.name))) { store.addExercises(named: $0) }
            }
            .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard Workout", role: .destructive) { store.discardWorkout() }
            }
        }
        .tint(Theme.accent)
        // Over the navigation bar too, so the rain starts at the top of the screen.
        .overlay { ConfettiLayer(bursts: $bursts).ignoresSafeArea() }
    }

    private func log(_ exercise: TemplateExercise, weightKg: Double, reps: Int, from origin: CGPoint?,
                     reachesGoal: Bool) {
        let kind = store.live?.celebration(forLogging: exercise.name, reachesGoal: reachesGoal) ?? .set
        store.logSet(exercise: exercise.name, reps: reps, weightKg: weightKg)
        bursts.append(ConfettiBurst(kind: kind, origin: origin))
    }

    private var watchStatus: some View {
        let recording = store.live?.watchRecording == true
        return HStack {
            Label {
                Text(recording ? "Live on Apple Watch" : store.watchProblem ?? "Waiting for Apple Watch…")
                    .font(.subheadline)
            } icon: {
                Image(systemName: "applewatch").foregroundStyle(recording ? .green : .secondary)
            }
            Spacer(minLength: 0)
            if !recording {
                Button("Retry") { store.openOnWatch() }.font(.subheadline).buttonStyle(.borderless)
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(session.startDate, style: .timer)
                .font(.system(size: 52, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(Theme.accent)
            HStack {
                StatView(value: "\(session.sets.count)", label: "Sets")
                StatView(value: store.unit.format(kg: session.totalVolumeKg), label: "Volume")
                StatView(value: progress.formatted(.percent.precision(.fractionLength(0))), label: "Complete")
            }
            if targetSets > 0 {
                ProgressView(value: progress).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 6)
    }
}

private struct ExerciseSection: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var goals: GoalStore
    let exercise: TemplateExercise
    let sets: [LoggedSet]
    let onLog: (_ weightKg: Double, _ reps: Int, _ from: CGPoint?, _ reachesGoal: Bool) -> Void
    let onDelete: (UUID) -> Void

    @State private var weight: Double?
    @State private var reps: Int?
    @FocusState private var editingWeight: Bool
    @State private var logButton = FrameBox()

    private var complete: Bool { sets.count >= exercise.targetSets }

    var body: some View {
        Section {
            ForEach(Array(sets.enumerated()), id: \.element.id) { i, s in
                HStack {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text("Set \(i + 1)")
                    Spacer()
                    Text("\(store.unit.format(kg: s.weightKg)) × \(s.reps)")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .onDelete { offsets in offsets.map { sets[$0].id }.forEach(onDelete) }

            HStack {
                Text("Weight")
                Spacer()
                TextField("0", value: weightBinding, format: .number)
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    .focused($editingWeight)
                    .font(.body.weight(.semibold)).monospacedDigit()
                    .frame(width: 70)
                Text(store.unit.rawValue).foregroundStyle(.secondary)
                Stepper("Weight") { weight = weightValue + store.unit.step }
                    onDecrement: { weight = max(0, weightValue - store.unit.step) }
                    .labelsHidden()
            }
            HStack {
                Text("Reps")
                Spacer()
                Text("\(repsValue)").font(.body.weight(.semibold)).monospacedDigit()
                Stepper("Reps") { reps = min(100, repsValue + 1) }
                    onDecrement: { reps = max(1, repsValue - 1) }
                    .labelsHidden()
            }

            Button {
                // Ending editing first commits a typed weight before it is read.
                editingWeight = false
                let origin = logButton.centre
                DispatchQueue.main.async {
                    let kg = store.unit.toKg(weightValue)
                    onLog(kg, repsValue, origin, reachesGoal(kg))
                }
            } label: {
                Text("Log Set").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .buttonBorderShape(.roundedRectangle(radius: 14))
            .trackFrame(in: logButton)
        } header: {
            Text(exercise.name)
        } footer: {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(sets.count) of \(exercise.targetSets) sets · target \(exercise.targetReps) reps")
                    .foregroundStyle(complete ? .green : .secondary)
                ForEach(goals.liftGoals(for: exercise.name)) { g in
                    let best = best(for: g)
                    Label(best >= g.target ? "Goal reached: \(store.unit.format(kg: g.target))"
                                           : "Goal \(store.unit.format(kg: g.target)) · best \(store.unit.format(kg: best))",
                          systemImage: "target")
                        .foregroundStyle(best >= g.target ? .green : Theme.accent)
                }
            }
        }
        .onChange(of: sets.map(\.id)) {
            weight = nil
            reps = nil
        }
    }

    /// Includes sets from this workout, which aren't in history yet.
    private func best(for goal: Goal) -> Double {
        max(goals.progress(goal, history: store.history).current, sets.map(\.weightKg).max() ?? 0)
    }

    /// True if this weight is the first to reach one of the exercise's goals.
    private func reachesGoal(_ weightKg: Double) -> Bool {
        goals.liftGoals(for: exercise.name).contains { best(for: $0) < $0.target && weightKg >= $0.target }
    }

    // Defaults follow the last logged set, falling back to the template.
    private var weightValue: Double {
        weight ?? store.unit.display(fromKg: sets.last?.weightKg ?? exercise.startingWeightKg)
    }
    private var repsValue: Int { reps ?? sets.last?.reps ?? exercise.targetReps }
    private var weightBinding: Binding<Double> {
        Binding(get: { (weightValue * 10).rounded() / 10 }, set: { weight = $0 })
    }
}
