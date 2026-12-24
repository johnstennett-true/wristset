import Foundation
import SwiftUI
#if os(watchOS)
import WatchKit

struct WatchCelebration: Equatable {
    /// Nil when the Watch doesn't know the count.
    var count: Int?
    /// False if the day was already counted.
    var isNewDay: Bool
}
#endif

/// Single source of truth on both iPhone and Watch. Persists to SQLite and syncs via WatchConnectivity.
@MainActor
final class WorkoutStore: ObservableObject {
    @Published var templates: [WorkoutTemplate] = [] {
        didSet {
            save { try $0.saveTemplates(templates) }
            pruneSchedule()
            pushToWatch()
        }
    }
    @Published var schedule: WeeklySchedule = [:] {
        didSet {
            guard schedule != oldValue else { return }
            save { try $0.saveSchedule(schedule) }
            pushToWatch()
        }
    }
    @Published var history: [WorkoutSession] = [] {
        didSet { save { try $0.saveHistory(history, replacing: oldValue) } }
    }
    @Published var unit: WeightUnit = .kg {
        didSet {
            save { try $0.saveUnit(unit) }
            pushToWatch()
        }
    }
    @Published var lastError: String?
    /// Workouts waiting for the user to confirm an import.
    @Published var pendingImport: WorkoutImport.Preview?
    @Published var importError: String?
    /// The exercise library, alphabetical.
    @Published private(set) var exercises: [Exercise] = []
    /// The workout in progress, shared with the other device.
    @Published private(set) var liveState = LiveState() {
        didSet {
            guard liveState != oldValue else { return }
            save { try $0.saveLive(liveState) }
            #if os(iOS)
            let workout = liveState.current
            Task { await WorkoutLiveActivityManager.shared.sync(with: workout) }
            #endif
        }
    }
    var live: LiveWorkout? { liveState.current }

    #if os(iOS)
    /// Why the Watch didn't open for the current workout.
    @Published private(set) var watchProblem: String?
    private let health = PhoneHealth()
    private var reopenedWatch = false
    #else
    private let health = WatchHealth()
    /// Which workout the Health recording belongs to.
    private var recordingID: UUID?
    /// Picking up a session from a previous run. Must finish before a new one starts,
    /// or the new one could be mistaken for a leftover and ended.
    private var recovery: Task<Void, Never>?
    /// The streak as the iPhone last reported it, plus workouts finished here since.
    @Published private(set) var streakSummary: StreakSummary?
    /// A finished workout waiting to be celebrated.
    @Published var celebration: WatchCelebration?
    /// The latest reading in this workout. Nil until there is one, and always nil without permission to read it.
    @Published private(set) var heartRate: HeartRate?
    #endif

    private var database: Database?

