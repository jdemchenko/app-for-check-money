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
    @ObservedObject private var currencySettings = CurrencySettings.shared

    @State private var name = ""
    @State private var currency: AppCurrency = .byn
    @State private var openingText = ""
    @State private var includeInHome = true
    @State private var makePrimary = false
    @State private var limitEnabled = false
    @State private var limitAmountText = ""
    @State private var limitUsePreset = true
    @State private var limitCustomThreshold = ""
    @State private var limitCountTransfers = true
    @State private var limitAlertsEnabled = true
    /// Edit by business id — never hold a SwiftData model in `@State`
    /// (CloudKit replace after balance save can delete the stale reference and
    /// make the row vanish from `ForEach(id: \.id)`).
    @State private var editingId: String?
    @State private var saveError: String?
    @State private var limitPermissionDenied = false
    @State private var pendingDelete: MoneyAccount?
    @EnvironmentObject private var settings: AppSettingsStore
    @FocusState private var createFocus: CreateFocus?

    private let createFields: [CreateFocus] = [.name, .opening]

    private var activeAccounts: [MoneyAccount] {
        AccountCatalog.active(accounts)
    }

    var body: some View {
        NavigationStack {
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
                            accountRow(account)
                        }
                    }
                } header: {
                    L10n.text("accounts.list")
                }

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
                        ForEach(AppCurrency.allCases) { code in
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
                    Button(L10n.string("accounts.create")) { createAccount() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                } header: {
                    L10n.text("accounts.add")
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
            .checkMoneyFormKeyboard(focus: $createFocus, orderedFields: createFields)
            .navigationTitle(L10n.string("accounts.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
            .sheet(isPresented: Binding(
                get: { editingId != nil },
                set: { if !$0 { editingId = nil } }
            )) {
                if let editingId,
                   let account = accounts.first(where: { $0.id == editingId && !$0.isDeleted }) {
                    AccountEditSheet(
                        account: account,
                        accounts: accounts,
                        transactions: transactions
                    )
                }
            }
            .overlay {
                if let account = pendingDelete {
                    QuietConfirmOverlay(
                        title: String(
                            format: L10n.string("accounts.deleteConfirm"),
                            account.name
                        ),
                        message: L10n.string("accounts.deleteHint"),
                        confirmTitle: L10n.string("common.delete"),
                        confirmDestructive: true,
                        onConfirm: {
                            pendingDelete = nil
                            delete(account)
                        },
                        onCancel: { pendingDelete = nil }
                    )
                }
            }
            .animation(.easeOut(duration: 0.2), value: pendingDelete?.id)
            .onAppear {
                AccountCatalog.ensurePrimary(in: accounts)
                try? modelContext.save()
            }
        }
    }

    private func accountRow(_ account: MoneyAccount) -> some View {
        let native = AccountLedger.balance(account: account, transactions: transactions)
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

            HStack(spacing: 12) {
                Button(L10n.string("common.edit")) { editingId = account.id }
                Spacer()
                if !account.isPrimary {
                    Button(L10n.string("accounts.setPrimary")) { setPrimary(account) }
                }
                Button(L10n.string("accounts.archive")) { archive(account) }
                    .foregroundStyle(.secondary)
                Button(L10n.string("common.delete"), role: .destructive) { pendingDelete = account }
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
            editingId = account.id
        }
        .accessibilityAction(named: L10n.string("accounts.setPrimary")) {
            guard !account.isPrimary else { return }
            setPrimary(account)
        }
        .accessibilityAction(named: L10n.string("accounts.archive")) {
            archive(account)
        }
        .accessibilityAction(named: L10n.string("common.delete")) {
            pendingDelete = account
        }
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
        let opening = Double(openingText.replacingOccurrences(of: ",", with: ".")) ?? 0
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
        limitCountTransfers = true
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
        guard activeAccounts.count > 1 || accounts.count > 1 else {
            saveError = L10n.string("accounts.needOne")
            return
        }
        let fallback = AccountCatalog.primaryId(in: accounts.filter { $0.id != account.id })
        for tx in transactions where tx.accountId == account.id || (tx.accountId.isEmpty && account.id == AccountIDs.cashBYN) {
            tx.accountId = fallback
        }
        settings.setAccountLimit(nil, for: account.id)
        modelContext.delete(account)
        let remaining = accounts.filter { $0.id != account.id }
        AccountCatalog.ensurePrimary(in: remaining)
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

// MARK: - Edit sheet

private struct AccountEditSheet: View {
    private enum FocusField: Hashable {
        case name, balance
    }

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
    @State private var limitCountTransfers = true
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
                        ForEach(AppCurrency.allCases) { code in
                            Text(verbatim: code.code).tag(code)
                        }
                    } label: {
                        L10n.text("field.currency")
                    }
                    // Same copy as create («Начальный баланс») — value is the
                    // current wallet total the user sees in the list.
                    TextField(L10n.string("accounts.opening"), text: $balanceText)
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
            }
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

        // Capture identity before mutations — balance save must never regenerate id
        // or delete/reinsert the model (that made the row vanish from the list).
        let businessId = account.id
        guard !businessId.isEmpty else {
            saveError = L10n.string("store.saveFailed")
            return
        }

        let desired = Double(
            balanceText
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ",", with: ".")
        ) ?? 0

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

        // Post-save: account must still resolve by business id (no delete/reinsert).
        let stillThere = accounts.contains { $0.id == businessId && !$0.isDeleted }
            || ((try? modelContext.fetch(FetchDescriptor<MoneyAccount>())) ?? [])
                .contains { $0.id == businessId && !$0.isDeleted }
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
