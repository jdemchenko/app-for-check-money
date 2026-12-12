import Foundation
import SwiftData
import UIKit

/// Quiet, once-only celebrations for calm milestones - no streaks, no pressure, no confetti.
@MainActor
enum QuietMilestoneService {
    private static let firstWeekKey = "milestone.firstWeek.played"
    private static let limitHeldKey = "milestone.limitHeld.v1"
    private static let goalsKey = "milestone.goals.celebrated.v1"

    /// Launch / foreground / after saves: check first-week + previous-month limit held.
    static func evaluateAmbient(
        accounts: [MoneyAccount],
        transactions: [MoneyTransaction],
        goals: [MoneyGoal] = [],
        settings: AppSettingsStore,
        now: Date = .now,
        defaults: UserDefaults = .standard
    ) {
        evaluateFirstWeek(transactions: transactions, now: now, defaults: defaults)
        evaluateLimitHeld(
            accounts: accounts,
            transactions: transactions,
            settings: settings,
            now: now,
            defaults: defaults
        )
        for goal in goals where !goal.isCompleted {
            let progress = AccountLedger.goalProgress(
                goal: goal,
                accounts: accounts,
                transactions: transactions
            )
            if progress.ratio >= 1 {
                noteGoalAchieved(goalId: goal.id, goalName: goal.name, defaults: defaults)
            }
        }
    }

    /// Call after a goal top-up or mark-done when progress reaches the target.
    static func noteGoalAchieved(
        goalId: String,
        goalName: String,
        defaults: UserDefaults = .standard
    ) {
        var celebrated = loadStringSet(key: goalsKey, defaults: defaults)
        guard !celebrated.contains(goalId) else { return }
        celebrated.insert(goalId)
        saveStringSet(celebrated, key: goalsKey, defaults: defaults)

        let trimmed = goalName.trimmingCharacters(in: .whitespacesAndNewlines)
        let body: String = {
            if trimmed.isEmpty {
                return L10n.string("milestone.goalAchieved.body")
            }
            return String(format: L10n.string("milestone.goalAchieved.bodyNamed"), trimmed)
        }()
        QuietMilestonePresenter.shared.present(
            kind: .goalAchieved,
            title: L10n.string("milestone.goalAchieved.title"),
            body: body
        )
    }

    // MARK: - First week

    static func firstWeekEligible(
        transactions: [MoneyTransaction],
        now: Date = .now,
        calendar: Calendar = .current
    ) -> Bool {
        let days = Set(transactions.map { calendar.startOfDay(for: $0.date) })
        guard days.count >= 7 else { return false }
        // Quiet gate: ignore empty demo noise with only 1–2 ops across many days.
        return transactions.count >= 3
    }

    private static func evaluateFirstWeek(
        transactions: [MoneyTransaction],
        now: Date,
        defaults: UserDefaults
    ) {
        guard !defaults.bool(forKey: firstWeekKey) else { return }
        guard firstWeekEligible(transactions: transactions, now: now) else { return }
        defaults.set(true, forKey: firstWeekKey)
        QuietMilestonePresenter.shared.present(
            kind: .firstWeek,
            title: L10n.string("milestone.firstWeek.title"),
            body: L10n.string("milestone.firstWeek.body")
        )
    }

    // MARK: - Limit held (previous calendar month)

    /// Previous month had spend and stayed at or under the account limit - no account name in copy.
    static func limitHeldCandidates(
        accounts: [MoneyAccount],
        transactions: [MoneyTransaction],
        settings: AppSettingsStore,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> [String] {
        guard let prevRange = StatsPeriod.month.previousRange(now: now, calendar: calendar) else {
            return []
        }
        let prevKey = AccountLimitService.monthKey(for: prevRange.start, calendar: calendar)
        var hits: [String] = []
        for account in accounts where !account.isArchived {
            guard let prefs = settings.accountLimit(for: account.id), prefs.amount > 0 else { continue }
            let spent = previousMonthSpend(
                account: account,
                transactions: transactions,
                countTransfers: prefs.countTransfers,
                range: prevRange
            )
            guard spent > 0, spent <= prefs.amount else { continue }
            hits.append("\(account.id)|\(prevKey)")
        }
        return hits
    }

    private static func evaluateLimitHeld(
        accounts: [MoneyAccount],
        transactions: [MoneyTransaction],
        settings: AppSettingsStore,
        now: Date,
        defaults: UserDefaults
    ) {
        let candidates = limitHeldCandidates(
            accounts: accounts,
            transactions: transactions,
            settings: settings,
            now: now
        )
        guard !candidates.isEmpty else { return }
        var fired = loadStringSet(key: limitHeldKey, defaults: defaults)
        var anyNew = false
        for key in candidates where !fired.contains(key) {
            fired.insert(key)
            anyNew = true
        }
        guard anyNew else { return }
        saveStringSet(fired, key: limitHeldKey, defaults: defaults)
        QuietMilestonePresenter.shared.present(
            kind: .limitHeld,
            title: L10n.string("milestone.limitHeld.title"),
            body: L10n.string("milestone.limitHeld.body")
        )
    }

    private static func previousMonthSpend(
        account: MoneyAccount,
        transactions: [MoneyTransaction],
        countTransfers: Bool,
        range: (start: Date, end: Date)
    ) -> Double {
        let spent = transactions.reduce(0.0) { partial, tx in
            guard tx.type == .expense else { return partial }
            guard tx.date >= range.start, tx.date < range.end else { return partial }
            let aid = tx.accountId.isEmpty ? AccountIDs.cashBYN : tx.accountId
            guard aid == account.id else { return partial }
            if !countTransfers, tx.isGoalOrDebtTransfer { return partial }
            return partial + CurrencyConverter.convert(tx.amount, from: tx.currency, to: account.currency)
        }
        return (spent * 100).rounded() / 100
    }

    // MARK: - Persistence helpers

    private static func loadStringSet(key: String, defaults: UserDefaults) -> Set<String> {
        Set(defaults.stringArray(forKey: key) ?? [])
    }

    private static func saveStringSet(_ set: Set<String>, key: String, defaults: UserDefaults) {
        defaults.set(Array(set).sorted(), forKey: key)
    }
}
