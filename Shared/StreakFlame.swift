import SwiftUI

/// The drawing pieces shared by the iPhone and Watch celebrations.
enum StreakStyle {
    static let gold = Color(red: 1.0, green: 0.78, blue: 0.2)
    static let fire: [Color] = [Theme.accent, .orange, .yellow, .orange]
    static let golden: [Color] = [gold, .yellow, .white, .orange]
    static let confetti: [Color] = [Theme.accent, .orange, gold, .white, .pink]
}

/// Three nested flames that sway on their own when `flickers` is set.
struct StreakFlame: View {
    var size: CGFloat
    var lit = true
    var gold = false
    var flickers = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !flickers || !lit || reduceMotion)) { context in
            let t = flickers && lit && !reduceMotion ? context.date.timeIntervalSinceReferenceDate : 0
            ZStack(alignment: .bottom) {
                layer(1, colors: outer, wave: wave(t, 7.1))
                layer(0.68, colors: middle, wave: wave(t, 9.7))
                layer(0.38, colors: inner, wave: wave(t, 12.3))
            }
        }
        .frame(width: size, height: size * 1.15, alignment: .bottom)
        .accessibilityHidden(true)
    }

    private var outer: [Color] {
        !lit ? [.gray.opacity(0.7), .gray] : gold ? [.orange, Color(red: 0.8, green: 0.5, blue: 0)] : [.red, Theme.accent]
    }
    private var middle: [Color] {
        !lit ? [.gray.opacity(0.4), .gray.opacity(0.7)] : gold ? [StreakStyle.gold, .orange] : [.orange, .red]
    }
    private var inner: [Color] {
        !lit ? [.gray.opacity(0.25), .gray.opacity(0.4)] : gold ? [.white, StreakStyle.gold] : [.yellow, .orange]
    }

    /// Two sine waves that don't line up read as flicker.
    private func wave(_ t: Double, _ speed: Double) -> Double {
        t == 0 ? 0 : (sin(t * speed) + sin(t * speed * 1.7 + 1)) / 2
    }

    private func layer(_ scale: CGFloat, colors: [Color], wave: Double) -> some View {
        Image(systemName: "flame.fill")
            .resizable()
            .scaledToFit()
            .frame(width: size * scale, height: size * 1.15 * scale)
            .foregroundStyle(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
            .scaleEffect(x: 1 - wave * 0.03, y: 1 + wave * 0.06, anchor: .bottom)
            .rotationEffect(.degrees(wave * 2.5), anchor: .bottom)
            .padding(.bottom, scale < 1 ? size * 0.06 : 0)
    }
}

/// Particles computed from the time alone, so there is no simulation to keep in step.
struct ParticleBurst: View {
    enum Style {
        /// Fly out, then fall.
        case burst
        /// Spiral in to the centre.
        case gather
        /// Paper that tumbles down from above.
        case confetti
    }

    var count: Int
    var colors: [Color]
    var style = Style.burst
    var duration = 1.4
    var delay = 0.0
    /// Where the burst starts, as a fraction of the view.
    var origin = UnitPoint.center
    var reach: CGFloat = 220
    var seed: UInt64 = 1

    @State private var start = Date()
    @State private var finished = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation(paused: finished)) { context in
                Canvas { canvas, size in
                    let elapsed = context.date.timeIntervalSince(start) - delay
                    guard elapsed >= 0, !finished else { return }
                    draw(&canvas, size: size, elapsed: elapsed)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                try? await Task.sleep(for: .seconds(delay + duration * 1.3))
                finished = true
            }
        }
    }

    private func draw(_ canvas: inout GraphicsContext, size: CGSize, elapsed: Double) {
        var random = SeededGenerator(seed: seed)
        let centre = CGPoint(x: size.width * origin.x, y: size.height * origin.y)
        for _ in 0..<min(count, 300) {
            // Every particle draws the same numbers each frame, whether or not it is visible.
            let angle = Double.random(in: 0..<(2 * .pi), using: &random)
            let power = Double.random(in: 0.35...1, using: &random)
            let radius = CGFloat.random(in: 2...5, using: &random)
            let life = duration * Double.random(in: 0.6...1.3, using: &random)
            let across = Double.random(in: 0...1, using: &random)
            let spin = Double.random(in: -9...9, using: &random)
            let color = colors.randomElement(using: &random) ?? .orange
            let progress = elapsed / life
            guard progress < 1 else { continue }

            let point: CGPoint
            var opacity = 1 - progress * progress
            switch style {
            case .burst:
                // Drag slows the launch; gravity takes over later.
                let travel = Double(reach) * power * (1 - exp(-3.5 * elapsed))
                point = CGPoint(x: centre.x + cos(angle) * travel,
                                y: centre.y + sin(angle) * travel + 140 * elapsed * elapsed)
            case .gather:
                let left = pow(1 - progress, 1.6)
                let distance = Double(reach) * (0.5 + power) * left
                let turned = angle + progress * 3
                point = CGPoint(x: centre.x + cos(turned) * distance, y: centre.y + sin(turned) * distance)
                opacity = min(1, progress * 3)
            case .confetti:
                point = CGPoint(x: size.width * across + sin(elapsed * 4 + angle) * 14,
                                y: -20 + (size.height + 40) * progress * (0.7 + power * 0.5))
                opacity = min(1, (1 - progress) * 4)
            }

            canvas.opacity = opacity
            if style == .confetti {
                var piece = canvas
                piece.translateBy(x: point.x, y: point.y)
                piece.rotate(by: .radians(angle + spin * elapsed))
                piece.fill(Path(CGRect(x: -radius, y: -radius * 1.8, width: radius * 2,
                                       height: radius * 3.6 * abs(cos(spin * elapsed)) + 1)),
                           with: .color(color))
            } else {
                let r = radius * (1 - progress * 0.5)
                canvas.fill(Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)),
                            with: .color(color))
            }
        }
    }
}

/// SplitMix64: the same seed gives the same particles on every frame.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Squash, stretch and wiggle when `trigger` changes.
struct FlamePop<Trigger: Equatable>: ViewModifier {
    var trigger: Trigger
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Pose {
        var x = 1.0, y = 1.0, angle = 0.0
    }

    func body(content: Content) -> some View {
        let still = reduceMotion
        return content.keyframeAnimator(initialValue: Pose(), trigger: trigger) { view, pose in
            view.scaleEffect(x: still ? 1 : pose.x, y: still ? 1 : pose.y, anchor: .bottom)
                .rotationEffect(.degrees(still ? 0 : pose.angle), anchor: .bottom)
        } keyframes: { _ in
            KeyframeTrack(\.y) {
                CubicKeyframe(0.8, duration: 0.1)
                CubicKeyframe(1.25, duration: 0.15)
                SpringKeyframe(1, duration: 0.4, spring: .bouncy)
            }
            KeyframeTrack(\.x) {
                CubicKeyframe(1.18, duration: 0.1)
                CubicKeyframe(0.9, duration: 0.15)
                SpringKeyframe(1, duration: 0.4, spring: .bouncy)
            }
            KeyframeTrack(\.angle) {
                LinearKeyframe(0, duration: 0.2)
                CubicKeyframe(-8, duration: 0.1)
                CubicKeyframe(8, duration: 0.12)
                CubicKeyframe(-4, duration: 0.1)
                CubicKeyframe(0, duration: 0.13)
            }
        }
    }
}
