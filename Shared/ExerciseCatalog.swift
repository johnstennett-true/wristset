import Foundation

enum MuscleGroup: String, CaseIterable, Identifiable {
    case chest = "Chest", back = "Back", shoulders = "Shoulders", arms = "Arms", legs = "Legs"
    case glutes = "Glutes", core = "Core", fullBody = "Full Body", cardio = "Cardio", other = "Other"
    var id: String { rawValue }
}

/// A selectable exercise. The name identifies it, so the same movement is tracked together over time.
struct Exercise: Identifiable, Hashable {
    let name: String
    let group: MuscleGroup
    let equipment: String
    var isCustom = false
    var id: String { name }

    /// Every word typed must appear in the name, muscle group or equipment.
    func matches(_ search: String) -> Bool {
        let haystack = "\(name) \(group.rawValue) \(equipment)"
        return search.split(separator: " ").allSatisfy { haystack.localizedStandardContains($0) }
    }
}

/// The exercises that ship with the app, written to the database when it is created or upgraded.
/// To add more later, insert them in a new database migration step.
enum ExerciseCatalog {
    static var all: [Exercise] {
        groups.flatMap { group, entries in
            entries.flatMap { equipment, names in
                names.map { Exercise(name: $0, group: group, equipment: equipment) }
            }
        }
    }

    private static let groups: [(MuscleGroup, [(String, [String])])] = [
        (.chest, [
            ("Barbell", ["Bench Press", "Incline Bench Press", "Decline Bench Press"]),
            ("Dumbbell", ["Dumbbell Bench Press", "Incline Dumbbell Press", "Decline Dumbbell Press",
                          "Dumbbell Fly", "Incline Dumbbell Fly", "Dumbbell Pullover"]),
            ("Machine", ["Machine Chest Press", "Incline Machine Press", "Pec Deck", "Smith Machine Bench Press"]),
            ("Cable", ["Cable Crossover", "Low to High Cable Fly", "High to Low Cable Fly"]),
            ("Bodyweight", ["Push-Up", "Incline Push-Up", "Decline Push-Up", "Chest Dip"]),
        ]),
        (.back, [
            ("Barbell", ["Deadlift", "Barbell Row", "Pendlay Row", "T-Bar Row", "Rack Pull", "Barbell Shrug"]),
            ("Dumbbell", ["Dumbbell Row", "Chest-Supported Dumbbell Row", "Dumbbell Shrug"]),
            ("Machine", ["Machine Row", "Assisted Pull-Up", "Machine Pullover", "Back Extension"]),
            ("Cable", ["Lat Pulldown", "Close-Grip Lat Pulldown", "Seated Cable Row", "Straight-Arm Pulldown",
                       "Single-Arm Cable Row"]),
            ("Bodyweight", ["Pull-Up", "Chin-Up", "Neutral-Grip Pull-Up", "Inverted Row"]),
        ]),
        (.shoulders, [
            ("Barbell", ["Overhead Press", "Push Press", "Seated Barbell Shoulder Press", "Upright Row"]),
            ("Dumbbell", ["Dumbbell Shoulder Press", "Arnold Press", "Lateral Raise", "Front Raise",
                          "Rear Delt Fly"]),
            ("Machine", ["Machine Shoulder Press", "Reverse Pec Deck", "Machine Lateral Raise"]),
            ("Cable", ["Cable Lateral Raise", "Cable Front Raise", "Face Pull"]),
            ("Bodyweight", ["Pike Push-Up", "Handstand Push-Up"]),
        ]),
        (.arms, [
            ("Barbell", ["Barbell Curl", "EZ-Bar Curl", "Preacher Curl", "Reverse Curl", "Close-Grip Bench Press",
                         "Skull Crusher", "Wrist Curl"]),
            ("Dumbbell", ["Dumbbell Curl", "Hammer Curl", "Incline Dumbbell Curl", "Concentration Curl",
                          "Overhead Triceps Extension", "Triceps Kickback"]),
            ("Machine", ["Machine Biceps Curl", "Machine Triceps Extension"]),
            ("Cable", ["Cable Curl", "Triceps Pushdown", "Rope Pushdown", "Cable Overhead Extension"]),
            ("Bodyweight", ["Triceps Dip", "Bench Dip", "Diamond Push-Up"]),
        ]),
        (.legs, [
            ("Barbell", ["Back Squat", "Front Squat", "Box Squat", "Pause Squat", "Romanian Deadlift",
                         "Stiff-Leg Deadlift", "Barbell Lunge", "Standing Calf Raise"]),
            ("Dumbbell", ["Goblet Squat", "Dumbbell Lunge", "Walking Lunge", "Reverse Lunge",
                          "Bulgarian Split Squat", "Step-Up", "Dumbbell Romanian Deadlift"]),
            ("Machine", ["Leg Press", "Hack Squat", "Smith Machine Squat", "Leg Extension", "Lying Leg Curl",
                         "Seated Leg Curl", "Seated Calf Raise", "Leg Press Calf Raise", "Hip Adduction"]),
            ("Bodyweight", ["Bodyweight Squat", "Jump Squat", "Pistol Squat", "Nordic Curl", "Wall Sit"]),
        ]),
        (.glutes, [
            ("Barbell", ["Hip Thrust", "Barbell Glute Bridge", "Sumo Deadlift", "Good Morning"]),
            ("Dumbbell", ["Dumbbell Hip Thrust", "Curtsy Lunge"]),
            ("Machine", ["Machine Hip Thrust", "Hip Abduction", "Glute Kickback Machine"]),
            ("Cable", ["Cable Kickback", "Cable Pull-Through"]),
            ("Bodyweight", ["Glute Bridge", "Single-Leg Glute Bridge"]),
        ]),
        (.core, [
            ("Bodyweight", ["Plank", "Side Plank", "Crunch", "Sit-Up", "Bicycle Crunch", "Lying Leg Raise",
                            "Hanging Leg Raise", "Hanging Knee Raise", "Russian Twist", "Dead Bug", "Bird Dog",
                            "Mountain Climber", "V-Up", "Hollow Hold"]),
            ("Cable", ["Cable Crunch", "Pallof Press", "Cable Woodchop"]),
            ("Machine", ["Machine Crunch"]),
            ("Other", ["Ab Wheel Rollout"]),
        ]),
        (.fullBody, [
            ("Barbell", ["Power Clean", "Hang Clean", "Clean and Jerk", "Snatch", "Thruster", "Trap Bar Deadlift"]),
            ("Kettlebell", ["Kettlebell Swing", "Turkish Get-Up", "Kettlebell Clean and Press"]),
            ("Bodyweight", ["Burpee", "Bear Crawl"]),
            ("Other", ["Farmer's Carry", "Sled Push", "Sled Pull", "Battle Ropes", "Wall Ball", "Box Jump"]),
        ]),
        (.cardio, [
            ("Machine", ["Treadmill Run", "Stationary Bike", "Rowing Machine", "Elliptical", "Stair Climber",
                         "Ski Erg", "Assault Bike"]),
            ("Other", ["Outdoor Run", "Cycling", "Swimming", "Jump Rope", "Walking"]),
        ]),
    ]
}
