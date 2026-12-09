import Foundation

/// One-shot first-launch prompt: set account `openingBalance` (not a tx).
enum InitialBalanceStore {
    static let shownKey = "initialBalance.prompt.shown"

    /// Pure helpers for validation / eligibility (selftests + UI).
    enum Logic {
        /// Comma or dot decimals; finite; non-negative. Empty → 0.
        static func parseAmount(_ raw: String) -> Double? {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return 0 }
            let normalized = trimmed
                .replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: ",", with: ".")
            guard let value = Double(normalized), value.isFinite, value >= 0 else { return nil }
            return (value * 100).rounded() / 100
        }

        /// Offer only on a fresh empty ledger that has not seen this prompt.
        /// `openingBalances` are raw account opening amounts (not labeled tuples —
        /// Swift forbids single-element labeled tuple types).
        static func shouldOffer(
            shown: Bool,
            onboardingDone: Bool,
            needsAccountGate: Bool,
            transactionCount: Int,
            openingBalances: [Double]
        ) -> Bool {
            guard onboardingDone, !needsAccountGate else { return false }
            guard !shown else { return false }
            if transactionCount > 0 { return false }
            if openingBalances.contains(where: { abs($0) > 0.000_05 }) { return false }
            return true
        }

        /// Opening balance changes wallet total without creating income/expense rows.
        static func balanceAfterOpening(
            opening: Double,
            signedTransactionSum: Double
        ) -> Double {
            ((opening + signedTransactionSum) * 100).rounded() / 100
        }
    }

    static var wasShown: Bool {
        UserDefaults.standard.bool(forKey: shownKey)
    }

    static func markShown() {
        UserDefaults.standard.set(true, forKey: shownKey)
        UbiquitousSettingsMirror.pushUserDefaultsKey(shownKey)
    }

    static func shouldOffer(
        onboardingDone: Bool,
        needsAccountGate: Bool,
        transactionCount: Int,
        accounts: [MoneyAccount]
    ) -> Bool {
        let openings = accounts.map(\.openingBalance)
        let eligible = Logic.shouldOffer(
            shown: wasShown,
            onboardingDone: onboardingDone,
            needsAccountGate: needsAccountGate,
            transactionCount: transactionCount,
            openingBalances: openings
        )
        // Upgrade / migrated installs: permanently suppress without showing.
        if !eligible, !wasShown, (transactionCount > 0
            || openings.contains(where: { abs($0) > 0.000_05 })) {
            markShown()
        }
        return Logic.shouldOffer(
            shown: wasShown,
            onboardingDone: onboardingDone,
            needsAccountGate: needsAccountGate,
            transactionCount: transactionCount,
            openingBalances: openings
        )
    }

    #if DEBUG
    static func resetForTesting() {
        UserDefaults.standard.removeObject(forKey: shownKey)
    }

    static func debugSelfCheck() -> [String] {
        var failures: [String] = []

        if Logic.parseAmount("12,5") != 12.5 {
            failures.append("parse 12,5")
        }
        if Logic.parseAmount("12.50") != 12.5 {
            failures.append("parse 12.50")
        }
        if Logic.parseAmount("") != 0 {
            failures.append("parse empty → 0")
        }
        if Logic.parseAmount("-3") != nil {
            failures.append("reject negative")
        }
        if Logic.parseAmount("abc") != nil {
            failures.append("reject non-numeric")
        }

        // Opening balance is not a transaction — signed sum unchanged.
        let after = Logic.balanceAfterOpening(opening: 100, signedTransactionSum: 0)
        if after != 100 {
            failures.append("opening-only balance \(after)")
        }
        let withSpend = Logic.balanceAfterOpening(opening: 100, signedTransactionSum: -30)
        if withSpend != 70 {
            failures.append("opening + spend \(withSpend)")
        }

        if Logic.shouldOffer(
            shown: false,
            onboardingDone: true,
            needsAccountGate: false,
            transactionCount: 0,
            openingBalances: [0]
        ) != true {
            failures.append("should offer fresh install")
        }
        if Logic.shouldOffer(
            shown: true,
            onboardingDone: true,
            needsAccountGate: false,
            transactionCount: 0,
            openingBalances: [0]
        ) != false {
            failures.append("suppress when shown")
        }
        if Logic.shouldOffer(
            shown: false,
            onboardingDone: true,
            needsAccountGate: false,
            transactionCount: 2,
            openingBalances: [0]
        ) != false {
            failures.append("suppress when txs exist")
        }
        if Logic.shouldOffer(
            shown: false,
            onboardingDone: true,
            needsAccountGate: false,
            transactionCount: 0,
            openingBalances: [50]
        ) != false {
            failures.append("suppress when opening already set")
        }
        if Logic.shouldOffer(
            shown: false,
            onboardingDone: true,
            needsAccountGate: true,
            transactionCount: 0,
            openingBalances: [0]
        ) != false {
            failures.append("wait for account gate")
        }

        return failures
    }
    #endif
}
