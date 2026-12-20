import SwiftUI

/// Particles made of pixels: square sprites and tiny bitmap digits that sit on a grid, move at a low
/// frame rate, leave stepped trails and blink out instead of fading, like an old game screen.
/// Used for the confetti and for the flame's embers and smoke.
///
/// Every frame is computed from the time alone, so there is no simulation to keep in step.
struct PixelConfetti: View {
    enum Style {
        /// A small fountain that leaps up and falls back.
        case pop
        /// Flies out in every direction, then falls.
        case burst
        /// Falls from the top across the whole view.
        case rain
        /// Spirals in to the origin.
        case gather
        /// Drifts up from the origin and spreads.
        case smoke
    }

    enum Shapes {
        /// Blocks, pluses, diamonds and bits.
        case confetti
        /// Small blocks that shrink to a single pixel as they burn out.
        case embers
    }

    static let palette: [Color] = [Theme.accent, .orange, StreakStyle.gold, .cyan, .primary]
    static let golden: [Color] = [StreakStyle.gold, .yellow, .orange, .primary]

    var style = Style.burst
    var count = 40
    var colors = PixelConfetti.palette
    var shapes = Shapes.confetti
    /// One cell of the grid everything snaps to, in points.
    var pixel: CGFloat = 3
    var duration = 1.4
    var delay = 0.0
    /// Where `pop` and `burst` start, in the view's own coordinates. Nil is the middle.
    var origin: CGPoint?
    var reach: CGFloat = 200
    var seed: UInt64 = 1
    /// Low on purpose: the stepping is the look.
    var fps = 24.0

    /// How long until the last pixel is gone, after `delay`.
    var lifetime: Double { duration * (style == .rain ? 1.7 : 1.25) }

