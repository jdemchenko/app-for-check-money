import SwiftUI
import SwiftData

struct DebtsView: View {
    private enum CreateFocus: Hashable {
        case person, amount, note
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettingsStore
    @Query(sort: \MoneyDebt.createdAt, order: .reverse) private var debts: [MoneyDebt]
    @Query(sort: \MoneyAccount.sortOrder) private var accounts: [MoneyAccount]
    @Query private var transactions: [MoneyTransaction]
    @ObservedObject private var currencySettings = CurrencySettings.shared
    @ObservedObject private var enabledCurrencies = EnabledCurrencies.shared

    @State private var person = ""
    @State private var amountText = ""
    @State private var direction: DebtDirection = .iOwe
    @State private var currency: AppCurrency = .byn
    @State private var note = ""
    @State private var accountId: String = AccountIDs.cashBYN
    @State private var showSettled = false
    @State private var settleDebt: MoneyDebt?
    @State private var settleText = ""
    @State private var settleAccountId: String = AccountIDs.cashBYN
    @State private var editingDebt: MoneyDebt?
    @State private var pendingDelete: MoneyDebt?
    @State private var saveError: String?
    @State private var showCreate = false
    @FocusState private var createFocus: CreateFocus?

    private let createFields: [CreateFocus] = [.person, .amount, .note]

    private var visible: [MoneyDebt] {
        debts.filter { showSettled || !$0.isSettled }
    }

    private var openDebts: [MoneyDebt] { debts.filter { !$0.isSettled } }

    private var summaryIOwe: Double {
        openDebts.filter { $0.direction == .iOwe }.reduce(0) { partial, debt in
            let prog = AccountLedger.debtProgress(debt: debt, transactions: transactions)
            return partial + CurrencyConverter.convert(
                prog.remaining,
                from: debt.currency,
                to: currencySettings.displayCurrency
            )
        }
    }

    private var summaryOwedToMe: Double {
        openDebts.filter { $0.direction == .owedToMe }.reduce(0) { partial, debt in
            let prog = AccountLedger.debtProgress(debt: debt, transactions: transactions)
            return partial + CurrencyConverter.convert(
                prog.remaining,
                from: debt.currency,
                to: currencySettings.displayCurrency
            )
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    summaryBlock
                    Toggle(L10n.string("debt.showSettled"), isOn: $showSettled)
                }

                Section {
                    if visible.isEmpty {
                        ContentUnavailableView(
                            L10n.string("debt.empty"),
                            systemImage: "person.2",
                            description: L10n.text("debt.emptyHint")
                        )
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                    } else {
                        ForEach(visible, id: \.persistentModelID) { debt in
                            debtCard(debt)
                        }
                    }
                }

                if let saveError {
                    Section {
                        Text(saveError).foregroundStyle(AppTheme.expense)
                    }
                }
            }
            .metalListScreen()
            .navigationTitle(L10n.string("debt.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        person = ""
                        amountText = ""
                        note = ""
                        direction = .iOwe
                        currency = .byn
                        accountId = AccountCatalog.primaryId(in: accounts)
                        showCreate = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(L10n.string("debt.add"))
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
            .sheet(isPresented: $showCreate) {
                debtCreateSheet
            }
            .overlay {
                if pendingDelete != nil {
                    AppConfirmationDialog(
                        title: L10n.string("debt.deleteConfirm"),
                        message: L10n.string("common.deleteHint"),
                        confirmTitle: L10n.string("common.delete"),
                        confirmDestructive: true,
                        onConfirm: {
                            if let debt = pendingDelete {
                                deleteDebt(debt)
                            }
                            pendingDelete = nil
                        },
                        onCancel: { pendingDelete = nil }
                    )
                }
            }
            .animation(.easeOut(duration: 0.2), value: pendingDelete?.id)
            .onAppear {
                accountId = AccountCatalog.primaryId(in: accounts)
            }
            .sheet(isPresented: Binding(
                get: { settleDebt != nil },
                set: { if !$0 { settleDebt = nil; settleText = "" } }
            )) {
                // Do not `if let settleDebt` — shadowing @State and assigning
                // settleDebt = nil inside nested closures crashes Swift 6.4.2
                // (NamingPatternRequest / TypeCheckDecl).
                if let debt = settleDebt {
                    DebtSettleSheet(
                        debt: debt,
                        accounts: accounts,
                        transactions: transactions,
                        settleText: $settleText,
                        settleAccountId: $settleAccountId,
                        onCancel: {
                            settleDebt = nil
                            settleText = ""
                        },
                        onSave: { confirmSettle(debt) }
                    )
                }
            }
            .sheet(isPresented: Binding(
                get: { editingDebt != nil },
                set: { if !$0 { editingDebt = nil } }
            )) {
                if let debt = editingDebt {
                    DebtEditSheet(debt: debt, accounts: accounts)
                }
            }
        }
    }

