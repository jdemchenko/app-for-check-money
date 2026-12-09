import SwiftUI

/// Glance list of the latest Watch / phone-synced expenses (separate rows for multi-add).
struct WatchRecentView: View {
    @EnvironmentObject private var store: WatchStore

    private var isRussian: Bool {
        Locale.preferredLanguages.contains { $0.hasPrefix("ru") }
            || Locale.current.language.languageCode?.identifier.hasPrefix("ru") == true
    }

    var body: some View {
        List {
            Section {
                if store.snapshot.recent.isEmpty {
                    Text(isRussian ? "Пока пусто" : "Nothing yet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.snapshot.recent.prefix(12), id: \.id) { tx in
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
                    Text(isRussian ? "Сегодня −" : "Today −")
                    BynText(
                        SharedMoneyFormat.currency(
                            store.snapshot.todayExpense,
                            code: store.snapshot.displayCurrency
                        ),
                        style: .caption2,
                        monospacedDigit: true
                    )
                }
            }
        }
    }
}
