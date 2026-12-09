import Foundation

enum CategoryMatcher {
    /// Explicit name → learned rule → built-in keywords (shared with Watch / voice).
    static func autoAssign(
        text: String,
        categories: [MoneyCategory],
        preferredType: TransactionType? = nil
    ) -> MoneyCategory? {
        let shared = categories.map(\.asSharedDTO)
        let preferredRaw = preferredType?.rawValue
        guard let dto = SharedCategoryMatcher.resolve(
            text: text,
            categories: shared,
            preferredTypeRaw: preferredRaw
        ) else { return nil }
        return categories.first { $0.id == dto.id }
    }

    static func categories(
        for type: TransactionType,
        in categories: [MoneyCategory]
    ) -> [MoneyCategory] {
        categories
            .filter { $0.kind.matches(type) }
            .sorted { $0.sortOrder < $1.sortOrder }
    }
}
