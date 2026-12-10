import SwiftUI
import UIKit

/// Celebrations get their own window, so open sheets, alerts and full-screen covers can't hide them.
@MainActor
enum CelebrationWindow {
    private static var window: UIWindow?
    private static weak var previousKey: UIWindow?

    static var isShowing: Bool { window != nil }

    /// Returns false if there is no scene on screen to show it in.
    static func show(_ event: StreakEvent, week: [WeekDayStatus], onDismiss: @escaping () -> Void) -> Bool {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return false }

        let close = {
            window?.isHidden = true
            window = nil
            previousKey?.makeKey()
            onDismiss()
        }
        let content: AnyView
        let interactive: Bool
        switch event {
        case .tick(let count):
            content = AnyView(DailyTickBanner(count: count, week: week, onDone: close))
            interactive = false
        case .milestone(let milestone, let count):
            content = AnyView(MilestoneView(milestone: milestone, count: count, week: week, onDone: close))
            interactive = true
        }

        let new = UIWindow(windowScene: scene)
        new.windowLevel = .alert + 1
        new.overrideUserInterfaceStyle = scene.keyWindow?.overrideUserInterfaceStyle ?? .unspecified
        let host = UIHostingController(rootView: content.tint(Theme.accent))
        host.view.backgroundColor = .clear
        new.rootViewController = host
        // The banner lets every touch through to the app underneath.
        new.isUserInteractionEnabled = interactive
        previousKey = scene.keyWindow
        window = new
        if interactive { new.makeKeyAndVisible() } else { new.isHidden = false }
        return true
    }
}
