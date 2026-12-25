import UIKit
import UserNotifications

/// Notifications de l'app (baisses de prix, budget, nouvelle version, renouvellement) : elles partent de l'iPhone
/// lui-même. Ce qui est cherché app fermée est dans AwayCheck.swift.
enum Notifier {
    @discardableResult
    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        do {
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    /// Ce que l'utilisateur a répondu à la demande d'afficher les notifications.
    static func permission() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Tout de suite.
    static func notify(title: String, body: String, id: String) {
        add(id: id, title: title, body: body, after: nil)
    }

    /// Notification à une date (rien si elle est déjà passée).
    static func schedule(id: String, title: String, body: String, at date: Date) {
        let delay = date.timeIntervalSinceNow
        guard delay > 1 else { return }
        add(id: id, title: title, body: body, after: delay)
    }

    /// Faux pendant une vérification dont l'utilisateur a choisi l'heure : il est prévenu aussitôt, même la nuit.
    @MainActor static var waitsForMorning = true

    /// Tout de suite, sauf la nuit quand l'app est fermée : au matin.
    @MainActor
    static func announce(title: String, body: String, id: String) {
        if waitsForMorning, UIApplication.shared.applicationState != .active, let morning = morning(after: Date()) {
            schedule(id: id, title: title, body: body, at: morning)
        } else {
            notify(title: title, body: body, id: id)
        }
    }

    /// Entre 22 h et 8 h : 8 heures, le matin qui suit. En journée : nil.
    static func morning(after date: Date, calendar: Calendar = .current) -> Date? {
        let hour = calendar.component(.hour, from: date)
        guard hour >= 22 || hour < 8 else { return nil }
        return calendar.nextDate(after: date, matching: DateComponents(hour: 8, minute: 0), matchingPolicy: .nextTime)
    }

    static func cancel(_ ids: [String]) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    private static func add(id: String, title: String, body: String, after delay: TimeInterval?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = delay.map { UNTimeIntervalNotificationTrigger(timeInterval: $0, repeats: false) }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger)) { _ in }
    }

    /// Affiche aussi les notifications quand l'app est ouverte, et ouvre le bon onglet quand on en touche une.
    static func listen() {
        UNUserNotificationCenter.current().delegate = NotificationListener.shared
    }

    /// L'onglet dont parle une notification, d'après son identifiant.
    static func tab(for id: String) -> AppTab? {
        let tabs: [(start: String, tab: AppTab)] = [
            ("suivi", .compare), ("rayon", .compare), ("rappel", .compare), ("budget", .budget),
            ("cuisine", .recipes), ("version", .stores), ("signature", .stores),
        ]
        return tabs.first { id.hasPrefix($0.start) }?.tab
    }
}

final class NotificationListener: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationListener()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.identifier
        DispatchQueue.main.async {
            if let tab = Notifier.tab(for: id) {
                AppModel.shared.showSettings = false
                AppModel.shared.selectedTab = tab
            }
            completionHandler()
        }
    }
}