    @State private var start = Date()
    @State private var finished = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation(minimumInterval: 1 / fps, paused: finished)) { context in
                Canvas { canvas, size in
                    let elapsed = context.date.timeIntervalSince(start) - delay
                    guard elapsed >= 0, !finished else { return }
                    draw(&canvas, size: size, time: (elapsed * fps).rounded(.down) / fps)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                try? await Task.sleep(for: .seconds(delay + lifetime))
                finished = true
            }
        }
    }

    private func draw(_ canvas: inout GraphicsContext, size: CGSize, time: Double) {
        guard !colors.isEmpty else { return }
        var random = SeededGenerator(seed: seed)
        let centre = origin ?? CGPoint(x: size.width / 2, y: size.height / 2)
        let gap = pixel >= 3 ? pixel * 0.15 : 0
        for _ in 0..<min(count, 300) {
            // Every particle draws the same numbers each frame, whether or not it is visible.
            let spread = Double.random(in: 0..<1, using: &random)
            let power = Double.random(in: 0.35...1, using: &random)
            let life = duration * Double.random(in: 0.6...1.2, using: &random)
            let across = Double.random(in: 0...1, using: &random)
            let wait = duration * Double.random(in: 0...0.5, using: &random)
            let roll = Double.random(in: 0..<1, using: &random)
            let tint = Int.random(in: 0..<colors.count, using: &random)
            let glitches = Double.random(in: 0..<1, using: &random) < 0.2
            let trails = Double.random(in: 0..<1, using: &random) < 0.5

            // Rain arrives in a shower, not all at once.
            let t = style == .rain ? time - wait : time
            let progress = t / life
            guard t >= 0, progress < 1 else { continue }
            // Blink out over the last stretch instead of fading; gathering pixels blink in instead.
            let frame = Int((t * fps).rounded())
            let blinking = style == .gather ? progress < 0.2 : progress > 0.7
            if blinking, frame / 2 % 2 == 1 { continue }

            let angle: Double = switch style {
            case .pop: -.pi / 2 + (spread - 0.5) * 1.3
            case .burst, .rain, .gather, .smoke: spread * 2 * .pi
            }
            func position(_ t: Double) -> CGPoint {
                switch style {
                case .pop, .burst:
                    // Drag slows the launch; gravity takes over later.
                    let travel = Double(reach) * power * (1 - exp(-3.5 * t))
                    let gravity = style == .pop ? 280.0 : 140.0
                    return CGPoint(x: centre.x + cos(angle) * travel,
                                   y: centre.y + sin(angle) * travel + gravity * t * t)
                case .rain:
                    // The sway snaps to the grid, so it reads as the odd one-cell hop.
                    return CGPoint(x: size.width * across + sin(t * 3 + angle) * pixel * 3,
                                   y: -pixel * 6 + (size.height + pixel * 12) * t / life)
                case .gather:
                    let progress = t / life
                    let distance = Double(reach) * (0.5 + power) * pow(1 - progress, 1.6)
                    let turned = angle + progress * 3
                    return CGPoint(x: centre.x + cos(turned) * distance, y: centre.y + sin(turned) * distance)
                case .smoke:
                    let rise = Double(reach) * power * (1 - exp(-2 * t))
                    return CGPoint(x: centre.x + (across - 0.5) * rise * 1.4 + sin(t * 4 + angle) * pixel,
                                   y: centre.y - rise)
                }
            }

            // Some pixels cycle through the palette, like a glitching screen.
            let color = colors[glitches ? (tint + frame / 3) % colors.count : tint]
            if trails {
                for (back, opacity) in [(2.0, 0.2), (1.0, 0.45)] where t - back / fps >= 0 {
                    let p = position(t - back / fps)
                    canvas.opacity = opacity
                    canvas.fill(Path(CGRect(x: snap(p.x), y: snap(p.y), width: pixel, height: pixel)
                                        .insetBy(dx: gap, dy: gap)),
                                with: .color(color))
                }
            }

            let sprite = switch shapes {
            case .confetti: Self.sprite(roll)
            // Embers start as a block or a single pixel, and blocks burn down to one.
            case .embers: roll < 0.6 && progress < 0.5 ? Self.sprites[0].sprite : Self.dot
            }
            let p = position(t)
            let left = snap(p.x - CGFloat(sprite.width) * pixel / 2)
            let top = snap(p.y - CGFloat(sprite.height) * pixel / 2)
            var path = Path()
            for cell in sprite.cells {
                path.addRect(CGRect(x: left + CGFloat(cell.x) * pixel, y: top + CGFloat(cell.y) * pixel,
                                    width: pixel, height: pixel).insetBy(dx: gap, dy: gap))
            }
            canvas.opacity = 1
            canvas.fill(path, with: .color(color))
        }
    }

    private func snap(_ value: CGFloat) -> CGFloat { (value / pixel).rounded(.down) * pixel }

    private struct Sprite {
        let width: Int
        let height: Int
        let cells: [(x: Int, y: Int)]

        init(_ rows: [String]) {
            height = rows.count
            width = rows.map(\.count).max() ?? 0
            cells = rows.enumerated().flatMap { y, row in
                row.enumerated().compactMap { x, character in character == "#" ? (x, y) : nil }
            }
        }
    }

    /// Mostly blocks, with the odd plus, diamond and bit mixed in.
    private static let sprites: [(weight: Double, sprite: Sprite)] = [
        (0.35, Sprite(["##", "##"])),
        (0.2, Sprite([".#.", "###", ".#."])),
        (0.15, Sprite([".#.", "#.#", ".#."])),
        (0.15, Sprite([".#.", "##.", ".#.", ".#.", "###"])),
        (0.15, Sprite([".#.", "#.#", "#.#", "#.#", ".#."])),
    ]

    private static let dot = Sprite(["#"])

    private static func sprite(_ roll: Double) -> Sprite {
        var left = roll
        for entry in sprites {
            if left < entry.weight { return entry.sprite }
            left -= entry.weight
        }
        return sprites[0].sprite
    }
}

/// One celebration waiting to play in a `ConfettiLayer`.
struct ConfettiBurst: Identifiable, Equatable {
    let id = UUID()
    let kind: SetCelebration
    /// Where it starts, in global coordinates. Nil is the middle of the layer.
    var origin: CGPoint?
    let seed = UInt64.random(in: 1...UInt64.max)
}

/// Plays queued bursts over whatever it covers, without taking touches.
struct ConfettiLayer: View {
    @Binding var bursts: [ConfettiBurst]

