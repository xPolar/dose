import Foundation
import UserNotifications

enum Notifications {
    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    @MainActor
    static func reschedule(routines: [Routine]) {
        let center = UNUserNotificationCenter.current()
        let items = routines.map { r in
            (id: r.id.uuidString, title: r.title, code: r.releaseCode ?? "", amount: Fmt.amount(r.amount) + " " + r.unit, times: r.timesMinutes, weekdays: r.weekdays, enabled: r.enabled && r.remind, refill: r.refillReminder && r.isLow, daysLeft: r.daysLeft, stock: r.stock)
        }
        center.getPendingNotificationRequests { pending in
            let ours = pending.map(\.identifier).filter { $0.hasPrefix("dose.") }
            center.removePendingNotificationRequests(withIdentifiers: ours)
            for r in items {
                if r.enabled {
                    for minutes in r.times {
                        for day in r.weekdays {
                            let content = UNMutableNotificationContent()
                            content.title = "\(r.title) \(r.code.isEmpty ? "" : r.code + " ")· \(r.amount)"
                            content.body = "Time for your scheduled dose."
                            content.sound = .default
                            var dc = DateComponents()
                            dc.weekday = day
                            dc.hour = minutes / 60
                            dc.minute = minutes % 60
                            let trigger = UNCalendarNotificationTrigger(dateMatching: dc, repeats: true)
                            center.add(UNNotificationRequest(identifier: "dose.\(r.id).\(day).\(minutes)", content: content, trigger: trigger))
                        }
                    }
                }
                if r.refill {
                    let content = UNMutableNotificationContent()
                    content.title = "Refill \(r.title)"
                    content.body = r.stock <= 0 ? "You're out." : "About \(Int(r.daysLeft.rounded(.down))) days left (\(Fmt.amount(r.stock)) on hand)."
                    content.sound = .default
                    var dc = DateComponents()
                    dc.hour = 10
                    dc.minute = 0
                    let trigger = UNCalendarNotificationTrigger(dateMatching: dc, repeats: false)
                    center.add(UNNotificationRequest(identifier: "dose.refill.\(r.id)", content: content, trigger: trigger))
                }
            }
        }
    }
}
