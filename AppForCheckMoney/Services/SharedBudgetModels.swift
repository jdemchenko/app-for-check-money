import Foundation
import CloudKit

/// Cross-account family / couple ledger (CloudKit CKShare). Separate from private SwiftData.
enum SharedBudgetRole: String, Codable, CaseIterable {
    case owner
    case participant
}

enum SharedBudgetShareStatus: String, Codable, CaseIterable, Identifiable {
    /// No shared budget on this device.
    case idle
    /// Owner created the budget / CKShare; nobody invited yet.
    case ready
    /// At least one non-owner participant is pending (or invite was actually sent).
    case inviting
    /// Partner accepted (or local user is a participant).
    case active
    case disconnected
    case unavailable
    case error

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .idle: return "share.status.idle"
        case .ready: return "share.status.ready"
        case .inviting: return "share.status.inviting"
        case .active: return "share.status.active"
        case .disconnected: return "share.status.disconnected"
        case .unavailable: return "share.status.unavailable"
        case .error: return "share.status.error"
        }
    }

    /// Settings row / list label: never show "invite sent" for ready, never invent rejected.
    var settingsLabelKey: String {
        switch self {
        case .idle, .disconnected:
            return titleKey
        default:
            return titleKey
        }
    }
}

/// Snapshot of a CKShare participant for the budget screen (owner excluded in UI lists).
struct SharedBudgetParticipantInfo: Codable, Identifiable, Hashable {
    var id: String
    var displayName: String
    /// pending | accepted | removed | unknown
    var acceptanceRaw: String
    var isOwner: Bool

    var acceptanceTitleKey: String {
        switch acceptanceRaw {
        case "pending": return "share.participant.pending"
        case "accepted": return "share.participant.accepted"
        case "removed": return "share.participant.removed"
        default: return "share.participant.unknown"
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
    /// Optional link to a shared wallet (`CMSharedAccount`). Empty = unassigned.
    var accountId: String?
    /// Optional link to a shared goal when this expense is a contribute debit (NEW-P1-3).
    var goalId: String?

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
        recordName: String? = nil,
        accountId: String? = nil,
        goalId: String? = nil
    ) {
        self.id = id
        self.amount = amount
        self.typeRaw = type.rawValue
        self.note = note
        self.date = date
        self.categoryName = categoryName
        self.createdByDisplay = createdByDisplay
        self.recordName = recordName
        self.accountId = accountId
        self.goalId = goalId
    }
}

/// Shared wallet inside the CKShare zone (not SwiftData `MoneyAccount`).
struct SharedBudgetAccount: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var openingBalance: Double
    var currencyRaw: String
    var createdByDisplay: String
    var createdAt: Date
    var updatedAt: Date
    var recordName: String?
    /// SF Symbol for quiet list chrome (additive CloudKit field).
    var symbolName: String

    var currency: AppCurrency {
        get { AppCurrency.parse(currencyRaw) }
        set { currencyRaw = newValue.rawValue }
    }

    init(
        id: String = UUID().uuidString,
        name: String,
        openingBalance: Double = 0,
        currencyRaw: String = AppCurrency.byn.rawValue,
        createdByDisplay: String,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        recordName: String? = nil,
        symbolName: String = "banknote"
    ) {
        self.id = id
        self.name = name
        self.openingBalance = openingBalance
        self.currencyRaw = currencyRaw
        self.createdByDisplay = createdByDisplay
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.recordName = recordName
        self.symbolName = symbolName.isEmpty ? "banknote" : symbolName
    }

    enum CodingKeys: String, CodingKey {
        case id, name, openingBalance, currencyRaw, createdByDisplay
        case createdAt, updatedAt, recordName, symbolName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        openingBalance = try c.decodeIfPresent(Double.self, forKey: .openingBalance) ?? 0
        currencyRaw = try c.decodeIfPresent(String.self, forKey: .currencyRaw) ?? AppCurrency.byn.rawValue
        createdByDisplay = try c.decodeIfPresent(String.self, forKey: .createdByDisplay) ?? ""
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .now
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .now
        recordName = try c.decodeIfPresent(String.self, forKey: .recordName)
        let symbol = try c.decodeIfPresent(String.self, forKey: .symbolName) ?? "banknote"
        symbolName = symbol.isEmpty ? "banknote" : symbol
    }

    /// Opening + signed shared transactions tagged with this account.
    func balance(in transactions: [SharedBudgetTransaction]) -> Double {
        let delta = transactions.reduce(0.0) { partial, tx in
            guard tx.accountId == id else { return partial }
            return partial + (tx.type == .income ? tx.amount : -tx.amount)
        }
        return ((openingBalance + delta) * 100).rounded() / 100
    }

    /// Quiet SF Symbol choices for shared wallets.
    static let symbolChoices = [
        "banknote", "creditcard", "wallet.pass", "house.fill", "cart.fill", "tram.fill",
    ]
}

