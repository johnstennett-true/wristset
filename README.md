<div align="center">

```
██╗    ██╗██████╗ ██╗███████╗████████╗███████╗███████╗████████╗
██║    ██║██╔══██╗██║██╔════╝╚══██╔══╝██╔════╝██╔════╝╚══██╔══╝
██║ █╗ ██║██████╔╝██║███████╗   ██║   ███████╗█████╗     ██║
██║███╗██║██╔══██╗██║╚════██║   ██║   ╚════██║██╔══╝     ██║
╚███╔███╔╝██║  ██║██║███████║   ██║   ███████║███████╗   ██║
 ╚══╝╚══╝ ╚═╝  ╚═╝╚═╝╚══════╝   ╚═╝   ╚══════╝╚══════╝   ╚═╝
```

**Start a workout on your iPhone. Log every set from your wrist.**

[![Build](https://img.shields.io/github/check-runs/johnstennett-true/wristset/main?style=for-the-badge&logo=xcode&logoColor=white&label=build&nameFilter=Wristset%20%7C%20Default%20%7C%20Archive%20-%20iOS)](https://github.com/johnstennett-true/wristset/commits/main)
[![Tests](https://img.shields.io/github/check-runs/johnstennett-true/wristset/main?style=for-the-badge&logo=xcode&logoColor=white&label=tests&nameFilter=Wristset%20%7C%20Default%20%7C%20Test%20-%20iOS)](https://github.com/johnstennett-true/wristset/commits/main)
[![Version](https://img.shields.io/badge/version-1.0%20(4)-9D2235?style=for-the-badge)](#roadmap)
[![TestFlight public beta](https://img.shields.io/badge/TestFlight-public%20beta-0D96F6?style=for-the-badge&logo=apple&logoColor=white)](https://testflight.apple.com/join/qjmFVggF)

[![Swift](https://img.shields.io/badge/Swift-5.9-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org)
[![iOS](https://img.shields.io/badge/iOS-17%2B-000000?style=flat-square&logo=apple&logoColor=white)](#build)
[![watchOS](https://img.shields.io/badge/watchOS-10%2B-000000?style=flat-square&logo=apple&logoColor=white)](#build)
[![SwiftUI](https://img.shields.io/badge/SwiftUI-native-0A84FF?style=flat-square&logo=swift&logoColor=white)](#design)
[![SQLite](https://img.shields.io/badge/storage-SQLite-003B57?style=flat-square&logo=sqlite&logoColor=white)](#how-it-works)
[![Dependencies](https://img.shields.io/badge/dependencies-none-brightgreen?style=flat-square)](#build)
[![Status](https://img.shields.io/badge/status-in%20development-orange?style=flat-square)](#roadmap)

</div>

---

## Overview

Wristset is a native workout logger for iPhone and Apple Watch. Build templates, start a workout on your
phone, and it opens on your watch so you can log sets without touching your phone. Everything is stored
on-device, and there is no account. If you choose to share with AI agents, a copy goes to the
[Wristset server](server/README.md) until you turn sharing off. Optional food searches send the text you type to
[USDA FoodData Central](https://fdc.nal.usda.gov) or, as a backup, [Open Food Facts](https://world.openfoodfacts.org).
Barcode lookups send the scanned product code to Open Food Facts.

## Features

| | |
|---|---|
| **Live two-device workouts** | Start on iPhone and the Watch opens the same session. Sets logged on either show up on both. |
| **Workout Live Activity** | See elapsed time, the next exercise, and set count on the Lock Screen and Dynamic Island during a workout. |
| **Home Screen widgets** | Glance at weekly training consistency, the next planned workout, recent volume, and progress on a selected lift. |
| **Exercise library** | Searchable catalog of common exercises in SQLite, so history is tracked consistently by name. |
| **Templates** | Build reusable workouts and sync them to the watch. |
| **Weekly schedule** | Plan a workout or rest day for each weekday. Today's workout is one tap away on both devices. |
| **Workout reminders** | An optional notification on planned days, skipped once you've trained. Scheduled on the iPhone, with no server. |
| **Wrist-first logging** | Pages instead of scrolling. The first has the current set: Digital Crown or +/- for weight, +/- for reps, one tap to log. Between sets it shows only the 90s rest timer, with a haptic when it ends. |
| **Heart rate and duration** | One swipe away during a workout on the Watch. |
| **History and stats** | Weekly volume chart and month-grouped history. |
| **Daily streak** | Finish a workout or log food to count the day. Rest days and US federal holidays don't break it. Animated celebrations and haptics on both devices. |
| **Calorie tracker** | Search or scan packaged food barcodes, save foods and ingredient-based meals to My Foods, plan meals by day, and track calories and macros against a daily goal. |
| **AI agents** | Optional and off by default. Let Claude or another MCP agent read your workouts, and food and body weight if you add them. |
| **Apple look and feel** | System lists, SF Symbols, light and dark mode, Razorback cardinal accent. |

## Build

Requires a Mac with Xcode 15+.

```bash
brew install xcodegen
xcodegen generate
open Wristset.xcodeproj
```

Then run the `Wristset` scheme on a paired iPhone and Watch.

Workout Live Activities require Live Activities to be enabled for Wristset in iOS Settings.
Home Screen widgets share a compact workout summary through the `group.net.truelabsllc.wristset` App Group. Enable
App Groups for both the iOS app and widget extension identifiers in the Apple Developer portal before signing.

Food search uses a free [USDA FoodData Central key](https://fdc.nal.usda.gov/api-key-signup). Put it in
`Config/Secrets.xcconfig`, which git ignores, then build:

```bash
echo 'USDA_API_KEY = your-key' > Config/Secrets.xcconfig
```

Without that file the app builds as usual and searches Open Food Facts only. CI writes the same file from a secret
named `USDA_API_KEY`: an Xcode Cloud workflow environment variable (marked secret), or the Codemagic `ios_signing`
group.

### Crash reporting and active users

The iPhone app uses Firebase Crashlytics for crash reports and Google Analytics for active-user metrics. To enable
them:

1. Create a Firebase project with Google Analytics enabled, then register an iOS app with bundle ID
   `net.truelabsllc.wristset`.
2. Download its `GoogleService-Info.plist` into `Wristset/`. This file is git-ignored; do not commit it.
3. Run `xcodegen generate` again and build the app. Without the plist, the app still launches but Firebase is not
   initialized.

The app's build phase uploads dSYM symbols for readable Crashlytics reports when the plist is present. For CI
builds, the Xcode Cloud post-clone script reads the plist from the `FIREBASE_IOS_PLIST_BASE64` secret environment
variable. It accepts either the raw XML contents of `GoogleService-Info.plist` or a one-line base64 value (generated
with `base64 < Wristset/GoogleService-Info.plist | tr -d '\n' | pbcopy`). Add the value as a **Secret** environment
variable to each Xcode Cloud workflow that should enable Firebase. Workflows without it still build, but Firebase is
disabled.

Swift package pins are tracked in `Config/Package.resolved` and copied into the generated Xcode project for Xcode
Cloud, where automatic dependency resolution is disabled. After changing package dependencies, run
`xcodebuild -resolvePackageDependencies -project Wristset.xcodeproj -scheme Wristset`, then copy the generated
`Wristset.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` to `Config/Package.resolved`.

Review the app's privacy disclosures before releasing; do not add workout, nutrition, or health details to analytics
events.

`project.yml` signs with the TrueLabs LLC team (`net.truelabsllc.wristset`). To use another team, change
`DEVELOPMENT_TEAM` and the bundle IDs. The watch ID must stay `<iOS ID>.watchkitapp`; also update
`WKCompanionAppBundleIdentifier`.

## CI and releases

[`codemagic.yaml`](codemagic.yaml) runs on Codemagic. Pull requests into `main` get an unsigned compile check.
Pushing a tag such as `v1.0.0` builds, signs and uploads to TestFlight, using the tag as the version. One-time
setup is listed at the top of that file.

## Design

Follows Apple's system look: standard lists, system colors, SF Symbols, and light and dark mode
(Settings → Appearance). The one brand color is Razorback cardinal `#9D2235`, used as the tint.

## How it works

```
 iPhone                                   Apple Watch
┌──────────────────────┐   start     ┌──────────────────────┐
│ Templates · Library  │ ──────────▶ │ Live workout         │
│ History · Settings   │             │ Crown · Log Set      │
│                      │ ◀─────────▶ │ Rest timer · Haptic  │
│                      │             │ Heart rate           │
│ SQLite               │  sets sync  │                      │
└──────────────────────┘             └──────────────────────┘
```

- **Exercise library** ships as a SQLite table (`Shared/ExerciseCatalog.swift`). Search it when building a
  template or mid-workout, or add your own.
- **Weekly schedule**: plan a template or a rest day for each weekday. The Workouts screen shows the week, and the
  Watch shows today's workout at the top of its list.
- **Nutrition**: food search tries [USDA FoodData Central](https://fdc.nal.usda.gov) first (public domain, includes
  branded foods and FNDDS survey foods with common serving measures) and falls back to
  [Open Food Facts](https://world.openfoodfacts.org) when the build has no key, USDA is unreachable or rate limited,
  or it finds nothing. Restaurant-specific menu items are not guaranteed to be in either free database. Logged foods
  are copied into the entry, so
  history never changes if a food does. Custom foods and meals made from My Foods ingredients are reusable in the diary
  and the day-by-day meal plan. Barcode scans look up packaged products in Open Food Facts; unknown products can still
  be searched by name or entered manually. Planned items stay separate from eaten totals until logged. Search lives in
  `Wristset/FoodSearch.swift`. Set the daily goal in Settings.
- **Reminders** are local notifications for the next 28 days (`Wristset/ReminderScheduler.swift`), rebuilt when the
  schedule or history changes and whenever the app opens.
- **Templates** live on the iPhone and sync to the watch over WatchConnectivity.
- **Live workouts**: starting on the iPhone opens the same workout on the Watch (`startWatchApp`). Merge rules
  are in `Shared/LiveWorkout.swift`; data travels over HealthKit workout mirroring and WatchConnectivity.
- **Streak**: the rules are pure functions in `Shared/Streak.swift`. Each item's calendar day and each schedule change
  are saved, so time zones and later edits don't rewrite the past. Holidays come from `Shared/Holidays.swift` and act
  like rest days: they never break a streak, and only count if something is logged. The iPhone sends the Watch a
  summary. In debug builds, launch with `-streakDemo 30` to preview a celebration.
- **Watch workout pages**: swipe sideways between the set or rest timer, heart rate and duration, and the controls
  (undo, finish, discard). The Digital Crown is kept for the weight. Rest follows the newest set, wherever it was logged.
- **Apple Health**: saves workouts. The Watch also asks to read heart rate, to show it during a workout and keep it with
  the saved workout. Nothing else is read, and without that permission everything else still works.
- **AI agents**: with sharing on, the iPhone sends a copy of its data to an MCP server (`Wristset/AgentAccess.swift`,
  [`server/`](server/README.md)). The feature is hidden until `AGENT_SERVER_HOST` is set in `Config/Wristset.xcconfig`.
- **Storage**: SQLite (`Shared/Database.swift`, `wristset.sqlite` in Application Support).

## Roadmap

- [x] CI builds with Xcode Cloud
- [ ] TestFlight release
- [x] Barcode scanning for packaged foods
- [ ] Per-exercise personal records
- [ ] iCloud sync
- [ ] Watch complications
- [x] Heart rate

---

<div align="center">
<sub>Built by TrueLabs LLC</sub>
</div>
