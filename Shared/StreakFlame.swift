import SwiftUI

/// The drawing pieces shared by the iPhone and Watch celebrations.
enum StreakStyle {
    static let gold = Color(red: 1.0, green: 0.78, blue: 0.2)
    static let fire: [Color] = [Theme.accent, .orange, .yellow, .orange]
    static let golden: [Color] = [gold, .yellow, .white, .orange]
    static let confetti: [Color] = [Theme.accent, .orange, gold, .white, .pink]
}

/// A pixel-art flame: three nested tongues drawn on a 12 × 14 grid. With `flickers` set it crackles,
/// stepping a few times a second like a game sprite instead of swaying smoothly.
struct StreakFlame: View {
    var size: CGFloat
    var lit = true
    var gold = false
    var flickers = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let columns = 12
    private static let rows = 14
    /// Slower than the confetti: a flame should crackle, not buzz.
    private static let fps = 10.0

    var body: some View {
        let animating = flickers && lit && !reduceMotion
        TimelineView(.animation(minimumInterval: 1 / Self.fps, paused: !animating)) { context in
            let t = animating ? (context.date.timeIntervalSinceReferenceDate * Self.fps).rounded(.down) / Self.fps : 0
            Canvas { canvas, area in draw(&canvas, area: area, t: t) }
        }
        .frame(width: size, height: size * 1.15)
        .accessibilityHidden(true)
    }

    private struct Tongue {
        let scale: Double
        let top: Color
        let bottom: Color
        /// How fast it flickers.
        var speed = 0.0
    }

    /// Outside in.
    private var tongues: [Tongue] {
        if !lit {
            return [Tongue(scale: 1, top: .gray.opacity(0.7), bottom: .gray),
                    Tongue(scale: 0.7, top: .gray.opacity(0.4), bottom: .gray.opacity(0.7)),
                    Tongue(scale: 0.44, top: .gray.opacity(0.25), bottom: .gray.opacity(0.4))]
        }
        if gold {
            return [Tongue(scale: 1, top: .orange, bottom: Color(red: 0.8, green: 0.5, blue: 0), speed: 7.1),
                    Tongue(scale: 0.7, top: StreakStyle.gold, bottom: .orange, speed: 9.7),
                    Tongue(scale: 0.44, top: .white, bottom: StreakStyle.gold, speed: 12.3)]
        }
        return [Tongue(scale: 1, top: .red, bottom: Theme.accent, speed: 7.1),
                Tongue(scale: 0.7, top: .orange, bottom: .red, speed: 9.7),
                Tongue(scale: 0.44, top: .yellow, bottom: .orange, speed: 12.3)]
    }

    private func draw(_ canvas: inout GraphicsContext, area: CGSize, t: Double) {
        let side = min(area.width / CGFloat(Self.columns), area.height / CGFloat(Self.rows))
        let left = (area.width - side * CGFloat(Self.columns)) / 2
        let top = area.height - side * CGFloat(Self.rows)
        let gap = side >= 3 ? side * 0.15 : 0
        let layers = tongues
        // The innermost tongue that covers a cell wins.
        var grid: [[(layer: Int, upper: Bool)?]] = (0..<Self.rows).map { row in
            (0..<Self.columns).map { column in
                let u = (Double(column) + 0.5) / Double(Self.columns) * 2 - 1
                let v = (Double(row) + 0.5) / Double(Self.rows)
                return layers.indices.reversed().lazy.compactMap { index in
                    covers(u: u, v: v, layer: layers[index], outer: index == 0, t: t).map { (index, $0) }
                }.first
            }
        }
        // Bottom up, drop cells with nothing under them, so no stray pixel floats above the tip.
        for row in stride(from: Self.rows - 2, through: 0, by: -1) {
            for column in 0..<Self.columns where grid[row][column] != nil {
                let below = max(column - 1, 0)...min(column + 1, Self.columns - 1)
                if below.allSatisfy({ grid[row + 1][$0] == nil }) { grid[row][column] = nil }
            }
        }
        // One path per colour, so the whole flame is six fills.
        var paths = Array(repeating: Path(), count: layers.count * 2)
        for (row, cells) in grid.enumerated() {
            for (column, cell) in cells.enumerated() {
                guard let cell else { continue }
                paths[cell.layer * 2 + (cell.upper ? 0 : 1)].addRect(
                    CGRect(x: left + CGFloat(column) * side, y: top + CGFloat(row) * side, width: side, height: side)
                        .insetBy(dx: gap, dy: gap))
            }
        }
        for (index, layer) in layers.enumerated() {
            canvas.fill(paths[index * 2], with: .color(layer.top))
            canvas.fill(paths[index * 2 + 1], with: .color(layer.bottom))
        }
    }

