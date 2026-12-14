import Foundation
import SwiftData

/// Full-ledger JSON backup (accounts, categories, transactions, debts, goals, recurring).
enum LedgerBackup {
    static let formatVersion = 1
    static let fileName = "CheckMoney-backup.json"

    enum Mode: String, Equatable {
        case merge
        case replace
    }

    struct Payload: Codable, Equatable {
        var formatVersion: Int
        var exportedAt: Date
        var accounts: [AccountDTO]
        var categories: [CategoryDTO]
        var transactions: [TransactionDTO]
        var debts: [DebtDTO]
        var goals: [GoalDTO]
        var recurring: [RecurringDTO]
    }

    struct AccountDTO: Codable, Equatable {
        var id: String
        var name: String
        var currency: String
        var spaceId: String
        var sortOrder: Int
        var isArchived: Bool
        var symbolName: String
        var openingBalance: Double
        var createdAt: Date
        var includeInHome: Bool
        var isPrimary: Bool
    }

    struct CategoryDTO: Codable, Equatable {
        var id: String
        var nameRu: String
        var nameEn: String
        var kind: String
        var keywordsCSV: String
        var colorHex: String
        var symbolName: String
        var isDefault: Bool
        var sortOrder: Int
        var seedKey: String
        var nameCustomized: Bool
        var presentationCustomized: Bool

        enum CodingKeys: String, CodingKey {
            case id, nameRu, nameEn, kind, keywordsCSV, colorHex, symbolName, isDefault, sortOrder
            case seedKey, nameCustomized, presentationCustomized
        }

        init(
            id: String,
            nameRu: String,
            nameEn: String,
            kind: String,
            keywordsCSV: String,
            colorHex: String,
            symbolName: String,
            isDefault: Bool,
            sortOrder: Int,
            seedKey: String = "",
            nameCustomized: Bool = false,
            presentationCustomized: Bool = false
        ) {
            self.id = id
            self.nameRu = nameRu
            self.nameEn = nameEn
            self.kind = kind
            self.keywordsCSV = keywordsCSV
            self.colorHex = colorHex
            self.symbolName = symbolName
            self.isDefault = isDefault
            self.sortOrder = sortOrder
            self.seedKey = seedKey
            self.nameCustomized = nameCustomized
            self.presentationCustomized = presentationCustomized
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            nameRu = try c.decode(String.self, forKey: .nameRu)
            nameEn = try c.decode(String.self, forKey: .nameEn)
            kind = try c.decode(String.self, forKey: .kind)
            keywordsCSV = try c.decode(String.self, forKey: .keywordsCSV)
            colorHex = try c.decode(String.self, forKey: .colorHex)
            symbolName = try c.decode(String.self, forKey: .symbolName)
            isDefault = try c.decode(Bool.self, forKey: .isDefault)
            sortOrder = try c.decode(Int.self, forKey: .sortOrder)
            seedKey = try c.decodeIfPresent(String.self, forKey: .seedKey) ?? ""
            nameCustomized = try c.decodeIfPresent(Bool.self, forKey: .nameCustomized) ?? false
            presentationCustomized = try c.decodeIfPresent(Bool.self, forKey: .presentationCustomized) ?? false
        }
    }

    struct TransactionDTO: Codable, Equatable {
        var id: String
        var amount: Double
        var type: String
        var categoryId: String
        var note: String?
        var date: Date
        var createdAt: Date
        var source: String
        var currency: String
        var paymentMethod: String
        var accountId: String
        var spaceId: String
        var linkKind: String
        var linkId: String
    }

    struct DebtDTO: Codable, Equatable {
        var id: String
        var personName: String
        var amount: Double
        var currency: String
        var direction: String
        var note: String?
        var createdAt: Date
        var settledAt: Date?
        var accountId: String?
    }

    struct GoalDTO: Codable, Equatable {
        var id: String
        var name: String
        var accountId: String
        var targetAmount: Double
        var currency: String
        var note: String?
        var createdAt: Date
        var isCompleted: Bool
    }

    struct RecurringDTO: Codable, Equatable {
        var id: String
        var amount: Double
        var type: String
        var categoryId: String
        var note: String?
        var currency: String
        var paymentMethod: String
        var frequency: String
        var nextFireDate: Date
        var isActive: Bool
        var createdAt: Date
        var accountId: String
    }

