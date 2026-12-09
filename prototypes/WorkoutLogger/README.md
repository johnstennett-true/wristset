# Workout Logger (iPhone + Apple Watch)

SwiftUI iOS 17+ app with a watchOS 10+ companion. Create workout templates, log sets on iPhone or
wrist-only on Apple Watch, and sync workouts to Apple Health. **All data lives in SQLite.**

## Build (needs a Mac with Xcode 15+)
1. `brew install xcodegen`
2. Edit `project.yml`: set `DEVELOPMENT_TEAM`; replace `com.example` bundle IDs and the app group
   `group.com.example.workoutlogger` (also in `Shared/Database.swift` → `AppGroup.id`).
   The watch ID must stay `<iOS ID>.watchkitapp`; keep `WKCompanionAppBundleIdentifier` equal to the iOS ID.
3. `xcodegen generate && open WorkoutLogger.xcodeproj`
4. Run on a paired iPhone + Watch (HealthKit/heart rate need real hardware). Unit tests: ⌘U on `WorkoutLoggerTests`.

## Storage (SQLite)
`Shared/Database.swift` is a small wrapper over the system `libsqlite3` (WAL, foreign keys, versioned
migrations via `PRAGMA user_version` — append new migrations, never edit old ones). `Shared/Repository.swift`
holds every query. Tables: `templates`, `template_exercises`, `sessions`, `session_exercises`, `sets`, `settings`.
- Each logged set is written the moment you tap ✓ — an in-progress workout is a `sessions` row with
  `is_draft = 1`, so killing the app loses nothing and the workout re-opens on next launch (phone and watch).
- Finished watch workouts are stored on the watch (`synced = 0`) and re-sent to the phone until delivery is confirmed;
  the phone ignores duplicates by id.
- Settings → export CSV, or back up the whole database file (share to iCloud Drive / Files).

## Features
- **iPhone**: templates, live workout logging, history, kg/lb, Apple Health write, energy estimate
  (5 METs × body mass × time; body mass from Health, else Settings), **Progress tab** (Swift Charts: weekly volume,
  estimated-1RM trend, heaviest / best e1RM / best volume), **PR alert** when a workout beats a previous best e1RM,
  delete a workout from the app and optionally from Apple Health.
- **Watch**: Digital Crown weight, +/- reps, Log Set, 90 s rest timer, haptics, live heart rate, undo, real
  `HKWorkoutSession` (energy and avg HR recorded), saves to Health itself (flagged so the phone never duplicates it).
- **Complication** (accessory circular / rectangular / corner / inline): workouts this week + last workout,
  read from the watch's SQLite file via an App Group.

## Known limits
- Not compiled in the authoring environment (Linux, no Xcode): expect to fix a few compiler errors on first build.
  The SQL/schema was executed and checked against a real SQLite engine; the Swift was reviewed by hand.
- No true multi-device cloud sync (CloudKit). Backup/export is manual via the share sheet.
- HealthKit only lets an app delete data it wrote; deleting a watch-saved workout from the phone is best-effort.
- Watch resume starts a fresh HealthKit session for the remainder (heart-rate gap while the app was down).
