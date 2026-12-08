import SwiftUI

enum Theme {
    #if os(watchOS)
    // watchOS is always dark and ignores light/dark asset variants.
    static let card = Color(white: 0.13)
    static let accent = Color(red: 229 / 255, green: 103 / 255, blue: 122 / 255)
    #else
    static let canvas = Color("Canvas")
    static let card = Color("Card")
    static let accent = Color("AccentColor")
    #endif
    static let success = Color(red: 0.13, green: 0.75, blue: 0.45)

    /// University of Arkansas "Razorback Red" (PMS 201).
    static let razorbackRed = Color(red: 157 / 255, green: 34 / 255, blue: 53 / 255)
    static let cardinal = LinearGradient(
        colors: [Color(red: 190 / 255, green: 45 / 255, blue: 67 / 255), razorbackRed,
                 Color(red: 92 / 255, green: 15 / 255, blue: 29 / 255)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// Phosphor icons (MIT, see Licenses/). Only the ones the app uses are bundled in Assets.xcassets.
enum Icon: String {
    case barbell = "barbell-duotone", barbellFill = "barbell-fill"
    case play = "play-fill", plus = "plus-bold", minus = "minus-bold", check = "check-bold"
    case history = "clock-counter-clockwise-fill", gear = "gear-six-fill"
    case heart = "heart-fill", heartbeat = "heartbeat-fill"
    case fire = "fire-duotone", fireFill = "fire-fill", lightning = "lightning-fill"
    case timer = "timer-duotone", trophy = "trophy-duotone", flag = "flag-checkered-fill"
    case trash = "trash-duotone", pencil = "pencil-simple-duotone", more = "dots-three-bold"
    case previous = "caret-left-bold", next = "caret-right-bold", undo = "arrow-counter-clockwise-bold"
    case calendar = "calendar-blank-duotone", stack = "stack-duotone", repeats = "repeat-bold"
    case scales = "scales-duotone", watch = "watch-duotone", chart = "chart-bar-duotone"

    var image: Image { Image(rawValue) }
}

struct IconView: View {
    let icon: Icon
    var size: CGFloat = 20

    init(_ icon: Icon, size: CGFloat = 20) {
        self.icon = icon
        self.size = size
    }

    var body: some View {
        icon.image.renderingMode(.template).resizable().scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// White icon on a gradient rounded square.
struct IconBadge: View {
    let icon: Icon
    var size: CGFloat = 44

    var body: some View {
        IconView(icon, size: size * 0.58)
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Theme.cardinal, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
    }
}
