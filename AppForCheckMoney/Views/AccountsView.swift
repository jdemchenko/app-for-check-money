import SwiftUI
import SwiftData

struct AccountsView: View {
    private enum CreateFocus: Hashable {
        case name, opening
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \MoneyAccount.sortOrder) private var accounts: [MoneyAccount]
    @Query private var transactions: [MoneyTransaction]
    @Query private var goals: [MoneyGoal]
    @Query private var debts: [MoneyDebt]
    @ObservedObject private var currencySettings = CurrencySettings.shared
    @ObservedObject private var enabledCurrencies = EnabledCurrencies.shared

    @State private var name = ""
    @State private var currency: AppCurrency = .byn
    @State private var openingText = ""
    @State private var includeInHome = true
    @State private var makePrimary = false
    @State private var limitEnabled = false
    @State private var limitAmountText = ""
    @State private var limitUsePreset = true
    @State private var limitCustomThreshold = ""
    @State private var limitCountTransfers = false
    @State private var limitAlertsEnabled = true
    /// Edit by store identity — never hold a SwiftData model in `@State`
    /// (CloudKit replace after balance save can delete the stale reference and
    /// make the row vanish from `ForEach(id: \.id)`). Prefer `persistentModelID`
    /// over the mutable business `id` string (CM-79 / CM-189).
    @State private var editingPersistentID: PersistentIdentifier?
    @State private var saveError: String?
    @State private var limitPermissionDenied = false
    @State private var pendingDeletePersistentID: PersistentIdentifier?
    @State private var showTransfer = false
    @State private var showCreate = false
    @EnvironmentObject private var settings: AppSettingsStore
    @FocusState private var createFocus: CreateFocus?

    private let createFields: [CreateFocus] = [.name, .opening]

    private var activeAccounts: [MoneyAccount] {
        AccountCatalog.active(accounts)
    }

