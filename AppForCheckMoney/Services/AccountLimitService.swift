import Foundation
import OSLog
import SwiftData
import UIKit

/// Per-account calendar-month spend caps and remaining / reached / exceeded notices.
enum AccountLimitService {
    private static let log = Logger(subsystem: "com.jdemchenko.CheckMoney", category: "AccountLimit")

    struct Snapshot: Equatable {
        let limit: Double
        let spent: Double
        let remaining: Double
        let threshold: Double
        let currency: AppCurrency

        /// Spent at or past the monthly cap.
        var isReached: Bool { limit > 0 && spent >= limit }
        /// Spent strictly past the monthly cap.
        var isExceeded: Bool { limit > 0 && spent > limit }
        /// Remaining (limit − month spend) at or below the alert threshold.
        var remainingAtOrBelowThreshold: Bool {
            limit > 0 && remaining <= threshold
        }
    }

    enum NoticeKind: String, CaseIterable {
        case threshold
        case reached
        case exceeded
    }

    /// Persisted once-per-month / per-level fire state (keyed by account id).
    struct FireState: Codable, Equatable {
        var monthKey: String
        /// `amount|threshold` — reset fires when the user edits the limit.
        var prefsSignature: String
        var thresholdFired: Bool
        var reachedFired: Bool
        var exceededFired: Bool

        enum CodingKeys: String, CodingKey {
            case monthKey, prefsSignature, thresholdFired, reachedFired, exceededFired
        }

        init(
            monthKey: String,
            prefsSignature: String,
            thresholdFired: Bool,
            reachedFired: Bool,
            exceededFired: Bool
        ) {
            self.monthKey = monthKey
            self.prefsSignature = prefsSignature
            self.thresholdFired = thresholdFired
            self.reachedFired = reachedFired
            self.exceededFired = exceededFired
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            monthKey = try c.decode(String.self, forKey: .monthKey)
            prefsSignature = try c.decode(String.self, forKey: .prefsSignature)
            thresholdFired = try c.decodeIfPresent(Bool.self, forKey: .thresholdFired) ?? false
            reachedFired = try c.decodeIfPresent(Bool.self, forKey: .reachedFired) ?? false
            exceededFired = try c.decodeIfPresent(Bool.self, forKey: .exceededFired) ?? false
        }
    }

    /// v3: always schedule UN + optional toast; drop sticky v1/v2 flags from earlier builds.
    private static let fireStateKey = "settings.limit.fired.v3"
    private static let legacyFireKeys = ["settings.limit.fired.v1", "settings.limit.fired.v2"]
    private static let migratedKey = "settings.limit.fired.migrated.v3"

    static func monthSpend(
        account: MoneyAccount,
        transactions: [MoneyTransaction],
        countTransfers: Bool,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> Double {
        guard let start = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) else {
            return 0
        }
        let end = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: start)
            .flatMap { calendar.date(bySettingHour: 23, minute: 59, second: 59, of: $0) }
            ?? now

