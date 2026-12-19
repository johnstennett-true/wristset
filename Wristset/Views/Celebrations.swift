import SwiftUI

/// Seven days with a check for each one logged.
struct WeekDots: View {
    let week: [WeekDayStatus]
    var size: CGFloat = 28
    /// How many days have lit up, for the one-by-one reveal.
    var revealed = 7

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(week.enumerated()), id: \.element.id) { index, day in
                let shown = index < revealed
                VStack(spacing: 4) {
                    Text(Calendar.current.veryShortWeekdaySymbols[day.weekday - 1])
                        .font(.caption2.weight(day.isToday ? .bold : .regular))
                        .foregroundStyle(day.isToday ? .primary : .secondary)
                    ZStack {
                        Circle().fill(shown && day.state == .done ? AnyShapeStyle(Color.orange.gradient)
                                      : AnyShapeStyle(Color.secondary.opacity(0.18)))
                        if day.isToday { Circle().strokeBorder(.orange, lineWidth: 2) }
                        symbol(day.state, shown: shown)
                            .font(.system(size: size * 0.45, weight: .bold))
                    }
                    .frame(width: size, height: size)
                    .scaleEffect(shown && day.state == .done ? 1 : 0.9)
                    .animation(.bouncy, value: shown)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Weekday.name(day.weekday))
                .accessibilityValue(description(day.state))
            }
        }
    }

    @ViewBuilder private func symbol(_ state: DayState, shown: Bool) -> some View {
        switch state {
        case .done:
            if shown { Image(systemName: "checkmark").foregroundStyle(.white).transition(.scale) }
        case .rest: Image(systemName: "moon.fill").foregroundStyle(.secondary)
        case .missed: Image(systemName: "xmark").foregroundStyle(.secondary)
        case .pending, .empty: EmptyView()
        }
    }

    private func description(_ state: DayState) -> String {
        switch state {
        case .done: "Logged"
        case .rest: "Rest day"
        case .missed: "Missed"
        case .pending: "Not logged yet"
        case .empty: "No entry"
        }
    }
}

/// The first thing logged each day: a card drops in at the top and the count rolls up.
struct DailyTickBanner: View {
    let count: Int
    let week: [WeekDayStatus]
    let onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var shown = false
    @State private var counted = false
    @State private var number: Int

    init(count: Int, week: [WeekDayStatus], onDone: @escaping () -> Void) {
        self.count = count
        self.week = week
        self.onDone = onDone
        _number = State(initialValue: max(count - 1, 0))
    }

    var body: some View {
        VStack {
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    StreakFlame(size: 40, flickers: true)
                        .modifier(FlamePop(trigger: counted))
                        .overlay {
                            if counted { ParticleBurst(count: 14, colors: StreakStyle.fire, duration: 0.8, reach: 70)
                                .frame(width: 200, height: 200) }
                        }
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(number)")
                            .font(.system(.largeTitle, design: .rounded).weight(.heavy))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(number)))
                        Text("day streak").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                WeekDots(week: week, size: 24, revealed: counted ? 7 : max(todayIndex, 0))
            }
            .padding(16)
            .frame(maxWidth: 420)
            .background(reduceTransparency ? AnyShapeStyle(Color(.secondarySystemBackground)) : AnyShapeStyle(.thickMaterial),
                        in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 20, y: 8)
            .padding(.horizontal, 12)
            .offset(y: shown || reduceMotion ? 0 : -240)
            .opacity(shown ? 1 : 0)
            Spacer()
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .sensoryFeedback(.success, trigger: counted)
        .task { await play() }
    }

    private var todayIndex: Int { week.firstIndex { $0.isToday } ?? 0 }

    private func play() async {
        withAnimation(reduceMotion ? .easeOut(duration: 0.25) : .spring(duration: 0.4, bounce: 0.3)) { shown = true }
        AccessibilityNotification.Announcement("Streak: \(count) \(count == 1 ? "day" : "days")").post()
        try? await Task.sleep(for: .milliseconds(350))
        withAnimation(.snappy) {
            counted = true
            number = count
        }
        try? await Task.sleep(for: .milliseconds(1700))
        withAnimation(.easeIn(duration: 0.3)) { shown = false }
        try? await Task.sleep(for: .milliseconds(320))
        onDone()
    }
}

