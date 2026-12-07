import Foundation
import SwiftData

/// Per-account calendar-month spend caps and remaining / exceeded local notices.
enum AccountLimitService {
    struct Snapshot: Equatable {
        let limit: Double
        let spent: Double
        let remaining: Double
        let threshold: Double
        let currency: AppCurrency

        var isOver: Bool { spent >= limit && limit > 0 }
        var remainingAtOrBelowThreshold: Bool {
            limit > 0 && remaining <= threshold
        }
    }

    enum NoticeKind: String, CaseIterable {
        case threshold
        case exceeded
    }

    /// Persisted once-per-month / per-level fire state (keyed by account id).
    struct FireState: Codable, Equatable {
        var monthKey: String
        /// `amount|threshold` - reset fires when the user edits the limit.
        var prefsSignature: String
        var thresholdFired: Bool
        var exceededFired: Bool
    }

    private static let fireStateKey = "settings.limit.fired.v1"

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
        String(format: "%.2f|%.2f", prefs.amount, prefs.alertThreshold)
    }

    /// Pure gate: which notice levels should fire given snapshot + persisted state.
    static func pendingNoticeKinds(
        snapshot: Snapshot,
        prefs: AccountLimitPrefs,
        fireState: FireState?,
        monthKey: String
    ) -> (kinds: [NoticeKind], nextState: FireState) {
        let signature = prefsSignature(prefs)
        var state = fireState
        if state?.monthKey != monthKey || state?.prefsSignature != signature {
            state = FireState(
                monthKey: monthKey,
                prefsSignature: signature,
                thresholdFired: false,
                exceededFired: false
            )
        }
        var kinds: [NoticeKind] = []
        var next = state ?? FireState(
            monthKey: monthKey,
            prefsSignature: signature,
            thresholdFired: false,
            exceededFired: false
        )

        if snapshot.remainingAtOrBelowThreshold, !next.thresholdFired {
            kinds.append(.threshold)
            next.thresholdFired = true
        }
        if snapshot.isOver, !next.exceededFired {
            kinds.append(.exceeded)
            next.exceededFired = true
        }
        return (kinds, next)
    }

    static func loadFireStates(defaults: UserDefaults = .standard) -> [String: FireState] {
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

    /// Clear fired flags for one account (limit removed or caller wants a clean slate).
    static func clearFireState(for accountId: String, defaults: UserDefaults = .standard) {
        var all = loadFireStates(defaults: defaults)
        all.removeValue(forKey: accountId)
        saveFireStates(all, defaults: defaults)
    }

    @MainActor
    static func evaluateAndNotify(
        account: MoneyAccount,
        transactions: [MoneyTransaction],
        settings: AppSettingsStore,
        now: Date = .now,
        defaults: UserDefaults = .standard
    ) async {
        guard settings.limitNoticesEnabled else { return }
        guard let prefs = settings.accountLimit(for: account.id), prefs.alertsEnabled else { return }
        guard let snap = snapshot(account: account, transactions: transactions, prefs: prefs, now: now) else {
            return
        }

        let key = monthKey(for: now)
        var all = loadFireStates(defaults: defaults)
        let (kinds, next) = pendingNoticeKinds(
            snapshot: snap,
            prefs: prefs,
            fireState: all[account.id],
            monthKey: key
        )
        guard !kinds.isEmpty else { return }

        for kind in kinds {
            let title = L10n.string("limit.noticeTitle")
            let fullText: String
            switch kind {
            case .threshold:
                fullText = String(
                    format: L10n.string("limit.noticeBody"),
                    account.name,
                    MoneyFormat.plainCurrency(snap.remaining, code: snap.currency),
                    MoneyFormat.plainCurrency(snap.limit, code: snap.currency)
                )
            case .exceeded:
                fullText = String(
                    format: L10n.string("limit.exceededBody"),
                    account.name,
                    MoneyFormat.plainCurrency(snap.limit, code: snap.currency)
                )
            }
            await ReminderService.scheduleLimitNotice(
                accountId: account.id,
                kind: kind.rawValue,
                title: title,
                fullText: fullText
            )
        }

        all[account.id] = next
        saveFireStates(all, defaults: defaults)
    }

    /// Launch / foreground: re-check every account that has a limit.
    @MainActor
    static func evaluateAllAndNotify(
        accounts: [MoneyAccount],
        transactions: [MoneyTransaction],
        settings: AppSettingsStore,
        now: Date = .now
    ) async {
        guard settings.limitNoticesEnabled else { return }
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

    /// Shared helper for App Intents / engines that only have a ModelContext.
    @MainActor
    static func evaluateAccountId(
        _ accountId: String,
        in context: ModelContext,
        settings: AppSettingsStore = .shared
    ) async {
        let accounts = (try? context.fetch(FetchDescriptor<MoneyAccount>())) ?? []
        let txs = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        let resolved = accountId.isEmpty ? AccountIDs.cashBYN : accountId
        guard let account = accounts.first(where: { $0.id == resolved }) else { return }
        await evaluateAndNotify(account: account, transactions: txs, settings: settings)
    }
}
