import Foundation
import SwiftData

enum RecurringEngine {
    /// Creates due transactions (catch-up loop, max 24 per rule) and advances `nextFireDate`.
    /// Uses deterministic transaction ids so two devices cannot double-post the same fire.
    @discardableResult
    static func applyDue(in context: ModelContext, now: Date = .now) -> Int {
        let descriptor = FetchDescriptor<RecurringRule>(
            predicate: #Predicate { $0.isActive == true }
        )
        let rules = (try? context.fetch(descriptor)) ?? []
        var created = 0
        for rule in rules {
            var guardCount = 0
            while rule.nextFireDate <= now, guardCount < 24 {
                let fireDate = rule.nextFireDate
                let txId = LedgerDeduper.recurringTransactionId(
                    ruleId: rule.id,
                    fireDate: fireDate
                )
                if transactionExists(id: txId, in: context) {
                    // Already posted on this or another device — advance without inserting.
                    rule.advanceNextFire()
                    guardCount += 1
                    continue
                }

                let tx = MoneyTransaction(
                    id: txId,
                    amount: rule.amount,
                    type: rule.type,
                    categoryId: rule.categoryId,
                    note: rule.note,
                    date: fireDate,
                    createdAt: now,
                    source: .manual,
                    currency: rule.currency,
                    paymentMethod: rule.paymentMethod,
                    accountId: rule.accountId.isEmpty
                        ? AccountIDs.cashBYN
                        : rule.accountId
                )
                context.insert(tx)
                rule.advanceNextFire()
                created += 1
                guardCount += 1
            }
        }
        if created > 0 {
            try? context.save()
        }
        return created
    }

    private static func transactionExists(id: String, in context: ModelContext) -> Bool {
        var descriptor = FetchDescriptor<MoneyTransaction>(
            predicate: #Predicate<MoneyTransaction> { $0.id == id }
        )
        descriptor.fetchLimit = 1
        let rows = (try? context.fetch(descriptor)) ?? []
        return !rows.isEmpty
    }
}