/// Family savings goal living in the shared CloudKit zone (not SwiftData).
struct SharedBudgetGoal: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var targetAmount: Double
    var currentAmount: Double
    var note: String?
    var createdByDisplay: String
    var isCompleted: Bool
    var createdAt: Date
    var updatedAt: Date
    var recordName: String?

    var progressRatio: Double {
        guard targetAmount > 0 else { return 0 }
        return min(1, max(0, currentAmount / targetAmount))
    }

    init(
        id: String = UUID().uuidString,
        name: String,
        targetAmount: Double,
        currentAmount: Double = 0,
        note: String? = nil,
        createdByDisplay: String,
        isCompleted: Bool = false,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        recordName: String? = nil
    ) {
        self.id = id
        self.name = name
        self.targetAmount = max(0, targetAmount)
        self.currentAmount = max(0, currentAmount)
        self.note = note
        self.createdByDisplay = createdByDisplay
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.updatedAt = updatedAt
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
    /// Shared family goals (CMSharedGoal). Default empty for older caches.
    var goals: [SharedBudgetGoal]
    /// Shared wallets (CMSharedAccount). Default empty for older caches.
    var accounts: [SharedBudgetAccount]
    /// Non-owner participants from the last CKShare fetch (empty for older caches).
    var participants: [SharedBudgetParticipantInfo]
    /// Set only when an invite was really handed off (pending participant / activity success).
    var inviteOffered: Bool

    var status: SharedBudgetShareStatus {
        get {
            if let parsed = SharedBudgetShareStatus(rawValue: statusRaw) {
                return parsed
            }
            // Legacy / unknown raw values must not surface as a fake "rejected" label.
            return .idle
        }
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

    /// Total shared balance: sum of account opening balances + all shared transactions.
    /// Opening used to be ignored here — new shared wallets with a start amount looked empty.
    var balance: Double {
        let openings = accounts.reduce(0.0) { $0 + $1.openingBalance }
        let delta = transactions.reduce(0.0) { partial, tx in
            partial + (tx.type == .income ? tx.amount : -tx.amount)
        }
        return ((openings + delta) * 100).rounded() / 100
    }

    enum CodingKeys: String, CodingKey {
        case budgetId, name, currencyRaw, statusRaw, roleRaw
        case zoneName, rootRecordName, shareRecordName, shareURLString
        case ownerDisplayName, lastError, updatedAt, transactions, goals, accounts
        case participants, inviteOffered
    }

    init(
        budgetId: String,
        name: String,
        currencyRaw: String,
        statusRaw: String,
        roleRaw: String,
        zoneName: String?,
        rootRecordName: String?,
        shareRecordName: String?,
        shareURLString: String?,
        ownerDisplayName: String?,
        lastError: String?,
        updatedAt: Date,
        transactions: [SharedBudgetTransaction],
        goals: [SharedBudgetGoal] = [],
        accounts: [SharedBudgetAccount] = [],
        participants: [SharedBudgetParticipantInfo] = [],
        inviteOffered: Bool = false
    ) {
        self.budgetId = budgetId
        self.name = name
        self.currencyRaw = currencyRaw
        self.statusRaw = statusRaw
        self.roleRaw = roleRaw
        self.zoneName = zoneName
        self.rootRecordName = rootRecordName
        self.shareRecordName = shareRecordName
        self.shareURLString = shareURLString
        self.ownerDisplayName = ownerDisplayName
        self.lastError = lastError
        self.updatedAt = updatedAt
        self.transactions = transactions
        self.goals = goals
        self.accounts = accounts
        self.participants = participants
        self.inviteOffered = inviteOffered
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        budgetId = try c.decode(String.self, forKey: .budgetId)
        name = try c.decode(String.self, forKey: .name)
        currencyRaw = try c.decode(String.self, forKey: .currencyRaw)
        statusRaw = try c.decode(String.self, forKey: .statusRaw)
        roleRaw = try c.decode(String.self, forKey: .roleRaw)
        zoneName = try c.decodeIfPresent(String.self, forKey: .zoneName)
        rootRecordName = try c.decodeIfPresent(String.self, forKey: .rootRecordName)
        shareRecordName = try c.decodeIfPresent(String.self, forKey: .shareRecordName)
        shareURLString = try c.decodeIfPresent(String.self, forKey: .shareURLString)
        ownerDisplayName = try c.decodeIfPresent(String.self, forKey: .ownerDisplayName)
        lastError = try c.decodeIfPresent(String.self, forKey: .lastError)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        transactions = try c.decodeIfPresent([SharedBudgetTransaction].self, forKey: .transactions) ?? []
        goals = try c.decodeIfPresent([SharedBudgetGoal].self, forKey: .goals) ?? []
        accounts = try c.decodeIfPresent([SharedBudgetAccount].self, forKey: .accounts) ?? []
        participants = try c.decodeIfPresent([SharedBudgetParticipantInfo].self, forKey: .participants) ?? []
        inviteOffered = try c.decodeIfPresent(Bool.self, forKey: .inviteOffered) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(budgetId, forKey: .budgetId)
        try c.encode(name, forKey: .name)
        try c.encode(currencyRaw, forKey: .currencyRaw)
        try c.encode(statusRaw, forKey: .statusRaw)
        try c.encode(roleRaw, forKey: .roleRaw)
        try c.encodeIfPresent(zoneName, forKey: .zoneName)
        try c.encodeIfPresent(rootRecordName, forKey: .rootRecordName)
        try c.encodeIfPresent(shareRecordName, forKey: .shareRecordName)
        try c.encodeIfPresent(shareURLString, forKey: .shareURLString)
        try c.encodeIfPresent(ownerDisplayName, forKey: .ownerDisplayName)
        try c.encodeIfPresent(lastError, forKey: .lastError)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(transactions, forKey: .transactions)
        try c.encode(goals, forKey: .goals)
        try c.encode(accounts, forKey: .accounts)
        try c.encode(participants, forKey: .participants)
        try c.encode(inviteOffered, forKey: .inviteOffered)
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
            transactions: [],
            goals: [],
            accounts: [],
            participants: [],
            inviteOffered: false
        )
    }

    /// True when the share is usable for home / finances surfaces (no idle chrome).
    var isConfiguredForHome: Bool {
        status == .active
    }

    /// Owner/participant can write shared ledger (voice, manual txn, goals, accounts).
    /// Broader than Home glance: ready/inviting still allow the couple flow before accept.
    var canMutateLedger: Bool {
        status == .active || status == .inviting || status == .ready
    }
}

