import SwiftUI

struct TransactionRowView: View {
    let transaction: MoneyTransaction
    let category: MoneyCategory?
    /// When set and different from the tx currency, show a quiet converted hint.
    var displayCurrency: AppCurrency? = nil

    var body: some View {
        HStack(spacing: AppTheme.spaceItem) {
            CategoryGlyph(
                symbolName: category?.symbolName ?? "circle.fill",
                colorHex: category?.colorHex ?? "8E8E93",
                size: 36
            )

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
                BynText(MoneyFormat.signed(transaction: transaction), style: .body, weight: .semibold, monospacedDigit: true)
                    .foregroundStyle(
                        transaction.type == .income ? AppTheme.income : Color.primary
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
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
            .layoutPriority(1)
        }
        .padding(.vertical, 6)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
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
