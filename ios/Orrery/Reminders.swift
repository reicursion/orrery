import UIKit
import UserNotifications

/// Puts the list that bridge.js works out into iOS, so reminders come even when Orrery is closed.
final class Reminders: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Reminders()
    private let center = UNUserNotificationCenter.current()
    @MainActor private var turn = 0

    func begin() {
        center.delegate = self
        Task { await warn() }
    }

    func ask() async -> String {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        return await status()
    }

    func status() async -> String {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: return "unknown"
        case .denied: return "denied"
        default: return "granted"
        }
    }

    /// Shows one in 5 seconds, to see whether iOS lets them through.
    func test() async -> Bool { await add("test", "Orrery", "Reminders work on this device.", after: 5) }

    /// Takes the whole list each time. Answers with how many iOS has waiting.
    @MainActor
    func replace(with list: [[String: Any]]) async -> Int {
        turn += 1
        let mine = turn
        let keep = Set(list.compactMap { $0["id"] as? String } + ["test"] + Signing.ids)
        let old = await center.pendingNotificationRequests()
        guard mine == turn else { return old.count }
        center.removePendingNotificationRequests(withIdentifiers: old.map { $0.identifier }.filter { !keep.contains($0) })
        for item in list {
            guard mine == turn else { break } // a newer list is already on its way
            guard let id = item["id"] as? String, let at = (item["at"] as? NSNumber)?.doubleValue else { continue }
            let wait = at / 1000 - Date().timeIntervalSince1970
            if wait > 3 { _ = await add(id, item["title"] as? String ?? "Orrery", item["body"] as? String ?? "", after: wait) }
        }
        await warn()
        return await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix("day-") }.count
    }

    private func add(_ id: String, _ title: String, _ body: String, after wait: TimeInterval) async -> Bool {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
            return true
        } catch { return false }
    }

    /// Says it the day before the app stops opening, at noon and in the evening.
    private func warn() async {
        guard let ends = Signing.ends else { return center.removePendingNotificationRequests(withIdentifiers: Signing.ids) }
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_GB")
        clock.dateFormat = "EEEE 'at' HH:mm"
        for (id, date) in zip(Signing.ids, Signing.warnings(before: ends, calendar: .current)) {
            let wait = date.timeIntervalSinceNow
            guard wait > 3 else { center.removePendingNotificationRequests(withIdentifiers: [id]); continue }
            let content = UNMutableNotificationContent()
            content.title = "Renew Orrery"
            content.body = "It stops opening on \(clock.string(from: ends)). Connect this device to your Mac and install Orrery again. Nothing in it is lost."
            content.sound = .default
            content.threadIdentifier = "renew"
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    /// A tapped reminder opens Urgent, which lists the same things.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.notification.request.identifier.hasPrefix("day-") { Task { @MainActor in OrreryPage.shared.lookAtTap() } }
        completionHandler()
    }
}

/// Until when iOS opens this app. With a free Apple Account that is 7 days after installing.
enum Signing {
    static let ids = ["renew-1", "renew-2"]

    static let ends: Date? = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) }.flatMap(read)

    /// The file is signed, with a plain property list inside.
    static func read(_ file: Data) -> Date? {
        guard let start = file.range(of: Data("<?xml".utf8)), let end = file.range(of: Data("</plist>".utf8), in: start.lowerBound..<file.endIndex) else { return nil }
        let list = try? PropertyListSerialization.propertyList(from: file.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any]
        return list?["ExpirationDate"] as? Date
    }

    /// 12:00 the day before, and the last 19:00 that is at least an hour before the end.
    static func warnings(before ends: Date, calendar: Calendar) -> [Date] {
        let before = calendar.date(byAdding: .day, value: -1, to: ends) ?? ends
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: before) ?? before
        let same = calendar.date(bySettingHour: 19, minute: 0, second: 0, of: ends) ?? ends
        let evening = same <= ends.addingTimeInterval(-3600) ? same : calendar.date(bySettingHour: 19, minute: 0, second: 0, of: before) ?? before
        return [noon, evening]
    }
}
