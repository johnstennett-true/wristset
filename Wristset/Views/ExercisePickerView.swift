import SwiftUI

/// Search the exercise library and pick one or more.
struct ExercisePickerView: View {
    @EnvironmentObject var store: WorkoutStore
    @Environment(\.dismiss) private var dismiss
    /// Shown as already in the workout and can't be picked again.
    let alreadyAdded: Set<String>
    let onAdd: ([String]) -> Void

    @State private var search = ""
    @State private var group: MuscleGroup?
    /// In the order picked, which is the order they are added.
    @State private var selected: [String] = []

    private var query: String { search.trimmingCharacters(in: .whitespaces) }
    /// A search looks through every muscle group, so a filter can't hide what was typed.
    private var results: [Exercise] {
        store.exercises.filter { query.isEmpty ? group == nil || $0.group == group : $0.matches(query) }
    }
    private var canCreate: Bool {
        !query.isEmpty && !store.exercises.contains { $0.name.caseInsensitiveCompare(query) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if query.isEmpty { filters }
                List {
                    ForEach(results) { row($0) }
                        .listRowBackground(Theme.card)
                    if canCreate {
                        createRow.listRowBackground(Theme.card)
                    }
                }
                .screenBackground()
                .contentMargins(.top, 4, for: .scrollContent)
                .scrollDismissesKeyboard(.immediately)
                .overlay {
                    if results.isEmpty && !canCreate {
                        ContentUnavailableView.search
                    }
                }
            }
            .background(Theme.canvas.ignoresSafeArea())
            // At the bottom because searching hides the navigation bar.
            .safeAreaInset(edge: .bottom) {
                if !selected.isEmpty {
                    Button(selected.count == 1 ? "Add 1 Exercise" : "Add \(selected.count) Exercises") {
                        onAdd(selected)
                        dismiss()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search exercises")
            .autocorrectionDisabled()
            .navigationTitle("Exercises")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .tint(Theme.accent)
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All", nil)
                ForEach(MuscleGroup.allCases) { g in
                    // "Other" only holds the user's own exercises.
                    if g != .other || store.exercises.contains(where: { $0.group == .other }) {
                        chip(g.rawValue, g)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private func chip(_ title: String, _ value: MuscleGroup?) -> some View {
        let on = group == value
        return Button { group = value } label: {
            Text(title).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(on ? AnyShapeStyle(Theme.cardinal) : AnyShapeStyle(Theme.card), in: Capsule())
                .foregroundStyle(on ? .white : .primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func row(_ exercise: Exercise) -> some View {
        let added = alreadyAdded.contains(exercise.name)
        let picked = selected.contains(exercise.name)
        return Button { toggle(exercise.name) } label: {
            HStack(spacing: 12) {
                IconBadge(icon: .barbell, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(exercise.name).font(.body.weight(.medium)).foregroundStyle(.primary)
                    Text("\(exercise.group.rawValue) · \(exercise.equipment)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if added {
                    Text("Added").font(.caption).foregroundStyle(.secondary)
                } else {
                    ZStack {
                        Circle().strokeBorder(.tertiary, lineWidth: 1.5).opacity(picked ? 0 : 1)
                        if picked {
                            Circle().fill(Theme.cardinal)
                            IconView(.check, size: 13).foregroundStyle(.white)
                        }
                    }
                    .frame(width: 26, height: 26)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(added)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    /// For anything the library doesn't have. Choosing a muscle group creates and selects it.
    private var createRow: some View {
        Menu {
            ForEach(MuscleGroup.allCases) { g in
                Button(g.rawValue) {
                    let name = store.createExercise(named: query, group: g)
                    if !selected.contains(name) { selected.append(name) }
                    self.group = nil
                }
            }
        } label: {
            HStack(spacing: 12) {
                IconView(.plus, size: 18).frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Create “\(query)”").font(.body.weight(.medium))
                    Text("Choose a muscle group").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func toggle(_ name: String) {
        if let i = selected.firstIndex(of: name) {
            selected.remove(at: i)
        } else {
            selected.append(name)
        }
    }
}
