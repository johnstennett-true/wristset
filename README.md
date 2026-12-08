# Workout Logger (iPhone + Apple Watch)

SwiftUI iOS 17+ app with a watchOS 10+ companion. Create workout templates, log sets on iPhone or
wrist-only on Apple Watch, and write workouts to Apple Health.

## Build (needs a Mac with Xcode 15+)
1. `brew install xcodegen`
2. Edit `project.yml`: set `DEVELOPMENT_TEAM` and change `com.example` bundle IDs
   (the watch ID must stay `<iOS ID>.watchkitapp`; also update `WKCompanionAppBundleIdentifier`).
3. `xcodegen generate && open WorkoutLogger.xcodeproj`
4. Run the `WorkoutLogger` scheme on a paired iPhone + Watch (HealthKit & Watch sensors need real hardware).

## How it works
- **Templates** live on the iPhone and sync to the watch (WatchConnectivity application context).
- **Watch workout**: starts an `HKWorkoutSession` (heart rate, keeps app active). Turn the Digital Crown
  for weight, +/- reps, tap **Log Set**; 90s rest timer + haptic. On finish the watch saves the HKWorkout
  to Health and queues the session to the phone (`transferUserInfo`), flagged `savedToHealth` so the
  phone never double-writes.
- **iPhone workout**: logs sets, then writes an HKWorkout (strength training) via `HKWorkoutBuilder`.
- Data is stored as JSON in Application Support (`Shared/WorkoutStore.swift`).

## Not yet done / ideas
Active-workout draft recovery after app kill, energy-burned estimate for phone workouts, charts/PRs,
iCloud sync, watch complications, Health deletion when deleting history.