/// What each milestone gets. Later ones pile on more.
private struct MilestoneStyle {
    let title: String
    let caption: String
    let particles: Int

    init(_ milestone: Int) {
        switch milestone {
        case 3: (title, caption, particles) = ("Spark", "Three days in. It's catching.", 40)
        case 7: (title, caption, particles) = ("One Week", "Seven days of showing up.", 70)
        case 14: (title, caption, particles) = ("Two Weeks", "This is turning into a habit.", 90)
        case 30: (title, caption, particles) = ("One Month", "A whole month. That's real.", 120)
        case 50: (title, caption, particles) = ("Fifty", "Fifty days of work in the bank.", 150)
        case 100: (title, caption, particles) = ("Triple Digits", "One hundred days. Few get here.", 200)
        case 365: (title, caption, particles) = ("One Year", "Every week of the year, you showed up.", 300)
        default: (title, caption, particles) = ("\(milestone / 365) Years", "Unstoppable.", 300)
        }
    }
}

/// Full screen: a ring closes, the flame slams in, the number counts up.
struct MilestoneView: View {
    let milestone: Int
    let count: Int
    let week: [WeekDayStatus]
    let onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AccessibilityFocusState private var continueFocused: Bool
    @State private var appeared = false
    @State private var ring = 0.0
    @State private var slammed = false
    @State private var flash = false
    @State private var number: Int
    @State private var titled = false
    @State private var revealed = 0
    @State private var haptics = StreakHaptics()

    init(milestone: Int, count: Int, week: [WeekDayStatus], onDone: @escaping () -> Void) {
        self.milestone = milestone
        self.count = count
        self.week = week
        self.onDone = onDone
        _number = State(initialValue: Streak.milestone(before: milestone))
    }

    private var style: MilestoneStyle { MilestoneStyle(milestone) }
    private var gold: Bool { milestone >= 50 }
    private var colors: [Color] { gold ? StreakStyle.golden : StreakStyle.fire }

    var body: some View {
        ZStack {
            background
            if milestone >= 100, slammed {
                PixelConfetti(style: .rain, count: 160, colors: StreakStyle.confetti, duration: 3.2, seed: 7)
                    .ignoresSafeArea()
            }
            if milestone >= 365, slammed {
                GeometryReader { proxy in
                    ForEach(Array([UnitPoint(x: 0.2, y: 0.22), UnitPoint(x: 0.8, y: 0.18), UnitPoint(x: 0.5, y: 0.12)]
                        .enumerated()), id: \.offset) { index, point in
                        PixelConfetti(count: 70, colors: StreakStyle.confetti, delay: 0.5 + Double(index) * 0.45,
                                      origin: CGPoint(x: proxy.size.width * point.x, y: proxy.size.height * point.y),
                                      reach: 140, seed: UInt64(index + 11))
                    }
                }
                .ignoresSafeArea()
            }
            content
        }
        .accessibilityAddTraits(.isModal)
        .opacity(appeared ? 1 : 0)
        .task { await play() }
        .onDisappear { haptics.stop() }
    }

    private var background: some View {
        ZStack {
            if reduceTransparency {
                Color(.systemBackground)
            } else {
                Rectangle().fill(.ultraThinMaterial)
                Color.black.opacity(0.75)
            }
            RadialGradient(colors: [(gold ? StreakStyle.gold : Theme.accent).opacity(0.6), .clear],
                           center: .center, startRadius: 0, endRadius: 420)
            Color.white.opacity(flash ? 0.35 : 0)
        }
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    private var content: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 18) {
                    Spacer(minLength: 0)
                    emblem
                    VStack(spacing: 0) {
                        Text("\(number)")
                            .font(.system(size: 88, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(number)))
                            .lineLimit(1).minimumScaleFactor(0.5)
                        Text("day streak").font(.title3.weight(.semibold))
                    }
                    VStack(spacing: 6) {
                        if milestone >= 30 { medal }
                        Text(style.title).font(.system(.largeTitle, design: .rounded).weight(.bold))
                        Text(style.caption).font(.headline).multilineTextAlignment(.center)
                    }
                    .offset(y: titled || reduceMotion ? 0 : 30)
                    .opacity(titled ? 1 : 0)

                    WeekDots(week: week, size: 32, revealed: revealed)
                        .frame(maxWidth: 360)
                        .opacity(titled ? 1 : 0)
                    Spacer(minLength: 0)

                    Button(action: onDone) {
                        Text("Keep It Going").font(.headline).frame(maxWidth: 320).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(gold ? .orange : Theme.accent)
                    .accessibilityFocused($continueFocused)
                }
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(style.title). \(count) day streak.")
    }

