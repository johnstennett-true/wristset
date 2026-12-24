import Foundation

/// A heart rate reading from the Watch.
struct HeartRate: Equatable {
    var bpm: Double
    var date: Date

    /// Readings arrive every few seconds during a workout. After this long without one, the sensor has lost
    /// contact and the old number would mislead.
    static let lifetime: TimeInterval = 60

    /// The whole number to show at `date`, or nil once the reading is too old.
    func display(at date: Date) -> Int? {
        date.timeIntervalSince(self.date) < Self.lifetime ? Int(bpm.rounded()) : nil
    }
}
