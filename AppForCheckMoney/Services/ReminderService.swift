import Foundation
import UserNotifications
import UIKit

/// Local reminders - Personal Team safe (no push server).
enum ReminderService {
    static let dailyLogId = "checkmoney.daily.log"
    static let recurringPrefix = "checkmoney.recurring."
    static let limitPrefix = "checkmoney.limit."

    /// userInfo key holding the unabridged body for expandable Lock Screen / banner text.
    static let fullTextUserInfoKey = "checkmoney.fullText"

    /// Backward-compatible alias used by older call sites / docs.
    static let notificationId = dailyLogId

    /// Returns `false` when permission was denied (caller should flip the toggle off).
    @MainActor
    @discardableResult
    static func apply(enabled: Bool, hour: Int, minute: Int = 0) async -> Bool {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [dailyLogId])
        guard enabled else { return true }

        let granted = await requestAuthorization()
        guard granted else { return false }

        var date = DateComponents()
        date.hour = max(0, min(23, hour))
        date.minute = max(0, min(59, minute))

        let title = L10n.string("reminder.notificationTitle")
        let body = L10n.string("reminder.notificationBody")
        let content = makeExpandableContent(title: title, fullText: body, kind: "daily")

        let trigger = UNCalendarNotificationTrigger(dateMatching: date, repeats: true)
        let request = UNNotificationRequest(
            identifier: dailyLogId,
            content: content,
            trigger: trigger
        )
        do {
            try await center.add(request)
            return true
        } catch {
            return false
        }
    }

    /// Schedule "day before" local alerts for active recurring rules.
    @MainActor
    static func scheduleRecurringDayBefore(rules: [RecurringRule]) async {
        let center = UNUserNotificationCenter.current()
        let existing = await center.pendingNotificationRequests()
        let stale = existing
            .map(\.identifier)
            .filter { $0.hasPrefix(recurringPrefix) }
        if !stale.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: stale)
        }

        let active = rules.filter(\.isActive)
        guard !active.isEmpty else { return }
        let granted = await requestAuthorization()
        guard granted else { return }

        let cal = Calendar.current
        for rule in active {
            guard let dayBefore = cal.date(byAdding: .day, value: -1, to: rule.nextFireDate) else {
                continue
            }
            // Fire at 10:00 local on the day before.
            var comps = cal.dateComponents([.year, .month, .day], from: dayBefore)
            comps.hour = 10
            comps.minute = 0

            let amount = MoneyFormat.plainCurrency(rule.amount, code: rule.currency)
            let note = rule.note?.isEmpty == false ? rule.note! : L10n.string("recurring.title")
            let fullText = String(
                format: L10n.string("reminder.recurringBody"),
                amount,
                note
            )
            let content = makeExpandableContent(
                title: L10n.string("reminder.recurringTitle"),
                fullText: fullText,
                kind: "recurring"
            )

            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let request = UNNotificationRequest(
                identifier: recurringPrefix + rule.id,
                content: content,
                trigger: trigger
            )
            try? await center.add(request)
        }
    }

    /// Account limit notice: fire via time-interval trigger (≥1s; calendar "now" often misses).
    @MainActor
    static func scheduleLimitNotice(
        accountId: String,
        kind: String,
        title: String,
        fullText: String,
        delay: TimeInterval = 1.0
    ) async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let status = settings.authorizationStatus
        let granted = await requestAuthorization()
        guard granted else {
            #if DEBUG
            print("limit notice skipped: auth=\(status.rawValue) account=\(accountId) kind=\(kind)")
            #endif
            return
        }

        let center = UNUserNotificationCenter.current()
        let identifier = limitPrefix + kind + "." + accountId
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])

        let content = makeExpandableContent(title: title, fullText: fullText, kind: "limit.\(kind)")
        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: max(1.0, delay),
            repeats: false
        )
        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: trigger
        )
        do {
            try await center.add(request)
        } catch {
            #if DEBUG
            print("limit notice schedule failed: \(error.localizedDescription)")
            #endif
        }
    }

    /// Builds notification content whose body is the full text (expandable on Lock Screen / long-press).
    static func makeExpandableContent(
        title: String,
        fullText: String,
        kind: String
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        // Keep the unabridged string in body so the system can expand to the full text.
        content.body = fullText
        content.sound = .default
        content.userInfo = [
            fullTextUserInfoKey: fullText,
            "checkmoney.kind": kind,
        ]
        return content
    }

    /// Prompt if needed; returns whether alerts can be delivered.
    @discardableResult
    static func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            do {
                return try await center.requestAuthorization(options: [.alert, .sound, .badge])
            } catch {
                return false
            }
        @unknown default:
            do {
                return try await center.requestAuthorization(options: [.alert, .sound, .badge])
            } catch {
                return false
            }
        }
    }

    /// Current authorization without prompting.
    static func authorizationGranted() async -> Bool {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        switch status {
        case .authorized, .provisional, .ephemeral: return true
        default: return false
        }
    }

    @MainActor
    static func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    /// Install once at launch so banners show while the app is foregrounded.
    @MainActor
    static func installNotificationDelegate() {
        UNUserNotificationCenter.current().delegate = CheckMoneyNotificationDelegate.shared
    }
}

/// Foreground presentation for local notices (limit remaining / exceeded, reminders).
final class CheckMoneyNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = CheckMoneyNotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let kind = notification.request.content.userInfo["checkmoney.kind"] as? String ?? ""
        // Limit notices: toast already shown from evaluate when active — keep NC entry,
        // suppress system banner to avoid double chrome. List stays for diagnostics.
        if kind.hasPrefix("limit.") {
            let title = notification.request.content.title
            let body = notification.request.content.body
            let raw = kind.replacingOccurrences(of: "limit.", with: "")
            let toneKind = CalmTone.LimitKind(rawValue: raw) ?? .threshold
            await MainActor.run {
                // If evaluate already toasted, this is a no-op queue append; still fine.
                LimitNoticePresenter.shared.present(kind: toneKind, title: title, body: body)
            }
            return [.list, .sound]
        }
        return [.banner, .list, .sound]
    }
}