    static var databaseURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("wristset.sqlite")
    }

    init() {
        // Property observers don't run during init, so loading doesn't write everything back.
        do {
            let db = try Database(url: Self.databaseURL)
            #if os(iOS)
            if db.isNew { try db.saveTemplates([Self.sampleTemplate]) }
            #endif
            templates = try db.loadTemplates()
            history = try db.loadHistory()
            unit = try db.loadUnit()
            exercises = try db.loadExercises()
            schedule = try db.loadSchedule()
            liveState = try db.loadLive()
            #if os(watchOS)
            streakSummary = try db.loadStreakSummary()
            #endif
            database = db
        } catch {
            lastError = "Couldn't open saved workouts: \(error.localizedDescription)"
        }

        health.onData = { [weak self] data in self?.receive(data) }
        let c = ConnectivityManager.shared
        c.onContext = { [weak self] ctx in Task { @MainActor in self?.apply(context: ctx) } }
        c.onWorkout = { [weak self] data in Task { @MainActor in self?.receive(data) } }
        c.onAvailable = { [weak self] in
            Task { @MainActor in
                self?.pushToWatch()
                self?.publish()
                #if os(iOS)
                self?.reopenWatch()
                #endif
            }
        }
        c.activate()
        #if os(watchOS)
        health.onHeartRate = { [weak self] in self?.heartRate = $0 }
        recovery = Task {
            if await health.recover(), liveState.current == nil { await health.end(nil) }
        }
        Task { await record() }
        #else
        let workout = liveState.current
        Task { await WorkoutLiveActivityManager.shared.sync(with: workout) }
        #endif
    }

    static let sampleTemplate = WorkoutTemplate(name: "Full Body A", exercises: [
        TemplateExercise(name: "Back Squat", targetSets: 3, targetReps: 5, startingWeightKg: 60),
        TemplateExercise(name: "Bench Press", targetSets: 3, targetReps: 5, startingWeightKg: 40),
        TemplateExercise(name: "Barbell Row", targetSets: 3, targetReps: 8, startingWeightKg: 40),
    ])

    private func save(_ write: (Database) throws -> Void) {
        guard let database else { return }
        do { try write(database) }
        catch { lastError = "Couldn't save: \(error.localizedDescription)" }
    }

    // MARK: Weekly schedule

    /// The template planned for a weekday, or nil on a rest day.
    func template(on day: Int) -> WorkoutTemplate? {
        schedule[day].flatMap { id in templates.first { $0.id == id } }
    }

    /// Days whose template was deleted become rest days.
    private func pruneSchedule() {
        let ids = Set(templates.map(\.id))
        schedule = schedule.filter { ids.contains($0.value) }
    }

    // MARK: Exercise library

    /// Adds a user's own exercise and returns the name to use, which may be an existing one.
    func createExercise(named name: String, group: MuscleGroup) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = exercises.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return existing.name
        }
        save { db in
            try db.addExercise(Exercise(name: name, group: group, equipment: "Custom", isCustom: true))
            exercises = try db.loadExercises()
        }
        return name
    }

    // MARK: Importing workouts

    /// Parses workout JSON from a link, file or the clipboard and queues it for the user to confirm.
    func prepareImport(url: URL) {
        do { try prepareImport(data: WorkoutImport.data(from: url)) }
        catch { importError = error.localizedDescription }
    }

    func prepareImport(data: Data) {
        do {
            pendingImport = try WorkoutImport.parse(data, exercises: exercises, templateNames: templates.map(\.name))
        } catch { importError = error.localizedDescription }
    }

    func confirmImport() {
        guard let preview = pendingImport else { return }
        pendingImport = nil
        for new in preview.newExercises { _ = createExercise(named: new.name, group: new.group) }
        templates += preview.templates
    }

    // MARK: Phone -> Watch

    private func pushToWatch() {
        #if os(iOS)
        guard let data = try? JSONEncoder().encode(templates),
              let days = try? JSONEncoder().encode(schedule) else { return }
        ConnectivityManager.shared.updateContext(["templates": data, "schedule": days, "unit": unit.rawValue])
        #endif
    }

    // MARK: Watch side: receive templates/schedule/unit

    func apply(context: [String: Any]) {
        if let d = context["templates"] as? Data,
           let t = try? JSONDecoder().decode([WorkoutTemplate].self, from: d), t != templates { templates = t }
        if let d = context["schedule"] as? Data,
           let s = try? JSONDecoder().decode(WeeklySchedule.self, from: d) { schedule = s }
        if let u = context["unit"] as? String, let w = WeightUnit(rawValue: u), w != unit { unit = w }
        #if os(watchOS)
        // The last context is delivered again on every launch, so only take newer ones.
        if let d = context["streak"] as? Data, let s = try? JSONDecoder().decode(StreakSummary.self, from: d),
           s.asOf > streakSummary?.asOf ?? .distantPast {
            setSummary(s)
        }
        #endif
    }

    #if os(watchOS)
    private func setSummary(_ summary: StreakSummary?) {
        streakSummary = summary
        save { try $0.saveStreakSummary(summary) }
    }

    private func celebrate(_ workout: LiveWorkout) {
        guard workout.status == .finished, !workout.session.sets.isEmpty, liveState.current == nil else { return }
        let day = Streak.dayNumber(workout.session.startDate)
        // A workout finished on the iPhone only animates here if this app is on screen.
        let visible = WKApplication.shared().applicationState == .active
        var celebrated = WatchCelebration(count: nil, isNewDay: true)
        switch streakSummary?.recordingWorkout(on: day) {
        case .already(let s):
            celebrated = WatchCelebration(count: s.count, isNewDay: false)
        case .extended(let s):
            setSummary(s)
            celebrated.count = s.count
        case .unknown, nil:
            break
        }
        if visible { celebration = celebrated }
    }
    #endif

    // MARK: Workout in progress

    func start(_ template: WorkoutTemplate) {
        var workout = LiveWorkout(name: template.name, exercises: template.exercises)
        #if os(watchOS)
        if workout.exercises.isEmpty { workout.exercises = [TemplateExercise(name: "Exercise")] }
        #endif
        handle(liveState.start(workout))
        publish()
        #if os(iOS)
        openOnWatch()
        #else
        Task { await record() }
        #endif
    }

    func logSet(exercise: String, reps: Int, weightKg: Double) {
        change { $0.sets.append(LoggedSet(exerciseName: exercise, reps: reps, weightKg: weightKg)) }
    }

    func removeSet(_ id: UUID) {
        change { $0.removeSet(id) }
    }

    func addExercises(named names: [String]) {
        change { $0.exercises += names.map { TemplateExercise(name: $0) } }
    }

    func finishWorkout() { end(.finished) }
    func discardWorkout() { end(.discarded) }

    private func change(_ edit: (inout LiveWorkout) -> Void) {
        guard var workout = liveState.current else { return }
        edit(&workout)
        liveState.current = workout
        publish()
    }

    private func end(_ status: LiveWorkout.Status) {
        guard let workout = liveState.end(status) else { return }
        handle(LiveState.Change(ended: [workout]))
        #if os(iOS)
        send(workout)    // On the Watch, handle() has already sent it.
        #endif
    }

    private func receive(_ data: Data) {
        guard let incoming = try? JSONDecoder().decode(LiveWorkout.self, from: data) else { return }
        let result = liveState.receive(incoming)
        handle(result)
        if let reply = result.reply { send(reply) }
        #if os(watchOS)
        Task { await record() }
        #endif
    }

    private func publish() {
        if let workout = liveState.current { send(workout) }
    }

    private func send(_ workout: LiveWorkout) {
        guard let data = try? JSONEncoder().encode(workout) else { return }
        ConnectivityManager.shared.sendWorkout(data, ended: workout.status != .active)
        Task {
            await health.send(data)
            #if os(watchOS)
            // Only after the final state has gone out, because ending closes the mirrored channel.
            if workout.status != .active, workout.id == recordingID, liveState.current == nil {
                await health.end(workout)
            }
            #endif
        }
    }

    private func handle(_ change: LiveState.Change) {
        #if os(iOS)
        if liveState.current == nil { watchProblem = nil }
        for workout in change.ended { store(workout) }
        #else
        for workout in change.ended {
            // Make sure the iPhone gets it, then close the Health recording.
            send(workout)
            celebrate(workout)
        }
        #endif
    }

    #if os(iOS)
    /// Adds or updates an ended workout in history.
    private func store(_ workout: LiveWorkout) {
        let session = workout.session
        let isNew = !history.contains { $0.id == session.id }
        var updated = history.filter { $0.id != session.id }
        if workout.status == .finished, !session.sets.isEmpty {
            updated.append(session)
            if isNew, !workout.watchRecording { Task { await health.save(session) } }
        }
        updated.sort { $0.startDate > $1.startDate }
        if updated != history { history = updated }
    }

    /// After a relaunch mid-workout, bring the Watch back once.
    private func reopenWatch() {
        guard !reopenedWatch else { return }
        reopenedWatch = true
        if let live, !live.watchRecording { openOnWatch() }
    }

    func openOnWatch() {
        watchProblem = nil
        Task { watchProblem = await health.openWatchApp() }
    }
    #else
    func requestHealthAccess() async {
        await health.requestAuthorization()
    }

    /// Keeps a Health recording running for the current workout.
    func record() async {
        await recovery?.value
        guard let workout = liveState.current else { return }
        await health.begin(at: workout.startDate)
        guard health.isRecording else { return }
        recordingID = liveState.current?.id ?? workout.id
        if liveState.current == nil {
            // It ended while the recording was starting.
            await health.end(liveState.closed.last { $0.id == workout.id })
        } else if liveState.current?.watchRecording == false {
            change { $0.watchRecording = true }
        }
    }

    /// The iPhone opened this app to start a workout. Record straight away; the details follow.
    func startedFromPhone() async {
        await recovery?.value
        await health.begin(at: Date())
        await record()
        try? await Task.sleep(for: .seconds(30))
        if liveState.current == nil { await health.end(nil) }
    }
    #endif
}
