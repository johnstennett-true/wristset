import SwiftUI

/// Shows what an import will add, and only saves once the user agrees.
struct ImportPreviewView: View {
    @EnvironmentObject var store: WorkoutStore
    let preview: WorkoutImport.Preview

    var body: some View {
        NavigationStack {
            List {
                ForEach(preview.templates) { template in
                    Section(template.name) {
                        ForEach(template.exercises) { e in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.name)
                                Text(detail(e)).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if !preview.newExercises.isEmpty {
                    Section("New exercises") {
                        ForEach(preview.newExercises, id: \.name) { Text("\($0.name) · \($0.group.rawValue)") }
                    }
                }
                if !preview.warnings.isEmpty {
                    Section("Adjusted") {
                        ForEach(preview.warnings, id: \.self) { Text($0).font(.subheadline) }
                    }
                }
            }
            .navigationTitle(preview.templates.count == 1 ? "Add Workout" : "Add \(preview.templates.count) Workouts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { store.pendingImport = nil } }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { store.confirmImport() }.bold() }
            }
        }
    }

    private func detail(_ e: TemplateExercise) -> String {
        let load = e.startingWeightKg > 0 ? " @ \(store.unit.format(kg: e.startingWeightKg))" : ""
        return "\(e.targetSets) × \(e.targetReps)\(load)"
    }
}
