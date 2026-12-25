import ActivityKit
import Foundation
import Observation
import UserNotifications

/// Minuteurs du mode cuisine : alerte à la fin (même téléphone verrouillé)
/// et compte à rebours dans la Dynamic Island de l'iPhone.
@Observable
final class CookingTimers {
    static let shared = CookingTimers()

    struct Item: Identifiable, Codable, Hashable {
        let id: UUID
        let label: String
        let recipeName: String
        let start: Date
        let end: Date
        /// Compte à rebours de la Dynamic Island (identifiant donné par iOS).
        var activityID: String? = nil

        func remaining(at now: Date) -> TimeInterval { max(end.timeIntervalSince(now), 0) }
        func isFinished(at now: Date) -> Bool { now >= end }
    }

    private(set) var items: [Item] = []
    private static let savedKey = "minuteursEnCours"

    /// Retrouve les minuteurs lancés avant que l'app soit fermée, et arrête les comptes à rebours sans minuteur.
    func restore(now: Date = Date()) {
        if items.isEmpty, let data = UserDefaults.standard.data(forKey: Self.savedKey) {
            items = Self.running((try? JSONDecoder().decode([Item].self, from: data)) ?? [], now: now)
        }
        let known = Set(items.compactMap(\.activityID))
        for activity in Activity<CookingTimerAttributes>.activities where !known.contains(activity.id) {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// Les minuteurs en cours, ou finis depuis moins d'une minute.
    static func running(_ items: [Item], now: Date) -> [Item] {
        items.filter { now.timeIntervalSince($0.end) <= 60 }
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(items.filter { $0.end > Date() }), forKey: Self.savedKey)
    }

    /// Lance un minuteur ; `alerts` : notification + Dynamic Island (désactivés pendant les tests d'interface).
    @discardableResult
    func start(seconds: Int, label: String, recipeName: String, emoji: String, alerts: Bool = true) -> Item {
        let now = Date()
        var item = Item(id: UUID(), label: label, recipeName: recipeName, start: now,
                        end: now.addingTimeInterval(TimeInterval(seconds)))
        guard alerts else {
            items.append(item)
            return item
        }

        let id = item.id
        Task {
            guard await Notifier.requestPermission() else { return }
            let content = UNMutableNotificationContent()
            content.title = "Minuteur terminé"
            content.body = "\(recipeName) : \(label)"
            content.sound = .default
            content.interruptionLevel = .timeSensitive
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(max(seconds, 1)), repeats: false)
            try? await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: Self.notificationID(id), content: content, trigger: trigger))
        }

        if ActivityAuthorizationInfo().areActivitiesEnabled {
            let attributes = CookingTimerAttributes(recipeName: recipeName, emoji: emoji)
            let state = CookingTimerAttributes.ContentState(label: label, start: item.start, end: item.end)
            item.activityID = try? Activity.request(attributes: attributes,
                                                    content: ActivityContent(state: state, staleDate: item.end),
                                                    pushType: nil).id
        }
        items.append(item)
        save()
        return item
    }

    func cancel(_ id: UUID) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.notificationID(id)])
        endActivity(items.first { $0.id == id }?.activityID, immediately: true)
        items.removeAll { $0.id == id }
        save()
    }

    /// Retire les minuteurs terminés depuis plus d'une minute (et leur compte à rebours).
    func cleanUp(now: Date = Date()) {
        let running = Self.running(items, now: now)
        guard running.count < items.count else { return }
        for item in items where !running.contains(item) {
            endActivity(item.activityID, immediately: false)
        }
        items = running
        save()
    }

    private func endActivity(_ id: String?, immediately: Bool) {
        guard let activity = Activity<CookingTimerAttributes>.activities.first(where: { $0.id == id }) else { return }
        Task {
            await activity.end(nil, dismissalPolicy: immediately ? .immediate : .after(Date().addingTimeInterval(120)))
        }
    }

    private static func notificationID(_ id: UUID) -> String { "cuisine-" + id.uuidString }

    /// « 4:05 », « 1:02:30 ».
    static func clock(_ remaining: TimeInterval) -> String {
        let total = Int(remaining.rounded(.up))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, seconds) }
        return String(format: "%d:%02d", minutes, seconds)
    }
}