    struct ApplyResult: Equatable {
        var accounts: Int
        var categories: Int
        var transactions: Int
        var debts: Int
        var goals: Int
        var recurring: Int
        var skippedDuplicates: Int
    }

    enum BackupError: LocalizedError {
        case empty
        case invalid
        case unsupportedVersion(Int)
        case unreadable

        var errorDescription: String? {
            switch self {
            case .empty: return L10n.string("import.empty")
            case .invalid: return L10n.string("import.invalidBackup")
            case .unsupportedVersion: return L10n.string("import.unsupportedBackup")
            case .unreadable: return L10n.string("import.failed")
            }
        }
    }

    // MARK: - Encode / decode

    static func makePayload(
        accounts: [MoneyAccount],
        categories: [MoneyCategory],
        transactions: [MoneyTransaction],
        debts: [MoneyDebt],
        goals: [MoneyGoal],
        recurring: [RecurringRule]
    ) -> Payload {
        Payload(
            formatVersion: formatVersion,
            exportedAt: .now,
            accounts: accounts.map {
                AccountDTO(
                    id: $0.id,
                    name: $0.name,
                    currency: $0.currency.rawValue,
                    spaceId: $0.spaceId,
                    sortOrder: $0.sortOrder,
                    isArchived: $0.isArchived,
                    symbolName: $0.symbolName,
                    openingBalance: $0.openingBalance,
                    createdAt: $0.createdAt,
                    includeInHome: $0.includeInHome,
                    isPrimary: $0.isPrimary
                )
            },
            categories: categories.map {
                CategoryDTO(
                    id: $0.id,
                    nameRu: $0.nameRu,
                    nameEn: $0.nameEn,
                    kind: $0.kindRaw,
                    keywordsCSV: $0.keywordsCSV,
                    colorHex: $0.colorHex,
                    symbolName: $0.symbolName,
                    isDefault: $0.isDefault,
                    sortOrder: $0.sortOrder,
                    seedKey: $0.seedKey,
                    nameCustomized: $0.nameCustomized,
                    presentationCustomized: $0.presentationCustomized
                )
            },
            transactions: transactions.map {
                TransactionDTO(
                    id: $0.id,
                    amount: $0.amount,
                    type: $0.typeRaw,
                    categoryId: $0.categoryId,
                    note: $0.note,
                    date: $0.date,
                    createdAt: $0.createdAt,
                    source: $0.sourceRaw,
                    currency: $0.currencyRaw,
                    paymentMethod: $0.paymentMethodRaw,
                    accountId: $0.accountId,
                    spaceId: $0.spaceId,
                    linkKind: $0.linkKindRaw,
                    linkId: $0.linkId
                )
            },
            debts: debts.map {
                DebtDTO(
                    id: $0.id,
                    personName: $0.personName,
                    amount: $0.amount,
                    currency: $0.currencyRaw,
                    direction: $0.directionRaw,
                    note: $0.note,
                    createdAt: $0.createdAt,
                    settledAt: $0.settledAt,
                    accountId: $0.accountId
                )
            },
            goals: goals.map {
                GoalDTO(
                    id: $0.id,
                    name: $0.name,
                    accountId: $0.accountId,
                    targetAmount: $0.targetAmount,
                    currency: $0.currencyRaw,
                    note: $0.note,
                    createdAt: $0.createdAt,
                    isCompleted: $0.isCompleted
                )
            },
            recurring: recurring.map {
                RecurringDTO(
                    id: $0.id,
                    amount: $0.amount,
                    type: $0.typeRaw,
                    categoryId: $0.categoryId,
                    note: $0.note,
                    currency: $0.currencyRaw,
                    paymentMethod: $0.paymentMethodRaw,
                    frequency: $0.frequencyRaw,
                    nextFireDate: $0.nextFireDate,
                    isActive: $0.isActive,
                    createdAt: $0.createdAt,
                    accountId: $0.accountId
                )
            }
        )
    }

