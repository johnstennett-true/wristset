import CoreHaptics
import UIKit

/// The feel of a milestone: a rising rumble, a hit, ticks that slow with the count, then a double thud.
@MainActor
final class StreakHaptics {
    /// When the flame lands, and how long the number then takes to count up. The animation uses these too.
    static let slam = 0.55
    static let countDuration = 0.8

    private var engine: CHHapticEngine?

    func play() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return fallback() }
        do {
            let engine = try CHHapticEngine()
            engine.playsHapticsOnly = true
            try engine.start()
            try engine.makePlayer(with: Self.pattern()).start(atTime: CHHapticTimeImmediate)
            engine.notifyWhenPlayersFinished { _ in .stopEngine }
            self.engine = engine
        } catch {
            fallback()
        }
    }

    func stop() {
        engine?.stop()
        engine = nil
    }

    private func fallback() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private static func pattern() throws -> CHHapticPattern {
        func event(_ type: CHHapticEvent.EventType, at time: Double, _ intensity: Float, _ sharpness: Float,
                   duration: Double = 0) -> CHHapticEvent {
            CHHapticEvent(eventType: type, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ], relativeTime: time, duration: duration)
        }

        var events = [
            event(.hapticContinuous, at: 0, 0.8, 0.2, duration: slam),
            event(.hapticTransient, at: slam, 1, 0.9),
        ]
        for step in 1...10 {
            let progress = Double(step) / 10
            events.append(event(.hapticTransient, at: slam + 0.15 + countDuration * progress * progress, 0.4, 0.7))
        }
        let end = slam + 0.15 + countDuration
        events.append(event(.hapticTransient, at: end + 0.08, 1, 0.3))
        events.append(event(.hapticTransient, at: end + 0.2, 1, 0.2))

        // The rumble swells from a quarter strength up to the hit.
        let swell = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 0.25),
            .init(relativeTime: slam - 0.01, value: 1),
            .init(relativeTime: slam, value: 1),
        ], relativeTime: 0)
        return try CHHapticPattern(events: events, parameterCurves: [swell])
    }
}
