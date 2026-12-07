import Foundation

enum CategoryMatcher {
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

    /// Scores categories by keyword hits; returns best match for optional preferred type.
    /// On equal scores, the rightmost keyword hit wins («покупка техники» → telecom, not food).
    static func autoAssign(
        text: String,
        categories: [MoneyCategory],
        preferredType: TransactionType? = nil
    ) -> MoneyCategory? {
        let normalized = TextNormalizer.normalize(text)
        guard !normalized.isEmpty else { return nil }

        var best: (category: MoneyCategory, score: Double, rightmost: Int)?

        for category in categories {
            if let preferredType,
               !category.kind.matches(preferredType) {
                continue
            }

            var score = 0.0
            var rightmost = -1
            for keyword in category.keywords {
                let k = TextNormalizer.normalize(keyword)
                guard !k.isEmpty else { continue }

                if let range = keywordRange(k, in: normalized) {
                    // Longer / multi-token keywords win ties
                    score += max(1.5, Double(k.count) / 2.5)
                    rightmost = max(rightmost, normalized.distance(from: normalized.startIndex, to: range.lowerBound))
                    continue
                }

                // Light fuzzy: keyword tokens all present (order-independent)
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

            // Also match localized category names
            for name in [category.nameRu, category.nameEn] {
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

    static func categories(
        for type: TransactionType,
        in categories: [MoneyCategory]
    ) -> [MoneyCategory] {
        categories
            .filter { $0.kind.matches(type) }
            .sorted { $0.sortOrder < $1.sortOrder }
    }
}