enum SharedBudgetStatusResolver {
    /// Derive owner-facing status from a live CKShare (+ optional local "invite offered" flag).
    static func ownerStatus(
        from share: CKShare,
        inviteOffered: Bool
    ) -> SharedBudgetShareStatus {
        let others = share.participants.filter { $0.role != .owner }
        if others.contains(where: { $0.acceptanceStatus == .accepted }) {
            return .active
        }
        if others.contains(where: { $0.acceptanceStatus == .pending }) || inviteOffered {
            return .inviting
        }
        return .ready
    }

    static func participantInfos(from share: CKShare) -> [SharedBudgetParticipantInfo] {
        share.participants.map { participant in
            let name: String
            if let components = participant.userIdentity.nameComponents {
                let formatted = PersonNameComponentsFormatter.localizedString(
                    from: components,
                    style: .default
                )
                name = formatted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? (participant.userIdentity.lookupInfo?.emailAddress
                        ?? participant.userIdentity.lookupInfo?.phoneNumber
                        ?? L10n.string("share.participant.unknownName"))
                    : formatted
            } else {
                name = participant.userIdentity.lookupInfo?.emailAddress
                    ?? participant.userIdentity.lookupInfo?.phoneNumber
                    ?? L10n.string("share.participant.unknownName")
            }
            let acceptance: String
            switch participant.acceptanceStatus {
            case .pending: acceptance = "pending"
            case .accepted: acceptance = "accepted"
            case .removed: acceptance = "removed"
            default: acceptance = "unknown"
            }
            let id = participant.userIdentity.userRecordID?.recordName
                ?? participant.userIdentity.lookupInfo?.emailAddress
                ?? participant.userIdentity.lookupInfo?.phoneNumber
                ?? UUID().uuidString
            return SharedBudgetParticipantInfo(
                id: id,
                displayName: name,
                acceptanceRaw: acceptance,
                isOwner: participant.role == .owner
            )
        }
    }
}

enum SharedBudgetRecordType {
    static let budget = "CMSharedBudget"
    static let transaction = "CMSharedTxn"
    /// Family shared savings goal (additive schema — Deploy to Production).
    static let goal = "CMSharedGoal"
    /// Shared wallet inside the CKShare hierarchy (additive — Deploy to Production).
    static let account = "CMSharedAccount"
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
    static let goalId = "goalId"
    static let targetAmount = "targetAmount"
    static let currentAmount = "currentAmount"
    static let isCompleted = "isCompleted"
    static let updatedAt = "updatedAt"
    static let accountId = "accountId"
    static let openingBalance = "openingBalance"
    static let symbolName = "symbolName"
    /// On `CMSharedTxn`: optional contribute → goal link (additive schema field).
    static let linkedGoalId = "linkedGoalId"
}

/// CloudKit often returns numbers as `NSNumber` / `Int64`; bare `as? Double` drops records on pull.
enum SharedBudgetCKValue {
    static func double(_ record: CKRecord, _ key: String) -> Double? {
        let raw = record[key]
        if let value = raw as? Double { return value }
        if let value = raw as? Float { return Double(value) }
        if let value = raw as? Int64 { return Double(value) }
        if let value = raw as? Int { return Double(value) }
        if let value = raw as? NSNumber { return value.doubleValue }
        return nil
    }

    static func bool(_ record: CKRecord, _ key: String) -> Bool? {
        let raw = record[key]
        if let value = raw as? Bool { return value }
        if let value = raw as? Int64 { return value != 0 }
        if let value = raw as? Int { return value != 0 }
        if let value = raw as? NSNumber { return value.boolValue }
        return nil
    }

    static func string(_ record: CKRecord, _ key: String) -> String? {
        record[key] as? String
    }

    static func date(_ record: CKRecord, _ key: String) -> Date? {
        record[key] as? Date
    }
}
