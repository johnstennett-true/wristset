import SwiftUI

struct ActiveWorkoutView: View {
    @EnvironmentObject var store: WorkoutStore

    @State private var newExercise = ""
    @State private var addingExercise = false
    @State private var confirmDiscard = false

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
            ScrollView {
                VStack(spacing: 12) {
                    summary
                    watchStatus
                    ForEach(exercises) { ex in
                        ExerciseCard(exercise: ex, sets: session.sets.filter { $0.exerciseName == ex.name },
                                     onLog: { w, r in store.logSet(exercise: ex.name, reps: r, weightKg: w) },
                                     onDelete: { id in store.removeSet(id) })
                    }
                    Button { addingExercise = true } label: {
                        HStack(spacing: 8) {
                            IconView(.plus, size: 16)
                            Text("Add Exercise").font(.headline)
                        }
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .card(padding: 10)
                    }
                    .foregroundStyle(Theme.accent)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .screenBackground()
            .animation(.snappy, value: session.sets)
            .sensoryFeedback(.success, trigger: session.sets.count) { old, new in new > old }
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
            .alert("Add Exercise", isPresented: $addingExercise) {
                TextField("Name", text: $newExercise)
                Button("Add") {
                    let n = newExercise.trimmingCharacters(in: .whitespaces)
                    if !n.isEmpty { store.addExercise(named: n) }
                    newExercise = ""
                }
                Button("Cancel", role: .cancel) { newExercise = "" }
            }
            .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard Workout", role: .destructive) { store.discardWorkout() }
            }
        }
        .tint(Theme.accent)
    }

    private var watchStatus: some View {
        let recording = store.live?.watchRecording == true
        return HStack(spacing: 10) {
            IconView(.watch, size: 22)
                .foregroundStyle(recording ? Theme.success : Theme.accent)
            Text(recording ? "Live on Apple Watch" : store.watchProblem ?? "Waiting for Apple Watch…")
                .font(.subheadline.weight(.medium))
            Spacer(minLength: 0)
            if !recording {
                Button("Retry") { store.openOnWatch() }.font(.subheadline.bold())
            }
        }
        .card(padding: 12)
    }

    private var summary: some View {
        HStack(spacing: 18) {
            ZStack {
                Circle().stroke(.white.opacity(0.25), lineWidth: 8)
                Circle().trim(from: 0, to: progress)
                    .stroke(.white, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(progress, format: .percent.precision(.fractionLength(0)))
                    .font(.system(.subheadline, design: .rounded).bold())
            }
            .frame(width: 72, height: 72)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Progress")

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    IconView(.timer, size: 24)
                    Text(session.startDate, style: .timer)
                        .font(.system(.title, design: .rounded).bold()).monospacedDigit()
                }
                Text("\(session.sets.count) sets · \(store.unit.format(kg: session.totalVolumeKg))")
                    .font(.subheadline).opacity(0.9)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(18)
        .background(Theme.cardinal, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private struct ExerciseCard: View {
    @EnvironmentObject var store: WorkoutStore
    let exercise: TemplateExercise
    let sets: [LoggedSet]
    let onLog: (_ weightKg: Double, _ reps: Int) -> Void
    let onDelete: (UUID) -> Void

    @State private var weight: Double?
    @State private var reps: Int?
    @FocusState private var editingWeight: Bool

    private var complete: Bool { sets.count >= exercise.targetSets }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                IconBadge(icon: complete ? .trophy : .barbell, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(exercise.name).font(.headline)
                    Text("\(sets.count) of \(exercise.targetSets) sets · \(exercise.targetReps) reps")
                        .font(.caption).foregroundStyle(complete ? Theme.success : .secondary)
                }
                Spacer(minLength: 0)
            }

            ForEach(Array(sets.enumerated()), id: \.element.id) { i, s in
                HStack {
                    Text("\(i + 1)").font(.caption.bold()).foregroundStyle(.white)
                        .frame(width: 24, height: 24).background(Theme.success, in: Circle())
                    Text("\(store.unit.format(kg: s.weightKg)) × \(s.reps)")
                        .font(.body.weight(.medium)).monospacedDigit()
                    Spacer()
                    Button { onDelete(s.id) } label: {
                        IconView(.trash, size: 18).foregroundStyle(.secondary)
                            .frame(width: 36, height: 28).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Delete set \(i + 1)")
                }
            }

            HStack(spacing: 10) {
                adjuster(title: store.unit.rawValue, name: "weight",
                         minus: { weight = max(0, weightValue - store.unit.step) },
                         plus: { weight = weightValue + store.unit.step }) {
                    TextField("0", value: weightBinding, format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.center)
                        .focused($editingWeight)
                }
                adjuster(title: "reps", name: "reps",
                         minus: { reps = max(1, repsValue - 1) },
                         plus: { reps = min(100, repsValue + 1) }) {
                    Text("\(repsValue)")
                }
            }

            Button {
                // Ending editing first commits a typed weight before it is read.
                editingWeight = false
                DispatchQueue.main.async { onLog(store.unit.toKg(weightValue), repsValue) }
            } label: {
                HStack(spacing: 8) {
                    IconView(.check, size: 16)
                    Text("Log Set")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .card()
        .onChange(of: sets.map(\.id)) {
            weight = nil
            reps = nil
        }
    }

    private func adjuster(title: String, name: String, minus: @escaping () -> Void, plus: @escaping () -> Void,
                          @ViewBuilder value: () -> some View) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                stepButton(.minus, label: "Decrease \(name)", action: minus)
                value().font(.system(.title2, design: .rounded).bold()).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
                stepButton(.plus, label: "Increase \(name)", action: plus)
            }
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func stepButton(_ icon: Icon, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            IconView(icon, size: 14).foregroundStyle(Theme.accent)
                .frame(width: 36, height: 36).background(Theme.card, in: Circle())
        }
        .accessibilityLabel(label)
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
