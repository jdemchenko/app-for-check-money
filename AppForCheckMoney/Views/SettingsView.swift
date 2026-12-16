import AppIntents
import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import UIKit

/// Top-level Settings stacks (HIG Form/List hub → NavigationLink destinations).
enum SettingsHubDestination: String, CaseIterable, Hashable, Identifiable {
    case appearance
    case money
    case voiceSiri
    case applePay
    case data
    case notifications
    case about
    case advanced

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .appearance: return "settings.hub.appearance"
        case .money: return "settings.hub.money"
        case .voiceSiri: return "settings.hub.voiceSiri"
        case .applePay: return "settings.hub.applePay"
        case .data: return "settings.hub.data"
        case .notifications: return "settings.hub.notifications"
        case .about: return "settings.hub.about"
        case .advanced: return "settings.hub.advanced"
        }
    }

    var subtitleKey: String {
        switch self {
        case .appearance: return "settings.hub.appearance.subtitle"
        case .money: return "settings.hub.money.subtitle"
        case .voiceSiri: return "settings.hub.voiceSiri.subtitle"
        case .applePay: return "settings.hub.applePay.subtitle"
        case .data: return "settings.hub.data.subtitle"
        case .notifications: return "settings.hub.notifications.subtitle"
        case .about: return "settings.hub.about.subtitle"
        case .advanced: return "settings.hub.advanced.subtitle"
        }
    }

    var systemImage: String {
        switch self {
        case .appearance: return "paintbrush"
        case .money: return "banknote"
        case .voiceSiri: return "mic"
        case .applePay: return "wallet.pass"
        case .data: return "icloud"
        case .notifications: return "bell"
        case .about: return "info.circle"
        case .advanced: return "ellipsis.circle"
        }
    }

    /// Extra tokens for `.searchable` (existing setting titles / synonyms).
    var searchKeys: [String] {
        switch self {
        case .appearance:
            return [
                "settings.language", "settings.appearance", "settings.languageAndTheme",
                "settings.calmMode",
            ]
        case .money:
            return [
                "field.currency", "settings.displayCurrency", "settings.entryCurrency",
                "settings.bareRubleTitle", "settings.budgetsSection", "settings.categoryBudgets",
                "ledger.title", "recurring.title", "settings.ratesTitle", "budget.enabled",
            ]
        case .voiceSiri:
            return ["siri.hint.title", "siri.check.openSettings"]
        case .applePay:
            return [
                "applePay.title", "applePay.showSteps", "applePay.openShortcuts",
                "applePay.merchantRules.reset", "category.learning.reset",
            ]
        case .data:
            var keys = [
                "icloud.title", "export.share", "import.title", "export.json", "export.csv",
                "category.learning.reset", "privacy.categoryLearning",
            ]
            if ProductFeatures.sharedBudgetEnabled {
                keys.append(contentsOf: ["share.title", "share.create.cta", "space.title"])
            }
            return keys
        case .notifications:
            return [
                "reminder.title", "limit.noticesSection", "liveActivity.section",
                "liveActivity.enabled", "settings.haptics",
            ]
        case .about:
            return [
                "docs.section", "about.appName", "docs.privacy.title", "docs.security.title",
                "docs.terms.title", "about.website", "settings.showOnboarding",
            ]
        case .advanced:
            return [
                "lock.title", "settings.dataSection", "settings.deleteAllData",
                "category.learning.reset", "privacy.categoryLearning",
            ]
        }
    }

    static var primary: [SettingsHubDestination] {
        [.appearance, .money]
    }

    static var secondary: [SettingsHubDestination] {
        [.voiceSiri, .applePay, .data, .notifications, .about]
    }

    static var trailing: [SettingsHubDestination] {
        [.advanced]
    }
}

