import Foundation
import SwiftData

/// Savings piggy bank. Progress = linked History transfers, not the source account balance.
@Model
final class MoneyGoal {
    var id: String = ""
    var name: String = ""
    /// Source account for top-ups (money leaves this account).
    var accountId: String = ""
    var targetAmount: Double = 0
    /// ISO currency — usually matches the linked account.
    var currencyRaw: String = AppCurrency.byn.rawValue
    var note: String?
    var createdAt: Date = Date()
    var isCompleted: Bool = false

    init(
        id: String = UUID().uuidString,
        name: String,
        accountId: String,
        targetAmount: Double,
        currency: AppCurrency = .byn,
        note: String? = nil,
        createdAt: Date = .now,
        isCompleted: Bool = false
    ) {
        self.id = id
        self.name = name
        self.accountId = accountId
        self.targetAmount = max(0, targetAmount)
        self.currencyRaw = currency.rawValue
        self.note = note
        self.createdAt = createdAt
        self.isCompleted = isCompleted
    }

    var currency: AppCurrency {
        get { AppCurrency.parse(currencyRaw) }
        set { currencyRaw = newValue.rawValue }
    }

    func progress(currentBalance: Double) -> Double {
        guard targetAmount > 0 else { return 0 }
        return min(1, max(0, currentBalance / targetAmount))
    }
}
