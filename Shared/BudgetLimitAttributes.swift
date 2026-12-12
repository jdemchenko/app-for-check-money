import Foundation
import ActivityKit

/// Live Activity payload: remaining daily / weekly pace from the monthly budget + today spent.
/// Shared by the iPhone app (ActivityKit updates) and `CheckMoneyPhoneWidgets` (presentation).
struct BudgetLimitAttributes: ActivityAttributes {
    /// Fixed attributes stay empty — all values refresh with each expense.
    struct ContentState: Codable, Hashable {
        var updatedAt: Date
        var todaySpent: Double
        var weekSpent: Double
        var dailyRemaining: Double
        var weeklyRemaining: Double
        var dailyLimit: Double
        var weeklyLimit: Double
        var currencyCode: String
        var currencySymbol: String
        var languageCode: String
        var budgetEnabled: Bool

        var dailyProgress: Double {
            guard dailyLimit > 0 else { return 0 }
            return min(1, max(0, todaySpent / dailyLimit))
        }

        var weeklyProgress: Double {
            guard weeklyLimit > 0 else { return 0 }
            return min(1, max(0, weekSpent / weeklyLimit))
        }

        var isDailyOver: Bool { budgetEnabled && dailyLimit > 0 && todaySpent > dailyLimit }
        var isWeeklyOver: Bool { budgetEnabled && weeklyLimit > 0 && weekSpent > weeklyLimit }
    }
}

/// Pure math for Live Activity content (also covered by `scripts/live-activity-selftest.mjs`).
enum BudgetLimitLiveMath {
    /// Calendar-month pace: daily = monthly / daysInMonth, weekly = daily × 7.
    static func limits(
        monthlyBudget: Double,
        budgetEnabled: Bool,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> (daily: Double, weekly: Double) {
        guard budgetEnabled, monthlyBudget > 0 else { return (0, 0) }
        let days = Double(calendar.range(of: .day, in: .month, for: now)?.count ?? 30)
        guard days > 0 else { return (0, 0) }
        let daily = roundMoney(monthlyBudget / days)
        let weekly = roundMoney(daily * 7)
        return (daily, weekly)
    }

    static func remaining(limit: Double, spent: Double) -> Double {
        guard limit > 0 else { return 0 }
        return max(0, roundMoney(limit - spent))
    }

    static func roundMoney(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    static func weekSpend(
        amountsDated: [(date: Date, amount: Double)],
        now: Date = .now,
        calendar: Calendar = .current
    ) -> Double {
        guard let weekStart = calendar.date(
            from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)
        ) else {
            return 0
        }
        let total = amountsDated.reduce(0.0) { partial, row in
            guard row.date >= weekStart else { return partial }
            return partial + row.amount
        }
        return roundMoney(total)
    }

    static func makeState(
        todaySpent: Double,
        weekSpent: Double,
        monthlyBudget: Double,
        budgetEnabled: Bool,
        currencyCode: String,
        currencySymbol: String,
        languageCode: String,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> BudgetLimitAttributes.ContentState {
        let caps = limits(
            monthlyBudget: monthlyBudget,
            budgetEnabled: budgetEnabled,
            now: now,
            calendar: calendar
        )
        let today = roundMoney(todaySpent)
        let week = roundMoney(weekSpent)
        return BudgetLimitAttributes.ContentState(
            updatedAt: now,
            todaySpent: today,
            weekSpent: week,
            dailyRemaining: remaining(limit: caps.daily, spent: today),
            weeklyRemaining: remaining(limit: caps.weekly, spent: week),
            dailyLimit: caps.daily,
            weeklyLimit: caps.weekly,
            currencyCode: currencyCode,
            currencySymbol: currencySymbol,
            languageCode: languageCode,
            budgetEnabled: budgetEnabled && monthlyBudget > 0
        )
    }
}