    private var emblem: some View {
        ZStack {
            Circle()
                .trim(from: 0, to: ring)
                .stroke(AngularGradient(colors: colors + [colors[0]], center: .center),
                        style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 190, height: 190)
            if !slammed {
                ParticleBurst(count: style.particles / 2, colors: colors, style: .gather, duration: 0.55,
                              reach: 150, seed: 3)
                    .frame(width: 400, height: 400)
            } else {
                shockwave(delay: 0)
                if milestone >= 14 { shockwave(delay: 0.18) }
            }
            StreakFlame(size: 110, gold: gold, flickers: true)
                .scaleEffect(slammed || reduceMotion ? 1 : 0.01)
                .modifier(FlamePop(trigger: slammed))
            if slammed {
                ParticleBurst(count: style.particles, colors: colors, duration: 1.6, reach: 260, seed: 5)
                    .frame(width: 600, height: 700)
                // A quiet trickle that carries on after the burst.
                ParticleBurst(count: 24, colors: colors, duration: 5, delay: 1.4, reach: 150, seed: 9)
                    .frame(width: 400, height: 500)
            }
        }
        // The particles spill past the ring without pushing the rest of the screen around.
        .frame(width: 200, height: 200)
        .accessibilityHidden(true)
    }

    private func shockwave(delay: Double) -> some View {
        Shockwave(color: gold ? StreakStyle.gold : .orange, delay: delay)
    }

    private var medal: some View {
        Image(systemName: milestone >= 365 ? "crown.fill" : milestone >= 100 ? "trophy.fill" : "medal.fill")
            .font(.system(size: 36))
            .foregroundStyle(StreakStyle.gold.gradient)
            .rotation3DEffect(.degrees(titled || reduceMotion ? 0 : -540), axis: (x: 0, y: 1, z: 0))
            .animation(.spring(duration: 1.1, bounce: 0.25), value: titled)
            .accessibilityHidden(true)
    }

    private func play() async {
        if reduceMotion {
            number = count
            ring = 1
            slammed = true
            revealed = 7
            haptics.play()
            withAnimation(.easeOut(duration: 0.25)) {
                appeared = true
                titled = true
            }
            continueFocused = true
            return
        }
        haptics.play()
        withAnimation(.easeOut(duration: 0.2)) { appeared = true }
        withAnimation(.easeInOut(duration: StreakHaptics.slam)) { ring = 1 }
        guard await pause(StreakHaptics.slam) else { return }

        withAnimation(.spring(duration: 0.4, bounce: 0.6)) { slammed = true }
        flash = true
        withAnimation(.easeOut(duration: 0.4)) { flash = false }
        guard await pause(0.15) else { return }

        // Count up from the last milestone, slowing as it arrives.
        let from = number
        let steps = min(count - from, 16)
        var elapsed = 0.0
        for step in 1...max(steps, 1) {
            let progress = Double(step) / Double(max(steps, 1))
            let at = StreakHaptics.countDuration * progress * progress
            guard await pause(at - elapsed) else { return }
            elapsed = at
            withAnimation(.snappy(duration: 0.2)) {
                number = from + Int((Double(count - from) * progress).rounded())
            }
        }

        withAnimation(.spring(duration: 0.5, bounce: 0.35)) { titled = true }
        continueFocused = true
        for day in 1...7 {
            guard await pause(0.08) else { return }
            revealed = day
        }
    }

    private func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds))
        return !Task.isCancelled
    }
}

/// A ring that expands and fades once.
private struct Shockwave: View {
    let color: Color
    let delay: Double
    @State private var spread = false

    var body: some View {
        Circle()
            .stroke(color, lineWidth: spread ? 1 : 12)
            .frame(width: 130, height: 130)
            .scaleEffect(spread ? 3.2 : 1)
            .opacity(spread ? 0 : 0.9)
            .allowsHitTesting(false)
            .onAppear {
                withAnimation(.easeOut(duration: 0.7).delay(delay)) { spread = true }
            }
    }
}
