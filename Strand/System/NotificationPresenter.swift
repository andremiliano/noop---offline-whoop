import Foundation
import UserNotifications

/// Foreground presentation delegate for the app's local notifications (wind-down nudge, smart-alarm
/// backup, battery/illness alerts).
///
/// Without a `UNUserNotificationCenterDelegate`, iOS/macOS suppress a notification's banner while the
/// app is in the FOREGROUND (the default). A user testing a reminder with the app open would see
/// nothing and conclude notifications are broken. Returning banner + sound + list here makes them
/// visible whether the app is open or not — matching what the user expects from a reminder.
///
/// Cross-platform (iOS + macOS). Register once at launch:
/// `UNUserNotificationCenter.current().delegate = NotificationPresenter.shared`.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {

    static let shared = NotificationPresenter()

    private override init() { super.init() }

    /// K5: wired by the app root (`StrandApp` on macOS, `StrandiOSApp` on iOS) at launch to route a
    /// tapped scheduled morning-brief notification to the Coach screen via `NavRouter.openCoach()`. nil
    /// is a safe no-op (the tap is simply not routed) rather than a crash if this ever fires before the
    /// root has wired it.
    var onCoachBriefTapped: (() -> Void)?
    /// A tap on the notification of an automatic workout, or on one of its buttons. The buttons work with the app
    /// in the background, so this is awaited before iOS is told the answer was handled.
    var onAutoWorkoutAnswer: ((AutoWorkoutNotifier.Answer) async -> Void)?

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // A workout added while the app is open shows in Today's own banner: the list entry is enough.
        let auto = notification.request.content.categoryIdentifier.hasPrefix(AutoWorkoutNotifier.categoryPrefix)
        completionHandler(auto ? [.list] : [.banner, .sound, .list])
    }

    /// Handle a tap on a delivered notification. The scheduled morning brief (K5) and an automatic workout route
    /// somewhere; every other notification (wind-down, smart-alarm, battery/illness) just opens the app
    /// to wherever it was, matching the pre-K5 behaviour.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.notification.request.content.categoryIdentifier == CoachBriefScheduler.notificationCategoryId {
            onCoachBriefTapped?()
        }
        let content = response.notification.request.content
        if content.categoryIdentifier.hasPrefix(AutoWorkoutNotifier.categoryPrefix),
           response.actionIdentifier != UNNotificationDismissActionIdentifier {
            let answer = AutoWorkoutNotifier.answer(action: response.actionIdentifier,
                                                    start: content.userInfo[AutoWorkoutNotifier.startKey] as? Int)
            Task { @MainActor in
                await onAutoWorkoutAnswer?(answer)
                completionHandler()
            }
            return
        }
        completionHandler()
    }
}
