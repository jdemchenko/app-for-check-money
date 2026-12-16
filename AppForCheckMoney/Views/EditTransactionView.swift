import SwiftUI
import SwiftData

struct EditTransactionView: View {
    private enum FocusField: Hashable {
        case amount, note
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var settings: AppSettingsStore
    @Query(sort: \MoneyCategory.sortOrder) private var categories: [MoneyCategory]
    @Query(sort: \MoneyAccount.sortOrder) private var accounts: [MoneyAccount]
    @Query private var transactions: [MoneyTransaction]

    @Bindable var transaction: MoneyTransaction

    @State private var amountText: String = ""
    @State private var type: TransactionType = .expense
    @State private var categoryId: String = ""
    @State private var note: String = ""
    @State private var date: Date = .now
    @State private var currency: AppCurrency = .byn
    @State private var paymentMethod: PaymentMethod = .unspecified
    @State private var accountId: String = AccountIDs.cashBYN
    @State private var saveError: String?
    @FocusState private var focus: FocusField?
    @ObservedObject private var sharedBudget = SharedBudgetService.shared

    private let fields: [FocusField] = [.amount, .note]

    private var sharedBudgetActive: Bool {
        ProductFeatures.sharedBudgetEnabled && sharedBudget.state?.canMutateLedger == true
    }

    /// Linked goal/debt/transfer rows must stay personal — shared has no link model (NEW-P1-16).
    private var allowsSharedDestination: Bool {
        sharedBudgetActive && transaction.linkKind == .none
    }

    private var availableCategories: [MoneyCategory] {
        CategoryMatcher.categories(for: type, in: categories)
    }

