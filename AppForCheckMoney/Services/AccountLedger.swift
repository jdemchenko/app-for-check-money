import Foundation

/// Pure ledger math - balances, FX totals, goal progress, piggy migration. Covered by self-tests.
enum AccountLedger {
    /// UserDefaults flag: one-shot legacy goal → piggy seed migration.
    static let goalPiggyMigrationFlagKey = "ledger.goalPiggyMigration.v1"

    /// Result of seeding one legacy goal (progress was linked-account balance).
    struct GoalPiggySeed: Equatable {
        let goalId: String
        let accountId: String
        /// Amount in goal currency that becomes the first linked top-up.
        let seedAmount: Double
        /// Opening-balance bump in account currency so net account balance does not jump.
        let openingBump: Double
    }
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

    /// Plan seeds for goals that still have zero linked History rows.
    ///
    /// Old model: goal progress = full linked account balance (money stayed on the account).
    /// New model: progress = linked top-up expenses (money leaves the account).
    /// To avoid a progress jump to 0 **and** a Home balance jump, seed a top-up equal to the
    /// current account balance (in goal currency) and bump `openingBalance` by the same
    /// amount in account currency. Net account balance stays put; piggy shows the old figure.
    static func planGoalPiggyMigration(
        goals: [MoneyGoal],
        accounts: [MoneyAccount],
        transactions: [MoneyTransaction]
    ) -> [GoalPiggySeed] {
        var seeds: [GoalPiggySeed] = []
        // Simulate opening bumps so multiple goals on one account do not over-seed.
        var openingDeltas: [String: Double] = [:]
        var synthetic = transactions

        for goal in goals {
            let alreadyLinked = synthetic.contains {
                $0.linkKind == .goal && $0.linkId == goal.id
            }
            if alreadyLinked { continue }
            guard let account = accounts.first(where: { $0.id == goal.accountId }) else { continue }

            // Recompute balance with any opening bumps already planned for this account.
            let bumpedOpening = account.openingBalance + (openingDeltas[account.id] ?? 0)
            let native = ((bumpedOpening + signedSum(account: account, transactions: synthetic)) * 100).rounded() / 100
            let seedNative = max(0, native)
            let seed = ((CurrencyConverter.convert(seedNative, from: account.currency, to: goal.currency) * 100).rounded()) / 100
            guard seed > 0.009 else { continue }

            let bump = ((CurrencyConverter.convert(seed, from: goal.currency, to: account.currency) * 100).rounded()) / 100
            openingDeltas[account.id, default: 0] += bump
            seeds.append(GoalPiggySeed(
                goalId: goal.id,
                accountId: account.id,
                seedAmount: seed,
                openingBump: bump
            ))
            // Append a synthetic expense so a second goal on the same account sees the post-seed books.
            synthetic.append(MoneyTransaction(
                amount: seed,
                type: .expense,
                categoryId: "savings",
                note: goal.name,
                date: goal.createdAt,
                currency: goal.currency,
                accountId: account.id,
                linkKind: .goal,
                linkId: goal.id
            ))
        }
        return seeds
    }

    private static func signedSum(account: MoneyAccount, transactions: [MoneyTransaction]) -> Double {
        let mine = transactions.filter { tx in
            if !tx.accountId.isEmpty { return tx.accountId == account.id }
            return account.id == AccountIDs.cashBYN
        }
        return mine.reduce(0.0) { partial, tx in
            partial + CurrencyConverter.convert(tx.signedAmount, from: tx.currency, to: account.currency)
        }
    }

    /// Apply planned piggy seeds: bump openings, insert linked top-ups. Idempotent per goal id.
    @discardableResult
    static func applyGoalPiggyMigration(
        seeds: [GoalPiggySeed],
        goals: [MoneyGoal],
        accounts: [MoneyAccount],
        insert: (MoneyTransaction) -> Void
    ) -> Int {
        guard !seeds.isEmpty else { return 0 }
        let goalsById = Dictionary(goals.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let accountsById = Dictionary(accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var applied = 0
        for seed in seeds {
            guard let goal = goalsById[seed.goalId],
                  let account = accountsById[seed.accountId]
            else { continue }
            account.openingBalance = ((account.openingBalance + seed.openingBump) * 100).rounded() / 100
            let tx = makeGoalTopUpTransaction(
                goal: goal,
                amount: seed.seedAmount,
                date: goal.createdAt,
                note: L10n.string("goals.migrationSeedNote")
            )
            insert(tx)
            applied += 1
        }
        return applied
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
