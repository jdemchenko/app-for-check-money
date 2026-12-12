import SwiftUI

struct TransactionRowView: View {
    let transaction: MoneyTransaction
    let category: MoneyCategory?
    /// When set and different from the tx currency, show a quiet converted hint.
    var displayCurrency: AppCurrency? = nil

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                accessibilityLayout
            } else {
                regularLayout
            }
        }
        .padding(.vertical, 6)
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
    }

    private var regularLayout: some View {
        HStack(spacing: AppTheme.spaceItem) {
            glyph

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppTheme.TypeScale.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(subtitle)
                    .font(AppTheme.TypeScale.footnote)
                    .themeSecondary()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                amountText
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                convertedText
            }
            .layoutPriority(1)
        }
    }

    /// Accessibility sizes: title, details and amount stack so nothing is cut to «Transpo…».
    private var accessibilityLayout: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: AppTheme.spaceTight) {
                glyph
                Text(title)
                    .font(AppTheme.TypeScale.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            amountText
                .fixedSize(horizontal: false, vertical: true)
            convertedText
            Text(subtitle)
                .font(AppTheme.TypeScale.footnote)
                .themeSecondary()
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var glyph: some View {
        CategoryGlyph(
            symbolName: category?.symbolName ?? "circle.fill",
            colorHex: category?.colorHex ?? "8E8E93",
            size: 36
        )
    }

    private var amountText: some View {
        BynText(MoneyFormat.signed(transaction: transaction), style: .body, weight: .semibold, monospacedDigit: true)
            .foregroundStyle(
                transaction.type == .income
                    ? AppTheme.moneyInk(
                        isIncome: true,
                        differentiateWithoutColor: differentiateWithoutColor
                    )
                    : Color.primary
            )
    }

    @ViewBuilder
    private var convertedText: some View {
        if let displayCurrency,
           displayCurrency != transaction.currency {
            BynText(MoneyFormat.currency(
                transaction.amountIn(displayCurrency),
                code: displayCurrency
            ), style: .caption2, monospacedDigit: true)
            .themeTertiary()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
    }

    /// «Кафе, расход 5 белорусских рублей, сегодня» - no PUA glyph, no bare minus sign.
    private var spokenLabel: String {
        let kind = L10n.string(transaction.type == .income ? "a11y.income" : "a11y.expense")
        var parts = [title, kind + " " + MoneyFormat.spoken(transaction.amount, code: transaction.currency)]
        if let displayCurrency, displayCurrency != transaction.currency {
            parts.append(MoneyFormat.spoken(transaction.amountIn(displayCurrency), code: displayCurrency))
        }
        parts.append(subtitle.replacingOccurrences(of: " · ", with: ", "))
        return CurrencyAmountFormat.plainifying(parts.joined(separator: ", "))
    }

    private var categoryName: String {
        category?.displayName() ?? L10n.string("category.unknown")
    }

    /// Apple Pay rows lead with the merchant; the category moves to the subtitle.
    private var merchantTitle: String? {
        guard transaction.source == .applePay,
              let note = transaction.note?.trimmingCharacters(in: .whitespacesAndNewlines),
              !note.isEmpty,
              !IntentTransactionParsing.looksLikeCardLabel(note) else { return nil }
        return note
    }

    private var title: String {
        merchantTitle ?? categoryName
    }

    private var subtitle: String {
        if merchantTitle != nil {
            var parts = [categoryName]
            if transaction.paymentMethod != .unspecified {
                parts.append(transaction.paymentMethod.title)
            }
            parts.append(MoneyFormat.dayLabel(transaction.date))
            return parts.joined(separator: " · ")
        }
        var parts: [String] = []
        if transaction.paymentMethod != .unspecified {
            parts.append(transaction.paymentMethod.title)
        }
        if let note = transaction.note?.trimmingCharacters(in: .whitespacesAndNewlines),
           !note.isEmpty {
            parts.append(note)
        } else {
            parts.append(MoneyFormat.dayLabel(transaction.date))
        }
        return parts.joined(separator: " · ")
    }
}
