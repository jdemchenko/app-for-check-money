import Foundation

/// User-taught «merchant → category» rules for Apple Pay / Shortcuts records.
///
/// Written when the user changes the category of a record that has a merchant note;
/// read by `RecordExpenseIntent` before the grocery list and built-in keywords.
///
/// Storage: UserDefaults (the intent runs in the app process, so no App Group) plus an
/// iCloud KVS copy merged per merchant by `updatedAt`, so devices editing different merchants
/// never clobber each other. No SwiftData entity: a new CloudKit record type would need a
/// production schema deploy before it syncs.
enum MerchantCategoryRules {
    struct Rule: Codable, Equatable {
        /// Empty = removed (kept as a tombstone so the removal syncs).
        var categoryId: String
        var updatedAt: Double
    }

    struct Book: Codable, Equatable {
        var rules: [String: Rule] = [:]
        /// «Reset learned stores»: rules not newer than this are ignored on every device.
        var resetAt: Double = 0

        static let empty = Book()
    }

    private static let defaultsKey = "merchant.categoryRules.v1"
    private static let kvsKey = "cm.merchantRules.v1"
    private static let lock = NSLock()
    private static var didStartSync = false

    // MARK: - Pure logic

    /// Stable key for a merchant note: normalized, digits / store numbers dropped.
    /// `nil` for empty text, card labels, or fewer than two letters.
    static func key(for merchant: String) -> String? {
        let trimmed = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !IntentTransactionParsing.looksLikeCardLabel(trimmed) else { return nil }
        let words = IntentTransactionParsing.normalizeMerchant(trimmed)
            .split(separator: " ")
            .map { word in String(word.unicodeScalars.filter { !CharacterSet.decimalDigits.contains($0) }) }
            .filter { !$0.isEmpty }
        let key = words.joined(separator: " ")
        guard key.unicodeScalars.filter({ CharacterSet.letters.contains($0) }).count >= 2 else { return nil }
        return key
    }

    /// Per-merchant last-writer-wins; the newest reset wins and hides older rules.
    static func merge(_ a: Book, _ b: Book) -> Book {
        var out = Book(rules: a.rules, resetAt: max(a.resetAt, b.resetAt))
        for (key, rule) in b.rules {
            if let mine = out.rules[key], mine.updatedAt >= rule.updatedAt { continue }
            out.rules[key] = rule
        }
        out.rules = out.rules.filter { $0.value.updatedAt > out.resetAt }
        return out
    }

    static func categoryId(for merchant: String, in book: Book, validIds: Set<String>) -> String? {
        guard let key = key(for: merchant),
              let rule = book.rules[key],
              rule.updatedAt > book.resetAt,
              !rule.categoryId.isEmpty,
              validIds.contains(rule.categoryId) else { return nil }
        return rule.categoryId
    }

    // MARK: - Store

    static func categoryId(for merchant: String, validIds: Set<String>) -> String? {
        categoryId(for: merchant, in: load(), validIds: validIds)
    }

    static func remember(merchant: String, categoryId: String, now: Date = Date()) {
        guard !categoryId.isEmpty, let key = key(for: merchant) else { return }
        update { book in
            book.rules[key] = Rule(categoryId: categoryId, updatedAt: now.timeIntervalSince1970)
        }
    }

    /// Settings «Reset learned stores».
    static func resetAll(now: Date = Date()) {
        update { book in
            book.resetAt = now.timeIntervalSince1970
            book.rules = [:]
        }
    }

    /// One remembered merchant → category (Settings picker).
    struct Entry: Identifiable, Hashable {
        var id: String { key }
        let key: String
        let categoryId: String
        let updatedAt: Date
    }

    /// Active rules for selective reset UI (tombstones and pre-reset rows hidden).
    static func allEntries() -> [Entry] {
        let book = load()
        return book.rules.compactMap { key, rule -> Entry? in
            guard !rule.categoryId.isEmpty, rule.updatedAt > book.resetAt else { return nil }
            return Entry(
                key: key,
                categoryId: rule.categoryId,
                updatedAt: Date(timeIntervalSince1970: rule.updatedAt)
            )
        }
        .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
    }

    /// Drop selected merchants; writes tombstones so the removal syncs via KVS.
    static func removeKeys(_ keys: Set<String>, now: Date = Date()) {
        guard !keys.isEmpty else { return }
        let ts = now.timeIntervalSince1970
        update { book in
            for key in keys {
                guard let existing = book.rules[key], !existing.categoryId.isEmpty else { continue }
                book.rules[key] = Rule(categoryId: "", updatedAt: ts)
            }
        }
    }

    /// Category deleted: drop rules pointing at it.
    static func clearCategory(_ categoryId: String, now: Date = Date()) {
        update { book in
            for (key, rule) in book.rules where rule.categoryId == categoryId {
                book.rules[key] = Rule(categoryId: "", updatedAt: now.timeIntervalSince1970)
            }
        }
    }

    static var count: Int {
        let book = load()
        return book.rules.values.filter { !$0.categoryId.isEmpty && $0.updatedAt > book.resetAt }.count
    }

    static func startSync() {
        guard !didStartSync else { return }
        didStartSync = true
        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default,
            queue: .main
        ) { _ in
            pullRemote()
        }
        NSUbiquitousKeyValueStore.default.synchronize()
        pullRemote()
    }

    // MARK: - Private

    private static func pullRemote() {
        guard let remote = decode(NSUbiquitousKeyValueStore.default.data(forKey: kvsKey)) else { return }
        lock.lock()
        defer { lock.unlock() }
        let local = loadUnlocked()
        let merged = merge(local, remote)
        if merged != local { saveLocalUnlocked(merged) }
        if merged != remote { pushUnlocked(merged) }
    }

    private static func update(_ change: (inout Book) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        let remote = decode(NSUbiquitousKeyValueStore.default.data(forKey: kvsKey)) ?? .empty
        var book = merge(loadUnlocked(), remote)
        change(&book)
        saveLocalUnlocked(book)
        pushUnlocked(book)
    }

    private static func load() -> Book {
        lock.lock()
        defer { lock.unlock() }
        return loadUnlocked()
    }

    private static func loadUnlocked() -> Book {
        decode(UserDefaults.standard.data(forKey: defaultsKey)) ?? .empty
    }

    private static func saveLocalUnlocked(_ book: Book) {
        guard let data = try? JSONEncoder().encode(book) else { return }
        UserDefaults.standard.set(data, forKey: defaultsKey)
    }

    private static func pushUnlocked(_ book: Book) {
        guard let data = try? JSONEncoder().encode(book) else { return }
        NSUbiquitousKeyValueStore.default.set(data, forKey: kvsKey)
        NSUbiquitousKeyValueStore.default.synchronize()
    }

    private static func decode(_ data: Data?) -> Book? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(Book.self, from: data)
    }
}