struct SettingsView: View {
    @ObservedObject private var currencySettings = CurrencySettings.shared
    @ObservedObject private var enabledCurrencies = EnabledCurrencies.shared
    @ObservedObject private var rates = ExchangeRateStore.shared
    @ObservedObject private var syncMonitor = CloudKitSyncMonitor.shared
    @EnvironmentObject private var settings: AppSettingsStore
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \MoneyCategory.sortOrder) private var categories: [MoneyCategory]
    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]
    @Query(sort: \MoneyAccount.sortOrder) private var accounts: [MoneyAccount]
    @Query(sort: \MoneyDebt.createdAt, order: .reverse) private var debts: [MoneyDebt]
    @Query(sort: \MoneyGoal.createdAt, order: .reverse) private var goals: [MoneyGoal]
    @Query(sort: \RecurringRule.createdAt, order: .reverse) private var recurringRules: [RecurringRule]

    @State private var path = NavigationPath()
    @State private var searchText = ""
    @State private var showRecurring = false
    @State private var showLedger = false
    @State private var showApplePayGuide = false
    @State private var showOnboardingReplay = false
    @AppStorage(Haptics.enabledKey) private var hapticsEnabled = true
    @AppStorage(SpeechRecognitionLanguage.defaultsKey) private var speechLanguageRaw = SpeechRecognitionLanguage.automatic.rawValue
    @AppStorage(SpeechRecognitionLanguage.confirmedKey) private var speechLanguageConfirmed = false
    @AppStorage(VoiceLedgerDestination.prefersSharedKey) private var voicePrefersShared = false
    @State private var openDocument: AppDocument?
    @State private var budgetText: String = ""
    @State private var categoryBudgetTexts: [String: String] = [:]
    @State private var confirmDeleteAllData = false
    @State private var deleteAllError: String?
    @State private var didDeleteAllData = false
    @State private var confirmResetMerchantRules = false
    @State private var merchantRuleCount = MerchantCategoryRules.count
    @State private var confirmResetCategoryLearning = false
    @State private var categoryLearningCount = SharedCategoryLearning.learnedTokenCount
    @State private var learnedMemoryPicker: LearnedMemoryKind?
    @FocusState private var budgetFocused: Bool

    @State private var shareItem: ExportSharePayload?
    @State private var isPreparingExport = false
    @State private var showExportSpinner = false
    @State private var exportError: String?
    @State private var importMessage: String?
    @State private var showImporter = false
    @State private var pendingImportPayload: LedgerBackup.Payload?
    @State private var pendingCSVRows: [CSVImportRow]?
    @State private var showImportModePicker = false
    @State private var showSharedBudget = false
    @ObservedObject private var sharedBudget = SharedBudgetService.shared
    @State private var exportSpinnerTask: Task<Void, Never>?

    var body: some View {
        // Presentations/overlays attach to the NavigationStack so they stay above
        // pushed hub destinations (Delete all, Apple Pay resets, import dialogs).
        NavigationStack(path: $path) {
            Form {
                Group {
                    iCloudStatusCard
                    hubSections
                }
                .listRowBackground(GlassRowFill())
            }
            .metalListScreen()
            .checkMoneyDecimalKeyboardDismiss()
            .navigationTitle(L10n.string("settings.title"))
            .navigationBarTitleDisplayMode(.large)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .automatic),
                prompt: L10n.text("settings.search.prompt")
            )
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
            .navigationDestination(for: SettingsHubDestination.self) { destination in
                destinationView(destination)
            }
            .task { rates.refreshIfNeeded() }
            .onAppear {
                bootstrapBudgetFields()
                openScreenshotPathIfNeeded()
            }
            .checkMoneyAppearance(settings)
        }
        .overlay {
            if confirmDeleteAllData {
                AppConfirmationDialog(
                    title: L10n.string("settings.deleteAllData.confirmTitle"),
                    message: L10n.string("settings.deleteAllData.confirmBody"),
                    confirmTitle: L10n.string("common.delete"),
                    confirmDestructive: true,
                    dismissOnBackdropTap: false,
                    onConfirm: {
                        confirmDeleteAllData = false
                        performDeleteAllData()
                    },
                    onCancel: { confirmDeleteAllData = false }
                )
            } else if confirmResetMerchantRules {
                AppConfirmChoiceOverlay(
                    title: L10n.string("applePay.merchantRules.confirmTitle"),
                    message: L10n.string("applePay.merchantRules.confirmBody"),
                    primaryTitle: L10n.string("common.resetAll"),
                    primaryDestructive: true,
                    secondaryTitle: L10n.string("common.select"),
                    onPrimary: {
                        confirmResetMerchantRules = false
                        MerchantCategoryRules.resetAll()
                        merchantRuleCount = MerchantCategoryRules.count
                    },
                    onSecondary: {
                        confirmResetMerchantRules = false
                        learnedMemoryPicker = .merchantRules
                    },
                    onCancel: { confirmResetMerchantRules = false }
                )
            } else if confirmResetCategoryLearning {
                AppConfirmChoiceOverlay(
                    title: L10n.string("category.learning.confirmTitle"),
                    message: L10n.string("category.learning.confirmBody"),
                    primaryTitle: L10n.string("common.resetAll"),
                    primaryDestructive: true,
                    secondaryTitle: L10n.string("common.select"),
                    onPrimary: {
                        confirmResetCategoryLearning = false
                        SharedCategoryLearning.clearAll()
                        categoryLearningCount = SharedCategoryLearning.learnedTokenCount
                        PhoneWatchSync.shared.pushSnapshot()
                    },
                    onSecondary: {
                        confirmResetCategoryLearning = false
                        learnedMemoryPicker = .categoryTokens
                    },
                    onCancel: { confirmResetCategoryLearning = false }
                )
            }
        }
        .sheet(item: $learnedMemoryPicker) { kind in
            LearnedMemoryResetSheet(
                kind: kind,
                categoryName: { id in
                    if let cat = categories.first(where: { $0.id == id }) {
                        return cat.displayName()
                    }
                    let seed = L10n.string("category.seed.\(id)")
                    return seed == "category.seed.\(id)"
                        ? L10n.string("category.unknown")
                        : seed
                },
                onFinished: {
                    merchantRuleCount = MerchantCategoryRules.count
                    categoryLearningCount = SharedCategoryLearning.learnedTokenCount
                }
            )
        }
        .animation(.easeOut(duration: 0.2), value: confirmDeleteAllData)
        .animation(.easeOut(duration: 0.2), value: confirmResetMerchantRules)
        .animation(.easeOut(duration: 0.2), value: confirmResetCategoryLearning)
        .alert(
            L10n.string("settings.deleteAllData"),
            isPresented: $didDeleteAllData
        ) {
            Button(L10n.string("common.ok"), role: .cancel) {}
        } message: {
            Text(L10n.string("settings.deleteAllData.done"))
        }
        .confirmationDialog(
            L10n.string("import.modeTitle"),
            isPresented: $showImportModePicker,
            titleVisibility: .visible
        ) {
            Button(L10n.string("import.modeMerge")) {
                commitPendingImport(mode: .merge)
            }
            Button(importReplaceTitle, role: .destructive) {
                commitPendingImport(mode: .replace)
            }
            Button(L10n.string("common.cancel"), role: .cancel) {
                pendingImportPayload = nil
                pendingCSVRows = nil
            }
        } message: {
            Text(importModeHint)
        }
        .alert(
            L10n.string("export.share"),
            isPresented: Binding(
                get: { exportError != nil },
                set: { if !$0 { exportError = nil } }
            )
        ) {
            Button(L10n.string("common.ok"), role: .cancel) { exportError = nil }
        } message: {
            Text(exportError ?? "")
        }
        .alert(
            L10n.string("import.title"),
            isPresented: Binding(
                get: { importMessage != nil },
                set: { if !$0 { importMessage = nil } }
            )
        ) {
            Button(L10n.string("common.ok"), role: .cancel) { importMessage = nil }
        } message: {
            Text(importMessage ?? "")
        }
        .sheet(item: $shareItem) { item in
            ShareSheet(items: [item.url])
        }
        .overlay {
            if showExportSpinner {
                ProgressView()
                    .padding(20)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel(L10n.string("export.share"))
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json, .commaSeparatedText, .plainText],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { importFile(from: url) }
            case .failure:
                importMessage = L10n.string("import.failed")
            }
        }
        .sheet(isPresented: $showRecurring) {
            RecurringListView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .checkMoneyAppearance(settings)
        }
        .sheet(isPresented: $showSharedBudget) {
            SpacesView()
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

    private var importReplaceTitle: String {
        pendingCSVRows != nil
            ? L10n.string("import.modeReplaceTransactions")
            : L10n.string("import.modeReplace")
    }

    private var importModeHint: String {
        pendingCSVRows != nil
            ? L10n.string("import.modeHintCSV")
            : L10n.string("import.modeHint")
    }

    // MARK: - Hub

    @ViewBuilder
    private var hubSections: some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            Section {
                ForEach(SettingsHubDestination.primary) { dest in
                    hubLink(dest)
                }
            }
            Section {
                ForEach(SettingsHubDestination.secondary) { dest in
                    hubLink(dest)
                }
            }
            Section {
                ForEach(SettingsHubDestination.trailing) { dest in
                    hubLink(dest)
                }
            }
        } else {
            Section {
                ForEach(filteredDestinations(query: query)) { dest in
                    hubLink(dest)
                }
            } header: {
                L10n.text("settings.search.results")
            }
        }
    }

    private func hubLink(_ destination: SettingsHubDestination) -> some View {
        NavigationLink(value: destination) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    L10n.verbatim(L10n.string(destination.titleKey))
                    L10n.verbatim(L10n.string(destination.subtitleKey))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            } icon: {
                Image(systemName: destination.systemImage)
            }
        }
        .accessibilityLabel(L10n.string(destination.titleKey))
        .accessibilityHint(L10n.string(destination.subtitleKey))
        .accessibilityIdentifier("settings.hub.\(destination.rawValue)")
        .accessibilityInputLabels([
            L10n.string(destination.titleKey),
            L10n.string(destination.subtitleKey),
        ])
    }

    private func filteredDestinations(query: String) -> [SettingsHubDestination] {
        let needle = query.lowercased()
        return SettingsHubDestination.allCases.filter { dest in
            let haystacks = ([dest.titleKey, dest.subtitleKey] + dest.searchKeys)
                .map { L10n.string($0).lowercased() }
            return haystacks.contains { $0.contains(needle) }
                || dest.rawValue.lowercased().contains(needle)
        }
    }

    /// Compact iCloud / sync status. Sync line layout stays fixed (PR #82 / #84).
    private var iCloudStatusCard: some View {
        Section {
            NavigationLink(value: SettingsHubDestination.data) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Image(systemName: "icloud.fill")
                            .font(.title2)
                            .foregroundStyle(AppTheme.accent)
                            .frame(width: 36, height: 36)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            L10n.text("about.appName")
                                .font(.headline)
                            Text(syncMonitor.modeTitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    syncStatusRow
                }
                .padding(.vertical, 2)
            }
            .accessibilityIdentifier("settings.hub.icloudCard")
            .accessibilityLabel(L10n.string("settings.status.cardLabel"))
            .accessibilityValue(syncMonitor.modeTitle)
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
                L10n.text("icloud.status.syncing")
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
        .accessibilityIdentifier("settings.icloud.syncStatus")
    }

    @ViewBuilder
    private func destinationView(_ destination: SettingsHubDestination) -> some View {
        Form {
            Group {
                switch destination {
                case .appearance:
                    appearanceSections
                case .money:
                    moneySections
                case .voiceSiri:
                    siriSection
                case .applePay:
                    applePaySection
                case .data:
                    dataSections
                case .notifications:
                    notificationsSections
                case .about:
                    documentsSection
                case .advanced:
                    advancedSections
                }
            }
            .listRowBackground(GlassRowFill())
        }
        .metalListScreen()
        .checkMoneyDecimalKeyboardDismiss()
        .navigationTitle(L10n.string(destination.titleKey))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("settings.stack.\(destination.rawValue)")
    }

    // MARK: - Appearance

    private var appearanceSections: some View {
        Group {
            Section {
                // Use `label:` + `Text(verbatim:)` so Menu/Picker chrome cannot
                // re-resolve LocalizedStringKey against the device (Belarusian) locale.
                Picker(selection: $settings.preferredLanguage) {
                    ForEach(AppLanguage.allCases, id: \.self) { lang in
                        L10n.verbatim(lang.menuTitle).tag(lang)
                    }
                } label: {
                    L10n.text("settings.language")
                }
                .accessibilityIdentifier("settings.language")
                Picker(selection: $settings.appearance) {
                    ForEach(AppAppearance.allCases, id: \.self) { appearance in
                        L10n.verbatim(appearance.menuTitle).tag(appearance)
                    }
                } label: {
                    L10n.text("settings.appearance")
                }
                .accessibilityIdentifier("settings.appearance")
            } header: {
                L10n.text("settings.languageAndTheme")
            }

            Section {
                Toggle(isOn: $settings.calmModeEnabled) { L10n.text("settings.calmMode") }
                    .accessibilityIdentifier("settings.calmMode")
                    .accessibilityHint(L10n.string("settings.calmMode.hint"))
                    .accessibilityInputLabels([
                        L10n.string("settings.calmMode"),
                        L10n.string("a11y.voice.calmMode"),
                    ])
            } header: {
                L10n.text("settings.calmMode.section")
            } footer: {
                L10n.text("settings.calmMode.hint")
            }
        }
    }

    // MARK: - Money

    private var moneySections: some View {
        Group {
            currencySection
            budgetsSection
            ledgerSection
            recurringSection
            ratesSection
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
            .accessibilityIdentifier("settings.displayCurrency")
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
            .accessibilityIdentifier("settings.entryCurrency")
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
            .accessibilityIdentifier("settings.bareRuble")
            NavigationLink {
                ExtraCurrenciesSettingsView()
            } label: {
                LabeledContent(L10n.string("settings.extraCurrencies")) {
                    Text(extraCurrenciesSummary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .accessibilityIdentifier("settings.extraCurrencies")
        } header: {
            L10n.text("field.currency")
        } footer: {
            L10n.text("settings.displayCurrencyHint")
        }
        .onAppear {
            enabledCurrencies.refreshFromLedger(context: modelContext)
        }
    }

    private var extraCurrenciesSummary: String {
        let extras = enabledCurrencies.extraEnabled.sorted {
            $0.code.localizedCompare($1.code) == .orderedAscending
        }
        if extras.isEmpty {
            return L10n.string("settings.extraCurrenciesNone")
        }
        return extras.map(\.code).joined(separator: ", ")
    }

    private var budgetsSection: some View {
        Section {
            Toggle(L10n.string("budget.enabled"), isOn: $settings.budgetEnabled)
                .accessibilityIdentifier("settings.budget.enabled")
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
                        } else if let value = Double(normalized) {
                            settings.budgetAmount = value > 0 ? value : 0
                        }
                    }
                Picker(selection: $settings.budgetCurrency) {
                    ForEach(enabledCurrencies.pickerCurrencies) { code in
                        Text(verbatim: code.code).tag(code)
                    }
                } label: {
                    L10n.text("field.currency")
                }
            }
            NavigationLink {
                CategoryBudgetsView(categoryBudgetTexts: $categoryBudgetTexts)
            } label: {
                HStack {
                    L10n.text("settings.categoryBudgets")
                    Spacer()
                    Text(categoryBudgetsSummary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .accessibilityIdentifier("settings.categoryBudgets")
        } header: {
            L10n.text("settings.budgetsSection")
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

    private var ledgerSection: some View {
        Section {
            Button {
                showLedger = true
            } label: {
                Label(L10n.string("ledger.open"), systemImage: "briefcase")
            }
            .accessibilityIdentifier("settings.ledger.open")
        } header: {
            L10n.text("ledger.title")
        }
    }

    private var recurringSection: some View {
        Section {
            Button {
                showRecurring = true
            } label: {
                Label(L10n.string("recurring.manage"), systemImage: "arrow.clockwise")
            }
            .accessibilityIdentifier("settings.recurring.manage")
        } header: {
            L10n.text("recurring.title")
        }
    }

    private var ratesSection: some View {
        Section {
            ForEach(enabledCurrencies.pickerCurrencies.filter { $0 != .byn }) { code in
                BynText(rateLine(code: code), style: .footnote, monospacedDigit: true)
            }
            Button {
                Task { await rates.refresh(force: true) }
            } label: {
                if rates.isRefreshing {
                    ProgressView()
                } else {
                    Label(L10n.string("settings.ratesRefresh"), systemImage: "arrow.clockwise")
                }
            }
            .accessibilityIdentifier("settings.rates.refresh")
        } header: {
            L10n.text("settings.ratesTitle")
        } footer: {
            Text(rates.ratesFootnote)
        }
    }

    // MARK: - Siri

    @ViewBuilder
    private var siriSection: some View {
        Section {
            Picker(selection: Binding(
                get: { SpeechRecognitionLanguage(rawValue: speechLanguageRaw) ?? .automatic },
                set: { option in
                    SpeechRecognitionLanguage.select(option)
                    speechLanguageRaw = option.rawValue
                    speechLanguageConfirmed = true
                }
            )) {
                ForEach(SpeechRecognitionLanguage.allCases) { option in
                    L10n.text(option.titleKey).tag(option)
                }
            } label: {
                L10n.text("voice.speechLang.title")
            }
            .accessibilityIdentifier("settings.voice.speechLanguage")
            L10n.text((SpeechRecognitionLanguage(rawValue: speechLanguageRaw) ?? .automatic).subtitleKey)
                .font(.footnote)
                .foregroundStyle(.secondary)

            if ProductFeatures.sharedBudgetEnabled, sharedBudget.state?.canMutateLedger == true {
                Picker(selection: $voicePrefersShared) {
                    L10n.text("voice.ledger.personal").tag(false)
                    L10n.text("voice.ledger.shared").tag(true)
                } label: {
                    L10n.text("voice.ledger.destination")
                }
                .accessibilityIdentifier("settings.voice.destination")
                .onChange(of: voicePrefersShared) { _, prefersShared in
                    if prefersShared {
                        let id = VoiceLedgerDestination.resolvedSharedSelectionId(
                            sharedAccounts: sharedBudget.state?.accounts ?? []
                        )
                        VoiceLedgerDestination.remember(selectionId: id)
                    } else if let remembered = VoiceLedgerDestination.rememberedSelectionId,
                              !VoiceLedgerDestination.isSharedSelection(remembered) {
                        VoiceLedgerDestination.remember(selectionId: remembered)
                    } else {
                        VoiceLedgerDestination.prefersShared = false
                    }
                }
            }
        } header: {
            L10n.text("voice.speechLang.title")
        } footer: {
            L10n.text("voice.speechLang.footer")
        }

        Section {
            L10n.text("settings.voiceSiri.voiceNote")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(SiriPhraseHint.body())
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(SiriPhraseHint.categoryLine())
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(SiriPhraseHint.openFormLine())
                .font(.subheadline)
                .foregroundStyle(.secondary)
            L10n.text("siri.hint.appleLimit")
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
            .accessibilityIdentifier("settings.siri.openSettings")
            ShortcutsLink()
                .shortcutsLinkStyle(.automaticOutline)
                .frame(maxWidth: .infinity)
        } header: {
            L10n.text("siri.hint.title")
        } footer: {
            L10n.text("siri.hint.footer")
        }

        Section {
            Label(L10n.string("settings.voiceSiri.controlCenter"), systemImage: "switch.2")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityLabel(L10n.string("settings.voiceSiri.controlCenter"))
            Label(L10n.string("settings.voiceSiri.actionButton"), systemImage: "button.programmable")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityLabel(L10n.string("settings.voiceSiri.actionButton"))
            Label(L10n.string("settings.voiceSiri.lockWidget"), systemImage: "lock.circle")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityLabel(L10n.string("settings.voiceSiri.lockWidget"))
            Label(L10n.string("settings.voiceSiri.homeWidget"), systemImage: "rectangle.3.group")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityLabel(L10n.string("settings.voiceSiri.homeWidget"))
        } header: {
            L10n.text("settings.voiceSiri.quickEntryTitle")
        } footer: {
            L10n.text("settings.voiceSiri.honestLimit")
        }
    }

    // MARK: - Apple Pay

    private var applePayFooterText: String {
        [
            L10n.string("applePay.body"),
            L10n.string("applePay.walletNote"),
            L10n.string("applePay.terminalOnlyNote"),
            L10n.string("applePay.merchantRules.footer"),
            L10n.string("privacy.categoryLearning"),
        ].joined(separator: "\n")
    }

    private var applePaySection: some View {
        Section {
            applePayGuideButtons
            applePayResetButtons
        } header: {
            L10n.text("applePay.title")
        } footer: {
            Text(applePayFooterText)
        }
        .onAppear {
            merchantRuleCount = MerchantCategoryRules.count
            categoryLearningCount = SharedCategoryLearning.learnedTokenCount
        }
    }

    @ViewBuilder
    private var applePayGuideButtons: some View {
        Button {
            showApplePayGuide = true
        } label: {
            Label(L10n.string("applePay.showSteps"), systemImage: "list.number")
        }
        .accessibilityIdentifier("settings.applePay.guide")
        Button {
            openShortcutsApp()
        } label: {
            Label(L10n.string("applePay.openShortcuts"), systemImage: "arrow.up.forward.app")
        }
        .accessibilityIdentifier("settings.applePay.shortcuts")
    }

    @ViewBuilder
    private var applePayResetButtons: some View {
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
        .accessibilityIdentifier("settings.applePay.resetMerchants")

        Button(role: .destructive) {
            confirmResetCategoryLearning = true
        } label: {
            LabeledContent {
                Text("\(categoryLearningCount)")
                    .monospacedDigit()
            } label: {
                Label(L10n.string("category.learning.reset"), systemImage: "text.badge.checkmark")
            }
        }
        .disabled(categoryLearningCount == 0)
        .accessibilityIdentifier("settings.categoryLearning.reset")
    }

    // MARK: - Data & iCloud

    private var dataSections: some View {
        Group {
            iCloudSyncSection
            if ProductFeatures.sharedBudgetEnabled {
                sharedBudgetSection
            }
            importExportSection
        }
    }

    private var sharedBudgetSection: some View {
        Section {
            Button {
                showSharedBudget = true
            } label: {
                HStack {
                    Label(L10n.string("share.title"), systemImage: "person.2")
                    Spacer()
                    Text(sharedBudgetStatusLabel)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .accessibilityIdentifier("settings.share.open")
        }
    }

    private var sharedBudgetStatusLabel: String {
        guard let state = sharedBudget.state else {
            return L10n.string("share.status.idle")
        }
        // After disconnect: "Отключен"; when cleared: "Не подключен". Never a fake "rejected".
        switch state.status {
        case .disconnected:
            return L10n.string("share.status.disconnected")
        case .idle:
            return L10n.string("share.status.idle")
        default:
            return L10n.string(state.status.settingsLabelKey)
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
            .accessibilityIdentifier("settings.icloud.retry")
        } header: {
            L10n.text("icloud.title")
        } footer: {
            L10n.text("icloud.footer")
        }
        .transaction { $0.animation = nil }
        .onAppear {
            syncMonitor.retry()
        }
    }

    private var importExportSection: some View {
        Section {
            Button {
                showImporter = true
            } label: {
                Label(L10n.string("import.title"), systemImage: "square.and.arrow.down")
            }
            .accessibilityIdentifier("settings.import")
            Button {
                exportJSONBackup()
            } label: {
                Label(L10n.string("export.json"), systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("settings.export.json")
            Button {
                exportCSV()
            } label: {
                Label(L10n.string("export.csv"), systemImage: "tablecells")
            }
            .accessibilityIdentifier("settings.export.csv")
        } header: {
            L10n.text("export.share")
        } footer: {
            L10n.text("settings.importExport.hint")
        }
    }

    // MARK: - Notifications & haptics

    private var notificationsSections: some View {
        Group {
            remindersSection
            limitNoticesSection
            liveActivitySection
            Section {
                Toggle(L10n.string("settings.haptics"), isOn: $hapticsEnabled)
                    .onChange(of: hapticsEnabled) { _, isOn in
                        if isOn { Haptics.tap() }
                    }
                    .accessibilityIdentifier("settings.haptics")
            } header: {
                L10n.text("settings.haptics")
            }
        }
    }

    private var liveActivitySection: some View {
        Section {
            Toggle(L10n.string("liveActivity.enabled"), isOn: $settings.liveActivityEnabled)
                .onChange(of: settings.liveActivityEnabled) { _, enabled in
                    guard enabled else { return }
                    // Kick ActivityKit with the current ledger via the same path as expense saves.
                    NotificationCenter.default.post(name: .checkMoneyLiveActivityShouldRefresh, object: nil)
                }
                .accessibilityIdentifier("settings.liveActivity.enabled")
                .accessibilityLabel(L10n.string("liveActivity.enabled"))
                .accessibilityHint(L10n.string("liveActivity.hint"))
            if settings.liveActivityEnabled, !LiveActivityController.areActivitiesEnabled {
                Text(L10n.string("liveActivity.systemOff"))
                    .font(.footnote)
                    .foregroundStyle(.orange)
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link(L10n.string("limit.openSystemSettings"), destination: url)
                }
            }
        } header: {
            L10n.text("liveActivity.section")
        } footer: {
            L10n.text("liveActivity.hint")
        }
    }

    private var remindersSection: some View {
        Section {
            Toggle(L10n.string("reminder.enabled"), isOn: $settings.reminderEnabled)
                .onChange(of: settings.reminderEnabled) { _, enabled in
                    guard enabled else { return }
                    Task { @MainActor in
                        let granted = await ReminderService.requestAuthorization()
                        if granted {
                            settings.reminderDeniedBanner = false
                        } else {
                            settings.reminderDeniedBanner = true
                        }
                    }
                }
                .accessibilityIdentifier("settings.reminder.enabled")
            if settings.reminderEnabled {
                Stepper(
                    value: $settings.reminderHour,
                    in: 0...23
                ) {
                    Text(String(format: L10n.string("reminder.hourFormat"), settings.reminderHour))
                }
            }
            if settings.reminderDeniedBanner {
                L10n.text("reminder.denied")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link(L10n.string("limit.openSystemSettings"), destination: url)
                }
            }
        } header: {
            L10n.text("reminder.title")
        } footer: {
            L10n.text("reminder.hint")
        }
    }

    private var limitNoticesSection: some View {
        Section {
            Toggle(L10n.string("limit.noticesEnabled"), isOn: $settings.limitNoticesEnabled)
                .onChange(of: settings.limitNoticesEnabled) { _, enabled in
                    guard enabled else { return }
                    Task { @MainActor in
                        let granted = await ReminderService.requestAuthorization()
                        if granted {
                            settings.reminderDeniedBanner = false
                        } else {
                            settings.limitNoticesEnabled = false
                            settings.reminderDeniedBanner = true
                        }
                    }
                }
                .accessibilityIdentifier("settings.limit.notices")
            if settings.reminderDeniedBanner {
                Text(L10n.string("limit.permissionDenied"))
                    .font(.footnote)
                    .foregroundStyle(.orange)
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link(L10n.string("limit.openSystemSettings"), destination: url)
                }
            }
        } header: {
            L10n.text("limit.noticesSection")
        } footer: {
            L10n.text("limit.noticesHint")
        }
    }

    // MARK: - About

    private var documentsSection: some View {
        Section {
            LabeledContent(L10n.string("about.appName"), value: appVersionLine)
                .accessibilityIdentifier("settings.about.version")
            L10n.text("about.developerLine")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Link(destination: developerWebsiteURL) {
                Label(L10n.string("about.website"), systemImage: "arrow.up.right")
            }
            if let mail = URL(string: "mailto:checkmoney@mellowapps.app") {
                Link(L10n.string("docs.contact.email"), destination: mail)
            }
            ForEach(AppDocument.allCases) { doc in
                Button {
                    openDocument = doc
                } label: {
                    HStack {
                        L10n.verbatim(L10n.string(doc.titleKey))
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .frame(minHeight: AppTheme.touchMin)
                }
                .accessibilityIdentifier("settings.docs.\(doc.rawValue)")
            }
            Button(L10n.string("settings.showOnboarding")) {
                showOnboardingReplay = true
            }
            .accessibilityIdentifier("settings.showOnboarding")
        } header: {
            L10n.text("docs.section")
        } footer: {
            L10n.text("docs.sectionHint")
        }
    }

    // MARK: - Advanced

    private var advancedSections: some View {
        Group {
            securitySection
            dataResetSection
        }
    }

    private var securitySection: some View {
        Section {
            Toggle(AppLockService.biometryLabel, isOn: $settings.lockEnabled)
                .accessibilityIdentifier("settings.lock")
        } header: {
            L10n.text("lock.title")
        } footer: {
            L10n.text("lock.hint")
        }
    }

    private var dataResetFooterText: String {
        [
            L10n.string("privacy.categoryLearning"),
            L10n.string("settings.deleteAllData.footer"),
        ].joined(separator: "\n")
    }

    private var dataResetSection: some View {
        Section {
            Button(role: .destructive) {
                confirmResetCategoryLearning = true
            } label: {
                LabeledContent {
                    Text("\(categoryLearningCount)")
                        .monospacedDigit()
                } label: {
                    Label(L10n.string("category.learning.reset"), systemImage: "text.badge.checkmark")
                }
            }
            .disabled(categoryLearningCount == 0)
            .accessibilityIdentifier("settings.advanced.categoryLearning.reset")
            .onAppear { categoryLearningCount = SharedCategoryLearning.learnedTokenCount }

            Button(L10n.string("settings.deleteAllData"), role: .destructive) {
                deleteAllError = nil
                confirmDeleteAllData = true
            }
            .accessibilityIdentifier("settings.deleteAllData")
            if let errorMessage = deleteAllError {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(AppTheme.expense)
            }
        } header: {
            L10n.text("settings.dataSection")
        } footer: {
            Text(dataResetFooterText)
        }
    }

    // MARK: - Import / export

    private func exportCSV() {
        guard !transactions.isEmpty else {
            exportError = L10n.string("export.empty")
            return
        }
        let csv = CSVExport.makeCSV(
            transactions: transactions,
            categories: categories,
            from: nil,
            to: nil
        )
        let name = ExportFileNames.suggestedName(periodRaw: "operations", date: .now, ext: "csv")
        presentShareAfterBuilding {
            try CSVExport.writeTempFile(csv: csv, name: name)
        }
    }

    private func exportJSONBackup() {
        let payload = LedgerBackup.makePayload(
            accounts: accounts,
            categories: categories,
            transactions: transactions,
            debts: debts,
            goals: goals,
            recurring: recurringRules
        )
        let name = ExportFileNames.suggestedName(periodRaw: "backup", date: .now, ext: "json")
        presentShareAfterBuilding {
            try LedgerBackup.writeTempFile(payload, name: name)
        }
    }

    /// Build the file first, then open `.sheet(item:)`. Spinner only if work is slow.
    private func presentShareAfterBuilding(_ build: @escaping () throws -> URL) {
        guard !isPreparingExport else { return }
        isPreparingExport = true
        showExportSpinner = false
        exportSpinnerTask?.cancel()
        exportSpinnerTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, isPreparingExport else { return }
            showExportSpinner = true
        }
        Task { @MainActor in
            defer {
                exportSpinnerTask?.cancel()
                exportSpinnerTask = nil
                isPreparingExport = false
                showExportSpinner = false
            }
            do {
                let url = try build()
                let size = (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                guard size > 0 else {
                    exportError = L10n.string("export.failed")
                    return
                }
                shareItem = ExportSharePayload(url: url)
            } catch {
                exportError = L10n.string("export.failed")
            }
        }
    }

    private func importFile(from url: URL) {
        guard AppLockService.allowsDataWrites else {
            importMessage = L10n.string("lock.unlockToSave")
            return
        }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let ext = url.pathExtension.lowercased()
        if ext == "json" {
            do {
                pendingImportPayload = try LedgerBackup.decodeFile(url: url)
                pendingCSVRows = nil
                showImportModePicker = true
            } catch {
                importMessage = (error as? LocalizedError)?.errorDescription
                    ?? L10n.string("import.failed")
            }
            return
        }

        do {
            let rows = try CSVImport.parseFile(url: url)
            pendingCSVRows = rows
            pendingImportPayload = nil
            showImportModePicker = true
        } catch {
            importMessage = (error as? LocalizedError)?.errorDescription
                ?? L10n.string("import.failed")
        }
    }

    private func commitPendingImport(mode: LedgerBackup.Mode) {
        if let payload = pendingImportPayload {
            applyBackup(payload, mode: mode)
        } else if let rows = pendingCSVRows {
            applyCSVImport(rows, mode: mode)
        }
        pendingImportPayload = nil
        pendingCSVRows = nil
    }

    private func applyBackup(_ payload: LedgerBackup.Payload, mode: LedgerBackup.Mode) {
        do {
            let result = try LedgerBackup.apply(
                payload,
                mode: mode,
                in: modelContext,
                existingAccounts: accounts,
                existingCategories: categories,
                existingTransactions: transactions,
                existingDebts: debts,
                existingGoals: goals,
                existingRecurring: recurringRules
            )
            PhoneWatchSync.shared.pushSnapshot()
            importMessage = String(
                format: L10n.string("import.backupSuccessFormat"),
                result.accounts,
                result.categories,
                result.transactions,
                result.debts,
                result.goals,
                result.recurring,
                result.skippedDuplicates
            )
        } catch {
            importMessage = (error as? LocalizedError)?.errorDescription
                ?? L10n.string("import.failed")
        }
    }

    private func applyCSVImport(_ rows: [CSVImportRow], mode: LedgerBackup.Mode) {
        if mode == .replace {
            for tx in transactions {
                modelContext.delete(tx)
            }
        }

        let existingIds = mode == .replace
            ? Set<String>()
            : Set(transactions.map(\.id))
        var inserted = 0
        var skipped = 0

        for row in rows {
            let categoryId = resolveCategoryId(name: row.categoryName, type: row.type)
            let accountId = resolveAccountId(row.account)
            let duplicate = transactions.contains { tx in
                existingIds.contains(tx.id)
                    && abs(tx.amount - row.amount) < 0.001
                    && tx.currency == row.currency
                    && Calendar.current.isDate(tx.date, inSameDayAs: row.date)
                    && abs(tx.date.timeIntervalSince(row.date)) < 60
                    && (tx.note ?? "") == (row.note ?? "")
                    && (tx.accountId.isEmpty ? AccountIDs.cashBYN : tx.accountId) == accountId
            }
            if mode == .merge, duplicate {
                skipped += 1
                continue
            }
            let tx = MoneyTransaction(
                amount: row.amount,
                type: row.type,
                categoryId: categoryId,
                note: row.note,
                date: row.date,
                source: .manual,
                currency: row.currency,
                paymentMethod: row.payment,
                accountId: accountId
            )
            modelContext.insert(tx)
            inserted += 1
        }
        do {
            try modelContext.save()
            PhoneWatchSync.shared.pushSnapshot()
            if skipped > 0 {
                importMessage = String(
                    format: L10n.string("import.successWithSkipFormat"),
                    inserted,
                    skipped
                )
            } else {
                importMessage = String(format: L10n.string("import.successFormat"), inserted)
            }
        } catch {
            // Roll back deletes + inserts together so a failed replace cannot wipe later.
            modelContext.rollback()
            importMessage = L10n.string("store.saveFailed")
        }
    }

    private func resolveCategoryId(name: String, type: TransactionType) -> String {
        let norm = TextNormalizer.normalize(name)
        if !norm.isEmpty {
            if let match = categories.first(where: {
                TextNormalizer.normalize($0.nameRu) == norm
                    || TextNormalizer.normalize($0.nameEn) == norm
                    || TextNormalizer.normalize($0.displayName()) == norm
            }) {
                return match.id
            }
            if let fuzzy = categories.first(where: {
                TextNormalizer.normalize($0.nameRu).contains(norm)
                    || TextNormalizer.normalize($0.nameEn).contains(norm)
                    || norm.contains(TextNormalizer.normalize($0.nameRu))
            }) {
                return fuzzy.id
            }
        }
        return CategoryMatcher.categories(for: type, in: categories).first?.id
            ?? categories.first?.id
            ?? "other"
    }

    private func resolveAccountId(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return AccountCatalog.primaryId(in: accounts) }
        if accounts.contains(where: { $0.id == trimmed && !$0.isArchived }) {
            return trimmed
        }
        let norm = TextNormalizer.normalize(trimmed)
        if let byName = accounts.first(where: {
            !$0.isArchived && TextNormalizer.normalize($0.name) == norm
        }) {
            return byName.id
        }
        return AccountCatalog.primaryId(in: accounts)
    }

    // MARK: - Helpers

    private func performDeleteAllData() {
        Task {
            // Leave/stop CKShare on the server before local wipe; abort wipe if leave fails (V3-P1-6).
            let left = await SharedBudgetService.shared.leaveOrStopSharing()
            guard left else {
                await MainActor.run {
                    deleteAllError = SharedBudgetService.shared.state?.lastError
                        ?? L10n.string("store.saveFailed")
                }
                return
            }
            await MainActor.run {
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
        }
    }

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

    /// CI: `-screenshotSettingsPath money` (with `-screenshotSheet settings`) opens a stack.
    /// `-screenshotSettingsPath spaces` opens the shared-budget sheet from Data.
    private func openScreenshotPathIfNeeded() {
        #if DEBUG
        guard let raw = UserDefaults.standard.string(forKey: "screenshotSettingsPath"),
              path.isEmpty
        else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            if raw == "spaces" {
                guard ProductFeatures.sharedBudgetEnabled else { return }
                path.append(SettingsHubDestination.data)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                    showSharedBudget = true
                }
                return
            }
            guard let destination = SettingsHubDestination(rawValue: raw) else { return }
            path.append(destination)
        }
        #endif
    }
}

private struct ExtraCurrenciesSettingsView: View {
    @ObservedObject private var enabled = EnabledCurrencies.shared
    @Environment(\.modelContext) private var modelContext
    @State private var showAdd = false

    private var sortedExtras: [AppCurrency] {
        enabled.extraEnabled.sorted {
            let left = AppCurrency.allCases.firstIndex(of: $0) ?? 0
            let right = AppCurrency.allCases.firstIndex(of: $1) ?? 0
            return left < right
        }
    }

    private var addable: [AppCurrency] {
        let visible = Set(enabled.pickerCurrencies)
        return EnabledCurrencies.additionalSupported.filter { !visible.contains($0) }
    }

    var body: some View {
        List {
            Section {
                ForEach(sortedExtras) { code in
                    HStack(spacing: 12) {
                        BynText(code.localizedTitle, style: .body)
                        Spacer(minLength: 0)
                        if enabled.canRemoveFromExtras(code) {
                            Button {
                                enabled.disableExtra(code)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L10n.string("settings.extraCurrencies.remove"))
                        }
                    }
                    .frame(minHeight: AppTheme.touchMin)
                }
                if !addable.isEmpty {
                    Button {
                        showAdd = true
                    } label: {
                        Label(L10n.string("settings.extraCurrencies.add"), systemImage: "plus")
                    }
                }
            } header: {
                L10n.text("settings.extraCurrencies.added")
            }
        }
        .metalListScreen()
        .navigationTitle(L10n.string("settings.extraCurrencies"))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("settings.extraCurrencies.stack")
        .sheet(isPresented: $showAdd) {
            NavigationStack {
                List {
                    ForEach(addable) { code in
                        Button {
                            enabled.enableExtra(code)
                            showAdd = false
                        } label: {
                            BynText(code.localizedTitle, style: .body)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .metalListScreen()
                .navigationTitle(L10n.string("settings.extraCurrencies.add"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.string("common.cancel")) { showAdd = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .onAppear {
            enabled.refreshFromLedger(context: modelContext)
        }
    }
}

/// Standard checkmark list for currency pickers.
private struct CurrencyPickerForm: View {
    let title: String
    @Binding var selection: AppCurrency
    @ObservedObject private var enabledCurrencies = EnabledCurrencies.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            ForEach(enabledCurrencies.pickerCurrencies) { code in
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
        .metalListScreen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
