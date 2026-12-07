import Foundation

/// Pure ledger math — balances, FX totals, goal progress. Covered by self-tests.
enum AccountLedger {
    struct BalanceLine: Equatable {
        let accountId: String
        let name: String
        let currency: AppCurrency
        /// Balance in the account's own currency.
        let native: Double
        /// Same balance converted to display currency.
        let display: Double
    }

    struct Totals: Equatable {
        let lines: [BalanceLine]
        let displayCurrency: AppCurrency
        var totalDisplay: Double { lines.reduce(0) { $0 + $1.display } }
    }

    static func balance(
        account: MoneyAccount,
        transactions: [MoneyTransaction]
    ) -> Double {
        let mine = transactions.filter { tx in
            if !tx.accountId.isEmpty { return tx.accountId == account.id }
            // Legacy rows without accountId land on the default cash BYN wallet.
            return account.id == AccountIDs.cashBYN
        }
        let signed = mine.reduce(0.0) { partial, tx in
            partial + CurrencyConverter.convert(tx.signedAmount, from: tx.currency, to: account.currency)
        }
        return ((account.openingBalance + signed) * 100).rounded() / 100
    }

    /// - Parameter includeInHomeOnly: when true (Home / widget), only flagged accounts.
    static func totals(
        accounts: [MoneyAccount],
        transactions: [MoneyTransaction],
        displayCurrency: AppCurrency,
        includeInHomeOnly: Bool = false
    ) -> Totals {
        let active = accounts
            .filter { !$0.isArchived }
            .filter { includeInHomeOnly ? $0.includeInHome : true }
            .sorted { $0.sortOrder < $1.sortOrder }
        let lines: [BalanceLine] = active.map { account in
            let native = balance(account: account, transactions: transactions)
            let display = CurrencyConverter.convert(native, from: account.currency, to: displayCurrency)
            return BalanceLine(
                accountId: account.id,
                name: account.name,
                currency: account.currency,
                native: native,
                display: (display * 100).rounded() / 100
            )
        }
        return Totals(lines: lines, displayCurrency: displayCurrency)
    }

    /// Piggy progress from History rows linked to this goal (expenses = top-ups).
    static func goalProgress(
        goal: MoneyGoal,
        accounts: [MoneyAccount] = [],
        transactions: [MoneyTransaction]
    ) -> (current: Double, ratio: Double) {
        let linked = transactions.filter {
            $0.linkKind == .goal && $0.linkId == goal.id
        }
        var current = linked.reduce(0.0) { partial, tx in
            let converted = CurrencyConverter.convert(tx.amount, from: tx.currency, to: goal.currency)
            // Expense from source account → money into piggy; income linked → withdrawal.
            return partial + (tx.type == .expense ? converted : -converted)
        }
        current = max(0, (current * 100).rounded() / 100)
        _ = accounts // reserved for FX helpers / callers that still pass accounts
        return (current, goal.progress(currentBalance: current))
    }

    /// Create a top-up expense on the source account and link it to the goal.
    static func makeGoalTopUpTransaction(
        goal: MoneyGoal,
        amount: Double,
        source: EntrySource = .manual,
        date: Date = .now,
        note: String? = nil
    ) -> MoneyTransaction {
        let rounded = (amount * 100).rounded() / 100
        return MoneyTransaction(
            amount: rounded,
            type: .expense,
            categoryId: "savings",
            note: note ?? goal.name,
            date: date,
            source: source,
            currency: goal.currency,
            accountId: goal.accountId,
            linkKind: .goal,
            linkId: goal.id
        )
    }

    /// Paid / received so far toward a debt (linked History rows).
    static func debtProgress(
        debt: MoneyDebt,
        transactions: [MoneyTransaction]
    ) -> (paid: Double, remaining: Double, ratio: Double) {
        let linked = transactions.filter {
            $0.linkKind == .debt && $0.linkId == debt.id
        }
        var paid = linked.reduce(0.0) { partial, tx in
            partial + CurrencyConverter.convert(tx.amount, from: tx.currency, to: debt.currency)
        }
        paid = max(0, (paid * 100).rounded() / 100)
        let remaining = max(0, ((debt.amount - paid) * 100).rounded() / 100)
        return (paid, remaining, debt.progress(paid: paid))
    }

    /// Partial settle: iOwe → expense from account; owedToMe → income to account.
    static func makeDebtSettleTransaction(
        debt: MoneyDebt,
        amount: Double,
        accountId: String,
        source: EntrySource = .manual,
        date: Date = .now
    ) -> MoneyTransaction {
        let rounded = (amount * 100).rounded() / 100
        let type: TransactionType = debt.direction == .iOwe ? .expense : .income
        let categoryId = debt.direction == .iOwe ? "other-expense" : "other-income"
        return MoneyTransaction(
            amount: rounded,
            type: type,
            categoryId: categoryId,
            note: debt.personName,
            date: date,
            source: source,
            currency: debt.currency,
            accountId: accountId,
            linkKind: .debt,
            linkId: debt.id
        )
    }
}
