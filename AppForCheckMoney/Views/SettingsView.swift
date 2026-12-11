import AppIntents
import SwiftUI
import SwiftData
import UIKit

struct SettingsView: View {
    @ObservedObject private var currencySettings = CurrencySettings.shared
    @ObservedObject private var rates = ExchangeRateStore.shared
    @ObservedObject private var syncMonitor = CloudKitSyncMonitor.shared
    @EnvironmentObject private var settings: AppSettingsStore
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \MoneyCategory.sortOrder) private var categories: [MoneyCategory]

    @State private var showRecurring = false
    @State private var showLedger = false
    @State private var showApplePayGuide = false
    @State private var showOnboardingReplay = false
    @AppStorage(Haptics.enabledKey) private var hapticsEnabled = true
    @State private var openDocument: AppDocument?
    @State private var budgetText: String = ""
    @State private var categoryBudgetTexts: [String: String] = [:]
    @State private var confirmDeleteAllData = false
    @State private var deleteAllError: String?
    @State private var didDeleteAllData = false
    @State private var confirmResetMerchantRules = false
    @State private var merchantRuleCount = MerchantCategoryRules.count
    @AppStorage("settings.siriTip.visible") private var showSiriTip = true
    @FocusState private var budgetFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    languageAndThemeSection
                    currencySection
                    budgetsSection
                    documentsSection
                    ledgerSection
                    remindersSection
                    limitNoticesSection
                    securitySection
                    iCloudSyncSection
                    dataResetSection
                    siriSection
                    applePaySection
                    recurringSection
                    ratesSection
                }
                .listRowBackground(GlassRowFill())
            }
            .metalListScreen()
            .checkMoneyDecimalKeyboardDismiss()
            .navigationTitle(L10n.string("settings.title"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
            .task { rates.refreshIfNeeded() }
            .onAppear { bootstrapBudgetFields() }
            .checkMoneyAppearance(settings)
            .confirmationDialog(
                L10n.string("settings.deleteAllData.confirmTitle"),
                isPresented: $confirmDeleteAllData,
                titleVisibility: .visible
            ) {
                Button(L10n.string("settings.deleteAllData.confirm"), role: .destructive) {
                    performDeleteAllData()
                }
                Button(L10n.string("common.cancel"), role: .cancel) {}
            } message: {
                Text(L10n.string("settings.deleteAllData.confirmBody"))
            }
            .confirmationDialog(
                L10n.string("applePay.merchantRules.confirmTitle"),
                isPresented: $confirmResetMerchantRules,
                titleVisibility: .visible
            ) {
                Button(L10n.string("applePay.merchantRules.reset"), role: .destructive) {
                    MerchantCategoryRules.resetAll()
                    merchantRuleCount = MerchantCategoryRules.count
                }
                Button(L10n.string("common.cancel"), role: .cancel) {}
            } message: {
                Text(L10n.string("applePay.merchantRules.confirmBody"))
            }
            .alert(
                L10n.string("settings.deleteAllData"),
                isPresented: $didDeleteAllData
            ) {
                Button(L10n.string("common.ok"), role: .cancel) {}
            } message: {
                Text(L10n.string("settings.deleteAllData.done"))
            }
            .sheet(isPresented: $showRecurring) {
                RecurringListView()
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .checkMoneyAppearance(settings)
            }
            .sheet(isPresented: $showLedger) {
                LedgerHubView()
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .checkMoneyAppearance(settings)
            }
            .sheet(item: $openDocument) { doc in
                DocumentDetailView(document: doc)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .checkMoneyAppearance(settings)
            }
            .sheet(isPresented: $showApplePayGuide) {
                NavigationStack { ApplePayGuideView() }
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .checkMoneyAppearance(settings)
            }
            #if DEBUG
            .fullScreenCover(isPresented: $showOnboardingReplay) {
                OnboardingView {
                    settings.onboardingDone = true
                    showOnboardingReplay = false
                }
                .environmentObject(settings)
            }
            #endif
        }
    }

    // MARK: - Sections

    private var languageAndThemeSection: some View {
        Section {
            Picker(L10n.string("settings.language"), selection: $settings.preferredLanguage) {
                ForEach(AppLanguage.allCases, id: \.self) { lang in
                    Text(L10n.string(lang.titleKey)).tag(lang)
                }
            }
            Picker(L10n.string("settings.appearance"), selection: $settings.appearance) {
                ForEach(AppAppearance.allCases, id: \.self) { appearance in
                    Text(L10n.string(appearance.titleKey)).tag(appearance)
                }
            }
            Toggle(L10n.string("settings.haptics"), isOn: $hapticsEnabled)
                .onChange(of: hapticsEnabled) { _, isOn in
                    if isOn { Haptics.tap() }
                }
            #if DEBUG
            Button(L10n.string("settings.showOnboarding")) {
                showOnboardingReplay = true
            }
            #endif
        } header: {
            Text(L10n.string("settings.languageAndTheme"))
        } footer: {
            Text(L10n.string("settings.languageAndThemeHint"))
        }
    }

    private var currencySection: some View {
        Section {
            NavigationLink {
                CurrencyPickerForm(
                    title: L10n.string("settings.displayCurrency"),
                    selection: $currencySettings.displayCurrency
                )
            } label: {
                LabeledContent(L10n.string("settings.displayCurrency")) {
                    BynText(currencySettings.displayCurrency.settingsSummary, style: .body)
                        .foregroundStyle(.secondary)
                }
            }
            NavigationLink {
                CurrencyPickerForm(
                    title: L10n.string("settings.entryCurrency"),
                    selection: $currencySettings.entryCurrency
                )
            } label: {
                LabeledContent(L10n.string("settings.entryCurrency")) {
                    BynText(currencySettings.entryCurrency.settingsSummary, style: .body)
                        .foregroundStyle(.secondary)
                }
            }
            NavigationLink {
                BareRubleSettingsForm()
            } label: {
                LabeledContent(L10n.string("settings.bareRubleTitle")) {
                    Text(
                        currencySettings.bareRubleCurrency == .rub
                            ? L10n.string("settings.bareRubleRub")
                            : L10n.string("settings.bareRubleByn")
                    )
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
            }
        } header: {
            Text(L10n.string("field.currency"))
        } footer: {
            Text(L10n.string("settings.displayCurrencyHint"))
        }
    }

    private var budgetsSection: some View {
        Section {
            Toggle(L10n.string("budget.enabled"), isOn: $settings.budgetEnabled)
            if settings.budgetEnabled {
                TextField(L10n.string("budget.amount"), text: $budgetText)
                    .keyboardType(.decimalPad)
                    .focused($budgetFocused)
                    .onChange(of: budgetText) { _, newValue in
                        let normalized = newValue
                            .replacingOccurrences(of: ",", with: ".")
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        if normalized.isEmpty {
                            settings.budgetAmount = 0
                        } else if let value = Double(normalized), value > 0 {
                            settings.budgetAmount = value
                        }
                    }
                    .onAppear { budgetFocused = true }
                Picker(L10n.string("field.currency"), selection: $settings.budgetCurrency) {
                    ForEach(AppCurrency.allCases) { code in
                        Text(code.code).tag(code)
                    }
                }
            }
            NavigationLink {
                CategoryBudgetsView(categoryBudgetTexts: $categoryBudgetTexts)
            } label: {
                HStack {
                    Text(L10n.string("settings.categoryBudgets"))
                    Spacer()
                    Text(categoryBudgetsSummary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        } header: {
            Text(L10n.string("settings.budgetsSection"))
        } footer: {
            Text(L10n.string("settings.budgetsSectionHint"))
        }
    }

    private var categoryBudgetsSummary: String {
        let expense = categories.filter { $0.kind.matches(.expense) }
        let setCount = expense.reduce(0) { partial, cat in
            partial + (settings.categoryBudget(for: cat.id) != nil ? 1 : 0)
        }
        if setCount == 0 {
            return L10n.string("settings.categoryBudgetsNone")
        }
        return String(format: L10n.string("settings.categoryBudgetsCount"), setCount)
    }

    private var documentsSection: some View {
        Section {
            LabeledContent(L10n.string("about.appName"), value: appVersionLine)
            Text(L10n.string("about.developerLine"))
                .font(.footnote)
                .foregroundStyle(.secondary)
            Link(destination: developerWebsiteURL) {
                Label(L10n.string("about.website"), systemImage: "arrow.up.right")
            }
            ForEach(AppDocument.allCases) { doc in
                Button {
                    openDocument = doc
                } label: {
                    HStack {
                        Text(L10n.string(doc.titleKey))
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .frame(minHeight: AppTheme.touchMin)
                }
            }
        } header: {
            Text(L10n.string("docs.section"))
        } footer: {
            Text(L10n.string("docs.sectionHint"))
        }
    }

    private var ledgerSection: some View {
        Section {
            Button {
                showLedger = true
            } label: {
                Label(L10n.string("ledger.open"), systemImage: "briefcase")
            }
        } header: {
            Text(L10n.string("ledger.title"))
        }
    }

    private var remindersSection: some View {
        Section {
            Toggle(L10n.string("reminder.enabled"), isOn: $settings.reminderEnabled)
                .onChange(of: settings.reminderEnabled) { _, enabled in
                    guard enabled else { return }
                    Task { @MainActor in
                        let granted = await ReminderService.requestAuthorization()
                        if !granted { settings.reminderDeniedBanner = true }
                    }
                }
            if settings.reminderEnabled {
                Stepper(
                    value: $settings.reminderHour,
                    in: 0...23
                ) {
                    Text(String(format: L10n.string("reminder.hourFormat"), settings.reminderHour))
                }
            }
            if settings.reminderDeniedBanner {
                Text(L10n.string("reminder.denied"))
                    .font(.footnote)
                    .foregroundStyle(.orange)
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link(L10n.string("limit.openSystemSettings"), destination: url)
                }
            }
        } header: {
            Text(L10n.string("reminder.title"))
        } footer: {
            Text(L10n.string("reminder.hint"))
        }
    }

    private var limitNoticesSection: some View {
        Section {
            Toggle(L10n.string("limit.noticesEnabled"), isOn: $settings.limitNoticesEnabled)
                .onChange(of: settings.limitNoticesEnabled) { _, enabled in
                    guard enabled else { return }
                    Task { @MainActor in
                        let granted = await ReminderService.requestAuthorization()
                        if !granted { settings.reminderDeniedBanner = true }
                    }
                }
        } header: {
            Text(L10n.string("limit.noticesSection"))
        } footer: {
            Text(L10n.string("limit.noticesHint"))
        }
    }

    private var securitySection: some View {
        Section {
            Toggle(AppLockService.biometryLabel, isOn: $settings.lockEnabled)
        } header: {
            Text(L10n.string("lock.title"))
        } footer: {
            Text(L10n.string("lock.hint"))
        }
    }

    private var iCloudSyncSection: some View {
        Section {
            LabeledContent(L10n.string("icloud.mode.label")) {
                Text(syncMonitor.modeTitle)
                    .foregroundStyle(.secondary)
            }
            syncStatusRow
            if let reason = syncMonitor.unavailableReason {
                Text(reason)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let macHint = syncMonitor.macSyncHint {
                Text(macHint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if syncMonitor.needsICloudSignIn {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link(L10n.string("icloud.openSystemSettings"), destination: url)
                }
            }
            Button(L10n.string("icloud.retry")) {
                syncMonitor.retry()
            }
        } header: {
            Text(L10n.string("icloud.title"))
        } footer: {
            Text(L10n.string("icloud.footer"))
        }
        .transaction { $0.animation = nil }
        .onAppear {
            syncMonitor.retry()
        }
    }

    /// Always one row: the syncing indicator keeps its width and fades with opacity,
    /// so sync start/finish never inserts a row or reflows the Settings list.
    private var syncStatusRow: some View {
        let isSyncing = syncMonitor.isImportingOrExporting || syncMonitor.waitingForCloudData
        let line = syncMonitor.lastSyncLine.isEmpty
            ? L10n.string("icloud.status.notSynced")
            : syncMonitor.lastSyncLine
        return HStack(spacing: 8) {
            Text(line)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 16, height: 16)
                Text(L10n.string("icloud.status.syncing"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .opacity(isSyncing ? 1 : 0)
            .accessibilityHidden(!isSyncing)
        }
        .frame(minHeight: 22)
        .accessibilityElement(children: .combine)
    }

    private var dataResetSection: some View {
        Section {
            Button(L10n.string("settings.deleteAllData"), role: .destructive) {
                deleteAllError = nil
                confirmDeleteAllData = true
            }
            if let errorMessage = deleteAllError {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(AppTheme.expense)
            }
        } header: {
            Text(L10n.string("settings.dataSection"))
        } footer: {
            Text(L10n.string("settings.deleteAllData.footer"))
        }
    }

    private func performDeleteAllData() {
        do {
            try LedgerDataReset.wipeAll(in: modelContext, settings: settings)
            budgetText = ""
            categoryBudgetTexts = [:]
            bootstrapBudgetFields()
            deleteAllError = nil
            didDeleteAllData = true
        } catch {
            deleteAllError = L10n.string("store.saveFailed")
        }
    }

    private var siriSection: some View {
        Section {
            if showSiriTip {
                SiriTipView(intent: LogSpokenExpenseIntent(), isVisible: $showSiriTip)
            }
            Text(SiriPhraseHint.body())
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(SiriPhraseHint.openFormLine())
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(SiriPhraseHint.languageLine())
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Label(L10n.string("siri.check.openSettings"), systemImage: "gearshape")
            }
            ShortcutsLink()
                .shortcutsLinkStyle(.automaticOutline)
                .frame(maxWidth: .infinity)
        } header: {
            Text(L10n.string("siri.hint.title"))
        } footer: {
            Text(L10n.string("siri.hint.footer"))
        }
    }

    private var applePaySection: some View {
        Section {
            Button {
                showApplePayGuide = true
            } label: {
                Label(L10n.string("applePay.showSteps"), systemImage: "list.number")
            }
            Button {
                openShortcutsApp()
            } label: {
                Label(L10n.string("applePay.openShortcuts"), systemImage: "arrow.up.forward.app")
            }
            Button(role: .destructive) {
                confirmResetMerchantRules = true
            } label: {
                LabeledContent {
                    Text("\(merchantRuleCount)")
                        .monospacedDigit()
                } label: {
                    Label(L10n.string("applePay.merchantRules.reset"), systemImage: "arrow.counterclockwise")
                }
            }
            .disabled(merchantRuleCount == 0)
            .onAppear { merchantRuleCount = MerchantCategoryRules.count }
        } header: {
            Text(L10n.string("applePay.title"))
        } footer: {
            Text(
                L10n.string("applePay.body")
                    + "\n" + L10n.string("applePay.walletNote")
                    + "\n" + L10n.string("applePay.terminalOnlyNote")
                    + "\n" + L10n.string("applePay.merchantRules.footer")
            )
        }
    }

    private var recurringSection: some View {
        Section {
            Button {
                showRecurring = true
            } label: {
                Label(L10n.string("recurring.manage"), systemImage: "arrow.clockwise")
            }
        } header: {
            Text(L10n.string("recurring.title"))
        }
    }

    private var ratesSection: some View {
        Section {
            BynText(rateLine(code: .usd), style: .footnote, monospacedDigit: true)
            BynText(rateLine(code: .eur), style: .footnote, monospacedDigit: true)
            BynText(rateLine(code: .gbp), style: .footnote, monospacedDigit: true)
            BynText(rateLine(code: .rub), style: .footnote, monospacedDigit: true)
            Button {
                Task { await rates.refresh(force: true) }
            } label: {
                if rates.isRefreshing {
                    ProgressView()
                } else {
                    Label(L10n.string("settings.ratesRefresh"), systemImage: "arrow.clockwise")
                }
            }
        } header: {
            Text(L10n.string("settings.ratesTitle"))
        } footer: {
            Text(rates.ratesFootnote)
        }
    }

    // MARK: - Helpers

    private var appVersionLine: String {
        let marketing = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "-"
        return String(format: L10n.string("about.versionFormat"), marketing, build)
    }

    private var developerWebsiteURL: URL {
        URL(string: "https://mellowapps.app")!
    }

    private func rateLine(code: AppCurrency) -> String {
        let value = rates.bynPerUnit[code] ?? ExchangeRateStore.staticBynPerUnit[code] ?? 0
        let formatted = String(format: "%.4g", value)
        return "1 \(code.code) = \(formatted) BYN"
    }

    private func openShortcutsApp() {
        guard let url = URL(string: "shortcuts://") else { return }
        UIApplication.shared.open(url)
    }

    private func bootstrapBudgetFields() {
        budgetText = settings.budgetAmount > 0
            ? String(format: "%g", settings.budgetAmount)
            : ""
        var texts: [String: String] = [:]
        for cat in categories where cat.kind.matches(.expense) {
            if let limit = settings.categoryBudget(for: cat.id) {
                texts[cat.id] = String(format: "%g", limit)
            } else {
                texts[cat.id] = ""
            }
        }
        categoryBudgetTexts = texts
    }
}

/// Standard checkmark list for currency pickers.
private struct CurrencyPickerForm: View {
    let title: String
    @Binding var selection: AppCurrency
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            ForEach(AppCurrency.allCases) { code in
                Button {
                    selection = code
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        BynText(code.displaySymbol, style: .body, weight: .semibold, design: .monospaced)
                            .frame(width: 36, alignment: .leading)
                            .foregroundStyle(.secondary)
                        BynText(code.localizedTitle, style: .body)
                            .foregroundStyle(.primary)
                        Spacer(minLength: 0)
                        if selection == code {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(AppTheme.accent)
                        }
                    }
                    .contentShape(Rectangle())
                    .frame(minHeight: AppTheme.touchMin)
                }
                .buttonStyle(.plain)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