    #if os(watchOS)
    // Bigger pixels and a wider spread than the screen size alone would suggest, so a glance catches it.
    private let pixel: CGFloat = 3
    private let scale: CGFloat = 0.6
    private let density = 0.7
    #else
    private let pixel: CGFloat = 3
    private let scale: CGFloat = 1
    private let density = 1.0
    #endif

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            ZStack {
                ForEach(bursts) { burst in
                    let origin = burst.origin.map { CGPoint(x: $0.x - frame.minX, y: $0.y - frame.minY) }
                    let pieces = pieces(burst, origin: origin)
                    ZStack {
                        ForEach(pieces.indices, id: \.self) { pieces[$0] }
                        #if os(watchOS)
                        // On the Watch the button is under a finger, so every set also gets a check mid-screen.
                        PixelCheck(color: burst.kind == .set ? .green : StreakStyle.gold)
                            .position(x: frame.width / 2, y: frame.height / 2)
                        #endif
                    }
                    .task {
                        let end = max(pieces.map { $0.delay + $0.lifetime }.max() ?? 0, PixelCheck.duration)
                        try? await Task.sleep(for: .seconds(end))
                        bursts.removeAll { $0.id == burst.id }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func pieces(_ burst: ConfettiBurst, origin: CGPoint?) -> [PixelConfetti] {
        func make(_ style: PixelConfetti.Style, _ count: Int, colors: [Color] = PixelConfetti.palette,
                  duration: Double, delay: Double = 0, reach: CGFloat, salt: UInt64 = 0) -> PixelConfetti {
            PixelConfetti(style: style, count: Int(Double(count) * density), colors: colors, pixel: pixel,
                          duration: duration, delay: delay, origin: origin, reach: reach * scale,
                          seed: burst.seed &+ salt)
        }
        switch burst.kind {
        case .set:
            #if os(watchOS)
            // Around the check in the middle of the screen, not from under the finger.
            return [make(.burst, 36, duration: 1.1, reach: 150)]
            #else
            return [make(.pop, 18, duration: 0.9, reach: 110)]
            #endif
        case .exercise:
            return [make(.burst, 45, duration: 1.3, reach: 180)]
        case .goal:
            return [make(.burst, 60, colors: PixelConfetti.golden, duration: 1.5, reach: 220),
                    make(.pop, 24, colors: PixelConfetti.golden, duration: 1.1, delay: 0.2, reach: 140, salt: 1)]
        case .workout:
            return [make(.burst, 60, duration: 1.4, reach: 220),
                    make(.rain, 140, duration: 2.6, delay: 0.15, reach: 0, salt: 1)]
        }
    }
}

/// A big pixel check mark that pops in, holds and blinks out.
struct PixelCheck: View {
    var color = Color.green
    var pixel: CGFloat = 6

    static let duration = 0.9
    private static let fps = 24.0
    private static let rows = [
        ".........##",
        "........###",
        ".......###.",
        "##....###..",
        "###..###...",
        ".######....",
        "..####.....",
        "...##......",
    ]
    private static let cells: [(x: Int, y: Int)] = rows.enumerated().flatMap { y, row in
        row.enumerated().compactMap { x, character in character == "#" ? (x, y) : nil }
    }

    @State private var start = Date()
    @State private var finished = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / Self.fps, paused: finished)) { context in
            Canvas { canvas, area in
                let frame = Int(context.date.timeIntervalSince(start) * Self.fps)
                let t = Double(frame) / Self.fps
                guard t < Self.duration, !finished else { return }
                // With Reduce Motion it just shows and goes; otherwise it pops in a frame at a time and blinks out.
                if !reduceMotion, t > Self.duration - 0.3, frame / 2 % 2 == 1 { return }
                let side = reduceMotion ? pixel : frame < 2 ? pixel * 0.5 : frame < 4 ? pixel * 1.2 : pixel
                draw(&canvas, area: area, side: side)
            }
        }
        .frame(width: pixel * 14, height: pixel * 11)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            try? await Task.sleep(for: .seconds(Self.duration))
            finished = true
        }
    }

    private func draw(_ canvas: inout GraphicsContext, area: CGSize, side: CGFloat) {
        let left = (area.width - side * 11) / 2
        let top = (area.height - side * 8) / 2
        func rect(_ cell: (x: Int, y: Int)) -> CGRect {
            CGRect(x: left + CGFloat(cell.x) * side, y: top + CGFloat(cell.y) * side, width: side, height: side)
        }
        // A dark edge keeps it readable over whatever is behind it.
        var edge = Path(), fill = Path()
        for cell in Self.cells {
            edge.addRect(rect(cell).insetBy(dx: -side * 0.35, dy: -side * 0.35))
            fill.addRect(rect(cell).insetBy(dx: side * 0.12, dy: side * 0.12))
        }
        canvas.fill(edge, with: .color(.black.opacity(0.85)))
        canvas.fill(fill, with: .color(color))
    }
}

/// Remembers a view's on-screen frame without redrawing anything as it scrolls.
final class FrameBox {
    var frame = CGRect.zero
    var centre: CGPoint? { frame == .zero ? nil : CGPoint(x: frame.midX, y: frame.midY) }
}

extension View {
    func trackFrame(in box: FrameBox) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.frame = $0 }
    }
}
