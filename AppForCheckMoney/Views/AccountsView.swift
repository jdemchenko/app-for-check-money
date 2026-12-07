import SwiftUI
import SwiftData

struct AccountsView: View {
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
    @State private var editing: MoneyAccount?
    @State private var saveError: String?
    @State private var limitPermissionDenied = false
    @EnvironmentObject private var settings: AppSettingsStore

    private var activeAccounts: [MoneyAccount] {
        AccountCatalog.active(accounts)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    QuietSectionLabel(text: L10n.string("accounts.list"))
                    if activeAccounts.isEmpty {
                        Text(L10n.string("accounts.empty"))
                            .font(.footnote)
                            .themeTertiary()
                    }
                    ForEach(activeAccounts, id: \.id) { account in
                        accountCard(account)
                    }

                    QuietSectionLabel(text: L10n.string("accounts.add"))
                    GlassPanel(padding: 14, corner: AppTheme.cornerMedium) {
                        VStack(alignment: .leading, spacing: 10) {
                            TextField(L10n.string("accounts.name"), text: $name)
                                .glassField()
                            Picker(L10n.string("field.currency"), selection: $currency) {
                                ForEach(AppCurrency.allCases) { code in
                                    Text(code.code).tag(code)
                                }
                            }
                            .pickerStyle(.segmented)
                            TextField(L10n.string("accounts.opening"), text: $openingText)
                                .keyboardType(.decimalPad)
                                .glassField()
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
                                .buttonStyle(.borderedProminent)
                                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }

                    if let saveError {
                        Text(saveError)
                            .font(.footnote)
                            .foregroundStyle(AppTheme.expense)
                    }
                    if limitPermissionDenied {
                        Text(L10n.string("limit.permissionDenied"))
                            .font(.footnote)
                            .foregroundStyle(.orange)
                        Button(L10n.string("limit.openSystemSettings")) {
                            ReminderService.openSystemSettings()
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
                .padding(.horizontal, AppTheme.pageInset)
                .padding(.vertical, 16)
            }
            .liquidScreen()
            .navigationTitle(L10n.string("accounts.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
            .sheet(isPresented: Binding(
                get: { editing != nil },
                set: { if !$0 { editing = nil } }
            )) {
                if let editing {
                    AccountEditSheet(account: editing, accounts: accounts, transactions: transactions)
                }
            }
            .onAppear {
                AccountCatalog.ensurePrimary(in: accounts)
                try? modelContext.save()
            }
        }
    }

    private func accountCard(_ account: MoneyAccount) -> some View {
        let native = AccountLedger.balance(account: account, transactions: transactions)
        let display = CurrencyConverter.convert(
            native,
            from: account.currency,
            to: currencySettings.displayCurrency
        )
        return GlassPanel(padding: 14, corner: AppTheme.cornerMedium) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: account.symbolName)
                        .font(.title3)
                        .themeSecondary()
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(account.name).font(.subheadline.weight(.semibold))
                            if account.isPrimary {
                                Text(L10n.string("accounts.primaryBadge"))
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.thinMaterial, in: Capsule())
                                    .themeSecondary()
                            }
                        }
                        Text(flagsLine(account))
                            .font(.caption2)
                            .themeTertiary()
                        if let limitLine = limitLine(account) {
                            BynText(limitLine, style: .caption2, monospacedDigit: true)
                                .themeSecondary()
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        BynText(MoneyFormat.currency(native, code: account.currency), style: .subheadline, weight: .semibold, monospacedDigit: true)
                        if account.currency != currencySettings.displayCurrency {
                            BynText(MoneyFormat.currency(display, code: currencySettings.displayCurrency), style: .caption2, monospacedDigit: true)
                                .themeTertiary()
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button(L10n.string("common.edit")) { editing = account }
                        .font(.caption.weight(.semibold))
                    Spacer()
                    if !account.isPrimary {
                        Button(L10n.string("accounts.setPrimary")) {
                            setPrimary(account)
                        }
                        .font(.caption.weight(.semibold))
                    }
                    Button(L10n.string("accounts.archive")) {
                        archive(account)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    Button(L10n.string("common.delete"), role: .destructive) {
                        delete(account)
                    }
                    .font(.caption.weight(.semibold))
                }
            }
        }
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
        let resolvedLimit = AccountLimitFields.resolve(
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
            return
        }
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
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var settings: AppSettingsStore
    @Bindable var account: MoneyAccount
    let accounts: [MoneyAccount]
    let transactions: [MoneyTransaction]

    @State private var name: String = ""
    @State private var currency: AppCurrency = .byn
    @State private var openingText: String = ""
    @State private var includeInHome = true
    @State private var makePrimary = false
    @State private var limitEnabled = false
    @State private var limitAmountText = ""
    @State private var limitUsePreset = true
    @State private var limitCustomThreshold = ""
    @State private var limitCountTransfers = true
    @State private var limitAlertsEnabled = true
    @State private var limitPermissionDenied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField(L10n.string("accounts.name"), text: $name)
                        .glassField()
                    Picker(L10n.string("field.currency"), selection: $currency) {
                        ForEach(AppCurrency.allCases) { code in
                            Text(code.code).tag(code)
                        }
                    }
                    .pickerStyle(.segmented)
                    TextField(L10n.string("accounts.opening"), text: $openingText)
                        .keyboardType(.decimalPad)
                        .glassField()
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
                        Text(L10n.string("limit.permissionDenied"))
                            .font(.footnote)
                            .foregroundStyle(.orange)
                        Button(L10n.string("limit.openSystemSettings")) {
                            ReminderService.openSystemSettings()
                        }
                        .font(.caption.weight(.semibold))
                    }
                    GlassActionButton(title: L10n.string("common.save")) {
                        save()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(20)
            }
            .liquidScreen()
            .navigationTitle(L10n.string("common.edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { dismiss() }
                }
            }
            .onAppear {
                name = account.name
                currency = account.currency
                openingText = account.openingBalance == 0
                    ? ""
                    : String(format: "%g", account.openingBalance)
                includeInHome = account.includeInHome
                makePrimary = account.isPrimary
                AccountLimitFields.apply(
                    prefs: settings.accountLimit(for: account.id),
                    enabled: &limitEnabled,
                    amountText: &limitAmountText,
                    usePresetThreshold: &limitUsePreset,
                    customThresholdText: &limitCustomThreshold,
                    countTransfers: &limitCountTransfers,
                    alertsEnabled: &limitAlertsEnabled
                )
            }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        account.name = trimmed
        account.currency = currency
        account.openingBalance = Double(openingText.replacingOccurrences(of: ",", with: ".")) ?? 0
        account.includeInHome = includeInHome
        if makePrimary {
            AccountCatalog.setPrimary(id: account.id, in: accounts)
        } else if account.isPrimary && !makePrimary {
            // Keep at least one primary — ignore uncheck unless another primary exists.
            if accounts.contains(where: { $0.id != account.id && $0.isPrimary && !$0.isArchived }) {
                account.isPrimary = false
            }
        }
        AccountCatalog.ensurePrimary(in: accounts)
        let resolvedLimit = AccountLimitFields.resolve(
            enabled: limitEnabled,
            amountText: limitAmountText,
            usePresetThreshold: limitUsePreset,
            customThresholdText: limitCustomThreshold,
            countTransfers: limitCountTransfers,
            alertsEnabled: limitAlertsEnabled
        )
        settings.setAccountLimit(resolvedLimit, for: account.id)
        try? modelContext.save()
        PhoneWatchSync.shared.pushSnapshot()
        if let resolvedLimit, resolvedLimit.alertsEnabled {
            Task { @MainActor in
                let granted = await ReminderService.requestAuthorization()
                if granted {
                    limitPermissionDenied = false
                    await AccountLimitService.evaluateAndNotify(
                        account: account,
                        transactions: transactions,
                        settings: settings
                    )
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
