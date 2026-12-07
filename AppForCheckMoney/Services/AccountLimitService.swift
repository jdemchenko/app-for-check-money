import Foundation

/// Per-account calendar-month spend caps and remaining-threshold notices.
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

    /// After a save: if remaining just crossed the threshold, schedule a local notice.
    @MainActor
    static func evaluateAndNotify(
        account: MoneyAccount,
        transactions: [MoneyTransaction],
        settings: AppSettingsStore
    ) async {
        guard settings.limitNoticesEnabled else { return }
        guard let prefs = settings.accountLimit(for: account.id), prefs.alertsEnabled else { return }
        guard let snap = snapshot(account: account, transactions: transactions, prefs: prefs) else {
            return
        }
        guard snap.remainingAtOrBelowThreshold else { return }

        let title = L10n.string("limit.noticeTitle")
        let fullText = String(
            format: L10n.string("limit.noticeBody"),
            account.name,
            MoneyFormat.currency(snap.remaining, code: snap.currency),
            MoneyFormat.currency(snap.limit, code: snap.currency)
        )
        await ReminderService.scheduleLimitNotice(
            id: account.id,
            title: title,
            fullText: fullText,
            fireAt: Date().addingTimeInterval(2)
        )
    }
}