        let spent = transactions.reduce(0.0) { partial, tx in
            guard tx.type == .expense else { return partial }
            guard tx.date >= start, tx.date <= end else { return partial }
            let aid = tx.accountId.isEmpty ? AccountIDs.cashBYN : tx.accountId
            guard aid == account.id else { return partial }
            if !countTransfers, tx.isGoalOrDebtTransfer { return partial }
            return partial + CurrencyConverter.convert(tx.amount, from: tx.currency, to: account.currency)
        }
        return (spent * 100).rounded() / 100
    }

    static func snapshot(
        account: MoneyAccount,
        transactions: [MoneyTransaction],
        prefs: AccountLimitPrefs?,
        now: Date = .now
    ) -> Snapshot? {
        guard let prefs, prefs.amount > 0 else { return nil }
        let spent = monthSpend(
            account: account,
            transactions: transactions,
            countTransfers: prefs.countTransfers,
            now: now
        )
        let remaining = max(0, ((prefs.amount - spent) * 100).rounded() / 100)
        return Snapshot(
            limit: prefs.amount,
            spent: spent,
            remaining: remaining,
            threshold: max(0, prefs.alertThreshold),
            currency: account.currency
        )
    }

    static func monthKey(for date: Date = .now, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", comps.year ?? 0, comps.month ?? 0)
    }

    static func prefsSignature(_ prefs: AccountLimitPrefs) -> String {
        String(
            format: "%.2f|%.2f|%d|%d",
            prefs.amount,
            prefs.alertThreshold,
            prefs.countTransfers ? 1 : 0,
            prefs.alertsEnabled ? 1 : 0
        )
    }

    private static func blankFireState(monthKey: String, signature: String) -> FireState {
        FireState(
            monthKey: monthKey,
            prefsSignature: signature,
            thresholdFired: false,
            reachedFired: false,
            exceededFired: false
        )
    }

    /// Drop sticky flags from older builds once (v1/v2 toast-only path left users muted).
    static func migrateFireStateIfNeeded(defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: migratedKey) == nil else { return }
        for key in legacyFireKeys {
            defaults.removeObject(forKey: key)
        }
        defaults.removeObject(forKey: fireStateKey)
        defaults.set(true, forKey: migratedKey)
        log.info("migrated limit fire state to v3 (cleared legacy flags)")
    }

    /// Pure gate: which notice levels should fire given snapshot + persisted state.
    static func pendingNoticeKinds(
        snapshot: Snapshot,
        prefs: AccountLimitPrefs,
        fireState: FireState?,
        monthKey: String
    ) -> (kinds: [NoticeKind], nextState: FireState) {
        let signature = prefsSignature(prefs)
        var next = fireState
        // Month change, limit/threshold edit, or legacy/blank state → re-arm.
        if next?.monthKey != monthKey || next?.prefsSignature != signature {
            next = blankFireState(monthKey: monthKey, signature: signature)
        }
        next = next ?? blankFireState(monthKey: monthKey, signature: signature)

        var kinds: [NoticeKind] = []

        if snapshot.remainingAtOrBelowThreshold, !next!.thresholdFired {
            kinds.append(.threshold)
            next!.thresholdFired = true
        }
        if snapshot.isReached, !next!.reachedFired {
            kinds.append(.reached)
            next!.reachedFired = true
        }
        if snapshot.isExceeded, !next!.exceededFired {
            kinds.append(.exceeded)
            next!.exceededFired = true
        }
        return (kinds, next!)
    }

    static func loadFireStates(defaults: UserDefaults = .standard) -> [String: FireState] {
        migrateFireStateIfNeeded(defaults: defaults)
        guard let data = defaults.data(forKey: fireStateKey),
              let decoded = try? JSONDecoder().decode([String: FireState].self, from: data)
        else { return [:] }
        return decoded
    }

    static func saveFireStates(_ states: [String: FireState], defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(states) {
            defaults.set(data, forKey: fireStateKey)
        }
    }

    static func clearFireState(for accountId: String, defaults: UserDefaults = .standard) {
        migrateFireStateIfNeeded(defaults: defaults)
        var all = loadFireStates(defaults: defaults)
        all.removeValue(forKey: accountId)
        saveFireStates(all, defaults: defaults)
        log.debug("cleared fire state account=\(accountId, privacy: .public)")
    }

    static func clearAllFireStates(defaults: UserDefaults = .standard) {
        migrateFireStateIfNeeded(defaults: defaults)
        defaults.removeObject(forKey: fireStateKey)
        for key in legacyFireKeys {
            defaults.removeObject(forKey: key)
        }
        log.debug("cleared all limit fire states")
    }

    @MainActor
    static func evaluateAndNotify(
        account: MoneyAccount,
        transactions: [MoneyTransaction],
        settings: AppSettingsStore,
        now: Date = .now,
        defaults: UserDefaults = .standard
    ) async {
        migrateFireStateIfNeeded(defaults: defaults)
        let auth = await ReminderService.authorizationGranted()

        guard settings.limitNoticesEnabled else {
            log.debug("skip evaluate: global mute account=\(account.id, privacy: .public)")
            return
        }
        guard let prefs = settings.accountLimit(for: account.id), prefs.alertsEnabled else {
            log.debug("skip evaluate: no prefs/alerts account=\(account.id, privacy: .public)")
            return
        }
        guard let snap = snapshot(account: account, transactions: transactions, prefs: prefs, now: now) else {
            return
        }

        let key = monthKey(for: now)
        var all = loadFireStates(defaults: defaults)
        let prior = all[account.id]
        let (kinds, _) = pendingNoticeKinds(
            snapshot: snap,
            prefs: prefs,
            fireState: prior,
            monthKey: key
        )

        log.info(
            """
            evaluate account=\(account.id, privacy: .public) name=\(account.name, privacy: .public) \
            spent=\(snap.spent, format: .fixed(precision: 2)) \
            limit=\(snap.limit, format: .fixed(precision: 2)) \
            remaining=\(snap.remaining, format: .fixed(precision: 2)) \
            threshold=\(snap.threshold, format: .fixed(precision: 2)) \
            kinds=\(kinds.map(\.rawValue).joined(separator: ","), privacy: .public) \
            priorFired=t\(prior?.thresholdFired == true ? 1 : 0)r\(prior?.reachedFired == true ? 1 : 0)e\(prior?.exceededFired == true ? 1 : 0) \
            appState=\(UIApplication.shared.applicationState.rawValue) auth=\(auth)
            """
        )

        guard !kinds.isEmpty else { return }

        let foreground = UIApplication.shared.applicationState == .active
        let calm = settings.calmModeEnabled
        var delivered: Set<NoticeKind> = []
        if !auth {
            // In-app toast only while fixing permission. Do not advance fire state in
            // background without auth - otherwise later grant misses the rest of the month.
            if foreground {
                for kind in kinds {
                    let toneKind = CalmTone.LimitKind(rawValue: kind.rawValue) ?? .threshold
                    LimitNoticePresenter.shared.present(
                        kind: toneKind,
                        title: CalmTone.limitTitle(kind: toneKind, calm: calm),
                        body: bodyText(kind: kind, account: account, snap: snap, calm: calm)
                    )
                    delivered.insert(kind)
                }
            }
        } else {
            // Always schedule iOS local notifications (lock screen / NC).
            // When the app is active, also show the quiet toast; willPresent suppresses the system banner.
            for kind in kinds {
                let toneKind = CalmTone.LimitKind(rawValue: kind.rawValue) ?? .threshold
                let title = CalmTone.limitTitle(kind: toneKind, calm: calm)
                let fullText = bodyText(kind: kind, account: account, snap: snap, calm: calm)
                await ReminderService.scheduleLimitNotice(
                    accountId: account.id,
                    kind: kind.rawValue,
                    title: title,
                    fullText: fullText
                )
                delivered.insert(kind)
                if foreground {
                    LimitNoticePresenter.shared.present(kind: toneKind, title: title, body: fullText)
                }
                log.info(
                    "delivered kind=\(kind.rawValue, privacy: .public) account=\(account.id, privacy: .public) foreground=\(foreground)"
                )
            }
        }

        // Only arm fire flags for notices that were actually shown or scheduled.
        // Background + denied auth must not mute the rest of the month.
        guard !delivered.isEmpty else { return }
        let signature = prefsSignature(prefs)
        var armed = prior
        if armed?.monthKey != key || armed?.prefsSignature != signature {
            armed = blankFireState(monthKey: key, signature: signature)
        }
        armed = armed ?? blankFireState(monthKey: key, signature: signature)
        if delivered.contains(.threshold) { armed!.thresholdFired = true }
        if delivered.contains(.reached) { armed!.reachedFired = true }
        if delivered.contains(.exceeded) { armed!.exceededFired = true }
        all[account.id] = armed!
        saveFireStates(all, defaults: defaults)
    }

    private static func bodyText(
        kind: NoticeKind,
        account: MoneyAccount,
        snap: Snapshot,
        calm: Bool
    ) -> String {
        let toneKind = CalmTone.LimitKind(rawValue: kind.rawValue) ?? .threshold
        return CalmTone.limitBody(
            kind: toneKind,
            accountName: account.name,
            remaining: snap.remaining,
            limit: snap.limit,
            currency: snap.currency,
            calm: calm
        )
    }

    /// Launch / foreground: re-check every account that has a limit.
    @MainActor
    static func evaluateAllAndNotify(
        accounts: [MoneyAccount],
        transactions: [MoneyTransaction],
        settings: AppSettingsStore,
        now: Date = .now
    ) async {
        migrateFireStateIfNeeded()
        guard settings.limitNoticesEnabled else {
            log.debug("evaluateAll skipped: global mute")
            return
        }
        for account in accounts where !account.isArchived {
            guard settings.accountLimit(for: account.id) != nil else { continue }
            await evaluateAndNotify(
                account: account,
                transactions: transactions,
                settings: settings,
                now: now
            )
        }
    }

    @MainActor
    static func evaluateAccountId(
        _ accountId: String,
        in context: ModelContext,
        settings: AppSettingsStore? = nil
    ) async {
        // Resolve `.shared` inside this @MainActor body — a default-arg `.shared`
        // is type-checked as nonisolated and warns under Swift concurrency.
        let settings = settings ?? AppSettingsStore.shared
        let accounts = (try? context.fetch(FetchDescriptor<MoneyAccount>())) ?? []
        let txs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        let resolved = accountId.isEmpty ? AccountIDs.cashBYN : accountId
        guard let account = accounts.first(where: { $0.id == resolved }) else {
            log.error("evaluateAccountId missing account=\(resolved, privacy: .public)")
            return
        }
        await evaluateAndNotify(account: account, transactions: txs, settings: settings)
    }

}
