import Foundation
import SwiftData

@Model
final class MoneyTransaction {
    /// Business id (not CloudKit-unique — CloudKit forbids unique constraints).
    var id: String = ""
    var amount: Double = 0
    /// "expense" | "income"
    var typeRaw: String = TransactionType.expense.rawValue
    var categoryId: String = ""
    var note: String?
    var date: Date = Date()
    var createdAt: Date = Date()
    /// "manual" | "voice" | "applePay"
    var sourceRaw: String = EntrySource.manual.rawValue
    /// ISO-ish code stored per transaction: byn | rub | usd | eur.
    /// Missing/empty on legacy rows → treated as BYN (never rewritten in bulk).
    var currencyRaw: String = AppCurrency.byn.rawValue
    /// "" | cash | card — empty means unspecified (legacy rows).
    var paymentMethodRaw: String = ""
    /// Empty → default cash BYN account (`AccountIDs.cashBYN`).
    var accountId: String = ""
    /// Empty → private default space.
    var spaceId: String = SpaceIDs.privateDefault
    /// "" | goal | debt — marks piggy / debt money moves for limit accounting.
    var linkKindRaw: String = ""
    /// Linked goal / debt id when `linkKindRaw` is set.
    var linkId: String = ""

    init(
        id: String = UUID().uuidString,
        amount: Double,
        type: TransactionType,
        categoryId: String,
        note: String? = nil,
        date: Date = .now,
        createdAt: Date = .now,
        source: EntrySource = .manual,
        currency: AppCurrency = .byn,
        paymentMethod: PaymentMethod = .unspecified,
        accountId: String = AccountIDs.cashBYN,
        spaceId: String = SpaceIDs.privateDefault,
        linkKind: TransactionLinkKind = .none,
        linkId: String = ""
    ) {
        self.id = id
        self.amount = amount
        self.typeRaw = type.rawValue
        self.categoryId = categoryId
        self.note = note
        self.date = date
        self.createdAt = createdAt
        self.sourceRaw = source.rawValue
        self.currencyRaw = currency.rawValue
        self.paymentMethodRaw = paymentMethod.rawValue
        self.accountId = accountId
        self.spaceId = spaceId
        self.linkKindRaw = linkKind.rawValue
        self.linkId = linkId
    }

    var linkKind: TransactionLinkKind {
        get { TransactionLinkKind(rawValue: linkKindRaw) ?? .none }
        set { linkKindRaw = newValue.rawValue }
    }

    var isGoalOrDebtTransfer: Bool {
        linkKind == .goal || linkKind == .debt || linkKind == .transfer
    }

    /// Goal / debt / account-to-account moves (not ordinary spend/income).
    var isLedgerTransfer: Bool { isGoalOrDebtTransfer }

    var type: TransactionType {
        get { TransactionType(rawValue: typeRaw) ?? .expense }
        set { typeRaw = newValue.rawValue }
    }

    var source: EntrySource {
        get { EntrySource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    var currency: AppCurrency {
        get { AppCurrency.parse(currencyRaw) }
        set { currencyRaw = newValue.rawValue }
    }

    var paymentMethod: PaymentMethod {
        get { PaymentMethod.parse(paymentMethodRaw) }
        set { paymentMethodRaw = newValue.rawValue }
    }

    var signedAmount: Double {
        type == .income ? amount : -amount
    }

    /// Amount converted into a display currency (for totals only).
    func amountIn(_ display: AppCurrency) -> Double {
        CurrencyConverter.convert(amount, from: currency, to: display)
    }

    func signedAmountIn(_ display: AppCurrency) -> Double {
        type == .income ? amountIn(display) : -amountIn(display)
    }
}

enum EntrySource: String, Codable {
    case manual
    case voice
    /// Wallet / Shortcuts Transaction automation (silent Apple Pay log).
    case applePay
    /// Posted by `RecurringEngine` from an active rule.
    case recurring
}

enum TransactionLinkKind: String, Codable {
    case none = ""
    case goal
    case debt
    /// Paired expense+income legs for account↔account moves (same `linkId`).
    case transfer
}