    /// Nil if the tongue misses the cell, otherwise whether the cell is in its upper, lighter half.
    private func covers(u: Double, v: Double, layer: Tongue, outer: Bool, t: Double) -> Bool? {
        // Two sine waves that don't line up read as flicker.
        let wave = t == 0 ? 0 : (sin(t * layer.speed) + sin(t * layer.speed * 1.7 + 1)) / 2
        // Inner tongues sit a little above the base, inside the outer one.
        let base = layer.scale < 1 ? 0.06 : 0
        var y = (v - (1 - base - layer.scale)) / layer.scale
        // The tip reaches up and drops back.
        let lift = wave * 0.06
        y = (y + lift) / (1 + lift)
        guard y >= 0, y <= 1 else { return nil }
        // The tip sways more than the base.
        let x = (u / layer.scale) - wave * 0.3 * pow(1 - y, 2)
        // A teardrop: a narrow, pointed top that swells into a round bottom.
        let neck = 0.58
        var half = y < neck ? 0.8 * pow(y / neck, 1.3) : 0.8 * sqrt(max(0, 1 - pow((y - neck) / (1 - neck), 2)))
        // Tongues that climb the edges, out of step on each side.
        let phase = layer.speed * t + (x < 0 ? 0 : 2.1)
        half += 0.2 * sin(y * 11 - phase) * pow(1 - y, 1.5) * (outer ? 1 : 0.6)
        guard abs(x) < half else { return nil }
        return y < 0.5
    }
}

/// A ring drawn in grid cells. `trim` fills it clockwise from the top a cell at a time,
/// and animating it steps round like a loading bar on an old screen.
struct PixelRing: View, Animatable {
    var trim = 1.0
    var colors: [Color]
    var lineWidth: CGFloat
    var pixel: CGFloat = 3

    var animatableData: Double {
        get { trim }
        set { trim = newValue }
    }

    var body: some View {
        Canvas { canvas, area in
            Self.draw(&canvas, area: area, radius: min(area.width, area.height) / 2 - lineWidth / 2,
                      lineWidth: lineWidth, trim: trim, colors: colors, pixel: pixel)
        }
        .accessibilityHidden(true)
    }

    /// Bands of `colors` go round the ring in order.
    static func draw(_ canvas: inout GraphicsContext, area: CGSize, radius: CGFloat, lineWidth: CGFloat,
                     trim: Double, colors: [Color], pixel: CGFloat) {
        guard !colors.isEmpty, trim > 0, lineWidth > 0 else { return }
        let columns = Int(area.width / pixel), rows = Int(area.height / pixel)
        let left = (area.width - CGFloat(columns) * pixel) / 2
        let top = (area.height - CGFloat(rows) * pixel) / 2
        let centre = CGPoint(x: area.width / 2, y: area.height / 2)
        let gap = pixel >= 3 ? pixel * 0.15 : 0
        let bands = colors.count == 1 ? 1 : colors.count * 2
        var paths = Array(repeating: Path(), count: colors.count)
        for row in 0..<rows {
            for column in 0..<columns {
                let x = left + (CGFloat(column) + 0.5) * pixel - centre.x
                let y = top + (CGFloat(row) + 0.5) * pixel - centre.y
                guard abs((x * x + y * y).squareRoot() - radius) <= lineWidth / 2 else { continue }
                // Clockwise from twelve o'clock, 0 to 1.
                var angle = atan2(Double(x), Double(-y)) / (2 * .pi)
                if angle < 0 { angle += 1 }
                guard angle <= trim else { continue }
                paths[Int(angle * Double(bands)) % colors.count].addRect(
                    CGRect(x: left + CGFloat(column) * pixel, y: top + CGFloat(row) * pixel,
                           width: pixel, height: pixel).insetBy(dx: gap, dy: gap))
            }
        }
        for (index, color) in colors.enumerated() { canvas.fill(paths[index], with: .color(color)) }
    }
}

/// A pixel ring that bursts outward once and thins away.
struct PixelShockwave: View {
    let color: Color
    var delay = 0.0
    /// The ring's starting diameter. It spreads to a bit over three times that.
    var diameter: CGFloat = 130
    var pixel: CGFloat = 3

    private static let duration = 0.7
    private static let fps = 24.0
    @State private var start = Date()
    @State private var finished = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation(minimumInterval: 1 / Self.fps, paused: finished)) { context in
                Canvas { canvas, area in
                    let elapsed = (context.date.timeIntervalSince(start) - delay) * Self.fps
                    let progress = elapsed.rounded(.down) / Self.fps / Self.duration
                    guard progress >= 0, progress < 1, !finished else { return }
                    let eased = 1 - pow(1 - progress, 2)
                    canvas.opacity = 0.9 * (1 - eased)
                    PixelRing.draw(&canvas, area: area, radius: diameter / 2 * (1 + 2.2 * eased),
                                   lineWidth: max(pixel, 12 - 11 * eased), trim: 1, colors: [color], pixel: pixel)
                }
            }
            .frame(width: diameter * 3.4, height: diameter * 3.4)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                try? await Task.sleep(for: .seconds(delay + Self.duration))
                finished = true
            }
        }
    }
}

/// SplitMix64: the same seed gives the same particles on every frame.
struct SeededGenerator: RandomNumberGenerator {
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
