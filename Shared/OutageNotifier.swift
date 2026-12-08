// Shared/OutageNotifier.swift
import Foundation
import UserNotifications

enum OutageNotifier {
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static func scheduleUpcomingAlerts() {
        let center = UNUserNotificationCenter.current()
        let status = StatusCalculator.compute()
        let group = ScheduleStore.shared.group

        center.removeAllPendingNotificationRequests()
        let now = Date()

        for ev in status.upcomingOutages.prefix(8) {
            let fireDate = ev.startDate.addingTimeInterval(-15 * 60)
            guard fireDate > now else { continue }
            let durText = StatusCalculator.formatDuration(ev.durationMin)

            let content = UNMutableNotificationContent()
            content.title = "⚡ До вимкнення світла: 15хв"
            content.body = "Черга \(group) • Вимкнуть \(ev.rangeText) (на \(durText))"
            content.sound = .default

            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(5, fireDate.timeIntervalSince(now)),
                repeats: false
            )
            let req = UNNotificationRequest(identifier: "outage_\(ev.key)", content: content, trigger: trigger)
            center.add(req)
        }
    }

    static func sendTestNotification() {
        let center = UNUserNotificationCenter.current()
        let status = StatusCalculator.compute()
        let group = ScheduleStore.shared.group

        let content = UNMutableNotificationContent()
        if let next = status.upcomingOutages.first {
            let leftMin = max(1, Int(next.startDate.timeIntervalSinceNow / 60))
            let leftText = StatusCalculator.formatDuration(leftMin)
            let durText = StatusCalculator.formatDuration(next.durationMin)
            content.title = "⚡ До вимкнення світла: \(leftText)"
            content.body = "Черга \(group) • Вимкнуть \(next.rangeText) (на \(durText))"
        } else {
            content.title = "⚡ До вимкнення світла: 15хв"
            content.body = "Черга \(group) • Вимкнуть 18:30–22:00 (на 3г 30хв)"
        }
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let req = UNNotificationRequest(identifier: "test_\(UUID().uuidString)", content: content, trigger: trigger)
        center.add(req)
    }
}
