import SwiftUI

/// The streak card at the top of the Workouts tab.
struct StreakSection: View {
    @EnvironmentObject var streak: StreakStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// While a lost run is rolling down to zero.
    @State private var fallingFrom: Int?
    @State private var smoke = false

    private var snapshot: StreakSnapshot { streak.snapshot }
    private var count: Int { fallingFrom ?? snapshot.current }

    var body: some View {
        Section {
            // Re-checked each minute, for the evening warning.
            TimelineView(.everyMinute) { context in
                let atRisk = isAtRisk(context.date)
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        flame(atRisk: atRisk)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(count)")
                                .font(.system(.largeTitle, design: .rounded).weight(.heavy))
                                .monospacedDigit()
                                .contentTransition(.numericText(value: Double(count)))
                            Text("day streak").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if snapshot.best > 0 {
                            VStack(alignment: .trailing, spacing: 0) {
                                Text("\(snapshot.best)")
                                    .font(.system(.title2, design: .rounded).weight(.semibold)).monospacedDigit()
                                Text("best").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    WeekDots(week: snapshot.week)
                    status(atRisk: atRisk)
                }
                .padding(.vertical, 6)
            }
        }
        .task(id: snapshot.broken) { await showBreak() }
    }

    private func isAtRisk(_ now: Date) -> Bool {
        snapshot.current > 0 && snapshot.todayRequired && !snapshot.todayActive
            && Calendar.current.component(.hour, from: now) >= 18
    }

    /// Kept still: an endless animation in a List row redraws every frame and makes scrolling hitch.
    /// The flickering flame is saved for the celebrations, where nothing scrolls.
    private func flame(atRisk: Bool) -> some View {
        StreakFlame(size: 46, lit: count > 0, gold: snapshot.current >= 50)
            // A low flame in the evening; it settles once instead of pulsing.
            .scaleEffect(atRisk ? 0.86 : 1, anchor: .bottom)
            .opacity(atRisk ? 0.7 : 1)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: atRisk)
            .overlay(alignment: .top) {
                // A puff of grey pixels drifts up as the flame goes out.
                if smoke, fallingFrom != nil {
                    PixelConfetti(style: .smoke, count: 18, colors: [.gray, .secondary], shapes: .embers,
                                  duration: 1.2, origin: CGPoint(x: 50, y: 70), reach: 36)
                        .frame(width: 100, height: 80)
                        .offset(y: -60)
                }
            }
    }

    private func status(atRisk: Bool) -> some View {
        let (symbol, text, color): (String, String, Color) = if snapshot.todayActive {
            ("checkmark.circle.fill", "Today's in the books.", .green)
        } else if atRisk {
            ("clock.badge.exclamationmark.fill", "Log food or a workout by midnight to keep it.", .orange)
        } else if let holiday = Holidays.name(on: snapshot.today) {
            ("star.fill", "\(holiday). Your streak is safe.", .secondary)
        } else if !snapshot.todayRequired {
            ("moon.fill", "Rest day. Your streak is safe.", .secondary)
        } else if snapshot.current > 0 {
            ("flame", "Log food or a workout today.", .secondary)
        } else if let broken = snapshot.broken, broken.length >= 3 {
            ("arrow.counterclockwise", "Your \(broken.length)-day streak ended. Log anything to start again.", .secondary)
        } else {
            ("flame", "Log food or a workout to start a streak.", .secondary)
        }
        return Label {
            Text(text).foregroundStyle(.secondary)
        } icon: {
            Image(systemName: symbol).foregroundStyle(color)
        }
        .font(.subheadline)
    }

    /// Shown once: the flame goes out with a puff of smoke and the number runs down.
    private func showBreak() async {
        guard let broken = Streak.unseenBreak(snapshot, memory: streak.memory) else { return }
        guard !reduceMotion else { return streak.acknowledgeBreak() }
        fallingFrom = broken.length
        smoke = false
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled else { return fallingFrom = nil }
        withAnimation(.easeOut(duration: 1.2)) { smoke = true }
        withAnimation(.snappy(duration: 0.8)) { fallingFrom = 0 }
        try? await Task.sleep(for: .milliseconds(1300))
        fallingFrom = nil
        if !Task.isCancelled { streak.acknowledgeBreak() }
    }
}

/// The flame and count, for screens without the full card.
struct StreakChip: View {
    @EnvironmentObject var streak: StreakStore
    @ScaledMetric(relativeTo: .subheadline) private var flameSize = 13.0

    var body: some View {
        if streak.snapshot.current > 0 {
            HStack(spacing: 2) {
                StreakFlame(size: flameSize, lit: streak.snapshot.todayActive)
                    .modifier(FlamePop(trigger: streak.snapshot.todayActive))
                Text("\(streak.snapshot.current)")
                    .font(.system(.subheadline, design: .rounded).weight(.bold)).monospacedDigit()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Streak: \(streak.snapshot.current) days")
        }
    }
}
