import SwiftUI

/// The app uses system colors, materials and SF Symbols. The only brand color is the tint.
enum Theme {
    #if os(watchOS)
    // watchOS is always dark and ignores light/dark asset variants.
    static let accent = Color(red: 229 / 255, green: 103 / 255, blue: 122 / 255)
    #else
    /// University of Arkansas "Razorback Red" (PMS 201), lighter in dark mode.
    static let accent = Color("AccentColor")
    #endif
}
