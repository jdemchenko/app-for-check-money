import Foundation
import SwiftData

/// Multi-currency wallet / card / cash pot. Transactions optionally belong to an account.
@Model
final class MoneyAccount {
    /// Business id (deterministic for seeded cash). Not CloudKit-unique.
    var id: String = ""
    var name: String = ""
    var currencyRaw: String = AppCurrency.byn.rawValue
    var spaceId: String = SpaceIDs.privateDefault
    var sortOrder: Int = 0
    var isArchived: Bool = false
    var symbolName: String = "banknote"
    /// Opening balance in account currency (can be 0).
    var openingBalance: Double = 0
    var createdAt: Date = Date()
    /// When true, balance is included in Home / widget total (display currency).
    var includeInHome: Bool = true
    /// Default target for voice / manual / Apple Pay when the phrase does not name an account.
    var isPrimary: Bool = false

    init(
        id: String = UUID().uuidString,
        name: String,
        currency: AppCurrency = .byn,
        spaceId: String = SpaceIDs.privateDefault,
        sortOrder: Int = 0,
        isArchived: Bool = false,
        symbolName: String = "banknote",
        openingBalance: Double = 0,
        createdAt: Date = .now,
        includeInHome: Bool = true,
        isPrimary: Bool = false
    ) {
        self.id = id
        self.name = name
        self.currencyRaw = currency.rawValue
        self.spaceId = spaceId
        self.sortOrder = sortOrder
        self.isArchived = isArchived
        self.symbolName = symbolName
        self.openingBalance = openingBalance
        self.createdAt = createdAt
        self.includeInHome = includeInHome
        self.isPrimary = isPrimary
    }

    var currency: AppCurrency {
        get { AppCurrency.parse(currencyRaw) }
        set { currencyRaw = newValue.rawValue }
    }
}

enum AccountIDs {
    static let cashBYN = "account-cash-byn"
    /// Optional first-run initial-balance targets (created only if chosen).
    static let promptCash = "account-prompt-cash"
    static let promptCard = "account-prompt-card"
}

/// Resolve primary / named accounts without hard-coding cash BYN everywhere.
enum AccountCatalog {
    /// Active (non-archived) accounts, sortOrder ascending.
    static func active(_ accounts: [MoneyAccount]) -> [MoneyAccount] {
        accounts.filter { !$0.isArchived }.sorted { $0.sortOrder < $1.sortOrder }
    }

    /// Primary account for default voice / manual / Apple Pay booking.
    /// Falls back to seeded cash BYN, then first active account.
    static func primaryId(in accounts: [MoneyAccount]) -> String {
        if let primary = accounts.first(where: { $0.isPrimary && !$0.isArchived }) {
            return primary.id
        }
        if let cash = accounts.first(where: { $0.id == AccountIDs.cashBYN && !$0.isArchived }) {
            return cash.id
        }
        return active(accounts).first?.id ?? AccountIDs.cashBYN
    }

    static func primary(in accounts: [MoneyAccount]) -> MoneyAccount? {
        let id = primaryId(in: accounts)
        return accounts.first(where: { $0.id == id }) ?? active(accounts).first
    }

    /// Mark `id` as the only primary among active accounts.
    static func setPrimary(id: String, in accounts: [MoneyAccount]) {
        for account in accounts {
            account.isPrimary = (account.id == id) && !account.isArchived
        }
    }

    /// Ensure exactly one primary among active accounts (seed / migration).
    static func ensurePrimary(in accounts: [MoneyAccount]) {
        let live = active(accounts)
        guard !live.isEmpty else { return }
        if live.contains(where: \.isPrimary) { return }
        if let cash = live.first(where: { $0.id == AccountIDs.cashBYN }) {
            cash.isPrimary = true
        } else {
            live[0].isPrimary = true
        }
    }
}
