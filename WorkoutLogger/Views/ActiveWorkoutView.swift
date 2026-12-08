import SwiftUI

struct ActiveWorkoutView: View {
    @EnvironmentObject var store: WorkoutStore
    @AppStorage("writeToHealth") private var writeToHealth = true
    @Environment(\.dismiss) private var dismiss

    @State private var session: WorkoutSession
    @State private var exercises: [TemplateExercise]
    @State private var newExercise = ""
    @State private var addingExercise = false
    @State private var confirmDiscard = false
    @State private var finishing = false

    init(template: WorkoutTemplate) {
        _session = State(initialValue: WorkoutSession(name: template.name))
        _exercises = State(initialValue: template.exercises)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Label { Text(session.startDate, style: .timer) } icon: { Image(systemName: "timer") }
                        Spacer()
                        Text("\(session.sets.count) sets · \(store.unit.format(kg: session.totalVolumeKg))")
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline.monospacedDigit())
                }
                ForEach(exercises) { ex in
                    ExerciseSection(exercise: ex, sets: session.sets.filter { $0.exerciseName == ex.name },
                                    onLog: { w, r in
                                        session.sets.append(LoggedSet(exerciseName: ex.name, reps: r, weightKg: w))
                                    },
                                    onDelete: { id in session.sets.removeAll { $0.id == id } })
                }
                Section {
                    Button { addingExercise = true } label: { Label("Add Exercise", systemImage: "plus") }
                }
            }
            .navigationTitle(session.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Discard", role: .destructive) {
                        session.sets.isEmpty ? dismiss() : (confirmDiscard = true)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Finish") { finish() }.bold().disabled(finishing)
                }
            }
            .alert("Add Exercise", isPresented: $addingExercise) {
                TextField("Name", text: $newExercise)
                Button("Add") {
                    let n = newExercise.trimmingCharacters(in: .whitespaces)
                    if !n.isEmpty { exercises.append(TemplateExercise(name: n)) }
                    newExercise = ""
                }
                Button("Cancel", role: .cancel) { newExercise = "" }
            }
            .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard Workout", role: .destructive) { dismiss() }
            }
        }
    }

    private func finish() {
        guard !session.sets.isEmpty else { dismiss(); return }
        finishing = true
        Task {
            await store.finish(session, writeToHealth: writeToHealth)
            dismiss()
        }
    }
}

private struct ExerciseSection: View {
    @EnvironmentObject var store: WorkoutStore
    let exercise: TemplateExercise
    let sets: [LoggedSet]
    let onLog: (_ weightKg: Double, _ reps: Int) -> Void
    let onDelete: (UUID) -> Void

    @State private var weight: Double?
    @State private var reps: Int?

    var body: some View {
        Section {
            ForEach(Array(sets.enumerated()), id: \.element.id) { i, s in
                HStack {
                    Text("Set \(i + 1)").foregroundStyle(.secondary)
                    Spacer()
                    Text("\(store.unit.format(kg: s.weightKg)) × \(s.reps)").monospacedDigit()
                }
                .swipeActions { Button("Delete", role: .destructive) { onDelete(s.id) } }
            }
            HStack(spacing: 12) {
                TextField("Weight", value: weightBinding, format: .number)
                    .keyboardType(.decimalPad).textFieldStyle(.roundedBorder).frame(width: 90)
                Text(store.unit.rawValue).foregroundStyle(.secondary)
                Stepper("\(repsValue) reps", value: repsBinding, in: 1...100)
                Button {
                    onLog(store.unit.toKg(weightValue), repsValue)
                } label: { Image(systemName: "checkmark.circle.fill").font(.title2) }
                .buttonStyle(.borderless).tint(.green)
            }
        } header: {
            HStack {
                Text(exercise.name)
                Spacer()
                Text("\(sets.count)/\(exercise.targetSets) × \(exercise.targetReps)")
            }
        }
    }

    // Defaults follow the last logged set, falling back to the template.
    private var weightValue: Double {
        weight ?? store.unit.display(fromKg: sets.last?.weightKg ?? exercise.startingWeightKg)
    }
    private var repsValue: Int { reps ?? sets.last?.reps ?? exercise.targetReps }
    private var weightBinding: Binding<Double> {
        Binding(get: { (weightValue * 10).rounded() / 10 }, set: { weight = $0 })
    }
    private var repsBinding: Binding<Int> { Binding(get: { repsValue }, set: { reps = $0 }) }
}
