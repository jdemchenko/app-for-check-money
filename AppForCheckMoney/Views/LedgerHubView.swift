import SwiftUI
import SwiftData

/// Quiet hub for accounts, goals, debts, and the spaces shell.
struct LedgerHubView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(sort: \MoneyAccount.sortOrder) private var accounts: [MoneyAccount]
    @Query(sort: \MoneyGoal.createdAt, order: .reverse) private var goals: [MoneyGoal]
    @Query(sort: \MoneyDebt.createdAt, order: .reverse) private var debts: [MoneyDebt]
    @Query private var transactions: [MoneyTransaction]
    @ObservedObject private var currencySettings = CurrencySettings.shared
    @ObservedObject private var sharedBudget = SharedBudgetService.shared
    @ScaledMetric(relativeTo: .title) private var totalsSize: CGFloat = 36

    @State private var showAccounts = false
    @State private var showGoals = false
    @State private var showDebts = false
    @State private var showSharedBudget = false

    private var totals: AccountLedger.Totals {
        AccountLedger.totals(
            accounts: accounts,
            transactions: transactions,
            displayCurrency: currencySettings.displayCurrency,
            includeInHomeOnly: true
        )
    }

    private var openDebts: Int { debts.filter { !$0.isSettled }.count }

    var body: some View {
        let _ = locale
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.spaceSection) {
                    VStack(alignment: .leading, spacing: AppTheme.spaceTight) {
                        L10n.text("ledger.totalBalance")
                            .font(.footnote.weight(.medium))
                            .themeSecondary()
                        BynText(
                            MoneyFormat.currency(totals.totalDisplay, code: totals.displayCurrency),
                            size: totalsSize,
                            weight: .semibold,
                            design: .rounded,
                            monospacedDigit: true
                        )
                            .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.7 : 0.55)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                            .fixedSize(horizontal: false, vertical: true)
                        L10n.text("ledger.homeTotalHint")
                            .font(.caption2)
                            .themeTertiary()
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 4)

                    VStack(spacing: AppTheme.spaceItem) {
                        if ProductFeatures.sharedBudgetEnabled, let share = sharedBudget.state, share.isConfiguredForHome {
                            row(
                                title: L10n.string("share.title"),
                                subtitle: MoneyFormat.currency(share.balance, code: share.currency),
                                symbol: "person.2.fill"
                            ) { showSharedBudget = true }
                        }

                        row(
                            title: L10n.string("accounts.title"),
                            subtitle: L10n.activeAccountsCount(accounts.filter { !$0.isArchived }.count),
                            symbol: "creditcard"
                        ) { showAccounts = true }

                        row(
                            title: L10n.string("goals.title"),
                            subtitle: L10n.goalsCount(goals.count),
                            symbol: "target"
                        ) { showGoals = true }

                        row(
                            title: L10n.string("debt.title"),
                            subtitle: L10n.openDebtsCount(openDebts),
                            symbol: "person.2"
                        ) { showDebts = true }
                    }
                }
                .padding(.horizontal, AppTheme.pageInset)
                .padding(.vertical, AppTheme.spaceGroup)
            }
            .liquidScreen()
            .navigationTitle(L10n.string("ledger.title"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
            .sheet(isPresented: $showAccounts) { AccountsView() }
            .sheet(isPresented: $showGoals) { GoalsView() }
            .sheet(isPresented: $showDebts) { DebtsView() }
            .sheet(isPresented: $showSharedBudget) { SpacesView() }
            .onAppear { openScreenshotLedgerPathIfNeeded() }
        }
    }

    /// CI: `-screenshotSheet ledger -screenshotLedgerPath accounts|goals|debts`
    private func openScreenshotLedgerPathIfNeeded() {
        #if DEBUG
        guard let raw = UserDefaults.standard.string(forKey: "screenshotLedgerPath") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            switch raw {
            case "accounts": showAccounts = true
            case "goals": showGoals = true
            case "debts": showDebts = true
            default: break
            }
        }
        #endif
    }

    private func row(
        title: String,
        subtitle: String,
        symbol: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: AppTheme.spaceItem) {
                Image(systemName: symbol)
                    .font(AppTheme.TypeScale.body.weight(.semibold))
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 28, alignment: .center)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(AppTheme.TypeScale.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(AppTheme.TypeScale.caption)
                        .themeTertiary()
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .themeTertiary()
            }
            .padding(.horizontal, AppTheme.spaceItem)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: AppTheme.touchMin, alignment: .leading)
            .background { GlassCardBackground(corner: AppTheme.radiusGroup) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .quietPress()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(subtitle)
        .accessibilityHint(L10n.string("a11y.row.openHint"))
        .accessibilityAddTraits(.isButton)
        .accessibilityInputLabels([title, subtitle])
    }
}
