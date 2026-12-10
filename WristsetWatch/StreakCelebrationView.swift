import SwiftUI
import WatchKit

/// After a workout: a ring closes, the flame pops and the day is counted. Tap to dismiss.
struct StreakCelebrationView: View {
    let celebration: WatchCelebration
    let onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ring = 0.0
    @State private var popped = false
    @State private var number: Int

    init(celebration: WatchCelebration, onDone: @escaping () -> Void) {
        self.celebration = celebration
        self.onDone = onDone
        let count = celebration.count ?? 0
        _number = State(initialValue: celebration.isNewDay ? max(count - 1, 0) : count)
    }

    private var milestone: Bool {
        guard celebration.isNewDay, let count = celebration.count else { return false }
        return Streak.milestone(upTo: count) == count
    }
    private var gold: Bool { celebration.count ?? 0 >= 50 }
    private var colors: [Color] { gold ? StreakStyle.golden : StreakStyle.fire }

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .trim(from: 0, to: ring)
                        .stroke(gold ? StreakStyle.gold : .orange, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 90, height: 90)
                    StreakFlame(size: 48, gold: gold, flickers: true)
                        .scaleEffect(popped || reduceMotion ? 1 : 0.3)
                        .modifier(FlamePop(trigger: popped))
                    if popped, celebration.isNewDay {
                        ParticleBurst(count: milestone ? 60 : 30, colors: colors, duration: 1, reach: 90)
                            .frame(width: 200, height: 200)
                    }
                }
                .frame(width: 96, height: 96)

                if celebration.count != nil {
                    Text("\(number)")
                        .font(.system(.largeTitle, design: .rounded).weight(.heavy))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(number)))
                    Text(milestone ? "day milestone!" : "day streak").font(.headline)
                } else {
                    Text("Today counts").font(.headline)
                    Text("Your streak is on your iPhone.").font(.footnote).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                Button("Done", action: onDone).padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onDone)
        .task { await play() }
    }

    private func play() async {
        WKInterfaceDevice.current().play(.start)
        withAnimation(.easeInOut(duration: reduceMotion ? 0.25 : 0.5)) { ring = 1 }
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { return }
        withAnimation(.spring(duration: 0.4, bounce: 0.6)) { popped = true }
        withAnimation(.snappy) { number = celebration.count ?? 0 }
        WKInterfaceDevice.current().play(.success)
        guard milestone else { return }
        try? await Task.sleep(for: .milliseconds(600))
        if !Task.isCancelled { WKInterfaceDevice.current().play(.notification) }
    }
}
