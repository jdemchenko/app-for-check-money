import Foundation
import SwiftData

/// Person-level debt: I owe someone, or they owe me. Progress = linked History moves.
@Model
final class MoneyDebt {
    var id: String = ""
    var personName: String = ""
    var amount: Double = 0
    var currencyRaw: String = AppCurrency.byn.rawValue
    /// `iOwe` | `owedToMe`
    var directionRaw: String = DebtDirection.iOwe.rawValue
    var note: String?
    var createdAt: Date = Date()
    var settledAt: Date?
    /// Account used for settle / receive money moves.
    var accountId: String?

    init(
        id: String = UUID().uuidString,
        personName: String,
        amount: Double,
        currency: AppCurrency = .byn,
        direction: DebtDirection,
        note: String? = nil,
        createdAt: Date = .now,
        settledAt: Date? = nil,
        accountId: String? = nil
    ) {
        self.id = id
        self.personName = personName
        self.amount = max(0, amount)
        self.currencyRaw = currency.rawValue
        self.directionRaw = direction.rawValue
        self.note = note
        self.createdAt = createdAt
        self.settledAt = settledAt
        self.accountId = accountId
    }

    var currency: AppCurrency {
        get { AppCurrency.parse(currencyRaw) }
        set { currencyRaw = newValue.rawValue }
    }

    var direction: DebtDirection {
        get { DebtDirection(rawValue: directionRaw) ?? .iOwe }
        set { directionRaw = newValue.rawValue }
    }

    var isSettled: Bool { settledAt != nil }

    func settle(at date: Date = .now) {
        settledAt = date
    }

    func progress(paid: Double) -> Double {
        guard amount > 0 else { return 0 }
        return min(1, max(0, paid / amount))
    }
}

enum DebtDirection: String, CaseIterable, Identifiable, Codable {
    case iOwe
    case owedToMe

    var id: String { rawValue }

    var title: String {
        switch self {
        case .iOwe: return L10n.string("debt.iOwe")
        case .owedToMe: return L10n.string("debt.owedToMe")
        }
    }
}
