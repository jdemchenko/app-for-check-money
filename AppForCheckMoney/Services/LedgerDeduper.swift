import Foundation
import SwiftData

/// Merges CloudKit duplicates that share the same business `id`
/// (seeded categories/accounts/spaces; recurring-generated txs).
/// CloudKit forbids unique constraints, so two devices can each insert
/// the same deterministic id as separate records before sync.
enum LedgerDeduper {
    /// Run after seed + after CloudKit import settles.
    @discardableResult
    static func mergeDuplicates(in context: ModelContext) -> Int {
        var removed = 0
        removed += mergeByBusinessId(MoneyCategory.self, in: context) { keep, drop in
            // Prefer default flag / richer keywords on the survivor.
            if drop.isDefault { keep.isDefault = true }
            if keep.keywordsCSV.count < drop.keywordsCSV.count {
                keep.keywordsCSV = drop.keywordsCSV
            }
            if keep.nameRu.isEmpty { keep.nameRu = drop.nameRu }
            if keep.nameEn.isEmpty { keep.nameEn = drop.nameEn }
            if keep.seedKey.isEmpty, !drop.seedKey.isEmpty {
                keep.seedKey = drop.seedKey
            }
            // A customized name from either device must survive sync collapse.
            if drop.nameCustomized {
                keep.nameCustomized = true
                if !drop.nameRu.isEmpty { keep.nameRu = drop.nameRu }
                if !drop.nameEn.isEmpty { keep.nameEn = drop.nameEn }
            }
        }
        removed += mergeByBusinessId(MoneyAccount.self, in: context) { keep, drop in
            // Prefer the richer opening (seeded zero must not win over a synced balance).
            if abs(drop.openingBalance) > abs(keep.openingBalance) {
                keep.openingBalance = drop.openingBalance
            }
            if drop.isPrimary { keep.isPrimary = true }
            if drop.includeInHome { keep.includeInHome = true }
            if keep.name.isEmpty { keep.name = drop.name }
        }
        removed += mergeByBusinessId(MoneySpace.self, in: context) { keep, drop in
            if keep.name.isEmpty { keep.name = drop.name }
            if keep.inviteCode == nil { keep.inviteCode = drop.inviteCode }
        }
        removed += mergeByBusinessId(MoneyGoal.self, in: context) { keep, drop in
            if keep.name.isEmpty { keep.name = drop.name }
            if keep.targetAmount < drop.targetAmount { keep.targetAmount = drop.targetAmount }
            if drop.isCompleted { keep.isCompleted = true }
        }
        removed += mergeByBusinessId(MoneyDebt.self, in: context) { keep, drop in
            if keep.personName.isEmpty { keep.personName = drop.personName }
            if keep.amount < drop.amount { keep.amount = drop.amount }
            if keep.settledAt == nil { keep.settledAt = drop.settledAt }
        }
        removed += mergeByBusinessId(RecurringRule.self, in: context) { keep, drop in
            // Keep the further nextFireDate so we do not re-post caught-up fires.
            if drop.nextFireDate > keep.nextFireDate {
                keep.nextFireDate = drop.nextFireDate
            }
            if !drop.isActive { keep.isActive = false }
        }
        removed += mergeByBusinessId(MoneyTransaction.self, in: context) { keep, drop in
            if (keep.note ?? "").isEmpty, let note = drop.note { keep.note = note }
            if keep.accountId.isEmpty { keep.accountId = drop.accountId }
        }
        removed += mergeSoftPaymentDuplicates(in: context)

        if removed > 0 {
            try? context.save()
        }
        return removed
    }

    /// Deterministic recurring transaction id — stable across devices.
    static func recurringTransactionId(ruleId: String, fireDate: Date) -> String {
        let epoch = Int(fireDate.timeIntervalSince1970.rounded())
        return "recurring-\(ruleId)-\(epoch)"
    }

    /// Soft-merge Apple Pay / voice pairs inside the window.
    /// Requires same amount + currency + account + non-empty identical note so two
    /// genuine same-amount expenses are not collapsed.
    /// Tightened from 5 min → 90s (audit V3) to reduce false merges of real double spends.
    static let softDuplicateWindowSeconds: TimeInterval = 90

