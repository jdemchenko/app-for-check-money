import SwiftUI
import SwiftData

/// First-launch: set wallet opening balance (not income/expense). Native Form sheet.
struct InitialBalancePromptSheet: View {
    var accounts: [MoneyAccount]
    var onFinished: () -> Void

    @Environment(\.modelContext) private var modelContext
    @ObservedObject private var currencySettings = CurrencySettings.shared

    @State private var amountText = ""
    @State private var accountChoice: AccountChoice = .general
    @State private var isSaving = false
    @FocusState private var amountFocused: Bool

    private enum AccountChoice: String, CaseIterable, Identifiable {
        case general
        case cash
        case card
        var id: String { rawValue }
    }

    private var parsedAmount: Double? {
        InitialBalanceStore.Logic.parseAmount(amountText)
    }

    private var canSave: Bool {
        let trimmed = amountText.trimmingCharacters(in: .whitespacesAndNewlines)
        return !isSaving && !trimmed.isEmpty && parsedAmount != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(L10n.string("initialBalance.subtitle"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }

                Section {
                    HStack {
                        TextField(
                            L10n.string("initialBalance.amountPlaceholder"),
                            text: $amountText
                        )
                        .keyboardType(.decimalPad)
                        .disabled(isSaving)
                        .font(.body.monospacedDigit())
                        .focused($amountFocused)

                        BynText(
                            currencySettings.entryCurrency.displaySymbol,
                            style: .body,
                            weight: .semibold,
                            design: .monospaced
                        )
                        .foregroundStyle(.secondary)
                    }
                } header: {
                    Text(L10n.string("accounts.opening"))
                }

                Section {
                    Picker(L10n.string("field.account"), selection: $accountChoice) {
                        Text(L10n.string("initialBalance.account.general")).tag(AccountChoice.general)
                        Text(L10n.string("initialBalance.account.cash")).tag(AccountChoice.cash)
                        Text(L10n.string("initialBalance.account.card")).tag(AccountChoice.card)
                    }
                    .disabled(isSaving)
                } footer: {
                    Text(L10n.string("initialBalance.hint"))
                }
            }
            .checkMoneyDecimalKeyboardDismiss()
            .navigationTitle(L10n.string("initialBalance.title"))
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(true)
            .onAppear { amountFocused = true }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: AppTheme.spaceTight) {
                    Button {
                        save()
                    } label: {
                        Text(L10n.string("common.save"))
                    }
                    .disabled(!canSave)
                    .buttonStyle(BrandPrimaryButtonStyle())

                    Button {
                        skip()
                    } label: {
                        Text(L10n.string("common.skip"))
                    }
                    .disabled(isSaving)
                    .buttonStyle(BrandPrimaryButtonStyle(secondary: true))
                }
                .padding(.horizontal, AppTheme.pageInset)
                .padding(.top, AppTheme.spaceTight)
                .padding(.bottom, AppTheme.spaceTight)
                .background(.bar)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func save() {
        guard !isSaving else { return }
        guard let amount = parsedAmount else { return }
        isSaving = true
        let account = resolveAccount(for: accountChoice)
        account.openingBalance = amount
        if account.currency == .byn, currencySettings.entryCurrency != .byn {
            account.currency = currencySettings.entryCurrency
        }
        AccountCatalog.ensurePrimary(in: (try? modelContext.fetch(FetchDescriptor<MoneyAccount>())) ?? accounts)
        try? modelContext.save()
        InitialBalanceStore.markShown()
        PhoneWatchSync.shared.pushSnapshot()
        onFinished()
    }

    private func skip() {
        guard !isSaving else { return }
        isSaving = true
        InitialBalanceStore.markShown()
        onFinished()
    }

    private func resolveAccount(for choice: AccountChoice) -> MoneyAccount {
        switch choice {
        case .general:
            if let primary = AccountCatalog.primary(in: accounts) { return primary }
            return ensureNamedAccount(
                id: AccountIDs.cashBYN,
                name: L10n.string("account.generalDefault"),
                symbol: "banknote",
                primary: true
            )
        case .cash:
            return ensureNamedAccount(
                id: AccountIDs.promptCash,
                name: L10n.string("initialBalance.account.cash"),
                symbol: "banknote",
                primary: false
            )
        case .card:
            return ensureNamedAccount(
                id: AccountIDs.promptCard,
                name: L10n.string("initialBalance.account.card"),
                symbol: "creditcard",
                primary: false
            )
        }
    }

    private func ensureNamedAccount(
        id: String,
        name: String,
        symbol: String,
        primary: Bool
    ) -> MoneyAccount {
        if let existing = accounts.first(where: { $0.id == id && !$0.isArchived }) {
            return existing
        }
        // Prefer an already-named live account over inserting a duplicate.
        if let named = AccountCatalog.active(accounts).first(where: {
            $0.name.caseInsensitiveCompare(name) == .orderedSame
        }) {
            return named
        }
        let account = MoneyAccount(
            id: id,
            name: name,
            currency: currencySettings.entryCurrency,
            spaceId: SpaceIDs.privateDefault,
            sortOrder: (accounts.map(\.sortOrder).max() ?? 0) + 1,
            symbolName: symbol,
            includeInHome: true,
            isPrimary: primary
        )
        modelContext.insert(account)
        if primary {
            AccountCatalog.setPrimary(id: account.id, in: accounts + [account])
        }
        return account
    }
}
