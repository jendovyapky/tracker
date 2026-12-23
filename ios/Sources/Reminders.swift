import Foundation
import UserNotifications

/* Připomínky plánuje přímo iPhone (bez serveru a internetu). Dávku i pití jde zapsat rovnou z upozornění. */
enum Reminders {
    static func ask() async -> Bool { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false }

    static func apply(_ list: [Reminder], drinks: [DrinkDef]) async {
        let c = UNUserNotificationCenter.current()
        let quick = Array(drinks.sorted { $0.ml < $1.ml }.filter { $0.caf == 0 }.prefix(2))
        c.setNotificationCategories([
            UNNotificationCategory(identifier: "supp", actions: [
                UNNotificationAction(identifier: "take", title: "Vzal jsem"),
                UNNotificationAction(identifier: "later", title: "Za hodinu"),
                UNNotificationAction(identifier: "skip", title: "Dnes ne"),
            ], intentIdentifiers: []),
            UNNotificationCategory(identifier: "water", actions: quick.map { UNNotificationAction(identifier: "ml-\($0.id)", title: "\($0.name) \($0.ml) ml") }, intentIdentifiers: []),
            UNNotificationCategory(identifier: "week", actions: [], intentIdentifiers: []),
        ])
        let keep = await c.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("later-") }
        let old = await c.pendingNotificationRequests().map(\.identifier).filter { !$0.hasPrefix("later-") }
        c.removePendingNotificationRequests(withIdentifiers: old)
        if list.isEmpty { c.removePendingNotificationRequests(withIdentifiers: keep) }
        for r in list {
            let n = UNMutableNotificationContent()
            n.title = r.title; n.body = r.body; n.sound = .default; n.categoryIdentifier = r.kind.rawValue; n.threadIdentifier = r.kind.rawValue
            n.userInfo = ["day": r.day, "slots": r.slots]
            let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: r.date)
            try? await c.add(UNNotificationRequest(identifier: r.id, content: n, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }

    static func later(_ n: UNNotificationContent) async {
        guard let m = n.mutableCopy() as? UNMutableNotificationContent else { return }
        m.body = "Odložené o hodinu."
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "later-\(UUID().uuidString)", content: m, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)))
    }
}

final class NotifDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotifDelegate()
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let content = r.notification.request.content, a = r.actionIdentifier
        let day = content.userInfo["day"] as? String ?? "", ids = content.userInfo["slots"] as? [String] ?? [], kind = content.categoryIdentifier
        if a == "later" { await Reminders.later(content); return }
        await MainActor.run {
            let s = Store.shared; s.now = Date()
            if a == "take" || a == "skip" { s.take(ids: ids, day: day, skip: a == "skip") }
            else if a.hasPrefix("ml-"), let d = s.db.prefs.drinks.first(where: { "ml-\($0.id)" == a }) { s.drink(d) }
            else if a == UNNotificationDefaultActionIdentifier, kind == "week" { Router.shared.week = s.today; Router.shared.tab = .history }
        }
        // na pozadí má appka jen chvilku: počkat na uložení plánu a odeslání do cloudu
        try? await Task.sleep(for: .seconds(1)); await Store.shared.syncNow()
    }
}
