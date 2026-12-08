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
- **Templates** live on the iPhone and sync to the watch (WatchConnectivity application context).
- **Watch workout**: turn the Digital Crown for weight, +/- reps, tap **Log Set**; 90s rest timer + haptic.
  On finish the watch queues the session to the phone (`transferUserInfo`).
- **Storage**: SQLite (`Shared/Database.swift`, `wristset.sqlite` in Application Support). A stopgap until a
  long-term solution is chosen.
- **Apple Health** is not integrated for now, so there is no heart rate and no live workout session on the watch.

## Not yet done / ideas
Active-workout draft recovery after app kill, per-exercise PRs,
iCloud sync, watch complications, Apple Health.
