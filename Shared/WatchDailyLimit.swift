import Foundation

/// Daily allotment derived from the phone monthly budget.
/// Callers must pass `todayExpense` / `budgetSpent` in the **same currency** as `budgetAmount`
/// (budget currency). Display-currency spend belongs only in “today spent” labels.
/// Honest UX: when budget is off, complications fall back to today spend / month balance.
enum WatchDailyLimit {
    /// Calendar days in the month containing `date`.
    static func daysInMonth(for date: Date = .now, calendar: Calendar = .current) -> Int {
        calendar.range(of: .day, in: .month, for: date)?.count ?? 30
    }

    /// Soft daily ceiling = monthly budget / days in month (budget currency).
    static func dailyAllotment(budgetAmount: Double, date: Date = .now, calendar: Calendar = .current) -> Double {
        guard budgetAmount > 0 else { return 0 }
        let days = Double(daysInMonth(for: date, calendar: calendar))
        guard days > 0 else { return 0 }
        return ((budgetAmount / days) * 100).rounded() / 100
    }

    /// Remaining of today’s soft daily ceiling (may be negative when overspent).
    /// `todayExpense` must be today’s spend in **budget currency**.
    static func remainingToday(
        budgetEnabled: Bool,
        budgetAmount: Double,
        todayExpense: Double,
        date: Date = .now,
        calendar: Calendar = .current
    ) -> Double? {
        guard budgetEnabled, budgetAmount > 0 else { return nil }
        let allotment = dailyAllotment(budgetAmount: budgetAmount, date: date, calendar: calendar)
        return ((allotment - todayExpense) * 100).rounded() / 100
    }

    /// Month budget remaining (phone “бюджет месяца”) — both amounts in budget currency.
    static func remainingMonth(
        budgetEnabled: Bool,
        budgetAmount: Double,
        budgetSpent: Double
    ) -> Double? {
        guard budgetEnabled, budgetAmount > 0 else { return nil }
        return ((budgetAmount - budgetSpent) * 100).rounded() / 100
    }

    /// Progress 0…1 of today’s soft daily ceiling (`todayExpense` in budget currency).
    static func todayProgress(
        budgetEnabled: Bool,
        budgetAmount: Double,
        todayExpense: Double,
        date: Date = .now,
        calendar: Calendar = .current
    ) -> Double {
        guard budgetEnabled, budgetAmount > 0 else { return 0 }
        let allotment = dailyAllotment(budgetAmount: budgetAmount, date: date, calendar: calendar)
        guard allotment > 0 else { return 0 }
        return min(1, max(0, todayExpense / allotment))
    }
}