    private var canSave: Bool {
        let amount = Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0
        return amount > 0 && !categoryId.isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Group {
                            VStack(alignment: .leading, spacing: 10) {
                                L10n.text("field.amount")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                TextField("0", text: $amountText)
                                    .keyboardType(.decimalPad)
                                    .font(BynCurrencySymbol.font(.title2, weight: .semibold).monospacedDigit())
                                    .focused($focus, equals: .amount)
                            }
                        }
                        .id(FocusField.amount)

                        if transaction.linkKind == .none {
                            Picker(selection: $type) {
                                L10n.text("type.expense").tag(TransactionType.expense)
                                L10n.text("type.income").tag(TransactionType.income)
                            } label: {
                                L10n.text("field.type")
                            }
                            .pickerStyle(.segmented)
                            .onChange(of: type) { _, _ in
                                if !availableCategories.contains(where: { $0.id == categoryId }) {
                                    categoryId = availableCategories.first?.id ?? categoryId
                                }
                            }
                        } else {
                            L10n.text("history.linkedTransferHint")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }

                        QuietSectionLabel(text: L10n.string("field.category"))
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach(availableCategories, id: \.id) { cat in
                                Button {
                                    categoryId = cat.id
                                } label: {
                                    HStack(spacing: 8) {
                                        CategoryGlyph(symbolName: cat.symbolName, colorHex: cat.colorHex, size: 26)
                                        Text(cat.displayName())
                                            .font(.subheadline.weight(.medium))
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(8)
                                    .glassChip(selected: categoryId == cat.id)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .id("edit.categories")

                        VStack(alignment: .leading, spacing: 6) {
                            L10n.text("field.currency")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            CurrencyChipPicker(selection: $currency)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            L10n.text("field.payment")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Picker(selection: $paymentMethod) {
                                ForEach(PaymentMethod.allCases) { method in
                                    Text(verbatim: method.title).tag(method)
                                }
                            } label: {
                                L10n.text("field.payment")
                            }
                            .pickerStyle(.segmented)
                        }

                        VoiceAccountPicker(
                            personalAccounts: accounts,
                            sharedActive: allowsSharedDestination,
                            sharedAccounts: sharedBudget.state?.accounts ?? [],
                            selectedId: $accountId,
                            label: L10n.string("field.account")
                        )

                        if let saveError {
                            Text(saveError)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .accessibilityIdentifier("edit.saveError")
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            L10n.text("field.note")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            TextField(L10n.string("field.notePlaceholder"), text: $note, axis: .vertical)
                                .lineLimit(2...4)
                                .submitLabel(.done)
                                .focused($focus, equals: .note)
                                .onSubmit {
                                    focus = nil
                                    CheckMoneyKeyboard.dismiss()
                                }
                        }
                        .id(FocusField.note)

                        DatePicker(selection: $date, displayedComponents: .date) {
                            L10n.text("field.date")
                        }
                    }
                    .padding(20)
                    .checkMoneyKeyboardScrollPadding()
                }
                .liquidScreen()
                .checkMoneyFormKeyboard(focus: $focus, orderedFields: fields)
                .onChange(of: focus) { _, newFocus in
                    guard let newFocus else { return }
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 50_000_000)
                        withAnimation(AppTheme.springSnappy) {
                            proxy.scrollTo(newFocus, anchor: .top)
                        }
                    }
                }
            }
            .navigationTitle(L10n.string("common.edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) {
                        Task { await save() }
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }
            }
            .onAppear {
                amountText = String(format: "%g", transaction.amount)
                type = transaction.type
                categoryId = transaction.categoryId
                note = transaction.note ?? ""
                date = transaction.date
                currency = transaction.currency
                paymentMethod = transaction.paymentMethod
                let existing = transaction.accountId.isEmpty
                    ? AccountCatalog.primaryId(in: accounts)
                    : transaction.accountId
                accountId = accounts.contains(where: { $0.id == existing && !$0.isArchived })
                    ? existing
                    : AccountCatalog.primaryId(in: accounts)
                focus = .amount
            }
        }
    }

    @MainActor
    private func save() async {
        let normalized = amountText.replacingOccurrences(of: ",", with: ".")
        guard let amount = Double(normalized), amount > 0 else { return }
        guard !categoryId.isEmpty else { return }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if type == .expense, categoryId != transaction.categoryId, !trimmedNote.isEmpty {
            MerchantCategoryRules.remember(merchant: trimmedNote, categoryId: categoryId)
        }

        // Move personal → shared budget when the user picks «Общий».
        if VoiceLedgerDestination.isSharedSelection(accountId), allowsSharedDestination {
            let catName = categories.first(where: { $0.id == categoryId })?.displayName()
                ?? L10n.string("share.uncategorized")
            let to = sharedBudget.state?.currency ?? .byn
            let converted = (CurrencyConverter.convert(amount, from: currency, to: to) * 100).rounded() / 100
            let sharedAccountId = VoiceLedgerDestination.sharedAccountId(from: accountId)
            VoiceLedgerDestination.remember(selectionId: accountId)
            // CloudKit shared insert first — delete personal only after a non-nil id.
            let savedId = await sharedBudget.addTransaction(
                amount: converted,
                type: type,
                note: trimmedNote.isEmpty ? nil : trimmedNote,
                categoryName: catName,
                date: date,
                accountId: sharedAccountId
            )
            guard let savedId else {
                Haptics.error()
                saveError = sharedBudget.state?.lastError ?? L10n.string("store.saveFailed")
                return
            }
            modelContext.delete(transaction)
            guard (try? modelContext.save()) != nil else {
                await sharedBudget.deleteTransaction(id: savedId)
                Haptics.error()
                saveError = L10n.string("store.saveFailed")
                return
            }
            saveError = nil
            Haptics.saved()
            PhoneWatchSync.shared.pushSnapshot()
            dismiss()
            return
        }
        // Linked rows must not land on shared even if picker state is stale.
        if VoiceLedgerDestination.isSharedSelection(accountId), transaction.linkKind != .none {
            Haptics.error()
            saveError = L10n.string("edit.linkedNoShared")
            accountId = transaction.accountId.isEmpty
                ? AccountCatalog.primaryId(in: accounts)
                : transaction.accountId
            return
        }

        transaction.amount = (amount * 100).rounded() / 100
        // Linked goal/debt/transfer rows keep their type so progress math stays consistent.
        if transaction.linkKind == .none {
            transaction.type = type
        }
        transaction.categoryId = categoryId
        transaction.note = trimmedNote.nilIfEmpty
        transaction.date = date
        transaction.currency = currency
        transaction.paymentMethod = paymentMethod
        transaction.accountId = accounts.contains(where: { $0.id == accountId && !$0.isArchived })
            ? accountId
            : AccountCatalog.primaryId(in: accounts)
        guard (try? modelContext.save()) != nil else {
            Haptics.error()
            saveError = L10n.string("store.saveFailed")
            return
        }
        Haptics.saved()
        PhoneWatchSync.shared.pushSnapshot()
        if transaction.type == .expense {
            let aid = transaction.accountId.isEmpty ? AccountIDs.cashBYN : transaction.accountId
            if let account = accounts.first(where: { $0.id == aid }) {
                let all = (try? modelContext.fetch(FetchDescriptor<MoneyTransaction>())) ?? transactions
                Task {
                    await AccountLimitService.evaluateAndNotify(
                        account: account,
                        transactions: all,
                        settings: settings
                    )
                }
            }
        }
        dismiss()
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
