import Foundation

enum SharedCategoryMatcher {
    /// Unicode-safe token start (JS `\b` breaks on Cyrillic).
    private static let wb = #"(?<![0-9A-Za-zА-Яа-яЁё])"#

    /// Short keywords (≤4) must start a token so «газ» never matches inside «магазин»,
    /// while still allowing inflections («цвет»→«цветы», «сим»→«симка»).
    private static func keywordRange(_ keyword: String, in normalized: String) -> Range<String.Index>? {
        guard !keyword.isEmpty else { return nil }
        if keyword.count <= 4 {
            let escaped = NSRegularExpression.escapedPattern(for: keyword)
            let pattern = wb + escaped
            return normalized.range(of: pattern, options: .regularExpression)
        }
        return normalized.range(of: keyword)
    }

    private static func containsKeyword(_ keyword: String, in normalized: String) -> Bool {
        keywordRange(keyword, in: normalized) != nil
    }

    /// Category display name spoken in the phrase («еда», «food», «развлечения»).
    static func explicitCategory(
        text: String,
        categories: [SharedCategoryDTO],
        preferredTypeRaw: String? = nil
    ) -> SharedCategoryDTO? {
        let normalized = TextNormalizer.normalize(text)
        guard !normalized.isEmpty else { return nil }

        var best: (category: SharedCategoryDTO, score: Double, rightmost: Int)?
        for category in categories {
            if let preferredTypeRaw, !category.matchesType(preferredTypeRaw) { continue }
            var score = 0.0
            var rightmost = -1
            for name in displayNames(for: category) {
                let n = TextNormalizer.normalize(name)
                guard n.count >= 3 else { continue }
                if let range = keywordRange(n, in: normalized) {
                    score += max(3.0, Double(n.count) / 1.5)
                    rightmost = max(
                        rightmost,
                        normalized.distance(from: normalized.startIndex, to: range.lowerBound)
                    )
                }
            }
            if score > 0 {
                if best == nil
                    || score > best!.score
                    || (score == best!.score && rightmost > best!.rightmost) {
                    best = (category, score, rightmost)
                }
            }
        }
        return best?.category
    }

    /// RU / EN stored labels plus BE seed label when the category is a known seed.
    private static func displayNames(for category: SharedCategoryDTO) -> [String] {
        var names = [category.nameRu, category.nameEn]
        if let be = SharedCategoryLocalization.name(seedKey: category.id, languageCode: "be") {
            names.append(be)
        }
        return names
    }

    /// Scores categories by keyword hits; returns best match for optional preferred type.
    /// On equal scores, the rightmost keyword hit wins («покупка техники» → telecom, not food).
    static func autoAssign(
        text: String,
        categories: [SharedCategoryDTO],
        preferredTypeRaw: String? = nil
    ) -> SharedCategoryDTO? {
        let normalized = TextNormalizer.normalize(text)
        guard !normalized.isEmpty else { return nil }

        var best: (category: SharedCategoryDTO, score: Double, rightmost: Int)?

        for category in categories {
            if let preferredTypeRaw,
               !category.matchesType(preferredTypeRaw) {
                continue
            }

            var score = 0.0
            var rightmost = -1
            for keyword in category.keywords {
                let k = TextNormalizer.normalize(keyword)
                guard !k.isEmpty else { continue }

                if let range = keywordRange(k, in: normalized) {
                    score += max(1.5, Double(k.count) / 2.5)
                    rightmost = max(rightmost, normalized.distance(from: normalized.startIndex, to: range.lowerBound))
                    continue
                }

                let tokens = k.split(separator: " ").map(String.init).filter { $0.count >= 2 }
                if tokens.count >= 2, tokens.allSatisfy({ containsKeyword($0, in: normalized) }) {
                    score += Double(tokens.count)
                    for token in tokens {
                        if let range = keywordRange(token, in: normalized) {
                            rightmost = max(
                                rightmost,
                                normalized.distance(from: normalized.startIndex, to: range.lowerBound)
                            )
                        }
                    }
                }
            }

            for name in displayNames(for: category) {
                let n = TextNormalizer.normalize(name)
                if let range = keywordRange(n, in: normalized) {
                    score += max(2.0, Double(n.count) / 2.0)
                    rightmost = max(rightmost, normalized.distance(from: normalized.startIndex, to: range.lowerBound))
                }
            }

            if score > 0 {
                if best == nil
                    || score > best!.score
                    || (score == best!.score && rightmost > best!.rightmost) {
                    best = (category, score, rightmost)
                }
            }
        }

        return best?.category
    }