    static func mergeSoftPaymentDuplicates(
        in context: ModelContext,
        window: TimeInterval = softDuplicateWindowSeconds,
        now: Date = .now
    ) -> Int {
        let cutoff = now.addingTimeInterval(-window)
        let descriptor = FetchDescriptor<MoneyTransaction>(
            predicate: #Predicate<MoneyTransaction> { tx in
                tx.date >= cutoff && tx.typeRaw == "expense"
            },
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        let recent = (try? context.fetch(descriptor)) ?? []
        var removed = 0
        var survivors: [MoneyTransaction] = []

        for tx in recent {
            let source = tx.sourceRaw
            guard source == EntrySource.applePay.rawValue || source == EntrySource.voice.rawValue else {
                survivors.append(tx)
                continue
            }
            let noteNorm = normalize(tx.note ?? "")
            // Blank merchant/note: never soft-merge (too easy to false-match).
            guard !noteNorm.isEmpty else {
                survivors.append(tx)
                continue
            }
            let account = resolvedAccountId(tx.accountId)
            if let idx = survivors.firstIndex(where: { existing in
                isSoftPaymentDuplicate(
                    existing,
                    amount: tx.amount,
                    currencyRaw: tx.currencyRaw,
                    accountId: account,
                    noteNorm: noteNorm,
                    incomingSourceRaw: source
                )
            }) {
                let match = survivors[idx]
                // Prefer keeping applePay over voice when both exist; else earliest survivor.
                if match.sourceRaw == EntrySource.voice.rawValue,
                   tx.sourceRaw == EntrySource.applePay.rawValue {
                    context.delete(match)
                    survivors[idx] = tx
                } else {
                    context.delete(tx)
                }
                removed += 1
            } else {
                survivors.append(tx)
            }
        }
        return removed
    }

    /// Shared predicate for soft voice ↔ Apple Pay dedupe (LedgerDeduper + intents).
    /// Same-source pairs (voice↔voice / Pay↔Pay) must never soft-merge (V3 / NEW-P1-15).
    static func isSoftPaymentDuplicate(
        _ existing: MoneyTransaction,
        amount: Double,
        currencyRaw: String,
        accountId: String,
        noteNorm: String,
        incomingSourceRaw: String? = nil
    ) -> Bool {
        let existingSource = existing.sourceRaw
        guard existingSource == EntrySource.applePay.rawValue
            || existingSource == EntrySource.voice.rawValue
        else { return false }
        if let incoming = incomingSourceRaw {
            // Cross-source only: voice↔applePay.
            let cross = Set([existingSource, incoming])
            guard cross == Set([EntrySource.voice.rawValue, EntrySource.applePay.rawValue]) else {
                return false
            }
        }
        let existingNote = normalize(existing.note ?? "")
        guard !existingNote.isEmpty, existingNote == noteNorm else { return false }
        return abs(existing.amount - amount) < 0.005
            && existing.currencyRaw == currencyRaw
            && resolvedAccountId(existing.accountId) == accountId
    }

    static func resolvedAccountId(_ raw: String) -> String {
        raw.isEmpty ? AccountIDs.cashBYN : raw
    }

    // MARK: - Internals

    private static func mergeByBusinessId<T: PersistentModel>(
        _ type: T.Type,
        in context: ModelContext,
        merge: (T, T) -> Void
    ) -> Int where T: BusinessIdentifiable {
        let rows = (try? context.fetch(FetchDescriptor<T>())) ?? []
        var buckets: [String: [T]] = [:]
        for row in rows {
            let key = row.businessId
            guard !key.isEmpty else { continue }
            buckets[key, default: []].append(row)
        }

        var removed = 0
        for (_, group) in buckets where group.count > 1 {
            let sorted = group.sorted { lhs, rhs in
                // Prefer older createdAt as survivor (first writer / seed).
                lhs.businessCreatedAt < rhs.businessCreatedAt
            }
            guard let keep = sorted.first else { continue }
            for drop in sorted.dropFirst() {
                merge(keep, drop)
                context.delete(drop)
                removed += 1
            }
        }
        return removed
    }

    private static func normalize(_ raw: String) -> String {
        TextNormalizer.normalize(raw)
    }
}

/// Minimal surface so LedgerDeduper can merge any model with a business id.
private protocol BusinessIdentifiable: AnyObject {
    var businessId: String { get }
    var businessCreatedAt: Date { get }
}

extension MoneyCategory: BusinessIdentifiable {
    fileprivate var businessId: String { id }
    fileprivate var businessCreatedAt: Date { Date(timeIntervalSince1970: Double(sortOrder)) }
}

extension MoneyAccount: BusinessIdentifiable {
    fileprivate var businessId: String { id }
    fileprivate var businessCreatedAt: Date { createdAt }
}

extension MoneySpace: BusinessIdentifiable {
    fileprivate var businessId: String { id }
    fileprivate var businessCreatedAt: Date { createdAt }
}

extension MoneyGoal: BusinessIdentifiable {
    fileprivate var businessId: String { id }
    fileprivate var businessCreatedAt: Date { createdAt }
}

extension MoneyDebt: BusinessIdentifiable {
    fileprivate var businessId: String { id }
    fileprivate var businessCreatedAt: Date { createdAt }
}

extension RecurringRule: BusinessIdentifiable {
    fileprivate var businessId: String { id }
    fileprivate var businessCreatedAt: Date { createdAt }
}

extension MoneyTransaction: BusinessIdentifiable {
    fileprivate var businessId: String { id }
    fileprivate var businessCreatedAt: Date { createdAt }
}
