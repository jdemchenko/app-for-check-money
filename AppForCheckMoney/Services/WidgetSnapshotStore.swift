import Foundation
import WidgetKit

/// Publishes Home / balance snapshot for the iPhone widget.
/// Uses Keychain Sharing (Personal Team–safe) — not App Groups.
enum WidgetSnapshotStore {
    typealias Snapshot = SharedWidgetSnapshot
    /// Days included in the large-widget sparkline (oldest → newest).
    static let recentDayCount = 7

    static func save(_ snapshot: Snapshot) {
        SharedWidgetSnapshotStore.save(snapshot)
        // One WidgetKit fan-out: reloadAll covers every kind (incl. lock widgets).
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func load() -> Snapshot? {
        SharedWidgetSnapshotStore.load()
    }

    @MainActor
    static func publish(
        transactions: [MoneyTransaction],
        displayCurrency: AppCurrency,
        settings: AppSettingsStore,
        accounts: [MoneyAccount] = []
    ) {
        let cal = Calendar.current
        let now = Date.now
        let dayStart = cal.startOfDay(for: now)
        guard let monthStart = cal.date(from: cal.dateComponents([.year, .month], from: now)) else { return }
        let weekStart = cal.date(
            from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)
        ) ?? dayStart

        // Total balance across accounts in display currency (BYN-first FX via AccountLedger).
        // Prefer include-in-Home set (same as Home hero); if none flagged, sum all non-archived
        // (one account → that balance; zero accounts → 0).
        let preferHome = accounts.contains { !$0.isArchived && $0.includeInHome }
        let balanceAccounts = accounts
            .filter { !$0.isArchived }
            .filter { preferHome ? $0.includeInHome : true }
        let balanceById = Dictionary(uniqueKeysWithValues: balanceAccounts.map { ($0.id, $0) })
        var signedByAccount: [String: Double] = [:]

        let budgetCur = settings.budgetCurrency
        let paceCurrency: AppCurrency = settings.budgetEnabled ? budgetCur : displayCurrency
        var todayExpense = 0.0
        var monthIncome = 0.0
        var monthExpense = 0.0
        var budgetSpent = 0.0
        var todayPace = 0.0
        var weekPace = 0.0
        var recentDaily = Array(repeating: 0.0, count: recentDayCount)
        let sparkWindowStart = cal.date(byAdding: .day, value: -(recentDayCount - 1), to: dayStart)

        for tx in transactions {
            let accountKey = tx.accountId.isEmpty ? AccountIDs.cashBYN : tx.accountId
            if let account = balanceById[accountKey] {
                signedByAccount[accountKey, default: 0] += CurrencyConverter.convert(
                    tx.signedAmount,
                    from: tx.currency,
                    to: account.currency
                )
            }

            let isExpense = tx.type == .expense
            let isIncome = tx.type == .income
            let inMonth = tx.date >= monthStart

            // Align day/week pace with Home budget: exclude goal / debt / account transfers.
            let countsTowardSpend = isExpense && !tx.isLedgerTransfer
            if countsTowardSpend, tx.date >= dayStart {
                todayExpense += tx.amountIn(displayCurrency)
                todayPace += tx.amountIn(paceCurrency)
            }
            if countsTowardSpend, tx.date >= weekStart {
                weekPace += tx.amountIn(paceCurrency)
            }
            if isIncome, inMonth {
                monthIncome += tx.amountIn(displayCurrency)
            }
            if isExpense, inMonth {
                monthExpense += tx.amountIn(displayCurrency)
                if settings.budgetEnabled, !tx.isLedgerTransfer {
                    budgetSpent += tx.amountIn(budgetCur)
                }
            }
            if countsTowardSpend, let windowStart = sparkWindowStart {
                let day = cal.startOfDay(for: tx.date)
                if day >= windowStart, day <= dayStart {
                    let offset = cal.dateComponents([.day], from: windowStart, to: day).day ?? -1
                    if offset >= 0, offset < recentDayCount {
                        recentDaily[offset] += tx.amountIn(displayCurrency)
                    }
                }
            }
        }

        var totalBalance = 0.0
        for account in balanceAccounts {
            let native = ((account.openingBalance + (signedByAccount[account.id] ?? 0)) * 100).rounded() / 100
            let converted = CurrencyConverter.convert(native, from: account.currency, to: displayCurrency)
            totalBalance += (converted * 100).rounded() / 100
        }

        let monthCashflow = monthIncome - monthExpense
        let lang = resolvedLanguageCode(settings.preferredLanguage)
        let recentExpenses = recentExpenseRows(
            transactions: transactions,
            displayCurrency: displayCurrency,
            languageCode: lang,
            limit: 3
        )

        save(
            Snapshot(
                updatedAt: now,
                todayExpense: todayExpense,
                totalBalance: totalBalance,
                monthBalance: monthCashflow,
                monthExpense: monthExpense,
                currencySymbol: displayCurrency.displaySymbol,
                currencyCode: displayCurrency.code,
                budgetEnabled: settings.budgetEnabled,
                budgetAmount: settings.budgetAmount,
                budgetSpent: settings.budgetEnabled ? budgetSpent : 0,
                recentDailyExpenses: recentDaily,
                recentExpenses: recentExpenses,
                appearanceRaw: settings.appearance.rawValue,
                languageCode: lang
            )
        )

        LiveActivityController.sync(
            transactions: transactions,
            displayCurrency: displayCurrency,
            settings: settings,
            now: now,
            calendar: cal,
            todaySpent: todayPace,
            weekSpent: weekPace
        )
    }

