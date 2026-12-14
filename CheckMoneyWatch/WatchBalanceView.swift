import SwiftUI

/// Glance remaining daily limit + today spend with clear contrast and a11y.
struct WatchBalanceView: View {
    @EnvironmentObject private var store: WatchStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @ScaledMetric(relativeTo: .largeTitle) private var heroSize: CGFloat = 28

    private var snap: WatchSnapshot { store.snapshot }
    private var displayCurrency: SharedCurrencyCode { snap.displayCurrency }
    private var budgetCurrency: SharedCurrencyCode { snap.budgetCurrency }

    private var dailyRemaining: Double? {
        WatchDailyLimit.remainingToday(
            budgetEnabled: snap.budgetEnabled,
            budgetAmount: snap.budgetAmount,
            todayExpense: snap.todayExpenseBudget
        )
    }

    private var dailyAllotment: Double {
        WatchDailyLimit.dailyAllotment(budgetAmount: snap.budgetAmount)
    }

    private var progress: Double {
        WatchDailyLimit.todayProgress(
            budgetEnabled: snap.budgetEnabled,
            budgetAmount: snap.budgetAmount,
            todayExpense: snap.todayExpenseBudget
        )
    }

    private var monthRemaining: Double? {
        WatchDailyLimit.remainingMonth(
            budgetEnabled: snap.budgetEnabled,
            budgetAmount: snap.budgetAmount,
            budgetSpent: snap.budgetSpent
        )
    }

    private var heroAmount: Double {
        dailyRemaining ?? snap.balance
    }

    private var heroCurrency: SharedCurrencyCode {
        dailyRemaining != nil ? budgetCurrency : displayCurrency
    }

    private var heroIsRemaining: Bool { dailyRemaining != nil }

    private var overDaily: Bool {
        if let rem = dailyRemaining { return rem < 0 }
        return false
    }

    private var waitingForPhone: Bool {
        !snap.hasSyncedData
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(WatchL10n.tr(ru: "Остаток", be: "Рэшта", en: "Remaining"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)

                if waitingForPhone {
                    Text(
                        WatchL10n.tr(
                            ru: "Откройте CheckMoney на iPhone, чтобы подтянуть суммы.",
                            be: "Адкрыйце CheckMoney на iPhone, каб падцягнуць сумы.",
                            en: "Open CheckMoney on iPhone to load totals."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                } else {
                    BynText(
                        SharedMoneyFormat.currency(heroAmount, code: heroCurrency),
                        size: heroSize,
                        weight: .semibold,
                        monospacedDigit: true
                    )
                    .foregroundStyle(overDaily ? Color.red : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .accessibilityLabel(
                        heroIsRemaining
                            ? WatchL10n.tr(
                                ru: "Остаток дневного лимита",
                                be: "Рэшта дзеннага ліміту",
                                en: "Daily limit remaining"
                            )
                            : WatchL10n.tr(
                                ru: "Движение за месяц",
                                be: "Рух за месяц",
                                en: "Month cashflow"
                            )
                    )
                    .accessibilityValue(
                        CurrencyAmountFormat.plainFormat(heroAmount, code: heroCurrency.code)
                    )

                    if snap.budgetEnabled, snap.budgetAmount > 0 {
                        progressBar
                            .accessibilityHidden(true)
                        Text(
                            WatchL10n.tr(
                                ru: "Дневной лимит \(SharedMoneyFormat.currency(dailyAllotment, code: budgetCurrency))",
                                be: "Дзенны ліміт \(SharedMoneyFormat.currency(dailyAllotment, code: budgetCurrency))",
                                en: "Daily limit \(SharedMoneyFormat.currency(dailyAllotment, code: budgetCurrency))"
                            )
                        )
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .accessibilityLabel(
                            WatchL10n.tr(ru: "Дневной лимит", be: "Дзенны ліміт", en: "Daily limit")
                        )
                        .accessibilityValue(
                            CurrencyAmountFormat.plainFormat(dailyAllotment, code: budgetCurrency.code)
                        )
                    } else {
                        Text(
                            WatchL10n.tr(
                                ru: "Лимит месяца выключен - показан баланс.",
                                be: "Ліміт месяца выключаны - паказаны баланс.",
                                en: "Month limit off - showing balance."
                            )
                        )
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    Divider().opacity(0.35)

                    spendRow(
                        title: WatchL10n.tr(ru: "Сегодня", be: "Сёння", en: "Today"),
                        amount: snap.todayExpense,
                        currency: displayCurrency,
                        a11y: WatchL10n.tr(ru: "Потрачено сегодня", be: "Патрачана сёння", en: "Spent today")
                    )

                    if let monthRemaining {
                        row(
                            title: WatchL10n.tr(ru: "Месяц", be: "Месяц", en: "Month"),
                            amount: monthRemaining,
                            currency: budgetCurrency,
                            a11y: WatchL10n.tr(
                                ru: "Остаток месячного лимита",
                                be: "Рэшта месячнага ліміту",
                                en: "Month limit remaining"
                            )
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 2)
        }
        .navigationTitle(WatchL10n.tr(ru: "Лимит", be: "Ліміт", en: "Limit"))
    }

    private var progressBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.18))
                Capsule()
                    .fill(overDaily ? Color.red : Color.accentColor)
                    .frame(width: max(4, geo.size.width * progress))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: progress)
            }
        }
        .frame(height: dynamicTypeSize.isAccessibilitySize ? 10 : 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WatchL10n.tr(ru: "Прогресс дня", be: "Прагрэс дня", en: "Day progress"))
        .accessibilityValue("\(Int((progress * 100).rounded()))%")
    }

    private func row(title: String, amount: Double, currency: SharedCurrencyCode, a11y: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            BynText(
                SharedMoneyFormat.currency(amount, code: currency),
                style: .caption,
                weight: .semibold,
                monospacedDigit: true
            )
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(a11y)
        .accessibilityValue(
            CurrencyAmountFormat.plainFormat(amount, code: currency.code)
        )
    }

    private func spendRow(title: String, amount: Double, currency: SharedCurrencyCode, a11y: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            BynText(
                "−\(SharedMoneyFormat.currency(amount, code: currency))",
                style: .caption,
                weight: .semibold,
                monospacedDigit: true
            )
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(a11y)
        .accessibilityValue(
            CurrencyAmountFormat.plainFormat(amount, code: currency.code)
        )
    }
}
