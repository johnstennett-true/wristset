import SwiftUI
import WatchKit

/// The workout in progress, as pages that never scroll: the set or the rest timer, then heart rate and
/// duration, then the controls. Pages turn sideways because the Digital Crown sets the weight.
struct WatchWorkoutView: View {
    private enum Page { case set, metrics, controls }

    @EnvironmentObject var store: WorkoutStore
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    @State private var page = Page.set
    @State private var index = 0
    @State private var weight: Double = 0      // in the user's display unit
    @State private var reps = 8
    @State private var now = Date()            // updated when a rest starts or ends
    @State private var skippedRest: UUID?      // the set whose rest was skipped
    @State private var confirmFinish = false
    @State private var confirmDiscard = false
    @State private var bursts: [ConfettiBurst] = []

    private var sets: [LoggedSet] { store.live?.sets ?? [] }
    private var exercises: [TemplateExercise] { store.live?.exercises ?? [] }
    private var current: TemplateExercise? {
        exercises.indices.contains(index) ? exercises[index] : exercises.last
    }
    private var setsDone: Int { sets.filter { $0.exerciseName == current?.name }.count }
    private var restEnd: Date? { store.live?.restEnd(skipping: skippedRest) }

    var body: some View {
        TabView(selection: $page) {
            setOrRest.tag(Page.set)
            MetricsPage(startDate: store.live?.startDate ?? now, heartRate: store.heartRate).tag(Page.metrics)
            controls.tag(Page.controls)
        }
        .tabViewStyle(.page(indexDisplayMode: isLuminanceReduced ? .never : .automatic))
        .overlay { ConfettiLayer(bursts: $bursts).ignoresSafeArea() }
        .navigationBarBackButtonHidden()
        .onAppear(perform: loadDefaults)
        .onChange(of: current?.id) { loadDefaults() }
        .onChange(of: sets.map(\.id)) { loadDefaults() }
        .task(id: restEnd) { await waitForRest() }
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

    // MARK: Pages

    @ViewBuilder private var setOrRest: some View {
        if let restEnd, restEnd > now {
            RestPage(end: restEnd) { skippedRest = sets.last?.id }
        } else if let current {
            SetPage(exercise: current, setsDone: setsDone, unit: store.unit, weight: $weight, reps: $reps,
                    isShowing: page == .set,
                    onPrevious: index > 0 ? { move(-1) } : nil,
                    onNext: index < exercises.count - 1 ? { move(1) } : nil,
                    onLog: logSet)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "dumbbell.fill").font(.title).foregroundStyle(Theme.accent)
                Text("Add exercises on your iPhone").font(.footnote).multilineTextAlignment(.center)
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 6) {
            Button(action: removeLastSet) {
                VStack(spacing: 0) {
                    Label("Undo Last Set", systemImage: "arrow.uturn.backward")
                    // This page doesn't show the exercise, so say which one loses a set.
                    if let current { Text(current.name).font(.caption2).foregroundStyle(.secondary) }
                }
            }
            .disabled(setsDone == 0)
            Button { confirmFinish = true } label: {
                Label("Finish Workout", systemImage: "flag.checkered")
            }
            .buttonStyle(WorkoutButtonStyle(prominent: true))
            Button { confirmDiscard = true } label: {
                Label("Discard Workout", systemImage: "trash").foregroundStyle(.red)
            }
        }
        .buttonStyle(WorkoutButtonStyle())
        .fittedPage()
    }

    // MARK: Actions

    /// Brings the set back when the rest is over.
    private func waitForRest() async {
        let start = Date()
        now = start
        guard let restEnd, restEnd > start else { return }
        try? await Task.sleep(for: .seconds(restEnd.timeIntervalSince(start)))
        guard !Task.isCancelled else { return }
        let end = max(Date(), restEnd)
        now = end
        // Without a Health recording the app is suspended when the wrist drops; a late buzz would only confuse.
        if end.timeIntervalSince(restEnd) < 5 { WKInterfaceDevice.current().play(.notification) }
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
        let kind = store.live?.celebration(forLogging: current.name) ?? .set
        store.logSet(exercise: current.name, reps: reps, weightKg: store.unit.toKg(weight))
        bursts.append(ConfettiBurst(kind: kind))
        WKInterfaceDevice.current().play(kind == .set ? .success : .notification)
    }

    private func removeLastSet() {
        guard let set = sets.last(where: { $0.exerciseName == current?.name }) else { return }
        store.removeSet(set.id)
        page = .set
    }
}

// MARK: - Set

private struct SetPage: View {
    let exercise: TemplateExercise
    let setsDone: Int
    let unit: WeightUnit
    @Binding var weight: Double
    @Binding var reps: Int
    let isShowing: Bool
    /// Nil at the first or last exercise.
    let onPrevious: (() -> Void)?
    let onNext: (() -> Void)?
    let onLog: () -> Void

