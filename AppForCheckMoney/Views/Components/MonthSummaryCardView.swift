import SwiftUI

/// Quiet metal month-summary card for Statistics and share bitmaps.
/// Never includes personal account names - categories and totals only.
struct MonthSummaryCardView: View {
    let snapshot: StatsSnapshot
    /// Fixed layout for ImageRenderer share bitmaps; flexible for in-app list.
    var shareLayout: Bool = false
    var colorScheme: ColorScheme = .dark
    /// Optional override for ImageRenderer share PNGs (`\.colorSchemeContrast` is not writable).
    var forceIncreasedContrast: Bool? = nil

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.locale) private var locale

    private var increased: Bool { forceIncreasedContrast ?? (contrast == .increased) }

    var body: some View {
        let _ = locale
        VStack(alignment: .leading, spacing: shareLayout ? 20 : AppTheme.spaceItem) {
            header
            totals
            if let delta = snapshot.expenseDelta {
                deltaRow(delta)
            }
            if !snapshot.top3.isEmpty {
                topCategories
            }
            if shareLayout {
                Spacer(minLength: 0)
                brandFooter
            }
        }
        .padding(shareLayout ? 28 : 4)
        .frame(
            maxWidth: shareLayout ? .infinity : nil,
            maxHeight: shareLayout ? .infinity : nil,
            alignment: .topLeading
        )
        .background {
            if shareLayout {
                sharePlate
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spokenSummary)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            BrandMark(size: shareLayout ? 28 : 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string("stats.monthSummary"))
                    .font(shareLayout ? .title3.weight(.semibold) : .headline)
                    .foregroundStyle(AppTheme.metalPrimary(colorScheme, increased: increased))
                Text(monthTitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
            }
            Spacer(minLength: 8)
            if !shareLayout {
                Text("\(snapshot.transactionCount) \(L10n.string("stats.ops"))")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
            }
        }
    }

    private var totals: some View {
        VStack(alignment: .leading, spacing: shareLayout ? 14 : 10) {
            BynText(
                MoneyFormat.currency(snapshot.balance, code: snapshot.displayCurrency),
                size: shareLayout ? 44 : 32,
                weight: .semibold,
                design: .rounded,
                monospacedDigit: true
            )
            .foregroundStyle(AppTheme.metalPrimary(colorScheme, increased: increased))
            .minimumScaleFactor(0.6)
            .lineLimit(1)

            HStack(spacing: 18) {
                moneyColumn(
                    title: L10n.string("home.income"),
                    amount: snapshot.income,
                    isIncome: true
                )
                moneyColumn(
                    title: L10n.string("home.expense"),
                    amount: snapshot.expense,
                    isIncome: false
                )
                Spacer(minLength: 0)
            }
        }
    }

    private func moneyColumn(title: String, amount: Double, isIncome: Bool) -> some View {
        let ink = AppTheme.metalMoneyInk(
            isIncome: isIncome,
            scheme: colorScheme,
            differentiateWithoutColor: differentiateWithoutColor,
            increased: increased
        )
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: AppTheme.moneyKindSymbol(isIncome: isIncome))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ink)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
            }
            BynText(
                MoneyFormat.currency(amount, code: snapshot.displayCurrency),
                style: shareLayout ? .title3 : .subheadline,
                weight: .semibold,
                monospacedDigit: true
            )
            .foregroundStyle(ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
    }

    private func deltaRow(_ delta: Double) -> some View {
        let up = delta > 0
        let sign = delta > 0 ? "+" : ""
        let ink = AppTheme.metalMoneyInk(
            isIncome: !up,
            scheme: colorScheme,
            differentiateWithoutColor: differentiateWithoutColor,
            increased: increased
        )
        return Label {
            BynText(
                "\(L10n.string("stats.vsLastMonth")) \(sign)\(MoneyFormat.currency(delta, code: snapshot.displayCurrency))",
                style: .caption,
                monospacedDigit: true
            )
            .lineLimit(2)
            .minimumScaleFactor(0.75)
        } icon: {
            Image(systemName: AppTheme.moneyKindSymbol(isIncome: !up))
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(ink)
        .labelStyle(.titleAndIcon)
    }

    private var topCategories: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("stats.top3"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
            ForEach(Array(snapshot.top3.enumerated()), id: \.element.id) { index, row in
                HStack(spacing: 8) {
                    Text("\(index + 1)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
                        .frame(width: 14, alignment: .trailing)
                    Image(systemName: row.symbolName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
                        .frame(width: 18)
                    Text(row.name)
                        .font(shareLayout ? .callout : .subheadline)
                        .foregroundStyle(AppTheme.metalPrimary(colorScheme, increased: increased))
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    BynText(
                        MoneyFormat.currency(row.amount, code: snapshot.displayCurrency),
                        style: .caption,
                        weight: .semibold,
                        monospacedDigit: true
                    )
                    .foregroundStyle(AppTheme.metalPrimary(colorScheme, increased: increased))
                }
            }
        }
    }

    private var brandFooter: some View {
        HStack(spacing: 8) {
            Text(L10n.string("app.name"))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
            Spacer(minLength: 0)
            Text(L10n.string("stats.shareMonthFooter"))
                .font(.caption2)
                .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
                .multilineTextAlignment(.trailing)
        }
        .padding(.top, 8)
    }

    private var sharePlate: some View {
        RoundedRectangle(cornerRadius: AppTheme.radiusPanel, style: .continuous)
            .fill(
                LinearGradient(
                    colors: AppTheme.metalPlateStops(colorScheme),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay {
                RoundedRectangle(cornerRadius: AppTheme.radiusPanel, style: .continuous)
                    .strokeBorder(
                        Color.primary.opacity(increased ? 0.28 : 0.12),
                        lineWidth: increased ? 1.5 : 1
                    )
            }
    }

    private var monthTitle: String {
        Date.now.formatted(.dateTime.month(.wide).year().locale(L10n.uiLocale))
    }

    private var spokenSummary: String {
        var parts: [String] = [
            L10n.string("stats.monthSummary"),
            monthTitle,
            L10n.string("a11y.balance") + " " + MoneyFormat.spoken(snapshot.balance, code: snapshot.displayCurrency),
            L10n.string("home.income") + " " + MoneyFormat.spoken(snapshot.income, code: snapshot.displayCurrency),
            L10n.string("home.expense") + " " + MoneyFormat.spoken(snapshot.expense, code: snapshot.displayCurrency),
        ]
        if let delta = snapshot.expenseDelta {
            let sign = delta > 0 ? "+" : ""
            parts.append(
                L10n.string("stats.vsLastMonth") + " "
                    + sign + MoneyFormat.spoken(delta, code: snapshot.displayCurrency)
            )
        }
        for (index, row) in snapshot.top3.enumerated() {
            parts.append("\(index + 1). \(row.name), \(MoneyFormat.spoken(row.amount, code: snapshot.displayCurrency))")
        }
        return CurrencyAmountFormat.plainifying(parts.joined(separator: ". "))
    }
}