    private static func resolvedLanguageCode(_ language: AppLanguage) -> String {
        if let code = language.localizationCode { return code }
        return Locale.autoupdatingCurrent.language.languageCode?.identifier ?? "ru"
    }

    /// Newest ordinary expenses for the large Home widget list.
    private static func recentExpenseRows(
        transactions: [MoneyTransaction],
        displayCurrency: AppCurrency,
        languageCode: String,
        limit: Int
    ) -> [SharedWidgetRecentExpense] {
        guard limit > 0 else { return [] }
        let rows = transactions
            .filter { $0.type == .expense && !$0.isLedgerTransfer }
            .sorted { $0.date > $1.date }
            .prefix(limit)
        return rows.map { tx in
            let note = tx.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title: String = {
                if !note.isEmpty { return note }
                if let seed = SharedCategoryLocalization.name(
                    seedKey: tx.categoryId,
                    languageCode: languageCode
                ) {
                    return seed
                }
                switch SharedCategoryLocalization.normalizeLanguageCode(languageCode) {
                case "en": return "Expense"
                case "be": return "Выдатак"
                default: return "Расход"
                }
            }()
            return SharedWidgetRecentExpense(
                title: title,
                amount: tx.amountIn(displayCurrency),
                colorHex: WidgetCategoryChrome.colorHex(forCategoryId: tx.categoryId),
                symbolName: WidgetCategoryChrome.symbolName(forCategoryId: tx.categoryId)
            )
        }
    }

    /// Expense totals per calendar day for the last `dayCount` days (oldest → newest).
    static func recentDailyExpenses(
        transactions: [MoneyTransaction],
        displayCurrency: AppCurrency,
        endingAt dayStart: Date,
        dayCount: Int,
        calendar: Calendar = .current
    ) -> [Double] {
        guard dayCount > 0 else { return [] }
        guard let windowStart = calendar.date(byAdding: .day, value: -(dayCount - 1), to: dayStart) else {
            return Array(repeating: 0, count: dayCount)
        }
        var totals = Array(repeating: 0.0, count: dayCount)
        for tx in transactions where tx.type == .expense {
            let day = calendar.startOfDay(for: tx.date)
            guard day >= windowStart, day <= dayStart else { continue }
            let offset = calendar.dateComponents([.day], from: windowStart, to: day).day ?? 0
            guard offset >= 0, offset < dayCount else { continue }
            totals[offset] += tx.amountIn(displayCurrency)
        }
        return totals
    }
}
