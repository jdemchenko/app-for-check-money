import SwiftUI

/// Glance list of the latest Watch / phone-synced expenses (separate rows for multi-add).
struct WatchRecentView: View {
    @EnvironmentObject private var store: WatchStore

    private var languageCode: String { WatchStore.uiLanguageCode }
    private var isRussian: Bool { WatchL10n.usesSlavicCategoryNames }

    /// Newest first; phone snapshot is already ordered, local pending inserts at front.
    private var recentRows: [SharedTransactionDTO] {
        Array(
            store.snapshot.recent
                .sorted { $0.createdAt > $1.createdAt }
                .prefix(12)
        )
    }

    var body: some View {
        List {
            Section {
                if recentRows.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(
                            WatchL10n.tr(ru: "Пока пусто", be: "Пакуль пуста", en: "Nothing yet"),
                            systemImage: "mic"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Text(
                            WatchL10n.tr(
                                ru: "Запишите трату на циферблате или с iPhone.",
                                be: "Запішыце трату на цыферблаце або з iPhone.",
                                en: "Dictate on the watch face or from iPhone."
                            )
                        )
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    ForEach(recentRows, id: \.id) { tx in
                        let line = WatchExpenseLine.format(
                            tx: tx,
                            categories: store.snapshot.categories,
                            languageCode: languageCode
                        )
                        BynText(line, style: .caption, monospacedDigit: true)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                            .accessibilityLabel(CurrencyAmountFormat.plainifying(line))
                    }
                }
            } header: {
                Text(WatchL10n.tr(ru: "Недавние", be: "Нядаўнія", en: "Recent"))
            } footer: {
                HStack(spacing: 4) {
                    Text(WatchL10n.tr(ru: "Сегодня -", be: "Сёння -", en: "Today -"))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    BynText(
                        SharedMoneyFormat.currency(
                            store.snapshot.todayExpense,
                            code: store.snapshot.displayCurrency
                        ),
                        style: .caption2,
                        monospacedDigit: true
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                }
            }
        }
    }
}
