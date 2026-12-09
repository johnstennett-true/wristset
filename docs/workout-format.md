# Wristset workout format (v1)

Wristset imports workouts from JSON. Anything that can produce this — Claude, a script, a friend, a Shortcut — can hand workouts to the app. Nothing is saved until the user taps **Add** on a preview screen.

## Example

```json
{
  "wristset": 1,
  "unit": "lb",
  "workouts": [
    {
      "name": "Push Day",
      "exercises": [
        { "name": "Bench Press", "sets": 4, "reps": 6, "weight": 135 },
        { "name": "Incline Dumbbell Press", "sets": 3, "reps": 10, "weight": 50 },
        { "name": "Triceps Pushdown", "sets": 3, "reps": 12 }
      ]
    }
  ]
}
```

## Fields

| Field | Required | Notes |
| --- | --- | --- |
| `wristset` | yes | Format version. Currently `1`. Newer files are refused by older apps. |
| `unit` | no | `"kg"` (default) or `"lb"`. Applies to every `weight` in the file. |
| `workouts` | yes | 1–50 workouts. |
| `workouts[].name` | yes | Up to 60 characters. If a template with that name exists, a number is added ("Push Day 2"). |
| `workouts[].exercises` | yes | Up to 40, in order. |
| `exercises[].name` | yes | Matched to the exercise library ignoring case, punctuation and a trailing "s" ("push ups" → "Push-Up"). Unknown names are added as custom exercises. |
| `exercises[].sets` | no | Default 3. Clamped to 1–20. |
| `exercises[].reps` | no | Default 8. Clamped to 1–100. |
| `exercises[].weight` | no | Starting weight in `unit`. Default 0. |
| `exercises[].group` | no | Muscle group (`Chest`, `Back`, `Shoulders`, `Arms`, `Legs`, `Glutes`, `Core`, `Full Body`, `Cardio`, `Other`) for an exercise that isn't in the library. Default `Other`. |

Files over 256 KB are refused. Out-of-range values are adjusted and listed on the preview screen.

## Ways to deliver it

- **Link:** `wristset://import?data=<base64url JSON>` (best for tools) or `wristset://import?json=<percent-encoded JSON>`.
- **File:** open a `.json` file with Wristset (share sheet, Files, AirDrop).
- **Clipboard:** Workouts → **Paste Workout from Clipboard**.

The exercise library is in `Shared/ExerciseCatalog.swift`; the importer is `Shared/WorkoutImport.swift`.
