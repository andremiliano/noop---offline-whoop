import Foundation
import UserNotifications

/// Tells the wearer that NOOP added a workout by itself, without them opening the app. The notification can be
/// answered where it is: one tap for either of the two likeliest other types, or to take the workout away.
enum AutoWorkoutNotifier {

    static let categoryPrefix = "auto-workout"
    static let startKey = "autoWorkoutStart"
    static let removeAction = "auto-workout.remove"
    static let typeActionPrefix = "auto-workout.type."

    /// A workout that ended longer ago than this is added quietly: it is not news.
    static let staleAfterSeconds = 12 * 3600
    /// The scan reads two days of heart rate, so one per this long when nothing was synced.
    static let scanSpacingSeconds = 10 * 60
    private static let lastScanKey = "behavior.autoWorkoutLastScan"

    enum Answer: Equatable { case open, remove(start: Int), type(start: Int, sport: String) }

    static func isNews(end: Int, now: Int) -> Bool { now - end <= staleAfterSeconds }

    /// What a tap on the notification or one of its buttons means. Pure, so `StrandTests` covers it.
    static func answer(action: String, start: Int?) -> Answer {
        guard let start else { return .open }
        if action == removeAction { return .remove(start: start) }
        if action.hasPrefix(typeActionPrefix) {
            return .type(start: start, sport: String(action.dropFirst(typeActionPrefix.count)))
        }
        return .open
    }

    /// Ask when the setting is switched on, so the system prompt comes at a predictable moment.
    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static var scanIsDue: Bool {
        let last = UserDefaults.standard.double(forKey: lastScanKey)
        return Date().timeIntervalSince1970 - last >= Double(scanSpacingSeconds)
    }

    static func markScanned() { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastScanKey) }

    static func announce(_ e: AutoWorkoutEntry) async {
        guard isNews(end: e.end, now: Int(Date().timeIntervalSince1970)) else { return }
        let center = UNUserNotificationCenter.current()
        // The setting can be on without its switch ever having been touched, so the first workout asks. A no-op
        // once answered either way.
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }

        // The buttons are the workout's own likeliest types, so each pair of them is a category of its own.
        let others = Array(e.alternatives.prefix(2))
        let id = ([categoryPrefix] + others).joined(separator: "|")
        let buttons = others.map {
            UNNotificationAction(identifier: typeActionPrefix + $0,
                                 title: String(localized: "It was \(WorkoutSource.displaySport($0))"), options: [])
        } + [UNNotificationAction(identifier: removeAction, title: String(localized: "Not a workout"), options: .destructive)]
        var categories = await center.notificationCategories()
        categories = categories.filter { $0.identifier != id }
        categories.insert(UNNotificationCategory(identifier: id, actions: buttons, intentIdentifiers: []))
        center.setNotificationCategories(categories)

        let content = UNMutableNotificationContent()
        content.title = String(localized: "\(WorkoutSource.displaySport(e.sport)) added")
        content.body = String(localized: "\(timeRange(e)), \((e.end - e.start) / 60) min. Hold to change the type or remove it.")
        content.sound = .default
        content.categoryIdentifier = id
        content.userInfo = [startKey: e.start]
        try? await center.add(UNNotificationRequest(identifier: requestId(e.start), content: content, trigger: nil))
    }

    /// Answered in the app: the notification would now offer buttons for something already settled.
    static func clear(start: Int) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [requestId(start)])
    }

    private static func requestId(_ start: Int) -> String { "\(categoryPrefix)-\(start)" }

    /// "12:05-12:58", on the wearer's clock setting.
    static func timeRange(_ e: AutoWorkoutEntry) -> String {
        let f = AppClock.hourMinuteFormatter()
        return "\(f.string(from: Date(timeIntervalSince1970: TimeInterval(e.start))))-\(f.string(from: Date(timeIntervalSince1970: TimeInterval(e.end))))"
    }
}
