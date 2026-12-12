import Foundation

/// Cross-account family / couple ledger (CloudKit CKShare). Separate from private SwiftData.
enum SharedBudgetRole: String, Codable, CaseIterable {
    case owner
    case participant
}

enum SharedBudgetShareStatus: String, Codable, CaseIterable, Identifiable {
    case idle
    case inviting
    case active
    case disconnected
    case unavailable
    case error

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .idle: return "share.status.idle"
        case .inviting: return "share.status.inviting"
        case .active: return "share.status.active"
        case .disconnected: return "share.status.disconnected"
        case .unavailable: return "share.status.unavailable"
        case .error: return "share.status.error"
        }
    }
}

struct SharedBudgetTransaction: Codable, Identifiable, Hashable {
    var id: String
    var amount: Double
    var typeRaw: String
    var note: String?
    var date: Date
    var categoryName: String
    var createdByDisplay: String
    var recordName: String?

    var type: TransactionType {
        get { TransactionType(rawValue: typeRaw) ?? .expense }
        set { typeRaw = newValue.rawValue }
    }

    init(
        id: String = UUID().uuidString,
        amount: Double,
        type: TransactionType,
        note: String? = nil,
        date: Date = .now,
        categoryName: String,
        createdByDisplay: String,
        recordName: String? = nil
    ) {
        self.id = id
        self.amount = amount
        self.typeRaw = type.rawValue
        self.note = note
        self.date = date
        self.categoryName = categoryName
        self.createdByDisplay = createdByDisplay
        self.recordName = recordName
    }
}

struct SharedBudgetState: Codable, Equatable {
    var budgetId: String
    var name: String
    var currencyRaw: String
    var statusRaw: String
    var roleRaw: String
    var zoneName: String?
    var rootRecordName: String?
    var shareRecordName: String?
    var shareURLString: String?
    var ownerDisplayName: String?
    var lastError: String?
    var updatedAt: Date
    var transactions: [SharedBudgetTransaction]

    var status: SharedBudgetShareStatus {
        get { SharedBudgetShareStatus(rawValue: statusRaw) ?? .idle }
        set { statusRaw = newValue.rawValue }
    }

    var role: SharedBudgetRole {
        get { SharedBudgetRole(rawValue: roleRaw) ?? .owner }
        set { roleRaw = newValue.rawValue }
    }

    var currency: AppCurrency {
        get { AppCurrency.parse(currencyRaw) }
        set { currencyRaw = newValue.rawValue }
    }

    var balance: Double {
        transactions.reduce(0) { partial, tx in
            partial + (tx.type == .income ? tx.amount : -tx.amount)
        }
    }

    static func empty(name: String, currency: AppCurrency) -> SharedBudgetState {
        SharedBudgetState(
            budgetId: UUID().uuidString,
            name: name,
            currencyRaw: currency.rawValue,
            statusRaw: SharedBudgetShareStatus.idle.rawValue,
            roleRaw: SharedBudgetRole.owner.rawValue,
            zoneName: nil,
            rootRecordName: nil,
            shareRecordName: nil,
            shareURLString: nil,
            ownerDisplayName: nil,
            lastError: nil,
            updatedAt: .now,
            transactions: []
        )
    }
}

enum SharedBudgetRecordType {
    static let budget = "CMSharedBudget"
    static let transaction = "CMSharedTxn"
}

enum SharedBudgetField {
    static let budgetId = "budgetId"
    static let name = "name"
    static let currencyRaw = "currencyRaw"
    static let createdAt = "createdAt"
    static let amount = "amount"
    static let typeRaw = "typeRaw"
    static let note = "note"
    static let date = "date"
    static let categoryName = "categoryName"
    static let createdByDisplay = "createdByDisplay"
    static let transactionId = "transactionId"
}
