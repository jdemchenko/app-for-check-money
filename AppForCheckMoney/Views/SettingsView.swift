import SwiftUI
import SwiftData
import UIKit

struct SettingsView: View {
    @ObservedObject private var currencySettings = CurrencySettings.shared
    @ObservedObject private var rates = ExchangeRateStore.shared
    @EnvironmentObject private var settings: AppSettingsStore
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \MoneyCategory.sortOrder) private var categories: [MoneyCategory]
    // Currency lists are heavy; default collapsed so first Settings paint stays light.
    @AppStorage("settings.section.displayCurrency.expanded") private var displayCurrencyExpanded = false
    @AppStorage("settings.section.entryCurrency.expanded") private var entryCurrencyExpanded = false
    @AppStorage("settings.section.budgets.expanded") private var budgetsExpanded = false
    @AppStorage("settings.section.documents.expanded") private var documentsExpanded = false

    @State private var showRecurring = false
    @State private var showLedger = false
    @State private var showApplePayGuide = false
    @State private var showOnboardingReplay = false
    @State private var showProfileEdit = false
    @State private var showAccount = false
    @State private var openDocument: AppDocument?
    @State private var budgetText: String = ""
    @State private var categoryBudgetTexts: [String: String] = [:]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.spaceSection) {
                    // Isolated so ProfileStore publishes do not rebuild currency/rates trees.
                    ProfileSettingsBlock(
                        showProfileEdit: $showProfileEdit,
                        showAccount: $showAccount
                    )

                    languageAndThemeBlock

                    SettingsDisclosureSection(
                        title: L10n.string("settings.displayCurrency"),
                        subtitle: L10n.string("settings.displayCurrencyHint"),
                        isExpanded: $displayCurrencyExpanded,
                        collapsedSummary: currencySettings.displayCurrency.settingsSummary,
                        collapsedSummaryUsesBynGlyph: true
                    ) {
                        currencyPicker(selection: $currencySettings.displayCurrency)
                    }

                    SettingsDisclosureSection(
                        title: L10n.string("settings.entryCurrency"),
                        subtitle: L10n.string("settings.entryCurrencyHint"),
                        isExpanded: $entryCurrencyExpanded,
                        collapsedSummary: currencySettings.entryCurrency.settingsSummary,
                        collapsedSummaryUsesBynGlyph: true
                    ) {
                        currencyPicker(selection: $currencySettings.entryCurrency)
                    }

                    SettingsDisclosureSection(
                        title: L10n.string("settings.budgetsSection"),
                        subtitle: L10n.string("settings.budgetsSectionHint"),
                        isExpanded: $budgetsExpanded
                    ) {
                        VStack(alignment: .leading, spacing: AppTheme.spaceGroup) {
                            budgetPanel
                            categoryBudgetPanel
                        }
                    }

                    documentsBlock

                    ledgerLinkBlock
                    reminderBlock
                    securityBlock
                    siriHintBlock
                    applePayBlock
                    recurringBlock
                    ratesBlock
                }
                .padding(.horizontal, AppTheme.pageInset)
                .padding(.vertical, AppTheme.spaceGroup)
            }
            .liquidScreen()
            .navigationTitle(L10n.string("settings.title"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
            .task {
                rates.refreshIfNeeded()
            }
            .onAppear {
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
            .checkMoneyAppearance(settings)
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
            .sheet(isPresented: $showProfileEdit) {
                ProfileEditView()
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .checkMoneyAppearance(settings)
            }
            .sheet(isPresented: $showAccount) {
                AccountView()
                    .presentationDetents([.large, .medium])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(AppTheme.radiusPanel)
                    .checkMoneyAppearance(settings)
            }
            .sheet(item: $openDocument) { doc in
                DocumentDetailView(document: doc)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .checkMoneyAppearance(settings)
            }
        }
    }

    // MARK: - About + Documents

    private var appVersionLine: String {
        let marketing = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "-"
        return String(format: L10n.string("about.versionFormat"), marketing, build)
    }

    private var developerWebsiteURL: URL {
        URL(string: "https://mellowapps.app")!
    }

    private var documentsBlock: some View {
        SettingsDisclosureSection(
            title: L10n.string("docs.section"),
            subtitle: L10n.string("docs.sectionHint"),
            isExpanded: $documentsExpanded,
            collapsedSummary: appVersionLine
        ) {
            VStack(alignment: .leading, spacing: 12) {
                GlassPanel(padding: 14, corner: AppTheme.cornerMedium) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L10n.string("about.appName"))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)

                        Text(appVersionLine)
                            .font(.subheadline)
                            .themeSecondary()

                        Text(L10n.string("about.developerLine"))
                            .font(.subheadline)
                            .themeSecondary()
                            .fixedSize(horizontal: false, vertical: true)

                        Link(destination: developerWebsiteURL) {
                            HStack(spacing: 8) {
                                Text(L10n.string("about.website"))
                                    .font(.subheadline.weight(.semibold))
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.up.right")
                                    .font(.caption.weight(.semibold))
                                    .themeTertiary()
                            }
                            .padding(.top, 2)
                            .contentShape(Rectangle())
                        }
                        .accessibilityHint(L10n.string("about.websiteHint"))
                    }
                }

                GlassPanel(padding: 8, corner: AppTheme.cornerMedium) {
                    VStack(spacing: 0) {
                        ForEach(AppDocument.allCases) { doc in
                            Button {
                                openDocument = doc
                            } label: {
                                HStack(spacing: 12) {
                                    Text(L10n.string(doc.titleKey))
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .themeTertiary()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 14)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if doc != AppDocument.allCases.last {
                                Divider().opacity(0.2).padding(.leading, 12)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Language + appearance

    private var languageAndThemeBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuietSectionLabel(text: L10n.string("settings.languageAndTheme"))
            Text(L10n.string("settings.languageAndThemeHint"))
                .font(.footnote)
                .themeTertiary()

            GlassPanel(padding: 8, corner: AppTheme.cornerMedium) {
                VStack(spacing: 0) {
                    SettingsMenuRow(
                        title: L10n.string("settings.language"),
                        selectionTitle: L10n.string(settings.preferredLanguage.titleKey),
                        selection: $settings.preferredLanguage,
                        options: AppLanguage.allCases,
                        optionTitle: { L10n.string($0.titleKey) }
                    )

                    Divider().opacity(0.2).padding(.leading, 12)

                    SettingsMenuRow(
                        title: L10n.string("settings.appearance"),
                        selectionTitle: L10n.string(settings.appearance.titleKey),
                        selection: $settings.appearance,
                        options: AppAppearance.allCases,
                        optionTitle: { L10n.string($0.titleKey) }
                    )
                }
            }

            // Temporary: Ivan will remove after launch polish.
            Button {
                // Full-screen cover on Settings (not only root overlay after dismiss)
                // so the multi-page v2 onboarding is always what she sees.
                showOnboardingReplay = true
            } label: {
                HStack {
                    Text(L10n.string("settings.showOnboarding"))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                        .themeTertiary()
                }
                .padding(14)
                .background { SettingsRowSurface() }
            }
            .buttonStyle(.plain)
            .fullScreenCover(isPresented: $showOnboardingReplay) {
                OnboardingView {
                    settings.onboardingDone = true
                    showOnboardingReplay = false
                }
                .environmentObject(settings)
            }
        }
    }

    // MARK: - Ledger / reminders / security / shortcuts / rates

    private var ledgerLinkBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuietSectionLabel(text: L10n.string("ledger.title"))
            Button {
                showLedger = true
            } label: {
                HStack {
                    Text(L10n.string("ledger.open"))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .themeTertiary()
                }
                .padding(14)
                .background { SettingsRowSurface() }
            }
            .buttonStyle(.plain)
        }
    }

    private var siriHintBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuietSectionLabel(text: L10n.string("siri.hint.title"))
            GlassPanel(padding: 14, corner: AppTheme.cornerMedium) {
                Text(L10n.string("siri.hint.body"))
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var applePayBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuietSectionLabel(text: L10n.string("applePay.title"))
            Text(L10n.string("applePay.body"))
                .font(.footnote)
                .themeSecondary()
            Text(L10n.string("applePay.walletNote"))
                .font(.caption2)
                .themeTertiary()

            GlassPanel(padding: 14, corner: AppTheme.cornerMedium) {
                VStack(alignment: .leading, spacing: 12) {
                    Button {
                        showApplePayGuide = true
                    } label: {
                        HStack {
                            Text(L10n.string("applePay.showSteps"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .themeTertiary()
                        }
                        .frame(minHeight: AppTheme.touchMin - 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Divider().opacity(0.2)

                    Button {
                        openShortcutsApp()
                    } label: {
                        HStack {
                            Text(L10n.string("applePay.openShortcuts"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.forward.app")
                                .font(.caption.weight(.semibold))
                                .themeTertiary()
                        }
                        .frame(minHeight: AppTheme.touchMin - 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .sheet(isPresented: $showApplePayGuide) {
                NavigationStack {
                    ApplePayGuideView()
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .checkMoneyAppearance(settings)
            }
        }
    }

    private func openShortcutsApp() {
        // Ready-made automation lives in Shortcuts; open the app so the user can
        // add Automation → Transaction → Record expense (Personal Team, no iCloud link host).
        guard let url = URL(string: "shortcuts://") else { return }
        UIApplication.shared.open(url)
    }

    private var budgetPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.string("budget.title"))
                .font(.subheadline.weight(.semibold))
            Text(L10n.string("budget.hint"))
                .font(.footnote)
                .themeTertiary()

            GlassPanel(padding: 14, corner: AppTheme.cornerMedium) {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle(L10n.string("budget.enabled"), isOn: $settings.budgetEnabled)

                    if settings.budgetEnabled {
                        TextField(L10n.string("budget.amount"), text: $budgetText)
                            .keyboardType(.decimalPad)
                            .glassField()
                            .onChange(of: budgetText) { _, newValue in
                                let normalized = newValue.replacingOccurrences(of: ",", with: ".")
                                if let value = Double(normalized), value > 0 {
                                    settings.budgetAmount = value
                                }
                            }

                        Text(L10n.string("field.currency"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        CurrencyChipPicker(selection: $settings.budgetCurrency)
                    }
                }
            }
        }
    }

    private var categoryBudgetPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.string("budget.categories"))
                .font(.subheadline.weight(.semibold))
            Text(L10n.string("budget.categoriesHint"))
                .font(.footnote)
                .themeTertiary()

            GlassPanel(padding: 14, corner: AppTheme.cornerMedium) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(categories.filter { $0.kind.matches(.expense) }, id: \.id) { cat in
                        HStack(spacing: 10) {
                            Text(cat.displayName())
                                .font(.subheadline)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            TextField(
                                L10n.string("budget.amount"),
                                text: Binding(
                                    get: { categoryBudgetTexts[cat.id] ?? "" },
                                    set: { newValue in
                                        categoryBudgetTexts[cat.id] = newValue
                                        let normalized = newValue
                                            .replacingOccurrences(of: ",", with: ".")
                                            .trimmingCharacters(in: .whitespaces)
                                        if normalized.isEmpty {
                                            settings.setCategoryBudget(nil, for: cat.id)
                                        } else if let value = Double(normalized), value > 0 {
                                            settings.setCategoryBudget(value, for: cat.id)
                                        }
                                    }
                                )
                            )
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 110)
                            .glassField()
                        }
                    }
                }
            }
        }
    }

    private var reminderBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuietSectionLabel(text: L10n.string("reminder.title"))
            Text(L10n.string("reminder.hint"))
                .font(.footnote)
                .themeTertiary()

            GlassPanel(padding: 14, corner: AppTheme.cornerMedium) {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle(L10n.string("reminder.enabled"), isOn: $settings.reminderEnabled)

                    if settings.reminderEnabled {
                        Stepper(
                            value: $settings.reminderHour,
                            in: 0...23
                        ) {
                            Text(
                                String(
                                    format: L10n.string("reminder.hourFormat"),
                                    settings.reminderHour
                                )
                            )
                            .font(.subheadline)
                        }
                    }

                    Toggle(L10n.string("limit.noticesEnabled"), isOn: $settings.limitNoticesEnabled)
                        .onChange(of: settings.limitNoticesEnabled) { _, enabled in
                            guard enabled else { return }
                            Task { @MainActor in
                                let granted = await ReminderService.requestAuthorization()
                                if !granted {
                                    settings.reminderDeniedBanner = true
                                }
                            }
                        }

                    if settings.reminderDeniedBanner {
                        Text(L10n.string("reminder.denied"))
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Text(L10n.string("limit.permissionDenied"))
                            .font(.caption)
                            .foregroundStyle(.orange)
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            Link(L10n.string("limit.openSystemSettings"), destination: url)
                                .font(.caption.weight(.semibold))
                        }
                    }
                }
            }
        }
    }

    private var securityBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuietSectionLabel(text: L10n.string("lock.title"))
            Text(L10n.string("lock.hint"))
                .font(.footnote)
                .themeTertiary()

            GlassPanel(padding: 14, corner: AppTheme.cornerMedium) {
                Toggle(AppLockService.biometryLabel, isOn: $settings.lockEnabled)
            }
        }
    }

    private var recurringBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuietSectionLabel(text: L10n.string("recurring.title"))
            Button {
                showRecurring = true
            } label: {
                HStack {
                    Text(L10n.string("recurring.manage"))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .themeTertiary()
                }
                .padding(14)
                .background {
                    SettingsRowSurface()
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var ratesBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuietSectionLabel(text: L10n.string("settings.ratesTitle"))

            GlassPanel(padding: 14, corner: AppTheme.cornerMedium) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            BynText(rateLine(code: .usd), style: .footnote, monospacedDigit: true)
                            BynText(rateLine(code: .eur), style: .footnote, monospacedDigit: true)
                            BynText(rateLine(code: .gbp), style: .footnote, monospacedDigit: true)
                            BynText(rateLine(code: .rub), style: .footnote, monospacedDigit: true)
                        }
                        .foregroundStyle(.secondary)

                        Spacer(minLength: 8)

                        Button {
                            Task { await rates.refresh(force: true) }
                        } label: {
                            if rates.isRefreshing {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L10n.string("settings.ratesRefresh"))
                    }

                    Text(rates.ratesFootnote)
                        .font(.caption2)
                        .themeTertiary()
                }
            }
        }
    }

    private func rateLine(code: AppCurrency) -> String {
        let value = rates.bynPerUnit[code] ?? ExchangeRateStore.staticBynPerUnit[code] ?? 0
        let formatted = String(format: "%.4g", value)
        return "1 \(code.code) = \(formatted) BYN"
    }

    private func currencyPicker(selection: Binding<AppCurrency>) -> some View {
        GlassPanel(padding: 8, corner: AppTheme.cornerMedium) {
            VStack(spacing: 0) {
                ForEach(AppCurrency.allCases) { code in
                    Button {
                        selection.wrappedValue = code
                    } label: {
                        HStack(spacing: 12) {
                            BynText(code.displaySymbol, style: .body, weight: .semibold, design: .monospaced)
                                .frame(width: 36, alignment: .leading)
                                .foregroundStyle(.secondary)
                            BynText(code.localizedTitle, style: .body)
                                .foregroundStyle(.primary)
                            Spacer(minLength: 0)
                            if selection.wrappedValue == code {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if code != AppCurrency.allCases.last {
                        Divider().opacity(0.2).padding(.leading, 48)
                    }
                }
            }
        }
    }
}

/// Owns `ProfileStore` observation so avatar load/save does not rebuild all of Settings.
private struct ProfileSettingsBlock: View {
    @Binding var showProfileEdit: Bool
    @Binding var showAccount: Bool
    @ObservedObject private var profile = ProfileStore.shared
    @ObservedObject private var account = AccountStore.shared
    @AppStorage("settings.section.profile.expanded") private var profileExpanded = true

    var body: some View {
        SettingsDisclosureSection(
            title: L10n.string("profile.section"),
            subtitle: L10n.string("profile.sectionHint"),
            isExpanded: $profileExpanded,
            collapsedSummary: profile.resolvedDisplayName,
            leading: { ProfileAvatarView(size: 40) }
        ) {
            Button {
                showProfileEdit = true
            } label: {
                HStack(spacing: 14) {
                    ProfileAvatarView(size: 52)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.resolvedDisplayName)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(L10n.string("profile.edit.row"))
                            .font(.caption)
                            .themeTertiary()
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .themeTertiary()
                }
                .padding(AppTheme.spaceItem)
                .frame(minHeight: AppTheme.touchMin)
                .background { SettingsRowSurface() }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.string("profile.edit.title"))

            // Sign in with Apple lives in AccountView — reachable from Home guest banner
            // and explicitly from Settings (TestFlight users often skip the Home strip).
            Button {
                showAccount = true
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: account.state == .signedIn ? "person.crop.circle.badge.checkmark" : "apple.logo")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 28, alignment: .center)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(
                            account.state == .signedIn
                                ? L10n.string("account.settings.rowSignedIn")
                                : L10n.string("account.settings.rowSignIn")
                        )
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        Text(
                            account.state == .signedIn
                                ? L10n.string("account.settings.rowSignedInHint")
                                : L10n.string("account.settings.rowSignInHint")
                        )
                        .font(.caption)
                        .themeTertiary()
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .themeTertiary()
                }
                .padding(AppTheme.spaceItem)
                .frame(minHeight: AppTheme.touchMin)
                .background { SettingsRowSurface() }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                account.state == .signedIn
                    ? L10n.string("account.settings.rowSignedIn")
                    : L10n.string("account.signIn.apple")
            )
        }
    }
}

private struct SettingsRowSurface: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        AppTheme.continuousRect(AppTheme.cornerMedium)
            .fill(
                scheme == .dark
                    ? AnyShapeStyle(.ultraThinMaterial)
                    : AnyShapeStyle(Color.white.opacity(0.94))
            )
            .overlay {
                if scheme != .dark {
                    AppTheme.continuousRect(AppTheme.cornerMedium)
                        .strokeBorder(AppTheme.hairline(scheme), lineWidth: AppTheme.borderWidth)
                }
            }
    }
}
