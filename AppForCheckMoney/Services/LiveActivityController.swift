import Foundation
import ActivityKit
import OSLog

extension Notification.Name {
    /// Settings toggle turned on — root host republishes widget + Live Activity from the ledger.
    static let checkMoneyLiveActivityShouldRefresh = Notification.Name(
        "checkMoneyLiveActivityShouldRefresh"
    )
}

/// Starts / updates / ends the budget-pace Live Activity on Lock Screen + Dynamic Island.
@MainActor
enum LiveActivityController {
    private static let log = Logger(subsystem: "com.jdemchenko.CheckMoney", category: "LiveActivity")

    /// System Focus / Settings gate for Live Activities (ActivityKit).
    static var areActivitiesEnabled: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    /// Sync from the same publish path as Home Screen widgets (manual, voice, Siri, Apple Pay).
    /// Pass precomputed `todaySpent` / `weekSpent` from a shared ledger walk when available.
    static func sync(
        transactions: [MoneyTransaction],
        displayCurrency: AppCurrency,
        settings: AppSettingsStore,
        now: Date = .now,
        calendar: Calendar = .current,
        todaySpent: Double? = nil,
        weekSpent: Double? = nil
    ) {
        guard settings.liveActivityEnabled else {
            endAll(dismissal: .immediate)
            return
        }

        // When the monthly limit is on, spend + ceiling share budget currency (same as Home).
        // When off, show today in the display currency.
        let paceCurrency: AppCurrency = settings.budgetEnabled ? settings.budgetCurrency : displayCurrency
        let resolvedToday: Double
        let resolvedWeek: Double
        if let todaySpent, let weekSpent {
            resolvedToday = todaySpent
            resolvedWeek = weekSpent
        } else {
            let dayStart = calendar.startOfDay(for: now)
            let weekStart = calendar.date(
                from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)
            ) ?? dayStart
            resolvedToday = transactions
                .filter { $0.type == .expense && !$0.isLedgerTransfer && $0.date >= dayStart }
                .reduce(0.0) { $0 + $1.amountIn(paceCurrency) }
            resolvedWeek = transactions
                .filter { $0.type == .expense && !$0.isLedgerTransfer && $0.date >= weekStart }
                .reduce(0.0) { $0 + $1.amountIn(paceCurrency) }
        }

        let languageCode: String = {
            if let code = settings.preferredLanguage.localizationCode { return code }
            return Locale.autoupdatingCurrent.language.languageCode?.identifier ?? "ru"
        }()

        let state = BudgetLimitLiveMath.makeState(
            todaySpent: resolvedToday,
            weekSpent: resolvedWeek,
            monthlyBudget: settings.budgetAmount,
            budgetEnabled: settings.budgetEnabled,
            currencyCode: paceCurrency.code,
            currencySymbol: paceCurrency.displaySymbol,
            languageCode: languageCode,
            now: now,
            calendar: calendar
        )

        apply(state: state)
    }

    static func apply(state: BudgetLimitAttributes.ContentState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            log.info("Live Activities disabled by system")
            return
        }

        let stale = calendarEndOfDay(from: state.updatedAt)
        let content = ActivityContent(state: state, staleDate: stale)

        let existing = Activity<BudgetLimitAttributes>.activities
        if let activity = existing.first {
            Task {
                // End-of-day staleDate marks yesterday’s spend; always push a fresh content
                // state so a foreground / publish after midnight resets “today”.
                await activity.update(content)
            }
            // Keep a single activity - end any extras from prior builds.
            for extra in existing.dropFirst() {
                Task {
                    await extra.end(nil, dismissalPolicy: .immediate)
                }
            }
            return
        }

        do {
            _ = try Activity.request(
                attributes: BudgetLimitAttributes(),
                content: content,
                pushType: nil
            )
            log.info("Live Activity started")
        } catch {
            // Domain/code only — no personal budget figures in unified logs.
            let ns = error as NSError
            log.error(
                "Live Activity request failed domain=\(ns.domain, privacy: .public) code=\(ns.code, privacy: .public)"
            )
        }
    }

    static func endAll(dismissal: ActivityUIDismissalPolicy = .immediate) {
        let activities = Activity<BudgetLimitAttributes>.activities
        guard !activities.isEmpty else { return }
        for activity in activities {
            Task {
                await activity.end(nil, dismissalPolicy: dismissal)
            }
        }
        log.info("Live Activity ended (\(activities.count))")
    }

    private static func calendarEndOfDay(from date: Date, calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: DateComponents(day: 1, second: -1), to: start) ?? date.addingTimeInterval(3600)
    }
}