    /// Explicit name → learned → semantic alias (existing only) → built-in keywords.
    /// Never invents category ids; caller/SeedData may add missing defaults separately.
    static func resolve(
        text: String,
        categories: [SharedCategoryDTO],
        preferredTypeRaw: String? = nil
    ) -> SharedCategoryDTO? {
        if let explicit = explicitCategory(
            text: text,
            categories: categories,
            preferredTypeRaw: preferredTypeRaw
        ) {
            return explicit
        }
        if let learnedId = SharedCategoryLearning.suggestCategoryId(
            for: text,
            categories: categories,
            preferredTypeRaw: preferredTypeRaw
        ),
           let learned = categories.first(where: { $0.id == learnedId }) {
            return learned
        }
        if let semanticId = VoiceLexicon.semanticCategoryId(
            in: text,
            categories: categories,
            preferredTypeRaw: preferredTypeRaw
        ) ?? VoiceLexicon.semanticCategoryId(
            in: text,
            categories: categories,
            preferredTypeRaw: nil
        ),
           let semantic = categories.first(where: { $0.id == semanticId }) {
            return semantic
        }
        return autoAssign(
            text: text,
            categories: categories,
            preferredTypeRaw: preferredTypeRaw
        ) ?? autoAssign(
            text: text,
            categories: categories,
            preferredTypeRaw: nil
        )
    }

    static func categories(
        forRaw typeRaw: String,
        in categories: [SharedCategoryDTO]
    ) -> [SharedCategoryDTO] {
        categories
            .filter { $0.matchesType(typeRaw) }
            .sorted { $0.sortOrder < $1.sortOrder }
    }
}

extension SharedCategoryDTO {
    func matchesType(_ typeRaw: String) -> Bool {
        switch kindRaw {
        case "both": return true
        case "expense": return typeRaw == "expense"
        case "income": return typeRaw == "income"
        default: return typeRaw == "expense"
        }
    }
}

// MARK: - Local learning (history + QuietConfirm)

// SharedLearnedCategoryWeights lives in SyncModels.swift so Watch widgets can
// decode WatchSnapshot without compiling SharedCategoryMatcher / TextNormalizer.

/// On-device category memory from user history + QuietConfirm corrections.
///
/// Storage: UserDefaults + Documents JSON (no App Groups — same Personal Team constraint
/// as `LocalSyncStore`). Watch receives a copy inside `WatchSnapshot`.
enum SharedCategoryLearning {
    private static let defaultsKey = "checkmoney.categoryLearning.v1"
    private static let fileName = "category-learning.json"
    private static let bootstrapKey = "checkmoney.categoryLearning.bootstrapped.v1"

    static let observationWeight: Double = 1
    static let correctionWeight: Double = 3
    static let minConfidenceWeight: Double = 2
    static let minLeadMargin: Double = 1
    private static let maxPairWeight: Double = 50

    #if DEBUG
    private static var testOverride: SharedLearnedCategoryWeights?
    #endif

    private static let lock = NSLock()

    static func suggestCategoryId(
        for text: String,
        categories: [SharedCategoryDTO],
        preferredTypeRaw: String? = nil
    ) -> String? {
        let table = load().weights
        guard !table.isEmpty else { return nil }

        let tokens = TextNormalizer.learnableTokens(in: text)
        guard !tokens.isEmpty else { return nil }

        let allowed: Set<String> = {
            if let preferredTypeRaw {
                return Set(categories.filter { $0.matchesType(preferredTypeRaw) }.map(\.id))
            }
            return Set(categories.map(\.id))
        }()
        guard !allowed.isEmpty else { return nil }

        var scores: [String: Double] = [:]
        for token in tokens {
            if let byCategory = table[token] {
                for (categoryId, weight) in byCategory where allowed.contains(categoryId) {
                    scores[categoryId, default: 0] += weight
                }
            }
            for (stored, byCategory) in table {
                guard stored != token else { continue }
                guard stored.count >= 4, token.hasPrefix(stored) || stored.hasPrefix(token) else { continue }
                for (categoryId, weight) in byCategory where allowed.contains(categoryId) {
                    scores[categoryId, default: 0] += weight * 0.85
                }
            }
        }

        let ranked = scores.sorted { $0.value > $1.value }
        guard let best = ranked.first, best.value >= minConfidenceWeight else { return nil }
        let second = ranked.dropFirst().first?.value ?? 0
        guard best.value - second >= minLeadMargin else { return nil }
        return best.key
    }

    static func rememberObservation(
        text: String,
        categoryId: String,
        allowedCategoryIds: Set<String>? = nil
    ) {
        guard !categoryId.isEmpty else { return }
        if let allowedCategoryIds, !allowedCategoryIds.contains(categoryId) { return }
        apply(text: text, categoryId: categoryId, delta: observationWeight)
    }

    static func rememberCorrection(
        text: String,
        categoryId: String,
        allowedCategoryIds: Set<String>? = nil
    ) {
        guard !categoryId.isEmpty else { return }
        if let allowedCategoryIds, !allowedCategoryIds.contains(categoryId) { return }
        apply(text: text, categoryId: categoryId, delta: correctionWeight)
    }

