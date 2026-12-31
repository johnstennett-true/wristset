import { z } from "zod";

// What the iPhone app sends. Swift side: Wristset/AgentExport.swift. Both are tested against test/export.json.
// Weights are in kg, like the app's database. Times are ISO 8601 in UTC.

/** Food names from the databases can be long. Cut them rather than refuse the whole export. */
const text = z.string().transform((s) => s.slice(0, 200));
const time = z.iso.datetime();

function isTimeZone(name: string): boolean {
  try {
    new Intl.DateTimeFormat("en", { timeZone: name });
    return true;
  } catch {
    return false;
  }
}

export const Export = z.object({
  wristsetExport: z.literal(1),
  exportedAt: time,
  timeZone: z.string().refine(isTimeZone, "Unknown time zone"),
  unit: z.enum(["kg", "lb"]),
  streak: z.object({ current: z.int(), best: z.int() }),
  /** Newest first. */
  workouts: z.array(
    z.object({
      name: text,
      start: time,
      end: time.optional(),
      sets: z.array(z.object({ exercise: text, reps: z.int(), weightKg: z.number() })),
    }),
  ),
  templates: z.array(
    z.object({
      name: text,
      exercises: z.array(z.object({ name: text, sets: z.int(), reps: z.int(), weightKg: z.number() })),
    }),
  ),
  /** Weekdays without an entry are rest days. */
  schedule: z.array(z.object({ weekday: z.int().min(1).max(7), template: text })),
  goals: z.array(
    z.object({
      kind: z.enum(["lift", "bodyWeight", "calories", "protein", "weeklyWorkouts", "custom"]),
      name: text,
      /** Kilograms for lifts and body weight. */
      target: z.number(),
      current: z.number(),
      /** Custom goals only. */
      unit: text.optional(),
    }),
  ),
  /** Left out unless the person also shares food and body weight. Newest first. */
  weighIns: z.array(z.object({ at: time, kg: z.number() })).optional(),
  food: z
    .array(
      z.object({
        at: time,
        meal: text,
        name: text,
        servings: z.number(),
        /** Totals for what was eaten, not per serving. */
        calories: z.number(),
        protein: z.number(),
        carbs: z.number(),
        fat: z.number(),
      }),
    )
    .optional(),
});

export type Export = z.infer<typeof Export>;