    /// One pass over transactions for list balances (avoids O(accounts × txs)).
    private var balanceByAccountId: [String: Double] {
        var signed: [String: Double] = [:]
        let accountCurrency = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.currency) })
        for tx in transactions {
            let aid = tx.accountId.isEmpty ? AccountIDs.cashBYN : tx.accountId
            guard let currency = accountCurrency[aid] else { continue }
            signed[aid, default: 0] += CurrencyConverter.convert(
                tx.signedAmount,
                from: tx.currency,
                to: currency
            )
        }
        var out: [String: Double] = [:]
        for account in activeAccounts {
            out[account.id] = ((account.openingBalance + (signed[account.id] ?? 0)) * 100).rounded() / 100
        }
        return out
    }

    var body: some View {
        accountsNavigation
    }

    private var accountsNavigation: some View {
        let balances = balanceByAccountId
        return NavigationStack {
            Form {
                Section {
                    if activeAccounts.isEmpty {
                        ContentUnavailableView(
                            L10n.string("accounts.empty"),
                            systemImage: "creditcard",
                            description: L10n.text("accounts.emptyHint")
                        )
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                    } else {
                        // Track store identity, not the mutable business `id` string.
                        ForEach(activeAccounts, id: \.persistentModelID) { account in
                            accountRow(account, native: balances[account.id] ?? 0)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        requestDelete(account)
                                    } label: {
                                        Label(L10n.string("common.delete"), systemImage: "trash")
                                    }
                                }
                                .contextMenu {
                                    Button {
                                        beginEdit(account)
                                    } label: {
                                        Label(L10n.string("common.edit"), systemImage: "pencil")
                                    }
                                    if !account.isPrimary {
                                        Button {
                                            setPrimary(account)
                                        } label: {
                                            Label(L10n.string("accounts.setPrimary"), systemImage: "star")
                                        }
                                    }
                                    Button {
                                        archive(account)
                                    } label: {
                                        Label(L10n.string("accounts.archive"), systemImage: "archivebox")
                                    }
                                    Button(role: .destructive) {
                                        requestDelete(account)
                                    } label: {
                                        Label(L10n.string("common.delete"), systemImage: "trash")
                                    }
                                }
                        }
                    }
                } header: {
                    L10n.text("accounts.list")
                }

                if let saveError {
                    Section {
                        Text(saveError).foregroundStyle(AppTheme.expense)
                    }
                }
                if limitPermissionDenied {
                    Section {
                        L10n.text("limit.permissionDenied")
                            .foregroundStyle(.orange)
                        Button(L10n.string("limit.openSystemSettings")) {
                            ReminderService.openSystemSettings()
                        }
                    }
                }
            }
            .metalListScreen()
            .navigationTitle(L10n.string("accounts.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if activeAccounts.count >= 2 {
                        Button(L10n.string("accounts.transfer")) { showTransfer = true }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        resetCreateDraft()
                        showCreate = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(L10n.string("accounts.add"))
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
            .sheet(isPresented: $showCreate) {
                accountCreateSheet
            }
            .sheet(isPresented: Binding(
                get: { editingPersistentID != nil },
                set: { if !$0 { editingPersistentID = nil } }
            )) {
                if let editingPersistentID,
                   let account = accounts.first(where: {
                       $0.persistentModelID == editingPersistentID && !$0.isDeleted
                   }) {
                    AccountEditSheet(
                        account: account,
                        accounts: accounts,
                        transactions: transactions
                    )
                }
            }
            .sheet(isPresented: $showTransfer) {
                AccountTransferSheet(accounts: activeAccounts, transactions: transactions)
            }
            .overlay {
                if let pendingDeletePersistentID,
                   let account = accounts.first(where: {
                       $0.persistentModelID == pendingDeletePersistentID && !$0.isDeleted
                   }) {
                    AppConfirmationDialog(
                        title: String(
                            format: L10n.string("accounts.deleteConfirm"),
                            account.name
                        ),
                        message: L10n.string("accounts.deleteHint"),
                        confirmTitle: L10n.string("common.delete"),
                        confirmDestructive: true,
                        onConfirm: {
                            self.pendingDeletePersistentID = nil
                            delete(account)
                        },
                        onCancel: { self.pendingDeletePersistentID = nil }
                    )
                }
            }
            .animation(.easeOut(duration: 0.2), value: pendingDeletePersistentID)
            .onAppear {
                AccountCatalog.ensurePrimary(in: accounts)
                do {
                    try modelContext.save()
                    saveError = nil
                } catch {
                    saveError = L10n.string("store.saveFailed")
                }
            }
        }
    }

    private var accountCreateSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.string("accounts.name"), text: $name)
                        .textInputAutocapitalization(.sentences)
                        .submitLabel(.next)
                        .focused($createFocus, equals: .name)
                        .onSubmit {
                            CheckMoneyKeyboard.submitMoveNext(
                                current: createFocus,
                                orderedFields: createFields,
                                set: { createFocus = $0 }
                            )
                        }
                    Picker(selection: $currency) {
                        ForEach(enabledCurrencies.pickerCurrencies) { code in
                            Text(verbatim: code.code).tag(code)
                        }
                    } label: {
                        L10n.text("field.currency")
                    }
                    TextField(L10n.string("accounts.opening"), text: $openingText)
                        .keyboardType(.decimalPad)
                        .focused($createFocus, equals: .opening)
                    Toggle(L10n.string("accounts.includeInHome"), isOn: $includeInHome)
                    Toggle(L10n.string("accounts.makePrimary"), isOn: $makePrimary)
                    AccountLimitFields(
                        enabled: $limitEnabled,
                        amountText: $limitAmountText,
                        usePresetThreshold: $limitUsePreset,
                        customThresholdText: $limitCustomThreshold,
                        countTransfers: $limitCountTransfers,
                        alertsEnabled: $limitAlertsEnabled,
                        currency: currency
                    )
                }
            }
            .metalListScreen()
            .checkMoneyFormKeyboard(focus: $createFocus, orderedFields: createFields)
            .navigationTitle(L10n.string("accounts.add"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { showCreate = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) {
                        createAccount()
                        if saveError == nil {
                            showCreate = false
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { createFocus = .name }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func resetCreateDraft() {
        name = ""
        openingText = ""
        currency = .byn
        includeInHome = true
        makePrimary = false
        limitEnabled = false
        limitAmountText = ""
        limitUsePreset = true
        limitCustomThreshold = ""
        limitCountTransfers = false
        limitAlertsEnabled = true
    }

    private func accountRow(_ account: MoneyAccount, native: Double) -> some View {
        let display = CurrencyConverter.convert(
            native,
            from: account.currency,
            to: currencySettings.displayCurrency
        )
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: account.symbolName)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(account.name).font(.body.weight(.semibold))
                        if account.isPrimary {
                            L10n.text("accounts.primaryBadge")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(flagsLine(account))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    if let limitLine = limitLine(account) {
                        BynText(limitLine, style: .caption2, monospacedDigit: true)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    BynText(MoneyFormat.currency(native, code: account.currency), style: .body, weight: .semibold, monospacedDigit: true)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if account.currency != currencySettings.displayCurrency {
                        BynText(MoneyFormat.currency(display, code: currencySettings.displayCurrency), style: .caption2, monospacedDigit: true)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }
            .frame(minHeight: AppTheme.touchMin)

            // Edit / primary / archive only — never put Delete next to Edit in a Form
            // HStack (destructive role can steal taps / surface confirm too early).
            // Delete is swipe, context menu, or VoiceOver action → QuietConfirm only.
            HStack(spacing: 12) {
                Button(L10n.string("common.edit")) { beginEdit(account) }
                    .buttonStyle(.borderless)
                Spacer()
                if !account.isPrimary {
                    Button(L10n.string("accounts.setPrimary")) { setPrimary(account) }
                        .buttonStyle(.borderless)
                }
                Button(L10n.string("accounts.archive")) { archive(account) }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accountSpokenLabel(account, native: native, display: display))
        .accessibilityHint(L10n.string("a11y.row.openHint"))
        .accessibilityInputLabels([
            account.name,
            L10n.string("accounts.title"),
            L10n.string("a11y.voice.account"),
        ])
        .accessibilityAction(named: L10n.string("common.edit")) {
            beginEdit(account)
        }
        .accessibilityAction(named: L10n.string("accounts.setPrimary")) {
            guard !account.isPrimary else { return }
            setPrimary(account)
        }
        .accessibilityAction(named: L10n.string("accounts.archive")) {
            archive(account)
        }
        .accessibilityAction(named: L10n.string("common.delete")) {
            requestDelete(account)
        }
    }

    private func beginEdit(_ account: MoneyAccount) {
        // Edit and delete confirms must never overlap (CM-189).
        pendingDeletePersistentID = nil
        editingPersistentID = account.persistentModelID
    }

    private func requestDelete(_ account: MoneyAccount) {
        editingPersistentID = nil
        pendingDeletePersistentID = account.persistentModelID
    }

    private func accountSpokenLabel(_ account: MoneyAccount, native: Double, display: Double) -> String {
        var parts = [account.name]
        if account.isPrimary {
            parts.append(L10n.string("accounts.primaryBadge"))
        }
        parts.append(MoneyFormat.spoken(native, code: account.currency))
        if account.currency != currencySettings.displayCurrency {
            parts.append(MoneyFormat.spoken(display, code: currencySettings.displayCurrency))
        }
        parts.append(flagsLine(account).replacingOccurrences(of: " · ", with: ", "))
        return CurrencyAmountFormat.plainifying(parts.joined(separator: ", "))
    }

    private func flagsLine(_ account: MoneyAccount) -> String {
        var parts = [account.currency.code]
        if account.includeInHome {
            parts.append(L10n.string("accounts.includeInHomeShort"))
        } else {
            parts.append(L10n.string("accounts.excludeFromHomeShort"))
        }
        return parts.joined(separator: " · ")
    }

    private func limitLine(_ account: MoneyAccount) -> String? {
        guard let snap = AccountLimitService.snapshot(
            account: account,
            transactions: transactions,
            prefs: settings.accountLimit(for: account.id)
        ) else { return nil }
        return String(
            format: L10n.string("limit.remainingFormat"),
            MoneyFormat.currency(snap.remaining, code: snap.currency),
            MoneyFormat.currency(snap.limit, code: snap.currency)
        )
    }

    private func createAccount() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let opening = ((Double(openingText.replacingOccurrences(of: ",", with: ".")) ?? 0) * 100).rounded() / 100
        let shouldBePrimary = makePrimary || activeAccounts.isEmpty
        let account = MoneyAccount(
            name: trimmed,
            currency: currency,
            spaceId: SpaceIDs.privateDefault,
            sortOrder: (accounts.map(\.sortOrder).max() ?? 0) + 1,
            symbolName: currency == .byn ? "banknote" : "creditcard",
            openingBalance: opening,
            includeInHome: includeInHome,
            isPrimary: shouldBePrimary
        )
        modelContext.insert(account)
        if shouldBePrimary {
            AccountCatalog.setPrimary(id: account.id, in: accounts + [account])
        } else {
            AccountCatalog.ensurePrimary(in: accounts + [account])
        }
        let resolvedLimit = AccountLimitFieldCoding.resolve(
            enabled: limitEnabled,
            amountText: limitAmountText,
            usePresetThreshold: limitUsePreset,
            customThresholdText: limitCustomThreshold,
            countTransfers: limitCountTransfers,
            alertsEnabled: limitAlertsEnabled
        )
        settings.setAccountLimit(resolvedLimit, for: account.id)
        guard persist() else {
            modelContext.delete(account)
            Haptics.error()
            return
        }
        Haptics.saved()
        PhoneWatchSync.shared.pushSnapshot()
        if let resolvedLimit, resolvedLimit.alertsEnabled {
            Task { @MainActor in
                let granted = await ReminderService.requestAuthorization()
                limitPermissionDenied = !granted
                // Already-over / at-threshold spend must notify on save, not only on next expense.
                await AccountLimitService.evaluateAndNotify(
                    account: account,
                    transactions: transactions,
                    settings: settings
                )
            }
        }
        name = ""
        openingText = ""
        includeInHome = true
        makePrimary = false
        limitEnabled = false
        limitAmountText = ""
        limitUsePreset = true
        limitCustomThreshold = ""
        limitCountTransfers = false
        limitAlertsEnabled = true
    }

    private func setPrimary(_ account: MoneyAccount) {
        AccountCatalog.setPrimary(id: account.id, in: accounts)
        _ = persist()
        PhoneWatchSync.shared.pushSnapshot()
    }

    private func archive(_ account: MoneyAccount) {
        guard activeAccounts.count > 1 else {
            saveError = L10n.string("accounts.needOne")
            return
        }
        account.isArchived = true
        account.isPrimary = false
        AccountCatalog.ensurePrimary(in: accounts)
        _ = persist()
        PhoneWatchSync.shared.pushSnapshot()
    }

    private func delete(_ account: MoneyAccount) {
        // Same rule as archive: never leave zero live wallets.
        guard activeAccounts.count > 1 else {
            saveError = L10n.string("accounts.needOne")
            return
        }
        let remainingBefore = accounts.filter { $0.id != account.id }
        let fallback = AccountCatalog.primaryId(in: remainingBefore)
        let previousLimit = settings.accountLimits[account.id]
        // Fold opening into fallback so portfolio Σ does not jump by −opening (V3-P0-5).
        let opening = (account.openingBalance * 100).rounded() / 100
        if abs(opening) >= 0.005,
           let fallbackAccount = remainingBefore.first(where: { $0.id == fallback }) {
            fallbackAccount.openingBalance =
                ((fallbackAccount.openingBalance + opening) * 100).rounded() / 100
        }
        for tx in transactions where tx.accountId == account.id || (tx.accountId.isEmpty && account.id == AccountIDs.cashBYN) {
            tx.accountId = fallback
        }
        for goal in goals where goal.accountId == account.id {
            goal.accountId = fallback
        }
        for debt in debts where debt.accountId == account.id {
            debt.accountId = fallback
        }
        settings.setAccountLimit(nil, for: account.id)
        modelContext.delete(account)
        let remaining = accounts.filter { $0.id != account.id }
        AccountCatalog.ensurePrimary(in: remaining)
        guard persist() else {
            // Discard in-memory fold / reassigns / delete; restore limit prefs (V4-P1-ACCT).
            modelContext.rollback()
            if let previousLimit {
                settings.setAccountLimit(previousLimit, for: account.id)
            }
            Haptics.error()
            return
        }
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

// MARK: - Edit sheet

private struct AccountEditSheet: View {
    private enum FocusField: Hashable {
        case name, balance
    }

    @ObservedObject private var enabledCurrencies = EnabledCurrencies.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var settings: AppSettingsStore
    @Bindable var account: MoneyAccount
    let accounts: [MoneyAccount]
    let transactions: [MoneyTransaction]

    @State private var name: String = ""
    @State private var currency: AppCurrency = .byn
    /// Desired **current** ledger balance (opening + signed txs), not raw opening.
    @State private var balanceText: String = ""
    @State private var includeInHome = true
    @State private var makePrimary = false
    @State private var limitEnabled = false
    @State private var limitAmountText = ""
    @State private var limitUsePreset = true
    @State private var limitCustomThreshold = ""
    @State private var limitCountTransfers = false
    @State private var limitAlertsEnabled = true
    @State private var limitPermissionDenied = false
    @State private var saveError: String?
    @State private var didLoad = false
    @FocusState private var focus: FocusField?

    private let focusFields: [FocusField] = [.name, .balance]

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.string("accounts.name"), text: $name)
                        .textInputAutocapitalization(.sentences)
                        .submitLabel(.next)
                        .focused($focus, equals: .name)
                        .onSubmit {
                            CheckMoneyKeyboard.submitMoveNext(
                                current: focus,
                                orderedFields: focusFields,
                                set: { focus = $0 }
                            )
                        }
                    Picker(selection: $currency) {
                        ForEach(enabledCurrencies.pickerCurrencies) { code in
                            Text(verbatim: code.code).tag(code)
                        }
                    } label: {
                        L10n.text("field.currency")
                    }
                    TextField(L10n.string("accounts.currentBalance"), text: $balanceText)
                        .keyboardType(.decimalPad)
                        .focused($focus, equals: .balance)
                    Toggle(L10n.string("accounts.includeInHome"), isOn: $includeInHome)
                    Toggle(L10n.string("accounts.makePrimary"), isOn: $makePrimary)
                    AccountLimitFields(
                        enabled: $limitEnabled,
                        amountText: $limitAmountText,
                        usePresetThreshold: $limitUsePreset,
                        customThresholdText: $limitCustomThreshold,
                        countTransfers: $limitCountTransfers,
                        alertsEnabled: $limitAlertsEnabled,
                        currency: currency
                    )
                    if limitPermissionDenied {
                        L10n.text("limit.permissionDenied")
                            .foregroundStyle(.orange)
                        Button(L10n.string("limit.openSystemSettings")) {
                            ReminderService.openSystemSettings()
                        }
                    }
                    if let saveError {
                        Text(saveError).foregroundStyle(AppTheme.expense)
                    }
                }
                // Single Save in the nav bar (HIG). Do not add a bottom row duplicate.
                // Do not put Delete in this sheet — rename/edit must never offer delete (CM-189).
            }
            .metalListScreen()
            .checkMoneyFormKeyboard(focus: $focus, orderedFields: focusFields)
            .navigationTitle(L10n.string("common.edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) { save() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .onAppear {
                guard !didLoad else { return }
                didLoad = true
                loadFromAccount()
                focus = .name
            }
        }
    }

    private func loadFromAccount() {
        name = account.name
        currency = account.currency
        let current = AccountLedger.balance(account: account, transactions: transactions)
        balanceText = abs(current) < 0.000_05 ? "" : String(format: "%g", current)
        includeInHome = account.includeInHome
        makePrimary = account.isPrimary
        AccountLimitFieldCoding.apply(
            prefs: settings.accountLimit(for: account.id),
            enabled: &limitEnabled,
            amountText: &limitAmountText,
            usePresetThreshold: &limitUsePreset,
            customThresholdText: &limitCustomThreshold,
            countTransfers: &limitCountTransfers,
            alertsEnabled: &limitAlertsEnabled
        )
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !account.isDeleted else {
            saveError = L10n.string("store.saveFailed")
            return
        }

        // Capture identity before mutations — rename / balance save must never
        // regenerate id, delete, or reinsert the model (CM-79 / CM-189).
        let businessId = account.id
        let storeID = account.persistentModelID
        guard !businessId.isEmpty else {
            saveError = L10n.string("store.saveFailed")
            return
        }

        let parsedDesired = Double(
            balanceText
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ",", with: ".")
        ) ?? 0
        // Currency change: convert the shown (old-currency) total into the new unit
        // so the number the user sees does not silently become a new wealth amount.
        let desired: Double
        if currency != account.currency {
            desired = CurrencyConverter.convert(parsedDesired, from: account.currency, to: currency)
        } else {
            desired = parsedDesired
        }

        account.name = trimmed
        account.currency = currency
        _ = AccountLedger.applyDesiredCurrentBalance(
            desired,
            to: account,
            transactions: transactions
        )
        account.includeInHome = includeInHome
        if account.id != businessId {
            account.id = businessId
        }

        if makePrimary {
            AccountCatalog.setPrimary(id: businessId, in: accounts)
        } else if account.isPrimary && !makePrimary {
            // Keep at least one primary — ignore uncheck unless another primary exists.
            if accounts.contains(where: { $0.id != businessId && $0.isPrimary && !$0.isArchived }) {
                account.isPrimary = false
            }
        }
        AccountCatalog.ensurePrimary(in: accounts)
        let resolvedLimit = AccountLimitFieldCoding.resolve(
            enabled: limitEnabled,
            amountText: limitAmountText,
            usePresetThreshold: limitUsePreset,
            customThresholdText: limitCustomThreshold,
            countTransfers: limitCountTransfers,
            alertsEnabled: limitAlertsEnabled
        )
        settings.setAccountLimit(resolvedLimit, for: businessId)

        do {
            try modelContext.save()
            saveError = nil
        } catch {
            saveError = L10n.string("store.saveFailed")
            return
        }

        // Post-save: account must still resolve by store id / business id (no delete/reinsert).
        let fetched = (try? modelContext.fetch(FetchDescriptor<MoneyAccount>())) ?? []
        let stillThere = accounts.contains {
            ($0.persistentModelID == storeID || $0.id == businessId) && !$0.isDeleted
        } || fetched.contains {
            ($0.persistentModelID == storeID || $0.id == businessId) && !$0.isDeleted
        }
        guard stillThere else {
            saveError = L10n.string("store.saveFailed")
            return
        }

        PhoneWatchSync.shared.pushSnapshot()
        if let resolvedLimit, resolvedLimit.alertsEnabled {
            Task { @MainActor in
                let granted = await ReminderService.requestAuthorization()
                if granted {
                    limitPermissionDenied = false
                    // Re-resolve after await — CloudKit may have replaced the model object.
                    let live = accounts.first(where: { $0.id == businessId && !$0.isDeleted })
                        ?? account
                    if !live.isDeleted {
                        await AccountLimitService.evaluateAndNotify(
                            account: live,
                            transactions: transactions,
                            settings: settings
                        )
                    }
                    dismiss()
                } else {
                    limitPermissionDenied = true
                }
            }
        } else {
            dismiss()
        }
    }
}

