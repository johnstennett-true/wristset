import SwiftUI

/// Formats a goal's numbers, converting kg to the user's unit where the goal is a weight.
struct GoalFormat {
    let unit: WeightUnit

    func value(_ v: Double, for g: Goal) -> String {
        switch g.kind {
        case .lift, .bodyWeight: unit.format(kg: v)
        case .calories: "\(Int(v.rounded()).formatted()) kcal"
        case .protein: "\(Int(v.rounded())) g"
        case .weeklyWorkouts: "\(Int(v.rounded()))"
        case .custom: [number(v), g.unitLabel].filter { !$0.isEmpty }.joined(separator: " ")
        }
    }

    func number(_ v: Double) -> String { String(format: "%g", (v * 10).rounded() / 10) }

    /// One line on how far along the goal is.
    func status(_ g: Goal, _ p: GoalProgress) -> String {
        switch g.kind {
        case .calories:
            let left = p.target - p.current
            return left >= 0 ? "\(value(left, for: g)) left today" : "\(value(-left, for: g)) over today"
        case .protein: return "\(value(p.current, for: g)) of \(value(p.target, for: g)) today"
        case .weeklyWorkouts: return "\(value(p.current, for: g)) of \(value(p.target, for: g)) this week"
        default:
            if p.isMet { return "Reached \(value(p.target, for: g))" }
            return "\(value(p.current, for: g)) now · goal \(value(p.target, for: g))"
        }
    }
}

/// A goal with its progress bar. Used in the Goals tab and wherever else a goal is referenced.
struct GoalRow: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var goals: GoalStore
    let goal: Goal

    var body: some View {
        let p = goals.progress(goal, history: store.history)
        let f = GoalFormat(unit: store.unit)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(goal.title, systemImage: p.isMet ? "checkmark.seal.fill" : goal.kind.symbol)
                    .font(.headline)
                    .foregroundStyle(p.isMet ? .green : .primary)
                Spacer()
                Text(p.fraction.formatted(.percent.precision(.fractionLength(0))))
                    .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            }
            ProgressView(value: p.fraction)
                .tint(p.isMet ? .green : (p.isBudget && p.current > p.target ? .orange : Theme.accent))
            Text(f.status(goal, p)).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

struct GoalsView: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var goals: GoalStore
    @State private var editing: Goal?
    @State private var creating = false
    @State private var weighing = false

    var body: some View {
        NavigationStack {
            List {
                if goals.goals.isEmpty {
                    ContentUnavailableView {
                        Label("No Goals Yet", systemImage: "target")
                    } description: {
                        Text("Set a goal for a lift, your weight, calories, protein or anything else. Progress shows up next to it in the app.")
                    } actions: {
                        Button("Add a Goal") { creating = true }.buttonStyle(.borderedProminent)
                    }
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(goals.goals) { g in
                            Button { editing = g } label: { GoalRow(goal: g) }
                                .tint(.primary)
                                .swipeActions {
                                    Button("Delete", role: .destructive) { goals.delete(g.id) }
                                }
                        }
                    }
                    Section {
                        Button("Add Goal", systemImage: "plus") { creating = true }
                    }
                }

                Section {
                    if let latest = goals.weighIns.first {
                        LabeledContent("Latest", value: "\(store.unit.format(kg: latest.kg)) · \(latest.date.formatted(.dateTime.month(.abbreviated).day()))")
                    }
                    Button("Log Weigh-In", systemImage: "scalemass") { weighing = true }
                    ForEach(goals.weighIns.prefix(10)) { w in
                        HStack {
                            Text(w.date, format: .dateTime.month(.abbreviated).day().year())
                            Spacer()
                            Text(store.unit.format(kg: w.kg)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .swipeActions { Button("Delete", role: .destructive) { goals.deleteWeighIn(w.id) } }
                    }
                } header: {
                    Text("Body Weight")
                }
            }
            .headerProminence(.increased)
            .navigationTitle("Goals")
            .sheet(isPresented: $creating) { GoalEditorView(goal: nil) }
            .sheet(item: $editing) { GoalEditorView(goal: $0) }
            .sheet(isPresented: $weighing) { WeighInView() }
            .alert("Goals problem", isPresented: Binding(get: { goals.lastError != nil },
                                                         set: { if !$0 { goals.lastError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(goals.lastError ?? "") }
        }
    }
}

struct WeighInView: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var goals: GoalStore
    @Environment(\.dismiss) private var dismiss
    @State private var value: Double?
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    Text("Weight")
                    Spacer()
                    TextField("0", value: $value, format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
                    Text(store.unit.rawValue).foregroundStyle(.secondary)
                }
                DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
            }
            .navigationTitle("Weigh-In")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let value, value > 0 { goals.logWeight(kg: store.unit.toKg(value), on: date) }
                        dismiss()
                    }
                    .disabled((value ?? 0) <= 0)
                }
            }
            .onAppear {
                if value == nil, let kg = goals.latestWeight { value = (store.unit.display(fromKg: kg) * 10).rounded() / 10 }
            }
        }
        .presentationDetents([.medium])
    }
}

