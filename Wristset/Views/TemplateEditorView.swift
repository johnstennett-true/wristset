import SwiftUI

struct TemplateEditorView: View {
    @EnvironmentObject var store: WorkoutStore
    @Environment(\.dismiss) private var dismiss
    @State var template: WorkoutTemplate
    let onSave: (WorkoutTemplate) -> Void
    @State private var addingExercise = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("e.g. Push Day", text: $template.name)
                }
                Section("Exercises") {
                    ForEach($template.exercises) { $ex in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(ex.name).font(.headline)
                            Stepper("Sets: \(ex.targetSets)", value: $ex.targetSets, in: 1...20)
                            Stepper("Reps: \(ex.targetReps)", value: $ex.targetReps, in: 1...100)
                            HStack {
                                Text("Start weight (\(store.unit.rawValue))")
                                Spacer()
                                TextField("0", value: weightBinding($ex), format: .number)
                                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                    .frame(width: 80)
                            }
                        }
                    }
                    .onDelete { template.exercises.remove(atOffsets: $0) }
                    .onMove { template.exercises.move(fromOffsets: $0, toOffset: $1) }
                    Button("Add Exercise", systemImage: "plus") { addingExercise = true }
                }
            }
            .navigationTitle(template.name.isEmpty ? "New Template" : template.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var t = template
                        if t.name.isEmpty { t.name = "Workout" }
                        onSave(t); dismiss()
                    }
                }
            }
            .sheet(isPresented: $addingExercise) {
                ExercisePickerView(alreadyAdded: Set(template.exercises.map(\.name))) { names in
                    template.exercises += names.map { TemplateExercise(name: $0) }
                }
            }
        }
        .tint(Theme.accent)
    }

    private func weightBinding(_ ex: Binding<TemplateExercise>) -> Binding<Double> {
        Binding(
            get: { (store.unit.display(fromKg: ex.wrappedValue.startingWeightKg) * 10).rounded() / 10 },
            set: { ex.wrappedValue.startingWeightKg = store.unit.toKg($0) }
        )
    }
}
