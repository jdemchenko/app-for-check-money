import SwiftUI
import SwiftData

enum AppTab: Hashable {
    case home
    case stats
    case history
    case categories
}

/// Home / Stats / History / Categories — Add stays a Home sheet.
/// Uses `Tab` (iOS 18+) so iOS 26 applies system Liquid Glass to the tab bar with no custom chrome.
struct RootTabView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    /// Observe language/appearance publishes so tab titles refresh without recreating `@State`.
    @EnvironmentObject private var settings: AppSettingsStore
    @State private var selectedTab: AppTab = RootTabView.launchTab

    /// CI screenshots open a tab with `-screenshotTab history|stats`; Release always starts on Home.
    private static var launchTab: AppTab {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "screenshotTab") {
        case "history": return .history
        case "stats": return .stats
        case "categories": return .categories
        default: break
        }
        #endif
        return .home
    }

    #if DEBUG
    /// `-screenshotSeed 1`: a week of sample entries into an empty ledger, so CI screenshots
    /// show amounts and the By day chart. Debug builds only.
    private func seedScreenshotDataIfRequested() {
        guard UserDefaults.standard.bool(forKey: "screenshotSeed") else { return }
        let existing = (try? modelContext.fetchCount(FetchDescriptor<MoneyTransaction>())) ?? 0
        guard existing == 0 else { return }
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let entries: [(day: Int, amount: Double, type: TransactionType, category: String)] = [
            (0, 12.5, .expense, "food"), (0, 3.2, .expense, "transport"),
            (1, 46, .expense, "food"), (2, 8.4, .expense, "transport"),
            (3, 27.9, .expense, "food"), (4, 64, .expense, "food"),
            (5, 15, .expense, "transport"), (6, 33.6, .expense, "food"),
            (6, 1450, .income, "salary"),
        ]
        for entry in entries {
            let date = cal.date(byAdding: .day, value: -entry.day, to: today)?
                .addingTimeInterval(12 * 3600) ?? today
            modelContext.insert(MoneyTransaction(
                amount: entry.amount,
                type: entry.type,
                categoryId: entry.category,
                date: date,
                createdAt: date
            ))
        }
        try? modelContext.save()
    }
    #endif

    var body: some View {
        // Touch `preferredLanguage` so SwiftUI re-evaluates labels when it changes.
        let _ = settings.preferredLanguage
        TabView(selection: $selectedTab) {
            Tab(value: AppTab.home) {
                HomeView(selectedTab: $selectedTab)
            } label: {
                Label {
                    L10n.text("tab.home")
                } icon: {
                    Image(systemName: "house.fill")
                }
            }
            Tab(value: AppTab.stats) {
                StatsView()
            } label: {
                Label {
                    L10n.text("tab.stats")
                } icon: {
                    Image(systemName: "chart.bar.fill")
                }
            }
            Tab(value: AppTab.history) {
                HistoryView()
            } label: {
                Label {
                    L10n.text("tab.history")
                } icon: {
                    Image(systemName: "list.bullet")
                }
            }
            Tab(value: AppTab.categories) {
                CategoriesView()
            } label: {
                Label {
                    L10n.text("tab.categories")
                } icon: {
                    Image(systemName: "folder.fill")
                }
            }
        }
        .tint(AppTheme.accent)
        .task {
            #if DEBUG
            seedScreenshotDataIfRequested()
            #endif
            ExchangeRateStore.shared.refreshIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                PhoneWatchSync.shared.refreshAfterForeground()
            }
        }
    }
}

#Preview {
    RootTabView()
        .environmentObject(AppSettingsStore.shared)
        .modelContainer(
            for: [
                MoneyTransaction.self, MoneyCategory.self, RecurringRule.self,
                MoneyAccount.self, MoneyGoal.self, MoneyDebt.self, MoneySpace.self,
            ],
            inMemory: true
        )
}
