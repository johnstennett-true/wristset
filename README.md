# Wristset (iPhone + Apple Watch)

Workout app for simple iOS and Apple Watch: build workouts, store them locally on device, and track over time.

SwiftUI iOS 17+ app with a watchOS 10+ companion. Create workout templates, log sets on iPhone or
wrist-only on Apple Watch.

## Build (needs a Mac with Xcode 15+)
1. `brew install xcodegen`
2. `project.yml` signs with the TrueLabs LLC team (`net.truelabsllc.wristset`). To use another team, change
   `DEVELOPMENT_TEAM` and the bundle IDs (the watch ID must stay `<iOS ID>.watchkitapp`; also update
   `WKCompanionAppBundleIdentifier`).
3. `xcodegen generate && open Wristset.xcodeproj`
4. Run the `Wristset` scheme on a paired iPhone + Watch.

## Design
Razorback cardinal (#9D2235) theme with light and dark mode (Settings → Appearance). Icons are from [Phosphor](https://phosphoricons.com) (MIT); only the
ones in use are copied into `Shared/Assets.xcassets`.

## How it works
- **Exercise library**: common exercises ship in a SQLite table (`Shared/ExerciseCatalog.swift`). Search and
  pick them when building a template or during a workout, or create your own. History is tracked by name.
- **Weekly schedule**: plan a template or a rest day for each weekday. The main screen opens on today's workout,
  and any other day is one tap away. The Watch shows today's workout at the top of its list.
- **Templates** live on the iPhone and sync to the watch (WatchConnectivity application context).
- **Live workouts**: starting on the iPhone opens the same workout on the Watch (`startWatchApp`). Sets logged on
  either device appear on both, and finishing on either ends both. Merge rules are in `Shared/LiveWorkout.swift`;
  the data travels over HealthKit workout mirroring and WatchConnectivity.
- **Watch**: turn the Digital Crown for weight, +/- reps, tap **Log Set**; 90s rest timer + haptic.
- **Apple Health**: permission to save workouts only. Nothing is read.
- **Storage**: SQLite (`Shared/Database.swift`, `wristset.sqlite` in Application Support). A stopgap until a
  long-term solution is chosen.

## Not yet done / ideas
per-exercise PRs,
iCloud sync, watch complications, heart rate.