    static func clearCategory(_ categoryId: String) {
        lock.lock()
        defer { lock.unlock() }
        var table = loadUnlocked()
        var changed = false
        for token in Array(table.weights.keys) {
            if table.weights[token]?[categoryId] != nil {
                table.weights[token]?.removeValue(forKey: categoryId)
                if table.weights[token]?.isEmpty == true {
                    table.weights.removeValue(forKey: token)
                }
                changed = true
            }
        }
        if changed { saveUnlocked(table) }
    }

    /// Distinct stemmed tokens with at least one category weight (Settings badge).
    static var learnedTokenCount: Int {
        load().weights.count
    }

    /// One remembered word/stem → strongest category (Settings picker).
    struct Entry: Identifiable, Hashable {
        var id: String { token }
        let token: String
        let categoryId: String
        let weight: Double
    }

    /// Sorted list for selective reset UI.
    static func allEntries() -> [Entry] {
        load().weights.compactMap { token, byCategory -> Entry? in
            guard let best = byCategory.max(by: { $0.value < $1.value }) else { return nil }
            return Entry(token: token, categoryId: best.key, weight: best.value)
        }
        .sorted { $0.token.localizedCaseInsensitiveCompare($1.token) == .orderedAscending }
    }

    /// Drop selected stems only. Past transactions stay unchanged; nothing leaves the device.
    static func removeTokens(_ tokens: Set<String>) {
        guard !tokens.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        var table = loadUnlocked()
        var changed = false
        for token in tokens where table.weights.removeValue(forKey: token) != nil {
            changed = true
        }
        if changed { saveUnlocked(table) }
    }

    /// Settings reset / «Delete all data» — wipe learned weights and allow history re-bootstrap.
    static func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        saveUnlocked(.empty)
        UserDefaults.standard.removeObject(forKey: bootstrapKey)
        try? FileManager.default.removeItem(at: fileURL())
    }

    static func replaceAll(_ weights: SharedLearnedCategoryWeights) {
        lock.lock()
        defer { lock.unlock() }
        saveUnlocked(weights)
    }

    static func exportWeights() -> SharedLearnedCategoryWeights {
        load()
    }

    static func bootstrapFromHistoryIfNeeded(
        notesAndCategoryIds: [(note: String, categoryId: String)]
    ) {
        #if DEBUG
        if testOverride != nil { return }
        #endif
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: bootstrapKey) else { return }
        defaults.set(true, forKey: bootstrapKey)
        for row in notesAndCategoryIds {
            rememberObservation(text: row.note, categoryId: row.categoryId)
        }
    }

    private static func apply(text: String, categoryId: String, delta: Double) {
        let tokens = TextNormalizer.learnableTokens(in: text)
        guard !tokens.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        var table = loadUnlocked()
        for token in tokens {
            var byCategory = table.weights[token] ?? [:]
            let next = min(maxPairWeight, (byCategory[categoryId] ?? 0) + delta)
            byCategory[categoryId] = next
            table.weights[token] = byCategory
        }
        saveUnlocked(table)
    }

    private static func load() -> SharedLearnedCategoryWeights {
        lock.lock()
        defer { lock.unlock() }
        return loadUnlocked()
    }

    private static func loadUnlocked() -> SharedLearnedCategoryWeights {
        #if DEBUG
        if let testOverride { return testOverride }
        #endif
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(SharedLearnedCategoryWeights.self, from: data) {
            return decoded
        }
        if let data = try? Data(contentsOf: fileURL()),
           let decoded = try? JSONDecoder().decode(SharedLearnedCategoryWeights.self, from: data) {
            return decoded
        }
        return .empty
    }

    private static func saveUnlocked(_ table: SharedLearnedCategoryWeights) {
        #if DEBUG
        if testOverride != nil {
            testOverride = table
            return
        }
        #endif
        guard let data = try? JSONEncoder().encode(table) else { return }
        UserDefaults.standard.set(data, forKey: defaultsKey)
        try? FileManager.default.createDirectory(
            at: LocalSyncStore.documentsURL,
            withIntermediateDirectories: true
        )
        try? data.write(to: fileURL(), options: [.atomic])
    }

    private static func fileURL() -> URL {
        LocalSyncStore.documentsURL.appendingPathComponent(fileName)
    }

    #if DEBUG
    static func beginTestIsolation() {
        lock.lock()
        testOverride = .empty
        lock.unlock()
    }

    static func endTestIsolation() {
        lock.lock()
        testOverride = nil
        lock.unlock()
    }

    static func resetForTesting() {
        lock.lock()
        testOverride = .empty
        lock.unlock()
    }
    #endif
}