// MARK: - Transfer sheet

private struct AccountTransferSheet: View {
    private enum FocusField: Hashable { case amount, note }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var settings: AppSettingsStore

    let accounts: [MoneyAccount]
    let transactions: [MoneyTransaction]

    @State private var fromId: String = ""
    @State private var toId: String = ""
    @State private var amountText = ""
    @State private var note = ""
    @State private var saveError: String?
    @FocusState private var focus: FocusField?

    private var fromAccount: MoneyAccount? { accounts.first { $0.id == fromId } }
    private var toAccount: MoneyAccount? { accounts.first { $0.id == toId } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(selection: $fromId) {
                        ForEach(accounts, id: \.id) { account in
                            Text(account.name).tag(account.id)
                        }
                    } label: {
                        L10n.text("accounts.transferFrom")
                    }
                    Picker(selection: $toId) {
                        ForEach(accounts.filter { $0.id != fromId }, id: \.id) { account in
                            Text(account.name).tag(account.id)
                        }
                    } label: {
                        L10n.text("accounts.transferTo")
                    }
                    TextField(L10n.string("field.amount"), text: $amountText)
                        .keyboardType(.decimalPad)
                        .focused($focus, equals: .amount)
                    if let fromAccount {
                        Text(
                            String(
                                format: L10n.string("accounts.transferCurrencyHint"),
                                fromAccount.currency.code
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    TextField(L10n.string("field.notePlaceholder"), text: $note)
                        .focused($focus, equals: .note)
                } footer: {
                    Text(L10n.string("accounts.transferHint"))
                }
                if let saveError {
                    Section {
                        Text(saveError).foregroundStyle(AppTheme.expense)
                    }
                }
            }
            .metalListScreen()
            .navigationTitle(L10n.string("accounts.transfer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) { save() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .onAppear {
                if fromId.isEmpty {
                    fromId = AccountCatalog.primaryId(in: accounts)
                }
                if toId.isEmpty || toId == fromId {
                    toId = accounts.first { $0.id != fromId }?.id ?? ""
                }
                focus = .amount
            }
            .onChange(of: fromId) { _, newFrom in
                if toId == newFrom {
                    toId = accounts.first { $0.id != newFrom }?.id ?? ""
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var canSave: Bool {
        guard fromId != toId, !fromId.isEmpty, !toId.isEmpty else { return false }
        let amount = Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0
        return amount > 0
    }

    private func save() {
        guard let fromAccount, let toAccount, fromAccount.id != toAccount.id else { return }
        let amount = Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0
        guard amount > 0 else { return }
        let pair = AccountLedger.makeAccountTransfer(
            amount: amount,
            fromAccountId: fromAccount.id,
            toAccountId: toAccount.id,
            fromCurrency: fromAccount.currency,
            toCurrency: toAccount.currency,
            note: note
        )
        modelContext.insert(pair.from)
        modelContext.insert(pair.to)
        do {
            try modelContext.save()
            saveError = nil
        } catch {
            modelContext.delete(pair.from)
            modelContext.delete(pair.to)
            saveError = L10n.string("store.saveFailed")
            Haptics.error()
            return
        }
        Haptics.saved()
        PhoneWatchSync.shared.pushSnapshot()
        Task {
            await AccountLimitService.evaluateAndNotify(
                account: fromAccount,
                transactions: (try? modelContext.fetch(FetchDescriptor<MoneyTransaction>())) ?? transactions + [pair.from, pair.to],
                settings: settings
            )
        }
        dismiss()
    }
}