struct GoalEditorView: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var goals: GoalStore
    @Environment(\.dismiss) private var dismiss

    private let existing: Goal?
    @State private var kind: GoalKind
    @State private var exercise: String
    @State private var name: String
    @State private var unitLabel: String
    @State private var target: Double?
    /// Body weight and custom goals: where the user is starting from.
    @State private var startValue: Double?
    @State private var currentValue: Double?

    init(goal: Goal?) {
        existing = goal
        _kind = State(initialValue: goal?.kind ?? .lift)
        _exercise = State(initialValue: goal?.kind == .lift ? goal?.name ?? "" : "")
        _name = State(initialValue: goal?.kind == .custom ? goal?.name ?? "" : "")
        _unitLabel = State(initialValue: goal?.unitLabel ?? "")
        _target = State(initialValue: nil)
        _startValue = State(initialValue: nil)
    }

    private var availableKinds: [GoalKind] {
        GoalKind.allCases.filter { k in
            existing?.kind == k || !k.isSingleton || goals.goal(k) == nil
        }
    }

    private var isWeight: Bool { kind == .lift || kind == .bodyWeight }
    private var suffix: String {
        switch kind {
        case .lift, .bodyWeight: store.unit.rawValue
        case .calories: "kcal"
        case .protein: "g"
        case .weeklyWorkouts: "per week"
        case .custom: unitLabel
        }
    }

    private var valid: Bool {
        guard let t = target, t > 0 else { return false }
        switch kind {
        case .lift: return !exercise.isEmpty
        case .bodyWeight: return (startValue ?? goals.latestWeight.map { store.unit.display(fromKg: $0) } ?? 0) > 0
        case .custom: return !name.trimmingCharacters(in: .whitespaces).isEmpty && startValue != nil
        default: return true
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if existing == nil {
                    Picker("Type", selection: $kind) {
                        ForEach(availableKinds) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                }
                switch kind {
                case .lift:
                    Picker("Exercise", selection: $exercise) {
                        Text("Choose…").tag("")
                        ForEach(store.exercises) { Text($0.name).tag($0.name) }
                    }
                    if !exercise.isEmpty, let best = GoalMath.bestLift(named: exercise, in: store.history) {
                        LabeledContent("Current best", value: store.unit.format(kg: best))
                    }
                case .custom:
                    TextField("Goal name", text: $name)
                    TextField("Unit (optional)", text: $unitLabel)
                case .bodyWeight where goals.latestWeight == nil:
                    numberRow("Current weight", $startValue)
                case .bodyWeight:
                    LabeledContent("Current", value: store.unit.format(kg: goals.latestWeight ?? 0))
                default: EmptyView()
                }
                if kind == .custom {
                    numberRow("Starting value", $startValue)
                    if existing != nil { numberRow("Current value", $currentValue) }
                }
                numberRow(kind == .calories || kind == .protein ? "Daily target" : "Target", $target)
            }
            .navigationTitle(existing == nil ? "New Goal" : "Edit Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(!valid) }
            }
            .onAppear(perform: load)
        }
    }

    private func numberRow(_ title: String, _ value: Binding<Double?>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", value: value, format: .number)
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
            Text(suffix).foregroundStyle(.secondary)
        }
    }

    /// Fills the fields from the goal being edited, converting kg to the display unit.
    private func load() {
        guard let g = existing, target == nil else { return }
        target = isWeight ? store.unit.display(fromKg: g.target) : g.target
        target = target.map { ($0 * 10).rounded() / 10 }
        if g.kind == .custom { startValue = g.start; currentValue = g.manualCurrent ?? g.start }
    }

    private func save() {
        guard let t = target else { return }
        var g = existing ?? Goal(kind: kind, target: t)
        g.target = isWeight ? store.unit.toKg(t) : t
        switch kind {
        case .lift:
            g.name = exercise
            if existing == nil { g.start = GoalMath.bestLift(named: exercise, in: store.history) ?? 0 }
        case .bodyWeight:
            if existing == nil {
                if goals.latestWeight == nil, let s = startValue { goals.logWeight(kg: store.unit.toKg(s)) }
                g.start = goals.latestWeight ?? 0
            }
        case .custom:
            g.name = name.trimmingCharacters(in: .whitespaces)
            g.unitLabel = unitLabel.trimmingCharacters(in: .whitespaces)
            g.start = startValue ?? 0
            if existing != nil { g.manualCurrent = currentValue }
        default: break
        }
        goals.save(g)
        dismiss()
    }
}