    @FocusState private var crownSetsWeight: Bool

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Button { onPrevious?() } label: { Image(systemName: "chevron.left") }
                    .frame(width: 32).disabled(onPrevious == nil).accessibilityLabel("Previous exercise")
                VStack(spacing: 0) {
                    Text(exercise.name).font(.headline).lineLimit(1).minimumScaleFactor(0.6)
                    Text("Set \(setsDone + 1)/\(exercise.targetSets)")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                Button { onNext?() } label: { Image(systemName: "chevron.right") }
                    .frame(width: 32).disabled(onNext == nil).accessibilityLabel("Next exercise")
            }

            HStack(spacing: 4) {
                Button { weight = max(0, weight - unit.step) } label: { Image(systemName: "minus") }
                    .frame(width: 38).accessibilityLabel("Decrease weight")
                value(weightText, unit.rawValue)
                    .foregroundStyle(Theme.accent)
                    .focusable()
                    .focused($crownSetsWeight)
                    .digitalCrownRotation($weight, from: 0, through: 1000, by: unit.step,
                                          sensitivity: .medium, isContinuous: false,
                                          isHapticFeedbackEnabled: true)
                Button { weight = min(1000, weight + unit.step) } label: { Image(systemName: "plus") }
                    .frame(width: 38).accessibilityLabel("Increase weight")
            }

            HStack(spacing: 4) {
                Button { reps = max(1, reps - 1) } label: { Image(systemName: "minus") }
                    .frame(width: 38).accessibilityLabel("Fewer reps")
                value("\(reps)", "reps")
                Button { reps = min(100, reps + 1) } label: { Image(systemName: "plus") }
                    .frame(width: 38).accessibilityLabel("More reps")
            }

            Button("Log Set", action: onLog).buttonStyle(WorkoutButtonStyle(prominent: true))
        }
        .buttonStyle(WorkoutButtonStyle())
        .fittedPage()
        // The Crown has to be handed back after a rest or another page.
        .onAppear { crownSetsWeight = true }
        .onChange(of: isShowing) { if isShowing { crownSetsWeight = true } }
    }

    private var weightText: String { String(format: "%g", (weight * 10).rounded() / 10) }

    private func value(_ number: String, _ label: String) -> some View {
        (Text(number).font(.system(.title2, design: .rounded).bold().monospacedDigit())
            + Text(" \(label)").font(.caption))
            .lineLimit(1).minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Rest

private struct RestPage: View {
    let end: Date
    let onSkip: () -> Void

    var body: some View {
        let range = end.addingTimeInterval(-LiveWorkout.restDuration)...end
        VStack(spacing: 6) {
            Text("Rest").font(.headline).foregroundStyle(.secondary)
            Text(timerInterval: range, countsDown: true)
                .font(.system(size: 56, weight: .bold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.accent)
            ProgressView(timerInterval: range, countsDown: true, label: { EmptyView() },
                         currentValueLabel: { EmptyView() })
                .tint(Theme.accent)
                .accessibilityHidden(true)
            Button("Skip Rest", action: onSkip)
                .buttonStyle(WorkoutButtonStyle())
                .frame(maxHeight: 44)
        }
        .fittedPage()
    }
}

// MARK: - Heart rate and duration

private struct MetricsPage: View {
    let startDate: Date
    let heartRate: HeartRate?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            let bpm = heartRate?.display(at: context.date)
            VStack(spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: "heart.fill").foregroundStyle(Theme.accent)
                    Text(bpm.map { "\($0)" } ?? "--")
                        .font(.system(size: 42, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("BPM").font(.caption).foregroundStyle(.secondary)
                }
                .lineLimit(1).minimumScaleFactor(0.5)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Heart rate")
                .accessibilityValue(bpm.map { "\($0) beats per minute" } ?? "No reading")

                // Health doesn't say whether reading was declined, so only point there once a reading is overdue.
                if bpm == nil, context.date.timeIntervalSince(startDate) > 30 {
                    Text("No reading. Check Health access in Settings.")
                        .font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center)
                }

                VStack(spacing: 0) {
                    Text(startDate, style: .timer)
                        .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .multilineTextAlignment(.center)
                    Text("Duration").font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            .fittedPage()
        }
    }
}

// MARK: - Layout

/// Fills the height it's given. The system styles have a fixed height, and four rows of them don't fit the
/// smallest Watch without scrolling.
private struct WorkoutButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .lineLimit(1).minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(prominent ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.quaternary),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
    }
}

private extension View {
    /// One screen of a page. Text grows with the user's setting up to the largest size that still fits.
    func fittedPage() -> some View {
        padding(.horizontal, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}