    private var summaryBlock: some View {
        Group {
            VStack(alignment: .leading, spacing: 6) {
                L10n.text("debt.summary")
                    .font(.footnote.weight(.semibold))
                    .themeSecondary()
                HStack {
                    L10n.text("debt.iOwe")
                    Spacer()
                    BynText(MoneyFormat.currency(summaryIOwe, code: currencySettings.displayCurrency), style: .subheadline, monospacedDigit: true)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                HStack {
                    L10n.text("debt.owedToMe")
                    Spacer()
                    BynText(MoneyFormat.currency(summaryOwedToMe, code: currencySettings.displayCurrency), style: .subheadline, monospacedDigit: true)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
    }

    private func debtCard(_ debt: MoneyDebt) -> some View {
        let prog = AccountLedger.debtProgress(debt: debt, transactions: transactions)
        let source = accounts.first {
            $0.id == (debt.accountId ?? AccountCatalog.primaryId(in: accounts))
        }
        return Group {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(debt.personName).font(.subheadline.weight(.semibold))
                        Text(debt.direction.title)
                            .font(.caption2)
                            .themeTertiary()
                    }
                    Spacer()
                    BynText(MoneyFormat.currency(prog.remaining, code: debt.currency), style: .subheadline, weight: .semibold, monospacedDigit: true)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                ProgressView(value: prog.ratio)
                    .tint(.primary)
                HStack {
                    BynText(MoneyFormat.currency(prog.paid, code: debt.currency), style: .caption, monospacedDigit: true)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("/")
                    BynText(MoneyFormat.currency(debt.amount, code: debt.currency), style: .caption, monospacedDigit: true)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer()
                    Text("\(Int((prog.ratio * 100).rounded()))%")
                        .font(.caption)
                        .themeTertiary()
                }
                .foregroundStyle(.secondary)

                if let source {
                    Text(
                        String(
                            format: L10n.string("debt.accountFormat"),
                            source.name
                        )
                    )
                    .font(.caption2)
                    .themeTertiary()
                }

                if let note = debt.note, !note.isEmpty {
                    Text(note).font(.caption).themeSecondary()
                }

                if debt.isSettled {
                    HStack(spacing: 12) {
                        L10n.text("debt.settled")
                            .font(.caption.weight(.medium))
                            .themeTertiary()
                        Spacer()
                        Button(L10n.string("common.delete"), role: .destructive) {
                            pendingDelete = debt
                        }
                        .font(.caption.weight(.semibold))
                    }
                } else {
                    HStack(spacing: 12) {
                        Button(L10n.string("debt.partialSettle")) {
                            settleDebt = debt
                            settleText = ""
                            settleAccountId = debt.accountId
                                ?? AccountCatalog.primaryId(in: accounts)
                        }
                        .font(.caption.weight(.semibold))
                        Button(L10n.string("common.edit")) { editingDebt = debt }
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Button(L10n.string("common.delete"), role: .destructive) {
                            pendingDelete = debt
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
            }
            .opacity(debt.isSettled ? 0.55 : 1)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(debtSpokenLabel(debt, prog: prog, sourceName: source?.name))
        }
    }

    private func debtSpokenLabel(
        _ debt: MoneyDebt,
        prog: (paid: Double, remaining: Double, ratio: Double),
        sourceName: String?
    ) -> String {
        var parts = [debt.personName, debt.direction.title]
        parts.append(MoneyFormat.spoken(prog.remaining, code: debt.currency))
        parts.append(MoneyFormat.spoken(debt.amount, code: debt.currency))
        parts.append("\(Int((prog.ratio * 100).rounded()))%")
        if debt.isSettled {
            parts.append(L10n.string("debt.settled"))
        }
        if let sourceName {
            parts.append(String(format: L10n.string("debt.accountFormat"), sourceName))
        }
        if let note = debt.note, !note.isEmpty {
            parts.append(note)
        }
        return CurrencyAmountFormat.plainifying(parts.joined(separator: ", "))
    }

    private var debtCreateSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.string("debt.person"), text: $person)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.next)
                        .focused($createFocus, equals: .person)
                        .onSubmit {
                            CheckMoneyKeyboard.submitMoveNext(
                                current: createFocus,
                                orderedFields: createFields,
                                set: { createFocus = $0 }
                            )
                        }
                    TextField(L10n.string("debt.amount"), text: $amountText)
                        .keyboardType(.decimalPad)
                        .focused($createFocus, equals: .amount)
                    Picker(selection: $direction) {
                        ForEach(DebtDirection.allCases) { d in
                            Text(verbatim: d.title).tag(d)
                        }
                    } label: {
                        L10n.text("debt.direction")
                    }
                    .pickerStyle(.segmented)
                    Picker(selection: $currency) {
                        ForEach(enabledCurrencies.pickerCurrencies) { code in
                            Text(verbatim: code.code).tag(code)
                        }
                    } label: {
                        L10n.text("field.currency")
                    }
                    AccountPickerField(accounts: accounts, selectedId: $accountId)
                    TextField(L10n.string("field.note"), text: $note)
                        .submitLabel(.done)
                        .focused($createFocus, equals: .note)
                        .onSubmit {
                            createFocus = nil
                            CheckMoneyKeyboard.dismiss()
                        }
                }
            }
            .metalListScreen()
            .checkMoneyFormKeyboard(focus: $createFocus, orderedFields: createFields)
            .navigationTitle(L10n.string("debt.add"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { showCreate = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) {
                        createDebt()
                        if saveError == nil {
                            showCreate = false
                        }
                    }
                    .disabled(
                        person.trimmingCharacters(in: .whitespaces).isEmpty
                            || (Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0
                    )
                }
            }
            .onAppear { createFocus = .person }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func createDebt() {
        let who = person.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let amount = Double(amountText.replacingOccurrences(of: ",", with: ".")),
              amount > 0, !who.isEmpty
        else { return }
        let resolved = accounts.contains(where: { $0.id == accountId && !$0.isArchived })
            ? accountId
            : AccountCatalog.primaryId(in: accounts)
        let debt = MoneyDebt(
            personName: who,
            amount: ((amount * 100).rounded()) / 100,
            currency: currency,
            direction: direction,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil
                : note.trimmingCharacters(in: .whitespacesAndNewlines),
            accountId: resolved
        )
        modelContext.insert(debt)
        guard persist() else {
            modelContext.delete(debt)
            Haptics.error()
            return
        }
        Haptics.saved()
        person = ""
        amountText = ""
        note = ""
        createFocus = .person
    }

    private func confirmSettle(_ debt: MoneyDebt) {
        let amount = Double(settleText.replacingOccurrences(of: ",", with: ".")) ?? 0
        guard amount > 0 else { return }
        let prog = AccountLedger.debtProgress(debt: debt, transactions: transactions)
        guard prog.remaining > 0 else { return }
        let pay = min(amount, prog.remaining)
        let resolved = accounts.contains(where: { $0.id == settleAccountId && !$0.isArchived })
            ? settleAccountId
            : AccountCatalog.primaryId(in: accounts)
        let tx = AccountLedger.makeDebtSettleTransaction(
            debt: debt,
            amount: pay,
            accountId: resolved
        )
        modelContext.insert(tx)
        let previousAccountId = debt.accountId
        let previousSettledAt = debt.settledAt
        debt.accountId = resolved
        let next = AccountLedger.debtProgress(
            debt: debt,
            transactions: transactions + [tx]
        )
        if next.remaining <= 0.009 {
            debt.settle()
        }
        guard persist() else {
            modelContext.delete(tx)
            debt.accountId = previousAccountId
            debt.settledAt = previousSettledAt
            Haptics.error()
            return
        }
        Haptics.saved()
        PhoneWatchSync.shared.pushSnapshot()
        if tx.type == .expense, let account = accounts.first(where: { $0.id == resolved }) {
            let all = (try? modelContext.fetch(FetchDescriptor<MoneyTransaction>())) ?? transactions
            Task {
                await AccountLimitService.evaluateAndNotify(
                    account: account,
                    transactions: all,
                    settings: settings
                )
            }
        }
        settleDebt = nil
        settleText = ""
    }

    private func deleteDebt(_ debt: MoneyDebt) {
        for tx in transactions where tx.linkKind == .debt && tx.linkId == debt.id {
            tx.linkKind = .none
            tx.linkId = ""
        }
        modelContext.delete(debt)
        _ = persist()
        PhoneWatchSync.shared.pushSnapshot()
    }

    private func persist() -> Bool {
        do {
            try modelContext.save()
            saveError = nil
            return true
        } catch {
            saveError = L10n.string("store.saveFailed")
            return false
        }
    }
}

private struct DebtSettleSheet: View {
    let debt: MoneyDebt
    let accounts: [MoneyAccount]
    let transactions: [MoneyTransaction]
    @Binding var settleText: String
    @Binding var settleAccountId: String
    let onCancel: () -> Void
    let onSave: () -> Void

    @FocusState private var amountFocused: Bool

    private var remaining: Double {
        AccountLedger.debtProgress(debt: debt, transactions: transactions).remaining
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(debt.personName).font(.headline)
                    BynText(
                        String(
                            format: L10n.string("debt.remainingFormat"),
                            MoneyFormat.currency(remaining, code: debt.currency)
                        ),
                        style: .footnote,
                        monospacedDigit: true
                    )
                    .themeSecondary()
                    TextField(L10n.string("debt.settleAmount"), text: $settleText)
                        .keyboardType(.decimalPad)
                        .focused($amountFocused)
                    AccountPickerField(accounts: accounts, selectedId: $settleAccountId)
                    Button(L10n.string("debt.settleAll")) {
                        settleText = String(format: "%g", remaining)
                        amountFocused = true
                    }
                    .font(.caption.weight(.semibold))
                }
            }
            .metalListScreen()
            .checkMoneyDecimalKeyboardDismiss()
            .navigationTitle(L10n.string("debt.partialSettle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel"), action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save"), action: onSave)
                        .disabled((Double(settleText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0)
                }
            }
            .onAppear { amountFocused = true }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct DebtEditSheet: View {
    private enum FocusField: Hashable {
        case person, amount, note
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Bindable var debt: MoneyDebt
    let accounts: [MoneyAccount]

    @State private var person = ""
    @State private var amountText = ""
    @State private var direction: DebtDirection = .iOwe
    @State private var currency: AppCurrency = .byn
    @State private var accountId = AccountIDs.cashBYN
    @State private var note = ""
    @FocusState private var focus: FocusField?

    private let fields: [FocusField] = [.person, .amount, .note]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.string("debt.person"), text: $person)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.next)
                        .focused($focus, equals: .person)
                        .onSubmit {
                            CheckMoneyKeyboard.submitMoveNext(
                                current: focus,
                                orderedFields: fields,
                                set: { focus = $0 }
                            )
                        }
                    TextField(L10n.string("debt.amount"), text: $amountText)
                        .keyboardType(.decimalPad)
                        .focused($focus, equals: .amount)
                    Picker(selection: $direction) {
                        ForEach(DebtDirection.allCases) { d in
                            Text(verbatim: d.title).tag(d)
                        }
                    } label: {
                        L10n.text("debt.direction")
                    }
                    .pickerStyle(.segmented)
                    L10n.text("field.currency")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    CurrencyChipPicker(selection: $currency)
                    AccountPickerField(accounts: accounts, selectedId: $accountId)
                    TextField(L10n.string("field.note"), text: $note)
                        .submitLabel(.done)
                        .focused($focus, equals: .note)
                        .onSubmit {
                            focus = nil
                            CheckMoneyKeyboard.dismiss()
                        }
                }
            }
            .metalListScreen()
            .checkMoneyFormKeyboard(focus: $focus, orderedFields: fields)
            .navigationTitle(L10n.string("common.edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) { save() }
                        .disabled(
                            person.trimmingCharacters(in: .whitespaces).isEmpty
                                || (Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0
                        )
                }
            }
            .onAppear {
                person = debt.personName
                amountText = String(format: "%g", debt.amount)
                direction = debt.direction
                currency = debt.currency
                accountId = debt.accountId ?? AccountCatalog.primaryId(in: accounts)
                note = debt.note ?? ""
                focus = .person
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func save() {
        let who = person.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let amount = Double(amountText.replacingOccurrences(of: ",", with: ".")),
              amount > 0, !who.isEmpty
        else { return }
        debt.personName = who
        debt.amount = ((amount * 100).rounded()) / 100
        // Lock direction after the first linked payment (expense/income sense would invert).
        let hasLinkedPayments = ((try? modelContext.fetch(FetchDescriptor<MoneyTransaction>())) ?? [])
            .contains { $0.linkKind == .debt && $0.linkId == debt.id }
        if !hasLinkedPayments {
            debt.direction = direction
        }
        debt.currency = currency
        debt.accountId = accounts.contains(where: { $0.id == accountId && !$0.isArchived })
            ? accountId
            : AccountCatalog.primaryId(in: accounts)
        debt.note = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nil
            : note.trimmingCharacters(in: .whitespacesAndNewlines)
        let prog = AccountLedger.debtProgress(
            debt: debt,
            transactions: (try? modelContext.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
        )
        if prog.remaining <= 0.009, debt.settledAt == nil {
            debt.settle()
        }
        do {
            try modelContext.save()
            PhoneWatchSync.shared.pushSnapshot()
            dismiss()
        } catch {
            // Keep the editor open; amount was already validated.
        }
    }
}