    static func encode(_ payload: Payload) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(payload)
    }

    static func decode(_ data: Data) throws -> Payload {
        guard !data.isEmpty else { throw BackupError.empty }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            let payload = try decoder.decode(Payload.self, from: data)
            guard payload.formatVersion >= 1 else {
                throw BackupError.unsupportedVersion(payload.formatVersion)
            }
            if payload.formatVersion > formatVersion {
                throw BackupError.unsupportedVersion(payload.formatVersion)
            }
            return payload
        } catch let error as BackupError {
            throw error
        } catch {
            throw BackupError.invalid
        }
    }

    static func decodeFile(url: URL) throws -> Payload {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw BackupError.unreadable
        }
        return try decode(data)
    }

    static func writeTempFile(_ payload: Payload, name: String = fileName) throws -> URL {
        let safeName = ExportFileNames.sanitizeComponent(name)
        let data = try encode(payload)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(safeName, isDirectory: false)
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: - Apply

    @MainActor
    static func apply(
        _ payload: Payload,
        mode: Mode,
        in context: ModelContext,
        existingAccounts: [MoneyAccount],
        existingCategories: [MoneyCategory],
        existingTransactions: [MoneyTransaction],
        existingDebts: [MoneyDebt],
        existingGoals: [MoneyGoal],
        existingRecurring: [RecurringRule]
    ) throws -> ApplyResult {
        var skipped = 0

        do {
            return try applyMutations(
                payload,
                mode: mode,
                in: context,
                existingAccounts: existingAccounts,
                existingCategories: existingCategories,
                existingTransactions: existingTransactions,
                existingDebts: existingDebts,
                existingGoals: existingGoals,
                existingRecurring: existingRecurring,
                skipped: &skipped
            )
        } catch {
            // Mass deletes/inserts must not linger after a failed save.
            context.rollback()
            throw error
        }
    }

    @MainActor
    private static func applyMutations(
        _ payload: Payload,
        mode: Mode,
        in context: ModelContext,
        existingAccounts: [MoneyAccount],
        existingCategories: [MoneyCategory],
        existingTransactions: [MoneyTransaction],
        existingDebts: [MoneyDebt],
        existingGoals: [MoneyGoal],
        existingRecurring: [RecurringRule],
        skipped: inout Int
    ) throws -> ApplyResult {
        if mode == .replace {
            for tx in existingTransactions { context.delete(tx) }
            for debt in existingDebts { context.delete(debt) }
            for goal in existingGoals { context.delete(goal) }
            for rule in existingRecurring { context.delete(rule) }
            for account in existingAccounts { context.delete(account) }
            for category in existingCategories where !category.isDefault {
                context.delete(category)
            }
        }

        let liveAccounts = mode == .replace ? [] : existingAccounts
        let liveCategories = mode == .replace
            ? existingCategories.filter(\.isDefault)
            : existingCategories
        let liveTransactions = mode == .replace ? [] : existingTransactions
        let liveDebts = mode == .replace ? [] : existingDebts
        let liveGoals = mode == .replace ? [] : existingGoals
        let liveRecurring = mode == .replace ? [] : existingRecurring

        var accountIds = Set(liveAccounts.map(\.id))
        var categoryIds = Set(liveCategories.map(\.id))
        var transactionIds = Set(liveTransactions.map(\.id))
        var debtIds = Set(liveDebts.map(\.id))
        var goalIds = Set(liveGoals.map(\.id))
        var recurringIds = Set(liveRecurring.map(\.id))

        var accountsAdded = 0
        var categoriesAdded = 0
        var transactionsAdded = 0
        var debtsAdded = 0
        var goalsAdded = 0
        var recurringAdded = 0

        for dto in payload.categories {
            if categoryIds.contains(dto.id) {
                if mode == .merge {
                    skipped += 1
                    continue
                }
            }
            if let existing = liveCategories.first(where: { $0.id == dto.id }) {
                existing.nameRu = dto.nameRu
                existing.nameEn = dto.nameEn
                existing.kindRaw = dto.kind
                existing.keywordsCSV = dto.keywordsCSV
                existing.colorHex = dto.colorHex
                existing.symbolName = dto.symbolName
                existing.sortOrder = dto.sortOrder
                if !dto.seedKey.isEmpty { existing.seedKey = dto.seedKey }
                if dto.nameCustomized { existing.nameCustomized = true }
                if dto.presentationCustomized { existing.presentationCustomized = true }
                categoriesAdded += 1
                continue
            }
            let category = MoneyCategory(
                id: dto.id,
                nameRu: dto.nameRu,
                nameEn: dto.nameEn,
                kind: CategoryKind(rawValue: dto.kind) ?? .expense,
                keywords: dto.keywordsCSV
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty },
                colorHex: dto.colorHex,
                symbolName: dto.symbolName,
                isDefault: dto.isDefault,
                sortOrder: dto.sortOrder,
                seedKey: dto.seedKey,
                nameCustomized: dto.nameCustomized,
                presentationCustomized: dto.presentationCustomized
            )
            context.insert(category)
            categoryIds.insert(dto.id)
            categoriesAdded += 1
        }

        for dto in payload.accounts {
            if accountIds.contains(dto.id) {
                if mode == .merge {
                    skipped += 1
                    continue
                }
            }
            if let existing = liveAccounts.first(where: { $0.id == dto.id }) {
                existing.name = dto.name
                existing.currency = AppCurrency.parse(dto.currency)
                existing.spaceId = dto.spaceId
                existing.sortOrder = dto.sortOrder
                existing.isArchived = dto.isArchived
                existing.symbolName = dto.symbolName
                existing.openingBalance = dto.openingBalance
                existing.includeInHome = dto.includeInHome
                existing.isPrimary = dto.isPrimary
                accountsAdded += 1
                continue
            }
            let account = MoneyAccount(
                id: dto.id,
                name: dto.name,
                currency: AppCurrency.parse(dto.currency),
                spaceId: dto.spaceId,
                sortOrder: dto.sortOrder,
                isArchived: dto.isArchived,
                symbolName: dto.symbolName,
                openingBalance: dto.openingBalance,
                createdAt: dto.createdAt,
                includeInHome: dto.includeInHome,
                isPrimary: dto.isPrimary
            )
            context.insert(account)
            accountIds.insert(dto.id)
            accountsAdded += 1
        }

        for dto in payload.transactions {
            if transactionIds.contains(dto.id) {
                skipped += 1
                continue
            }
            let tx = MoneyTransaction(
                id: dto.id,
                amount: dto.amount,
                type: TransactionType(rawValue: dto.type) ?? .expense,
                categoryId: dto.categoryId,
                note: dto.note,
                date: dto.date,
                createdAt: dto.createdAt,
                source: EntrySource(rawValue: dto.source) ?? .manual,
                currency: AppCurrency.parse(dto.currency),
                paymentMethod: PaymentMethod.parse(dto.paymentMethod),
                accountId: dto.accountId.isEmpty ? AccountIDs.cashBYN : dto.accountId,
                spaceId: dto.spaceId.isEmpty ? SpaceIDs.privateDefault : dto.spaceId,
                linkKind: TransactionLinkKind(rawValue: dto.linkKind) ?? .none,
                linkId: dto.linkId
            )
            context.insert(tx)
            transactionIds.insert(dto.id)
            transactionsAdded += 1
        }

        for dto in payload.debts {
            if debtIds.contains(dto.id) {
                skipped += 1
                continue
            }
            let debt = MoneyDebt(
                id: dto.id,
                personName: dto.personName,
                amount: dto.amount,
                currency: AppCurrency.parse(dto.currency),
                direction: DebtDirection(rawValue: dto.direction) ?? .iOwe,
                note: dto.note,
                createdAt: dto.createdAt,
                settledAt: dto.settledAt,
                accountId: dto.accountId
            )
            context.insert(debt)
            debtIds.insert(dto.id)
            debtsAdded += 1
        }

        for dto in payload.goals {
            if goalIds.contains(dto.id) {
                skipped += 1
                continue
            }
            let goal = MoneyGoal(
                id: dto.id,
                name: dto.name,
                accountId: dto.accountId,
                targetAmount: dto.targetAmount,
                currency: AppCurrency.parse(dto.currency),
                note: dto.note,
                createdAt: dto.createdAt,
                isCompleted: dto.isCompleted
            )
            context.insert(goal)
            goalIds.insert(dto.id)
            goalsAdded += 1
        }

        for dto in payload.recurring {
            if recurringIds.contains(dto.id) {
                skipped += 1
                continue
            }
            let rule = RecurringRule(
                id: dto.id,
                amount: dto.amount,
                type: TransactionType(rawValue: dto.type) ?? .expense,
                categoryId: dto.categoryId,
                note: dto.note,
                currency: AppCurrency.parse(dto.currency),
                paymentMethod: PaymentMethod.parse(dto.paymentMethod),
                frequency: RecurringFrequency(rawValue: dto.frequency) ?? .monthly,
                nextFireDate: dto.nextFireDate,
                isActive: dto.isActive,
                createdAt: dto.createdAt,
                accountId: dto.accountId.isEmpty ? AccountIDs.cashBYN : dto.accountId
            )
            context.insert(rule)
            recurringIds.insert(dto.id)
            recurringAdded += 1
        }

        try context.save()

        return ApplyResult(
            accounts: accountsAdded,
            categories: categoriesAdded,
            transactions: transactionsAdded,
            debts: debtsAdded,
            goals: goalsAdded,
            recurring: recurringAdded,
            skippedDuplicates: skipped
        )
    }

    #if DEBUG
    /// Encode → decode → compare round-trip for a synthetic ledger payload.
    static func runDebugSelfTest() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let payload = Payload(
            formatVersion: formatVersion,
            exportedAt: now,
            accounts: [
                AccountDTO(
                    id: "acc-1",
                    name: "Cash",
                    currency: "byn",
                    spaceId: "space-private",
                    sortOrder: 0,
                    isArchived: false,
                    symbolName: "banknote",
                    openingBalance: 100,
                    createdAt: now,
                    includeInHome: true,
                    isPrimary: true
                )
            ],
            categories: [
                CategoryDTO(
                    id: "food",
                    nameRu: "Еда",
                    nameEn: "Food",
                    kind: "expense",
                    keywordsCSV: "еда,food",
                    colorHex: "AABBCC",
                    symbolName: "fork.knife",
                    isDefault: true,
                    sortOrder: 1
                )
            ],
            transactions: [
                TransactionDTO(
                    id: "tx-1",
                    amount: 12.5,
                    type: "expense",
                    categoryId: "food",
                    note: "Lunch",
                    date: now,
                    createdAt: now,
                    source: "manual",
                    currency: "byn",
                    paymentMethod: "card",
                    accountId: "acc-1",
                    spaceId: "space-private",
                    linkKind: "",
                    linkId: ""
                )
            ],
            debts: [
                DebtDTO(
                    id: "debt-1",
                    personName: "Alex",
                    amount: 50,
                    currency: "usd",
                    direction: "iOwe",
                    note: nil,
                    createdAt: now,
                    settledAt: nil,
                    accountId: "acc-1"
                )
            ],
            goals: [
                GoalDTO(
                    id: "goal-1",
                    name: "Trip",
                    accountId: "acc-1",
                    targetAmount: 1000,
                    currency: "byn",
                    note: nil,
                    createdAt: now,
                    isCompleted: false
                )
            ],
            recurring: [
                RecurringDTO(
                    id: "rec-1",
                    amount: 30,
                    type: "expense",
                    categoryId: "food",
                    note: "Rent",
                    currency: "byn",
                    paymentMethod: "",
                    frequency: "monthly",
                    nextFireDate: now,
                    isActive: true,
                    createdAt: now,
                    accountId: "acc-1"
                )
            ]
        )

        do {
            let data = try encode(payload)
            let decoded = try decode(data)
            precondition(decoded.formatVersion == payload.formatVersion)
            precondition(decoded.accounts == payload.accounts)
            precondition(decoded.categories == payload.categories)
            precondition(decoded.transactions == payload.transactions)
            precondition(decoded.debts == payload.debts)
            precondition(decoded.goals == payload.goals)
            precondition(decoded.recurring == payload.recurring)
            precondition(decoded.accounts.count == 1)
            precondition(decoded.transactions.first?.amount == 12.5)
            precondition(decoded.goals.first?.name == "Trip")
            precondition(decoded.recurring.first?.frequency == "monthly")
        } catch {
            preconditionFailure("LedgerBackup round-trip failed: \(error)")
        }
    }
    #endif
}
