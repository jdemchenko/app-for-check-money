import SwiftUI

/// Glance list of the latest Watch / phone-synced expenses (separate rows for multi-add).
struct WatchRecentView: View {
    @EnvironmentObject private var store: WatchStore

    private var isRussian: Bool {
        Locale.preferredLanguages.contains { $0.hasPrefix("ru") }
            || Locale.current.language.languageCode?.identifier.hasPrefix("ru") == true
    }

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
                    Text(isRussian ? "Пока пусто" : "Nothing yet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(recentRows, id: \.id) { tx in
                        BynText(
                            WatchExpenseLine.format(
                                tx: tx,
                                categories: store.snapshot.categories,
                                isRussian: isRussian
                            ),
                            style: .caption,
                            monospacedDigit: true
                        )
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    }
                }
            } header: {
                Text(isRussian ? "Недавние" : "Recent")
            } footer: {
                HStack(spacing: 4) {
                    Text(isRussian ? "Сегодня -" : "Today -")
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
