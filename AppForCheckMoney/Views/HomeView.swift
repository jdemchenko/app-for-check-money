import SwiftUI
import SwiftData
import UIKit
import CoreText

struct HomeView: View {
    @Binding var selectedTab: AppTab

    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.launchHomePulseToken) private var launchHomePulseToken
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.scenePhase) private var scenePhase
    /// Hero money scales with Dynamic Type; BYN glyph stays on the attributed run.
    @ScaledMetric(relativeTo: .largeTitle) private var balanceSize: CGFloat = 48
    @Query(sort: \MoneyTransaction.createdAt, order: .reverse)
    private var transactions: [MoneyTransaction]
    @Query(sort: \MoneyCategory.sortOrder)
    private var categories: [MoneyCategory]

    @ObservedObject private var currencySettings = CurrencySettings.shared
    @EnvironmentObject private var settings: AppSettingsStore
    @StateObject private var speech = SpeechRecognizer()
    @State private var pendingDraft: VoiceDraft?
    @State private var pendingBatch: [VoiceDraft]?
    @State private var pendingBatchPhrase: String = ""
    @State private var pendingRecurring: VoiceDraft?
    @State private var overrideCategoryId: String?
    @State private var overrideAccountId: String?
    @State private var overrideToAccountId: String?
    @State private var statusMessage: String?
    @State private var showStatus = false
    @State private var showManualAdd = false
    @State private var showSettings = false
    @State private var showLedger = false
    @State private var showSharedBudget = false
    @State private var micSession = MicHoldSession()
    @Query(sort: \MoneyAccount.sortOrder) private var accounts: [MoneyAccount]
    @ObservedObject private var sharedBudget = SharedBudgetService.shared
    /// Soft day-total / category % after save (DeepSeek-style, no toast).
    @State private var quietFeedback: String?
    @State private var quietFeedbackTask: Task<Void, Never>?
    /// Last auto-saved single voice expense - toast offers Отменить / Переместить.
    @State private var undoTxId: String?
    /// Last auto-saved shared CloudKit txn id (toast move/undo).
    @State private var undoSharedTxId: String?
    /// Snapshot used when moving a shared voice save back to personal.
    @State private var undoSharedSnapshot: SharedVoiceMoveSnapshot?
    @ObservedObject private var incoming = IncomingDraftStore.shared
    /// One-shot hero reveal / mic pulse after first-install LaunchWow handoff only.
    @State private var balanceReveal: Double = 1
    @State private var displayedBalance: Double = 0
    @State private var balanceBlur: CGFloat = 0
    @State private var micLaunchPulse = false
    @State private var heroAppeared = false
    /// True only during the launch count-up; later balance changes roll digits instead.
    @State private var heroCounting = false
    /// Row that just landed in Recent; glows briefly, then settles.
    @State private var justSavedId: String?
    @State private var editingTransaction: MoneyTransaction?
    /// Soft under-budget cue — once per process, not confetti spam.
    @State private var budgetCelebrateShown = false
    @State private var budgetUnderGlow = false
    /// Last voice destination: personal ledger vs shared budget (when active).
    @AppStorage(VoiceLedgerDestination.prefersSharedKey) private var voicePrefersShared = false

    private var displayCurrency: AppCurrency { currencySettings.displayCurrency }

    private var sharedBudgetActive: Bool {
        ProductFeatures.sharedBudgetEnabled && sharedBudget.state?.isConfiguredForHome == true
    }

    /// Home voice / move-to-shared only after the share is active (audit S4) — not ready/inviting.
    private var sharedBudgetMutable: Bool {
        ProductFeatures.sharedBudgetEnabled && sharedBudget.state?.isConfiguredForHome == true
    }

    private var sharedVoiceAccounts: [SharedBudgetAccount] {
        sharedBudget.state?.accounts ?? []
    }

    /// Every Home total from one pass over the ledger. `body` builds it once per update;
    /// summing through separate filtered computed properties walked all SwiftData rows
    /// about ten times per render.
    private struct HomeSummary {
        var income = 0.0
        var expense = 0.0
        var todayExpense = 0.0
        /// Month expenses in the budget currency, total and per budgeted category.
        var budgetSpent = 0.0
        var categorySpent: [String: Double] = [:]
        /// Sum of accounts flagged «include in Home», in display currency.
        var balance = 0.0
        /// Month cashflow (income − expense) in display currency.
        var monthCashflow: Double { income - expense }
    }

    private func makeSummary() -> HomeSummary {
        let cal = Calendar.current
        let now = Date.now
        let todayStart = cal.startOfDay(for: now)
        var month: ClosedRange<Date>?
        if let start = cal.date(from: cal.dateComponents([.year, .month], from: now)),
           let end = cal.date(byAdding: DateComponents(month: 1, day: -1), to: start) {
            let endOfDay = cal.date(bySettingHour: 23, minute: 59, second: 59, of: end) ?? end
            if start <= endOfDay { month = start...endOfDay }
        }
        let display = displayCurrency
        let budgetCurrency = settings.budgetCurrency
        let budgetedIds = Set(settings.categoryBudgets.keys)
        // Same account filter as include-in-Home ledger totals.
        let homeAccounts = accounts.filter { !$0.isArchived && $0.includeInHome }
        let homeById = Dictionary(uniqueKeysWithValues: homeAccounts.map { ($0.id, $0) })
        var signedByAccount: [String: Double] = [:]
        var summary = HomeSummary()
        for tx in transactions {
            // All-time signed sum per Home account (avoids a second A·T AccountLedger walk).
            let accountKey = tx.accountId.isEmpty ? AccountIDs.cashBYN : tx.accountId
            if let account = homeById[accountKey] {
                signedByAccount[accountKey, default: 0] += CurrencyConverter.convert(
                    tx.signedAmount,
                    from: tx.currency,
                    to: account.currency
                )
            }
            let date = tx.date
            let type = tx.type
            if type == .expense, date >= todayStart, !tx.isLedgerTransfer {
                summary.todayExpense += tx.amountIn(display)
            }
            guard month?.contains(date) ?? true else { continue }
            // Goal / debt / account transfers stay out of month cashflow and budget (NEW-P1-18).
            guard !tx.isLedgerTransfer else { continue }
            switch type {
            case .income:
                summary.income += tx.amountIn(display)
            case .expense:
                summary.expense += tx.amountIn(display)
                let inBudget = tx.amountIn(budgetCurrency)
                summary.budgetSpent += inBudget
                let categoryId = tx.categoryId
                if budgetedIds.contains(categoryId) {
                    summary.categorySpent[categoryId, default: 0] += inBudget
                }
            }
        }
        var balance = 0.0
        for account in homeAccounts {
            let native = ((account.openingBalance + (signedByAccount[account.id] ?? 0)) * 100).rounded() / 100
            let converted = CurrencyConverter.convert(native, from: account.currency, to: display)
            balance += (converted * 100).rounded() / 100
        }
        summary.balance = balance
        return summary
    }

    private var recent: [MoneyTransaction] {
        Array(transactions.prefix(6))
    }

    private func category(for tx: MoneyTransaction) -> MoneyCategory? {
        categories.first { $0.id == tx.categoryId }
    }

    var body: some View {
        let summary = makeSummary()
        NavigationStack {
            ScrollView {
                VStack(spacing: AppTheme.spaceSection) {
                    // First viewport: metal header (navbar + balance) + one CTA (hold-to-talk).
                    homeHeader(summary)
                    quickMic
                        .frame(maxWidth: .infinity)
                    if let quietFeedback {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            ExpandableText(text: quietFeedback, collapsedLines: 2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if undoTxId != nil || undoSharedTxId != nil {
                                HStack(spacing: 12) {
                                    if sharedBudgetMutable, undoTxId != nil {
                                        Button(L10n.string("voice.moveToShared")) {
                                            Task { await moveLastVoiceSaveToShared() }
                                        }
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppTheme.accent)
                                        .frame(minHeight: AppTheme.touchMin)
                                        .accessibilityLabel(L10n.string("voice.moveToShared"))
                                    }
                                    if ProductFeatures.sharedBudgetEnabled, undoSharedTxId != nil {
                                        Button(L10n.string("voice.moveToPersonal")) {
                                            Task { await moveLastSharedVoiceSaveToPersonal() }
                                        }
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppTheme.accent)
                                        .frame(minHeight: AppTheme.touchMin)
                                        .accessibilityLabel(L10n.string("voice.moveToPersonal"))
                                    }
                                    Button(L10n.string("common.undo")) {
                                        Task { await undoLastVoiceSave() }
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.accent)
                                    .frame(minHeight: AppTheme.touchMin)
                                    .accessibilityLabel(L10n.string("common.undo"))
                                }
                            }
                        }
                        .padding(.horizontal, 4)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    secondaryGlance(summary)
                    recentBlock
                }
                .animation(AppTheme.springFluid, value: quietFeedback)
                .padding(.horizontal, AppTheme.pageInset)
                #if DEBUG
                .offset(y: Self.screenshotOverscroll)
                #endif
            }
            // Metal sheen holds still while the list moves, so no sheen layer redraws mid-scroll.
            .onScrollPhaseChange { _, phase in
                MetalTiltMotion.shared.setScrolling(phase.isScrolling)
            }
            .onDisappear { MetalTiltMotion.shared.setScrolling(false) }
            // Pinned over the scroll: the header row reserves their slot, content slides under.
            .overlay(alignment: .topTrailing) {
                homeActions
                    .padding(.trailing, AppTheme.pageInset - 4)
            }
            .liquidScreen()
            // Own navbar row inside the metal header (scroll content starts below the
            // status bar / Dynamic Island safe area), so the system bar is hidden here.
            .navigationTitle("")
            .toolbar(.hidden, for: .navigationBar)
            // No system soft edge here: it dimmed a dark band over the plate while dragging.
            .homeTopScrollEdge()
            .onAppear(perform: handleHomeAppear)
            .sheet(item: pendingDraftBox) { box in
                confirmDraftSheet(for: box)
            }
            .sheet(isPresented: $showManualAdd) {
                NavigationStack {
                    AddTransactionView(embeddedInSheet: true)
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(AppTheme.radiusPanel)
            }
            // Full screen (not a detent sheet): hub + searchable Form should not
            // fight swipe-to-dismiss, and the metal canvas must cover the home
            // indicator without a see-through strip over Home.
            .fullScreenCover(isPresented: $showSettings) {
                SettingsView()
                    .environmentObject(settings)
                    .checkMoneyAppearance(settings)
            }
            .sheet(isPresented: $showLedger) {
                LedgerHubView()
                    .presentationDetents([.large, .medium])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(AppTheme.radiusPanel)
                    .checkMoneyAppearance(settings)
            }
            .sheet(isPresented: $showSharedBudget) {
                SpacesView()
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(AppTheme.radiusPanel)
                    .checkMoneyAppearance(settings)
            }
            .alert(L10n.string("app.name"), isPresented: $showStatus) {
                Button(L10n.string("common.ok"), role: .cancel) {}
            } message: {
                Text(statusMessage ?? "")
            }
            .overlay {
                if let batch = pendingBatch {
                    batchConfirmOverlay(batch)
                } else if let recurring = pendingRecurring {
                    recurringConfirmOverlay(recurring)
                }
            }
            .animation(AppTheme.springFluid, value: pendingBatch?.count)
            .animation(AppTheme.springFluid, value: pendingRecurring?.rawText)
            .onChange(of: incoming.pendingText) { _, _ in
                consumeIncomingDraft()
            }
            .onAppear {
                consumeIncomingDraft()
                consumeWidgetQuickAction()
                if !heroAppeared, launchHomePulseToken == 0 {
                    displayedBalance = summary.balance
                    balanceBlur = 0
                    balanceReveal = 1
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                consumeWidgetQuickAction()
                speech.recoverStaleFailedStatus()
                // Audio prewarm is coalesced on scenePhase `.active` (same foreground window).
            }
            .onReceive(NotificationCenter.default.publisher(for: .checkMoneyDidUnlock)) { _ in
                // Face ID unlock: pending Control Center / Action Button action survived lock.
                consumeIncomingDraft()
                consumeWidgetQuickAction()
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background:
                    // Control Center / app switcher only go `.inactive` — keep the hold alive.
                    abandonMicForBackground()
                case .active:
                    speech.recoverStaleFailedStatus()
                    // Recheck Music / Spotify and pick light vs full prewarm (once per foreground).
                    speech.prewarmAudioPath()
                    if micSession.isActive, !speech.isListening, !speech.isFinishingReleaseTail {
                        micSession.reset()
                    }
                case .inactive:
                    break
                @unknown default:
                    break
                }
            }
            .onChange(of: launchHomePulseToken) { _, token in
                guard token > 0 else { return }
                runHeroReveal(to: summary.balance)
            }
            .onChange(of: summary.balance) { _, newValue in
                guard !reduceMotion else {
                    displayedBalance = newValue
                    return
                }
                withAnimation(heroCounting ? AppTheme.springFluid : AppTheme.springSnappy) {
                    displayedBalance = newValue
                }
            }
            .sheet(item: $editingTransaction) { tx in
                EditTransactionView(transaction: tx)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(AppTheme.radiusPanel)
                    .checkMoneyAppearance(settings)
            }
            .id(currencySettings.displayCurrency.rawValue)
        }
    }

    /// Count-up + blur→sharp + one mic glass pulse (cold handoff or return open).
    private func runHeroReveal(to targetBalance: Double) {
        heroAppeared = true
        if reduceMotion {
            displayedBalance = targetBalance
            balanceBlur = 0
            balanceReveal = 1
            micLaunchPulse = false
            return
        }
        heroCounting = true
        displayedBalance = 0
        balanceBlur = 12
        balanceReveal = 0.4
        micLaunchPulse = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
            heroCounting = false
        }
        withAnimation(AppTheme.springFluid) {
            displayedBalance = targetBalance
            balanceBlur = 0
            balanceReveal = 1
        }
        withAnimation(AppTheme.springPress) {
            micLaunchPulse = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
            withAnimation(AppTheme.springFluid) {
                micLaunchPulse = false
            }
        }
    }

    @ViewBuilder
    private func batchConfirmOverlay(_ batch: [VoiceDraft]) -> some View {
        VoiceBatchConfirmView(
            phrase: pendingBatchPhrase.isEmpty
                ? batch.map(\.rawText).joined(separator: " · ")
                : pendingBatchPhrase,
            drafts: batch,
            categories: categories,
            accounts: accounts,
            displayCurrency: displayCurrency,
            entryCurrency: currencySettings.entryCurrency,
            sharedActive: sharedBudgetMutable,
            sharedAccounts: sharedVoiceAccounts,
            onConfirm: { resolved in saveBatch(resolved) },
            onCancel: {
                pendingBatch = nil
                pendingBatchPhrase = ""
            }
        )
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
        .zIndex(10)
    }

    @ViewBuilder
    private func recurringConfirmOverlay(_ draft: VoiceDraft) -> some View {
        let amount = MoneyFormat.currency(
            draft.amount ?? 0,
            code: draft.currency ?? currencySettings.entryCurrency
        )
        let freq = draft.frequency?.title ?? L10n.string("recurring.monthly")
        let cat = categories.first { $0.id == draft.categoryId }?.displayName() ?? "-"
        let detail = [amount, freq, cat, draft.note].filter { !$0.isEmpty }.joined(separator: " · ")

        AppConfirmationDialog(
            title: L10n.string("voice.recurringTitle"),
            message: detail,
            confirmTitle: L10n.string("voice.recurringSave"),
            confirmDestructive: false,
            onConfirm: { saveRecurring(draft) },
            onCancel: { pendingRecurring = nil }
        )
    }

    // MARK: - Sections

    /// Metal header: navbar row (mark + 3 glass buttons), then balance below it.
    /// The plate is a decorative background; it never takes touches.
    private func homeHeader(_ summary: HomeSummary) -> some View {
        let balance = summary.balance
        let monthCashflow = summary.monthCashflow
        // No extra gap under the navbar: the BYN glyph font already adds tall line ascent.
        return VStack(alignment: .leading, spacing: 0) {
            homeNavBar(balance: balance)

            AnimatedCurrencyLabel(
                amount: displayedBalance,
                code: displayCurrency,
                size: balanceSize,
                countsUp: heroCounting
            )
                .foregroundStyle(.primary)
                .contentTransition(
                    reduceMotion || heroCounting ? .identity : .numericText(value: displayedBalance)
                )
                .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.72 : 0.5)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .blur(radius: balanceBlur)
                .opacity(balanceReveal)
                .offset(y: (1 - balanceReveal) * 10)
                .accessibilityLabel(L10n.string("a11y.balance"))
                .accessibilityValue(MoneyFormat.spoken(balance, code: displayCurrency))
                .accessibilityAddTraits(.isHeader)
                .accessibilitySortPriority(100)
                .accessibilityInputLabels([
                    L10n.string("a11y.balance"),
                    L10n.string("a11y.voice.balance"),
                ])

            BynText(
                L10n.string("home.monthCashflow")
                    + ": "
                    + monthCashflowLabel(monthCashflow, code: displayCurrency),
                style: .subheadline
            )
            .themeTertiary()
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .padding(.top, AppTheme.spaceTight)
            .accessibilityLabel(
                L10n.string("home.monthCashflow") + ", " + MoneyFormat.spoken(monthCashflow, code: displayCurrency)
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, AppTheme.spaceGroup)
        .background(alignment: .bottom) {
            // Bleeds to the screen edges and up under the status bar / Dynamic Island,
            // so pull-to-bounce never reveals a gap above the plate.
            MetalHeaderPlate(bleed: Self.plateBleed)
                .padding(.horizontal, -AppTheme.pageInset)
                .padding(.top, -Self.plateBleed)
        }
    }

    #if DEBUG
    /// CI screenshots: `-screenshotOverscroll 320` shows Home as if pulled down by that many points.
    private static var screenshotOverscroll: CGFloat {
        CGFloat(UserDefaults.standard.double(forKey: "screenshotOverscroll"))
    }
    #endif

    /// Plate height laid out above the header: status bar plus any pull-down bounce.
    private static let plateBleed: CGFloat = 1600

    private func homeNavBar(balance: Double) -> some View {
        HStack(spacing: AppTheme.spaceTight) {
            BrandMark(size: 30)
            Spacer(minLength: 0)
        }
        .frame(minHeight: AppTheme.touchMin)
        // Mark's ink starts where the balance digits' ink starts, not at the text frame.
        .padding(.leading, BalanceInk.leadingInset(
            MoneyFormat.currency(balance, code: displayCurrency),
            size: balanceSize,
            rightToLeft: layoutDirection == .rightToLeft
        ))
    }

    private var homeActions: some View {
        HStack(spacing: AppTheme.spaceTight) {
            GlassCircleButton(
                systemImage: "briefcase",
                label: L10n.string("ledger.title")
            ) {
                showLedger = true
            }
            GlassCircleButton(
                systemImage: "gearshape",
                label: L10n.string("settings.title")
            ) {
                showSettings = true
            }
            GlassCircleButton(
                systemImage: "plus",
                label: L10n.string("home.addExpense")
            ) {
                showManualAdd = true
            }
        }
        .frame(minHeight: AppTheme.touchMin)
    }

    /// Below-fold glance: income/expense, today, budgets — one quiet panel, not hero clutter.
    private func secondaryGlance(_ summary: HomeSummary) -> some View {
        let income = summary.income
        let expense = summary.expense
        let todayExpense = summary.todayExpense
        let categoryRows = activeCategoryBudgetRows(summary)
        return Group {
            VStack(alignment: .leading, spacing: AppTheme.spaceItem) {
                HStack(spacing: 20) {
                    Label {
                        BynText(MoneyFormat.currency(income, code: displayCurrency), style: .subheadline, weight: .medium, monospacedDigit: true)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    } icon: {
                        Image(systemName: AppTheme.moneyKindSymbol(isIncome: true))
                    }
                    .foregroundStyle(
                        AppTheme.moneyInk(isIncome: true, differentiateWithoutColor: differentiateWithoutColor)
                    )
                    .accessibilityLabel(
                        CurrencyAmountFormat.plainifying(
                            L10n.string("a11y.income") + " " + MoneyFormat.spoken(income, code: displayCurrency)
                        )
                    )

                    Label {
                        BynText(MoneyFormat.currency(expense, code: displayCurrency), style: .subheadline, weight: .medium, monospacedDigit: true)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    } icon: {
                        Image(systemName: AppTheme.moneyKindSymbol(isIncome: false))
                    }
                    .foregroundStyle(
                        AppTheme.moneyInk(isIncome: false, differentiateWithoutColor: differentiateWithoutColor)
                    )
                    .accessibilityLabel(
                        CurrencyAmountFormat.plainifying(
                            L10n.string("a11y.expense") + " " + MoneyFormat.spoken(expense, code: displayCurrency)
                        )
                    )

                    Spacer(minLength: 0)
                }
                .font(.footnote)

                if todayExpense > 0 {
                    HStack {
                        L10n.text("home.today")
                            .font(.caption.weight(.medium))
                            .themeSecondary()
                        Spacer(minLength: 8)
                        BynText("−" + MoneyFormat.currency(todayExpense, code: displayCurrency), style: .caption, weight: .semibold, monospacedDigit: true)
                            .foregroundStyle(
                                AppTheme.moneyInk(isIncome: false, differentiateWithoutColor: differentiateWithoutColor)
                            )
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .accessibilityElement(children: .combine)
                }

                if settings.budgetEnabled, settings.budgetAmount > 0 {
                    let spent = summary.budgetSpent
                    let limit = settings.budgetAmount
                    let progress = min(1, max(0, spent / limit))
                    let overPlan = progress >= 1
                    let calm = settings.calmModeEnabled
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            L10n.text("budget.title")
                                .font(.caption.weight(.medium))
                                .themeSecondary()
                            Spacer(minLength: 8)
                            BynText(
                                MoneyFormat.currency(spent, code: settings.budgetCurrency)
                                    + " / "
                                    + MoneyFormat.currency(limit, code: settings.budgetCurrency)
                            , style: .caption, weight: .semibold, monospacedDigit: true)
                            .foregroundStyle(
                                overPlan
                                    ? CalmTone.overPlanInk(
                                        calm: calm,
                                        differentiateWithoutColor: differentiateWithoutColor,
                                        colorScheme: colorScheme
                                    )
                                    : AppTheme.labelSecondary(colorScheme)
                            )
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                AppTheme.continuousRect(3)
                                    .fill(AppTheme.trackFill(colorScheme))
                                AppTheme.continuousRect(3)
                                    .fill(
                                        overPlan
                                            ? CalmTone.overPlanTrack(
                                                calm: calm,
                                                differentiateWithoutColor: differentiateWithoutColor,
                                                colorScheme: colorScheme
                                            )
                                            : AppTheme.trackValue(
                                                colorScheme,
                                                emphasized: false,
                                                differentiateWithoutColor: differentiateWithoutColor
                                            )
                                    )
                                    .overlay {
                                        if overPlan, differentiateWithoutColor {
                                            QuietTrackHatch()
                                                .clipShape(AppTheme.continuousRect(3))
                                        }
                                    }
                                    .frame(width: max(4, geo.size.width * progress))
                            }
                        }
                        .frame(height: 4)
                        .clipShape(AppTheme.continuousRect(3))
                        .accessibilityLabel(L10n.string("budget.title"))
                        .accessibilityValue("\(Int((progress * 100).rounded()))%")
                        if overPlan {
                            L10n.verbatim(L10n.string(calm ? "budget.calm.overHint" : "budget.overHint"))
                                .font(.caption2)
                                .themeTertiary()
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("budget.overHint")
                        }
                    }
                }

                if ProductFeatures.sharedBudgetEnabled, let share = sharedBudget.state, share.isConfiguredForHome {
                    Button {
                        showSharedBudget = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "person.2.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.accent)
                                .accessibilityHidden(true)
                            Text(share.name)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            BynText(
                                MoneyFormat.currency(share.balance, code: share.currency),
                                style: .caption,
                                weight: .semibold,
                                monospacedDigit: true
                            )
                            .foregroundStyle(
                                AppTheme.moneyInk(
                                    isIncome: share.balance >= 0,
                                    differentiateWithoutColor: differentiateWithoutColor
                                )
                            )
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        }
                        .frame(minHeight: AppTheme.touchMin - 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home.sharedBudget")
                    .accessibilityLabel(L10n.string("share.title"))
                    .accessibilityValue(
                        "\(share.name), \(MoneyFormat.spoken(share.balance, code: share.currency))"
                    )
                }

                if !categoryRows.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        L10n.text("budget.categories")
                            .font(.caption.weight(.medium))
                            .themeSecondary()
                        ForEach(categoryRows.prefix(3), id: \.id) { row in
                            HStack {
                                Text(row.name)
                                    .font(.caption)
                                    .themeSecondary()
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                BynText(
                                    MoneyFormat.currency(row.spent, code: settings.budgetCurrency)
                                        + " / "
                                        + MoneyFormat.currency(row.limit, code: settings.budgetCurrency)
                                , style: .caption, weight: .semibold, monospacedDigit: true)
                                .foregroundStyle(
                                    row.progress >= 1
                                        ? CalmTone.overPlanInk(
                                            calm: settings.calmModeEnabled,
                                            differentiateWithoutColor: differentiateWithoutColor,
                                            colorScheme: colorScheme
                                        )
                                        : AppTheme.labelSecondary(colorScheme)
                                )
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    AppTheme.continuousRect(2)
                                        .fill(AppTheme.trackFill(colorScheme))
                                    AppTheme.continuousRect(2)
                                        .fill(
                                            row.progress >= 1
                                                ? CalmTone.overPlanTrack(
                                                    calm: settings.calmModeEnabled,
                                                    differentiateWithoutColor: differentiateWithoutColor,
                                                    colorScheme: colorScheme
                                                )
                                                : AppTheme.trackValue(
                                                    colorScheme,
                                                    emphasized: false,
                                                    differentiateWithoutColor: differentiateWithoutColor
                                                )
                                        )
                                        .overlay {
                                            if row.progress >= 1, differentiateWithoutColor {
                                                QuietTrackHatch()
                                                    .clipShape(AppTheme.continuousRect(2))
                                            }
                                        }
                                        .frame(width: max(4, geo.size.width * row.progress))
                                }
                            }
                            .frame(height: 3)
                            .clipShape(AppTheme.continuousRect(2))
                        }
                    }
                }
            }
            .padding(16)
        }
        .background {
            GlassCardBackground(corner: AppTheme.radiusGroup)
        }
        .overlay {
            AppTheme.continuousRect(AppTheme.radiusGroup)
                .strokeBorder(
                    AppTheme.income.opacity(budgetUnderGlow ? 0.45 : 0),
                    lineWidth: AppTheme.borderWidth
                )
                .animation(AppTheme.springFluid, value: budgetUnderGlow)
                .allowsHitTesting(false)
        }
    }

    private struct CategoryBudgetRow {
        let id: String
        let name: String
        let spent: Double
        let limit: Double
        var progress: Double { min(1, max(0, spent / max(limit, 0.0001))) }
    }

    private func activeCategoryBudgetRows(_ summary: HomeSummary) -> [CategoryBudgetRow] {
        settings.categoryBudgets.keys.compactMap { id -> CategoryBudgetRow? in
            guard let limit = settings.categoryBudget(for: id) else { return nil }
            let cat = categories.first { $0.id == id }
            return CategoryBudgetRow(
                id: id,
                name: cat?.displayName() ?? L10n.string("category.unknown"),
                spent: summary.categorySpent[id] ?? 0,
                limit: limit
            )
        }
        .sorted { $0.progress > $1.progress }
    }

    /// Hold to talk — the single primary CTA in the first viewport.
    /// `.failed` must not freeze the button: interruptions used to leave failed + locked UI.
    private var micGestureDisabled: Bool {
        switch speech.status {
        case .unavailable, .requestingPermission:
            return true
        default:
            return false
        }
    }

    private var isRequestingMicPermission: Bool {
        if case .requestingPermission = speech.status { return true }
        return false
    }

    private var micTitle: String {
        if isRequestingMicPermission { return L10n.string("voice.requestingPermission") }
        if micSession.isLocked { return L10n.string("voice.locked") }
        if speech.isListening { return L10n.string("voice.listening") }
        return L10n.string("home.quickEntry")
    }

    /// Only live session lines (permission / holding / locked). Idle coach copy lives in onboarding.
    private var micSubtitle: String? {
        if isRequestingMicPermission { return L10n.string("voice.requestingPermissionHint") }
        if micSession.isLocked { return L10n.string("home.quickEntryLocked") }
        if speech.isListening { return L10n.string("home.quickEntryStop") }
        return nil
    }

    private var quickMic: some View {
        VStack(spacing: 12) {
            HoldToTalkMicControl(
                session: $micSession,
                disabled: micGestureDisabled,
                listening: speech.isListening,
                pulse: micLaunchPulse,
                onEvent: handleMicSessionEvent
            ) {
                Image(systemName: micGlyphName)
                    .font(.system(size: 34, weight: .medium))
                    .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                    .symbolEffect(
                        .pulse,
                        isActive: speech.isListening && !micSession.isLocked && !reduceMotion
                    )
                    .quietInteractiveGlassCircle(listening: speech.isListening || micLaunchPulse || micSession.isLocked)
                    .animation(reduceMotion ? nil : AppTheme.springSnappy, value: speech.isListening)
                    .animation(reduceMotion ? nil : AppTheme.springSnappy, value: micLaunchPulse)
                    .animation(reduceMotion ? nil : AppTheme.springSnappy, value: isRequestingMicPermission)
                    .animation(reduceMotion ? nil : AppTheme.springSnappy, value: micSession.isLocked)
                    .frame(minWidth: AppTheme.touchMin, minHeight: AppTheme.touchMin)
            }
            .accessibilityValue(micAccessibilityValue)

            Text(micTitle)
                .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

            if let micSubtitle {
                Text(micSubtitle)
                    .font(AppTheme.TypeScale.footnote)
                    .themeTertiary()
                    .multilineTextAlignment(.center)
                    .lineLimit(6)
                    .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.78 : 0.88)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, AppTheme.spaceTight)
                    .transition(.opacity)
            }

            // Speech-language tip lives in Settings / onboarding — not the first Home viewport (audit H8).

            if case .unavailable(let message) = speech.status {
                VStack(spacing: 8) {
                    Text(message)
                        .font(.caption)
                        .themeTertiary()
                        .multilineTextAlignment(.center)
                    if message == L10n.string("voice.permissionDenied") {
                        Button(L10n.string("limit.openSystemSettings")) {
                            ReminderService.openSystemSettings()
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                        .accessibilityIdentifier("home.voice.openSettings")
                    }
                }
            } else if case .failed(let message) = speech.status {
                Text(message)
                    .font(.caption)
                    .themeTertiary()
            } else if speech.isListening, !speech.transcript.isEmpty {
                Text("“\(speech.transcript)”")
                    .font(.footnote)
                    .themeSecondary()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background {
                        AppTheme.continuousRect(AppTheme.radiusControl)
                            .fill(AppTheme.chromeControlFill(colorScheme))
                            .overlay {
                                AppTheme.continuousRect(AppTheme.radiusControl)
                                    .strokeBorder(AppTheme.hairline(colorScheme), lineWidth: AppTheme.borderWidth)
                            }
                    }
            }

            Button {
                pasteClipboardDraft()
            } label: {
                L10n.text("home.pasteDraft")
                    .font(.caption.weight(.medium))
                    .themeTertiary()
            }
            .buttonStyle(.plain)
            .accessibilityHint(L10n.string("home.pasteDraftHint"))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var micGlyphName: String {
        if micSession.isLocked { return "stop.fill" }
        if speech.isListening { return "waveform" }
        return "mic.fill"
    }

    private var micAccessibilityValue: String {
        if isRequestingMicPermission { return L10n.string("voice.requestingPermission") }
        if micSession.isLocked { return L10n.string("voice.locked") }
        if speech.isListening { return L10n.string("voice.listening") }
        return ""
    }

    private func handleMicSessionEvent(_ event: MicHoldSession.Event) {
        switch event {
        case .began:
            speech.recoverStaleFailedStatus()
            // Haptic already fired in HoldToTalkMicControl on finger-down.
            Haptics.prepare()
            applySilencePolicyForCurrentSession()
            // Always (re)start: cancels a prior 450ms release-tail so a quick re-press
            // does not skip start() and then get reset by the previous utterance.
            DispatchQueue.main.async {
                guard self.micSession.isActive else { return }
                self.speech.start()
            }
        case .locked:
            Haptics.micLock()
            VoiceLockTipStore.markShown()
            applySilencePolicyForCurrentSession()
        case .finished:
            VoiceLockTipStore.markShown()
            if speech.isListening {
                speech.stop()
            }
            Haptics.micUp()
        case .cancelled:
            VoiceLockTipStore.markShown()
            speech.cancel()
            Haptics.warning()
        }
    }

    /// Background / inactive: stop engine, keep draft when possible, guarantee idle UI.
    private func abandonMicForBackground() {
        guard micSession.isActive || speech.isListening else {
            speech.recoverStaleFailedStatus()
            // Drop full-prewarm session so Music can start while we are backgrounded.
            speech.releaseIdlePrewarmSession()
            return
        }
        _ = micSession.abandonForBackground()
        speech.allowsSilenceFinish = false
        speech.silenceFinishNanoseconds = MicHoldSession.defaultSilenceNanoseconds
        speech.abandonForBackground()
    }

    private func applySilencePolicyForCurrentSession() {
        if micSession.isLocked {
            speech.allowsSilenceFinish = true
            speech.silenceFinishNanoseconds = MicHoldSession.lockedSilenceNanoseconds
            // Partials alone never armed silence while hold had allowsSilenceFinish=false.
            speech.armSilenceFinishIfNeeded()
        } else {
            speech.allowsSilenceFinish = false
            speech.silenceFinishNanoseconds = MicHoldSession.defaultSilenceNanoseconds
        }
    }

    private var recentBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                QuietSectionLabel(text: L10n.string("home.recent"))
                Spacer(minLength: 8)
                if !recent.isEmpty {
                    Button(L10n.string("home.seeAll")) {
                        selectedTab = .history
                    }
                    .font(AppTheme.TypeScale.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.accent)
                    .frame(minHeight: AppTheme.touchMin)
                    .contentShape(Rectangle())
                    .quietPress(scale: 0.98)
                }
            }

            if recent.isEmpty {
                QuietEmptyPanel(
                    title: L10n.string("home.empty"),
                    systemImage: "mic.fill",
                    description: L10n.string("home.emptyHint")
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(recent, id: \.id) { tx in
                        VStack(spacing: 0) {
                            recentRow(tx)
                            if tx.id != recent.last?.id {
                                Divider().opacity(0.25).padding(.leading, 54)
                            }
                        }
                        .transition(recentRowTransition)
                    }
                }
                .animation(reduceMotion ? .easeOut(duration: 0.2) : AppTheme.springFluid, value: recent.map(\.id))
                .padding(.vertical, 4)
                .background {
                    GlassCardBackground(corner: AppTheme.radiusGroup)
                }
            }
        }
    }

    private var recentRowTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.96, anchor: .top)),
                removal: .opacity
            )
    }

    private func recentRow(_ tx: MoneyTransaction) -> some View {
        TransactionRowView(
            transaction: tx,
            category: category(for: tx),
            displayCurrency: displayCurrency
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .frame(minHeight: AppTheme.touchMin)
        .background {
            AppTheme.continuousRect(AppTheme.radiusControl)
                .fill(AppTheme.accent.opacity(justSavedId == tx.id ? 0.14 : 0))
                .padding(.horizontal, 4)
                .animation(.easeOut(duration: justSavedId == tx.id ? 0.25 : 0.9), value: justSavedId)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            Haptics.tap()
            editingTransaction = tx
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(L10n.string("a11y.row.editHint"))
        .accessibilityAction(named: L10n.string("common.edit")) {
            editingTransaction = tx
        }
        .accessibilityAction(named: L10n.string("home.seeAll")) {
            selectedTab = .history
        }
    }

    /// Glow on the row that just landed, then let it settle.
    private func markJustSaved(_ tx: MoneyTransaction) {
        justSavedId = tx.id
        let id = tx.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            if justSavedId == id { justSavedId = nil }
        }
    }

    /// Single minus for negative month balance - never "минус … - -123".
    private func monthCashflowLabel(_ value: Double, code: AppCurrency) -> String {
        if value < 0 {
            return "−" + MoneyFormat.currency(abs(value), code: code)
        }
        if value > 0 {
            return "+" + MoneyFormat.currency(value, code: code)
        }
        return MoneyFormat.currency(0, code: code)
    }

    // MARK: - Actions

    private func handleUtterance(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            flashQuiet(L10n.string("home.quickEntryEmpty"))
            return
        }
        // Goals are only needed for voice parse — fetch on demand, not via Home @Query.
        let goals = (try? modelContext.fetch(
            FetchDescriptor<MoneyGoal>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        )) ?? []
        let drafts = VoiceParser.parseMany(
            rawText: trimmed,
            categories: categories,
            accounts: accounts,
            goals: goals
        )
        guard let first = drafts.first else {
            flashQuiet(L10n.string("home.quickEntryNoAmount"))
            return
        }

        if drafts.count >= 2 {
            pendingBatchPhrase = trimmed
            pendingBatch = drafts
            speech.clearTranscript()
            return
        }

        if first.isRecurring, first.amount != nil {
            pendingRecurring = first
            speech.clearTranscript()
            return
        }

        let seededAccount = VoiceLedgerDestination.seedSelectionId(
            sharedActive: sharedBudgetMutable,
            sharedAccounts: sharedVoiceAccounts,
            personalAccounts: accounts,
            spokenAccountId: first.accountId
        )
        if first.isAutosaveReady, let categoryId = first.categoryId {
            // Shared destination never silent-autosaves into CKShare (H6/V6) — confirm sheet only.
            if ProductFeatures.sharedBudgetEnabled, VoiceLedgerDestination.isSharedSelection(seededAccount) {
                overrideCategoryId = first.categoryMatchedByKeyword ? first.categoryId : ""
                overrideAccountId = seededAccount
                pendingDraft = first
                speech.clearTranscript()
            } else {
                save(
                    first,
                    categoryId: categoryId,
                    accountId: seededAccount,
                    offerUndo: true
                )
            }
            return
        }
        if first.amount != nil {
            // Keep keyword matches; empty string leaves confirm unselected (no housing / soft default).
            overrideCategoryId = first.categoryMatchedByKeyword ? first.categoryId : ""
            overrideAccountId = seededAccount
            if first.isAccountTransfer {
                overrideToAccountId = first.transferToAccountId
                    ?? accounts.first(where: { $0.id != seededAccount && !$0.isArchived })?.id
            } else {
                overrideToAccountId = nil
            }
            pendingDraft = first
        } else {
            flash(L10n.string("home.quickEntryNoAmount"))
        }
    }

    private func consumeIncomingDraft() {
        guard AppLockService.allowsDataWrites else { return }
        guard let text = incoming.consume() else { return }
        handleUtterance(text)
    }

    /// Home Screen widget buttons stash a one-shot action (voice / text) then open the app.
    private func consumeWidgetQuickAction() {
        guard AppLockService.allowsDataWrites else { return }
        guard let action = SharedWidgetQuickActionStore.consume() else { return }
        selectedTab = .home
        switch action {
        case .voice:
            showManualAdd = false
            guard !micGestureDisabled else { return }
            // Replace any in-flight hold; route through the same locked event path (60s silence).
            if micSession.isActive || speech.isListening || speech.isFinishingReleaseTail {
                speech.cancel()
                micSession.reset()
            }
            if let event = micSession.beginLocked() {
                handleMicSessionEvent(event)
            }
        case .text:
            if micSession.isActive || speech.isListening {
                speech.cancel()
                micSession.reset()
            }
            showManualAdd = true
        }
    }

    private func pasteClipboardDraft() {
        guard let text = UIPasteboard.general.string?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty
        else {
            flash(L10n.string("home.pasteEmpty"))
            return
        }
        handleUtterance(text)
    }

    private func persistOrFlash() -> Bool {
        do {
            try modelContext.save()
            return true
        } catch {
            flash(L10n.string("store.saveFailed"), isError: true)
            return false
        }
    }

    private func save(
        _ draft: VoiceDraft,
        categoryId: String,
        accountId: String? = nil,
        offerUndo: Bool = false
    ) {
        guard let amount = draft.amount, amount > 0, amount.isFinite else { return }
        let requested = draft.accountId ?? accountId
        if ProductFeatures.sharedBudgetEnabled, let requested, VoiceLedgerDestination.isSharedSelection(requested) {
            Task {
                await saveSharedVoice(draft, categoryId: categoryId, selectionId: requested)
            }
            return
        }
        if draft.isAccountTransfer {
            saveAccountTransfer(draft, fromAccountId: requested, toAccountId: draft.transferToAccountId)
            return
        }
        let resolvedAccount = resolvedAccountId(requested)
        let linkKind: TransactionLinkKind = draft.goalId == nil ? .none : .goal
        let linkId = draft.goalId ?? ""
        let tx = MoneyTransaction(
            amount: (amount * 100).rounded() / 100,
            type: draft.type ?? .expense,
            categoryId: draft.goalId == nil ? categoryId : "savings",
            note: draft.note.isEmpty ? nil : draft.note,
            date: draft.resolvedDate(),
            source: .voice,
            currency: draft.currency ?? currencySettings.entryCurrency,
            accountId: resolvedAccount,
            linkKind: linkKind,
            linkId: linkId
        )
        modelContext.insert(tx)
        guard persistOrFlash() else {
            modelContext.delete(tx)
            return
        }
        rememberCategoryLearning(
            phrase: draft.rawText,
            note: draft.note,
            chosenCategoryId: categoryId,
            suggestedCategoryId: draft.categoryId
        )
        PhoneWatchSync.shared.pushSnapshot()
        speech.clearTranscript()
        pendingDraft = nil
        overrideAccountId = nil
        Haptics.saved()
        markJustSaved(tx)
        announceSaved(tx)
        evaluateAccountLimit(for: resolvedAccount)
        // Autosave still skips the confirm sheet (product); offer a clear Отменить toast.
        if (draft.type ?? .expense) == .expense {
            presentQuietFeedback(for: tx, offerUndo: offerUndo)
        } else if offerUndo {
            presentVoiceUndoToast(for: tx)
        } else {
            undoTxId = nil
            quietFeedback = nil
            maybeCelebrateBudgetUnderLimit(budgetSpent: makeSummary().budgetSpent)
        }
    }

    /// Voice transfer: debit source, credit destination. Spoken currency converts into the source wallet.
    private func saveAccountTransfer(
        _ draft: VoiceDraft,
        fromAccountId: String?,
        toAccountId: String?
    ) {
        guard let amount = draft.amount, amount > 0, amount.isFinite else { return }
        let fromId = resolvedAccountId(fromAccountId)
        let fallbackTo = accounts.first(where: { $0.id != fromId && !$0.isArchived })?.id
        guard let toId = toAccountId ?? fallbackTo,
              toId != fromId,
              let fromAccount = accounts.first(where: { $0.id == fromId && !$0.isArchived }),
              let toAccount = accounts.first(where: { $0.id == toId && !$0.isArchived })
        else {
            flash(L10n.string("store.saveFailed"), isError: true)
            return
        }
        let spoken = draft.currency ?? currencySettings.entryCurrency
        let fromAmount = CurrencyConverter.convert(amount, from: spoken, to: fromAccount.currency)
        guard fromAmount > 0, fromAmount.isFinite else {
            flash(L10n.string("store.saveFailed"), isError: true)
            return
        }
        let pair = AccountLedger.makeAccountTransfer(
            amount: fromAmount,
            fromAccountId: fromAccount.id,
            toAccountId: toAccount.id,
            fromCurrency: fromAccount.currency,
            toCurrency: toAccount.currency,
            note: draft.note.isEmpty ? nil : draft.note,
            source: .voice,
            date: draft.resolvedDate()
        )
        modelContext.insert(pair.from)
        modelContext.insert(pair.to)
        guard persistOrFlash() else {
            modelContext.delete(pair.from)
            modelContext.delete(pair.to)
            return
        }
        PhoneWatchSync.shared.pushSnapshot()
        speech.clearTranscript()
        pendingDraft = nil
        overrideAccountId = nil
        overrideToAccountId = nil
        Haptics.saved()
        markJustSaved(pair.from)
        announceSaved(pair.from)
        evaluateAccountLimit(for: fromAccount.id)
        presentVoiceUndoToast(for: pair.from)
    }

    private func evaluateAccountLimit(for accountId: String) {
        guard let account = accounts.first(where: { $0.id == accountId }) else { return }
        let context = modelContext
        let fallback = transactions
        let appSettings = settings
        Task(priority: .utility) {
            let all = (try? context.fetch(FetchDescriptor<MoneyTransaction>())) ?? fallback
            await AccountLimitService.evaluateAndNotify(
                account: account,
                transactions: all,
                settings: appSettings
            )
        }
    }

    private func resolvedAccountId(_ preferred: String?) -> String {
        if let preferred,
           !VoiceLedgerDestination.isSharedSelection(preferred),
           accounts.contains(where: { $0.id == preferred && !$0.isArchived }) {
            return preferred
        }
        return AccountCatalog.primaryId(in: accounts)
    }

    @MainActor
    @discardableResult
    private func saveSharedVoice(
        _ draft: VoiceDraft,
        categoryId: String,
        selectionId: String,
        offerUndo: Bool = true
    ) async -> Bool {
        guard sharedBudgetMutable else { return false }
        guard let amount = draft.amount, amount > 0, amount.isFinite else { return false }
        let from = draft.currency ?? currencySettings.entryCurrency
        let to = sharedBudget.state?.currency ?? .byn
        let converted = (CurrencyConverter.convert(amount, from: from, to: to) * 100).rounded() / 100
        let sharedAccountId = VoiceLedgerDestination.sharedAccountId(from: selectionId)
        VoiceLedgerDestination.remember(selectionId: selectionId)
        voicePrefersShared = true

        // «на цель» + shared must contribute (or block) — never silent ordinary expense (V3-P1-GOAL).
        if let personalGoalId = draft.goalId, !personalGoalId.isEmpty {
            let personalGoals = (try? modelContext.fetch(
                FetchDescriptor<MoneyGoal>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
            )) ?? []
            let personalName = personalGoals.first(where: { $0.id == personalGoalId })?.name
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let sharedGoals = sharedBudget.state?.goals ?? []
            let matched = sharedGoals.first(where: { $0.id == personalGoalId })
                ?? sharedGoals.first(where: { goal in
                    guard let personalName, !personalName.isEmpty else { return false }
                    return personalName.caseInsensitiveCompare(
                        goal.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    ) == .orderedSame
                })
            guard let matched else {
                Haptics.error()
                flashQuiet(L10n.string("share.goal.voiceNeedShared"))
                return false
            }
            let savedContributeId = await sharedBudget.contribute(
                toGoalId: matched.id,
                amount: converted,
                accountId: sharedAccountId
            )
            guard let savedContributeId else {
                Haptics.error()
                flashQuiet(sharedBudget.state?.lastError ?? L10n.string("store.saveFailed"))
                return false
            }
            rememberCategoryLearning(
                phrase: draft.rawText,
                note: draft.note,
                chosenCategoryId: categoryId,
                suggestedCategoryId: draft.categoryId
            )
            speech.clearTranscript()
            pendingDraft = nil
            overrideAccountId = nil
            Haptics.saved()
            // Contribute debit is a shared expense txn — offer Undo like ordinary shared voice (V4-P2-1).
            withAnimation(AppTheme.springFluid) {
                undoTxId = nil
                undoSharedTxId = savedContributeId
                undoSharedSnapshot = SharedVoiceMoveSnapshot(
                    amount: amount,
                    type: .expense,
                    categoryId: categoryId,
                    note: draft.note,
                    currency: from,
                    date: draft.resolvedDate()
                )
                quietFeedback = L10n.string("share.voice.saved")
            }
            scheduleQuietFeedbackClear(seconds: 10)
            return true
        }

        let catName = categories.first(where: { $0.id == categoryId })?.displayName()
            ?? L10n.string("share.uncategorized")
        let savedId = await sharedBudget.addTransaction(
            amount: converted,
            type: draft.type ?? .expense,
            note: draft.note.isEmpty ? nil : draft.note,
            categoryName: catName,
            date: draft.resolvedDate(),
            accountId: sharedAccountId
        )
        guard let savedId else {
            Haptics.error()
            flashQuiet(L10n.string("store.saveFailed"))
            return false
        }
        rememberCategoryLearning(
            phrase: draft.rawText,
            note: draft.note,
            chosenCategoryId: categoryId,
            suggestedCategoryId: draft.categoryId
        )
        speech.clearTranscript()
        pendingDraft = nil
        overrideAccountId = nil
        pendingBatch = nil
        pendingBatchPhrase = ""
        Haptics.saved()
        if offerUndo {
            withAnimation(AppTheme.springFluid) {
                undoTxId = nil
                undoSharedTxId = savedId
                undoSharedSnapshot = SharedVoiceMoveSnapshot(
                    amount: amount,
                    type: draft.type ?? .expense,
                    categoryId: categoryId,
                    note: draft.note,
                    currency: from,
                    date: draft.resolvedDate()
                )
                quietFeedback = L10n.string("share.voice.saved")
            }
            scheduleQuietFeedbackClear(seconds: 10)
        } else {
            undoTxId = nil
            undoSharedTxId = nil
            undoSharedSnapshot = nil
            flashQuiet(L10n.string("share.voice.saved"))
        }
        return true
    }

    /// QuietConfirm / batch: teach merchant→category locally (correction weighs more).
    private func rememberCategoryLearning(
        phrase: String,
        note: String,
        chosenCategoryId: String,
        suggestedCategoryId: String?
    ) {
        guard chosenCategoryId != "savings" else { return }
        let corpus = [phrase, note]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !corpus.isEmpty else { return }
        let allowed = Set(categories.map(\.id))
        let corrected = suggestedCategoryId != chosenCategoryId
        if corrected {
            SharedCategoryLearning.rememberCorrection(
                text: corpus,
                categoryId: chosenCategoryId,
                allowedCategoryIds: allowed
            )
        } else {
            SharedCategoryLearning.rememberObservation(
                text: corpus,
                categoryId: chosenCategoryId,
                allowedCategoryIds: allowed
            )
        }
    }

    private func saveBatch(_ batch: [VoiceDraft]) {
        // Every row must carry an explicit category — never fall back to “first”.
        guard batch.allSatisfy({
            guard let id = $0.categoryId, !id.isEmpty else { return false }
            return true
        }) else {
            flash(L10n.string("confirm.pickCategory"))
            return
        }
        let sharedSelections = batch.compactMap(\.accountId).filter { VoiceLedgerDestination.isSharedSelection($0) }
        let personalSelections = batch.compactMap(\.accountId).filter { !VoiceLedgerDestination.isSharedSelection($0) }
        // Mixed personal+shared batch is unsafe to auto-route — ask to confirm per row instead.
        if ProductFeatures.sharedBudgetEnabled, !sharedSelections.isEmpty, !personalSelections.isEmpty {
            flash(L10n.string("confirm.pickCategory"))
            pendingBatch = batch
            return
        }
        if ProductFeatures.sharedBudgetEnabled, let firstShared = sharedSelections.first {
            Task {
                var failed: [VoiceDraft] = []
                for draft in batch {
                    guard let categoryId = draft.categoryId else {
                        failed.append(draft)
                        continue
                    }
                    let selection = draft.accountId.flatMap {
                        VoiceLedgerDestination.isSharedSelection($0) ? $0 : nil
                    } ?? firstShared
                    let ok = await saveSharedVoice(
                        draft,
                        categoryId: categoryId,
                        selectionId: selection,
                        offerUndo: false
                    )
                    if !ok { failed.append(draft) }
                }
                if !failed.isEmpty {
                    pendingBatch = failed
                    flashQuiet(sharedBudget.state?.lastError ?? L10n.string("store.saveFailed"))
                } else {
                    pendingBatch = nil
                    pendingBatchPhrase = ""
                }
            }
            return
        }
        let originals = pendingBatch ?? batch
        let primary = AccountCatalog.primaryId(in: accounts)
        var lastExpense: MoneyTransaction?
        var inserted: [any PersistentModel] = []
        for (index, draft) in batch.enumerated() {
            guard let amount = draft.amount, amount > 0, amount.isFinite else { continue }
            guard let categoryId = draft.categoryId, !categoryId.isEmpty else { continue }
            let currency = draft.currency ?? currencySettings.entryCurrency
            let accountId = resolvedAccountId(draft.accountId ?? primary)
            let linkKind: TransactionLinkKind = draft.goalId == nil ? .none : .goal
            let linkId = draft.goalId ?? ""
            let rounded = (amount * 100).rounded() / 100
            let tx = MoneyTransaction(
                amount: rounded,
                type: draft.type ?? .expense,
                categoryId: draft.goalId == nil ? categoryId : "savings",
                note: draft.note.isEmpty ? nil : draft.note,
                date: draft.resolvedDate(),
                source: .voice,
                currency: currency,
                accountId: accountId,
                linkKind: linkKind,
                linkId: linkId
            )
            modelContext.insert(tx)
            inserted.append(tx)
            if tx.type == .expense { lastExpense = tx }
            let suggested = index < originals.count ? originals[index].categoryId : draft.categoryId
            rememberCategoryLearning(
                phrase: draft.rawText,
                note: draft.note,
                chosenCategoryId: categoryId,
                suggestedCategoryId: suggested
            )
            // Subscription clause → also draft a RecurringRule (on-device).
            if let frequency = draft.frequency {
                let rule = RecurringRule(
                    amount: rounded,
                    type: draft.type ?? .expense,
                    categoryId: categoryId,
                    note: draft.note.isEmpty ? nil : draft.note,
                    currency: currency,
                    frequency: frequency,
                    nextFireDate: Calendar.current.date(
                        byAdding: frequency == .weekly ? .day : .month,
                        value: 1,
                        to: draft.resolvedDate()
                    ) ?? draft.resolvedDate(),
                    accountId: accountId
                )
                modelContext.insert(rule)
                inserted.append(rule)
            }
        }
        guard persistOrFlash() else {
            for item in inserted { modelContext.delete(item) }
            return
        }
        PhoneWatchSync.shared.pushSnapshot()
        pendingBatch = nil
        pendingBatchPhrase = ""
        speech.clearTranscript()
        Haptics.saved()
        if let lastExpense { markJustSaved(lastExpense) }
        announce(L10n.batchEntryCount(inserted.compactMap { $0 as? MoneyTransaction }.count) + ". " + L10n.string("a11y.saved"))
        let touched = Set(batch.compactMap { resolvedAccountId($0.accountId) })
        for id in touched { evaluateAccountLimit(for: id) }
        if let lastExpense {
            presentQuietFeedback(for: lastExpense)
        } else {
            maybeCelebrateBudgetUnderLimit(budgetSpent: makeSummary().budgetSpent)
        }
    }

    private func saveRecurring(_ draft: VoiceDraft) {
        guard let amount = draft.amount, amount > 0,
              let frequency = draft.frequency
        else {
            pendingRecurring = nil
            return
        }
        let categoryId = draft.categoryId
            ?? CategoryMatcher.categories(for: draft.type ?? .expense, in: categories).first?.id
        guard let categoryId else {
            pendingRecurring = nil
            flash(L10n.string("voice.noCategory"))
            return
        }
        let rule = RecurringRule(
            amount: amount,
            type: draft.type ?? .expense,
            categoryId: categoryId,
            note: draft.note.isEmpty ? nil : draft.note,
            currency: draft.currency ?? currencySettings.entryCurrency,
            frequency: frequency,
            nextFireDate: .now,
            accountId: resolvedAccountId(draft.accountId)
        )
        modelContext.insert(rule)
        _ = RecurringEngine.applyDue(in: modelContext)
        guard persistOrFlash() else {
            modelContext.delete(rule)
            return
        }
        PhoneWatchSync.shared.pushSnapshot()
        pendingRecurring = nil
        Haptics.saved()
        announce(L10n.string("voice.recurringSaved"))
        quietFeedback = L10n.string("voice.recurringSaved")
        quietFeedbackTask?.cancel()
        quietFeedbackTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.35)) { quietFeedback = nil }
        }
    }

    private func presentQuietFeedback(for tx: MoneyTransaction, offerUndo: Bool = false) {
        let all = (try? modelContext.fetch(FetchDescriptor<MoneyTransaction>())) ?? transactions
        let tip = StatsEngine.quietFeedback(
            after: tx,
            all: all,
            categories: categories,
            displayCurrency: displayCurrency
        )
        let total = MoneyFormat.currency(tip.dayTotal, code: displayCurrency)
        let pct: String = {
            if tip.categoryPercent.truncatingRemainder(dividingBy: 1) == 0 {
                return "\(Int(tip.categoryPercent))"
            }
            return NumberFormatCache.percentDecimal(
                fractionDigits: 1,
                locale: CurrencyAmountFormat.appLocale
            ).string(from: NSNumber(value: tip.categoryPercent))
                ?? String(format: "%.1f", tip.categoryPercent)
        }()
        withAnimation(AppTheme.springFluid) {
            quietFeedback = String(
                format: L10n.string("home.quietFeedback"),
                total,
                tip.categoryName,
                pct
            )
            undoTxId = offerUndo ? tx.id : nil
        }
        maybeCelebrateBudgetUnderLimit(budgetSpent: makeSummary().budgetSpent)
        scheduleQuietFeedbackClear(seconds: 10)
    }

    private func presentVoiceUndoToast(for tx: MoneyTransaction) {
        withAnimation(AppTheme.springFluid) {
            quietFeedback = L10n.string("home.voiceSavedUndo")
            undoTxId = tx.id
        }
        scheduleQuietFeedbackClear(seconds: 10)
    }

    private func scheduleQuietFeedbackClear(seconds: Double) {
        quietFeedbackTask?.cancel()
        quietFeedbackTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(AppTheme.springFluid) {
                quietFeedback = nil
                undoTxId = nil
                undoSharedTxId = nil
                undoSharedSnapshot = nil
                budgetUnderGlow = false
            }
        }
    }

    @MainActor
    private func undoLastVoiceSave() async {
        if let sharedId = undoSharedTxId {
            // Clear toast only after CloudKit delete succeeds (V3-P0-3).
            let ok = await sharedBudget.deleteTransaction(id: sharedId)
            guard ok else {
                Haptics.error()
                flashQuiet(sharedBudget.state?.lastError ?? L10n.string("store.saveFailed"))
                return
            }
            Haptics.tap()
            withAnimation(AppTheme.springFluid) {
                undoSharedTxId = nil
                undoSharedSnapshot = nil
                undoTxId = nil
                quietFeedback = nil
            }
            return
        }
        guard let id = undoTxId,
              let tx = transactions.first(where: { $0.id == id })
                ?? ((try? modelContext.fetch(FetchDescriptor<MoneyTransaction>())) ?? [])
                .first(where: { $0.id == id })
        else {
            withAnimation(AppTheme.springFluid) {
                undoTxId = nil
                quietFeedback = nil
            }
            return
        }
        if tx.linkKind == .transfer, !tx.linkId.isEmpty {
            let linkId = tx.linkId
            let legs = ((try? modelContext.fetch(FetchDescriptor<MoneyTransaction>())) ?? transactions)
                .filter { $0.linkKind == .transfer && $0.linkId == linkId }
            for leg in legs {
                modelContext.delete(leg)
            }
        } else {
            modelContext.delete(tx)
        }
        guard persistOrFlash() else { return }
        PhoneWatchSync.shared.pushSnapshot()
        Haptics.tap()
        withAnimation(AppTheme.springFluid) {
            undoTxId = nil
            quietFeedback = nil
            justSavedId = nil
        }
    }

    @MainActor
    private func moveLastVoiceSaveToShared() async {
        guard sharedBudgetMutable else { return }
        guard let id = undoTxId,
              let tx = transactions.first(where: { $0.id == id })
                ?? ((try? modelContext.fetch(FetchDescriptor<MoneyTransaction>())) ?? [])
                .first(where: { $0.id == id })
        else { return }
        let snap = SharedVoiceMoveSnapshot(
            amount: tx.amount,
            type: tx.type,
            categoryId: tx.categoryId,
            note: tx.note ?? "",
            currency: tx.currency,
            date: tx.date
        )
        let selection = VoiceLedgerDestination.resolvedSharedSelectionId(
            sharedAccounts: sharedVoiceAccounts
        )
        // Shared CloudKit save first — only delete the personal row after a non-nil id.
        let savedId = await insertSharedSnapshot(snap, selectionId: selection)
        guard let savedId else {
            Haptics.error()
            flashQuiet(L10n.string("store.saveFailed"))
            return
        }
        modelContext.delete(tx)
        guard persistOrFlash() else {
            // Personal delete failed after shared save — keep shared row; user still has the money.
            await sharedBudget.deleteTransaction(id: savedId)
            Haptics.error()
            flashQuiet(L10n.string("store.saveFailed"))
            return
        }
        PhoneWatchSync.shared.pushSnapshot()
        Haptics.saved()
        withAnimation(AppTheme.springFluid) {
            undoTxId = nil
            justSavedId = nil
            undoSharedTxId = savedId
            undoSharedSnapshot = snap
            quietFeedback = L10n.string("share.voice.saved")
        }
        scheduleQuietFeedbackClear(seconds: 10)
    }

    @MainActor
    private func insertSharedSnapshot(
        _ snap: SharedVoiceMoveSnapshot,
        selectionId: String
    ) async -> String? {
        let catName = categories.first(where: { $0.id == snap.categoryId })?.displayName()
            ?? L10n.string("share.uncategorized")
        let to = sharedBudget.state?.currency ?? .byn
        let converted = (CurrencyConverter.convert(snap.amount, from: snap.currency, to: to) * 100).rounded() / 100
        let sharedAccountId = VoiceLedgerDestination.sharedAccountId(from: selectionId)
        VoiceLedgerDestination.remember(selectionId: selectionId)
        voicePrefersShared = true
        return await sharedBudget.addTransaction(
            amount: converted,
            type: snap.type,
            note: snap.note.isEmpty ? nil : snap.note,
            categoryName: catName,
            date: snap.date,
            accountId: sharedAccountId
        )
    }

    @MainActor
    private func moveSnapshotToShared(_ snap: SharedVoiceMoveSnapshot, selectionId: String) async {
        guard let savedId = await insertSharedSnapshot(snap, selectionId: selectionId) else {
            Haptics.error()
            flashQuiet(L10n.string("store.saveFailed"))
            return
        }
        Haptics.saved()
        withAnimation(AppTheme.springFluid) {
            undoTxId = nil
            undoSharedTxId = savedId
            undoSharedSnapshot = snap
            quietFeedback = L10n.string("share.voice.saved")
        }
        scheduleQuietFeedbackClear(seconds: 10)
    }

    @MainActor
    private func moveLastSharedVoiceSaveToPersonal() async {
        guard let sharedId = undoSharedTxId,
              let snap = undoSharedSnapshot
        else { return }
        // Personal insert+save first — delete shared only after success (mirror H1; avoids money loss).
        let accountId = AccountCatalog.primaryId(in: accounts)
        let tx = MoneyTransaction(
            amount: snap.amount,
            type: snap.type,
            categoryId: snap.categoryId,
            note: snap.note.isEmpty ? nil : snap.note,
            date: snap.date,
            source: .voice,
            currency: snap.currency,
            accountId: accountId
        )
        modelContext.insert(tx)
        guard persistOrFlash() else {
            modelContext.delete(tx)
            Haptics.error()
            flashQuiet(L10n.string("store.saveFailed"))
            return
        }
        let deleted = await sharedBudget.deleteTransaction(id: sharedId)
        // If shared delete failed, roll back personal to avoid personal+shared duplicate (V3-P1-1).
        if !deleted || sharedBudget.state?.transactions.contains(where: { $0.id == sharedId }) == true {
            modelContext.delete(tx)
            _ = try? modelContext.save()
            Haptics.error()
            flashQuiet(sharedBudget.state?.lastError ?? L10n.string("store.saveFailed"))
            return
        }
        VoiceLedgerDestination.remember(selectionId: accountId)
        voicePrefersShared = false
        PhoneWatchSync.shared.pushSnapshot()
        Haptics.saved()
        withAnimation(AppTheme.springFluid) {
            undoSharedTxId = nil
            undoSharedSnapshot = nil
            undoTxId = tx.id
            quietFeedback = L10n.string("home.voiceSavedUndo")
        }
        scheduleQuietFeedbackClear(seconds: 10)
    }

    /// Quiet glass-style status (recognition miss / Undo fail) - not a system alert.
    /// Keep undo IDs so a failed Undo/move does not silently drop the affordance (V4-P1-UNDO).
    private func flashQuiet(_ message: String) {
        Haptics.warning()
        withAnimation(AppTheme.springFluid) {
            quietFeedback = message
        }
        scheduleQuietFeedbackClear(seconds: 3.2)
    }

    /// Subtle under-budget celebration — once per process, no confetti.
    private func maybeCelebrateBudgetUnderLimit(budgetSpent spent: Double) {
        guard settings.budgetEnabled, settings.budgetAmount > 0 else { return }
        guard !budgetCelebrateShown else { return }
        guard spent > 0, spent < settings.budgetAmount else { return }
        budgetCelebrateShown = true
        budgetUnderGlow = true
        let remaining = settings.budgetAmount - spent
        let line = String(
            format: L10n.string("home.budgetUnder"),
            MoneyFormat.currency(remaining, code: settings.budgetCurrency)
        )
        if let existing = quietFeedback, !existing.isEmpty {
            quietFeedback = existing + " · " + line
        } else {
            quietFeedback = line
        }
        Haptics.soft()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
            withAnimation(AppTheme.springFluid) {
                budgetUnderGlow = false
            }
        }
    }

    private func flash(_ message: String, isError: Bool = false) {
        // Soft recognition / empty prompts stay on the quiet banner; hard failures keep alert.
        if !isError {
            flashQuiet(message)
            return
        }
        Haptics.error()
        statusMessage = message
        showStatus = true
    }

    /// VoiceOver hears what was saved; the quiet Home UI shows no toast.
    private func announceSaved(_ tx: MoneyTransaction) {
        let name = category(for: tx)?.displayName() ?? L10n.string("category.unknown")
        announce(
            L10n.string("a11y.saved") + ": " + name + ", "
                + MoneyFormat.spoken(tx.amount, code: tx.currency)
        )
    }

    private func announce(_ text: String) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        // After the confirm sheet closes, or VoiceOver drops the announcement while focus moves.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            UIAccessibility.post(notification: .announcement, argument: CurrencyAmountFormat.plainifying(text))
        }
    }

    // MARK: - Body helpers (keep `body` type-checkable under Release wholemodule)

    private var pendingDraftBox: Binding<PendingDraftBox?> {
        Binding(
            get: { pendingDraft.map { PendingDraftBox(draft: $0) } },
            set: { pendingDraft = $0?.draft }
        )
    }

    private func handleHomeAppear() {
        speech.allowsSilenceFinish = false
        speech.silenceFinishNanoseconds = MicHoldSession.defaultSilenceNanoseconds
        speech.onUtteranceFinished = { text in
            // Ignore a stale release-tail finish if the user already started a new hold.
            if micSession.isHolding { return }
            micSession.reset()
            speech.allowsSilenceFinish = false
            speech.silenceFinishNanoseconds = MicHoldSession.defaultSilenceNanoseconds
            handleUtterance(text)
        }
        speech.onEngineAbandoned = {
            if micSession.isHolding { return }
            micSession.reset()
            speech.allowsSilenceFinish = false
            speech.silenceFinishNanoseconds = MicHoldSession.defaultSilenceNanoseconds
        }
        speech.recoverStaleFailedStatus()
        // Defer mic prepare / prewarm until after the first Home frame.
        Task(priority: .utility) {
            await speech.prepare()
            speech.prewarmAudioPath()
        }
        runDebugSelfChecksIfNeeded()
        #if DEBUG
        // CI smoke: `-screenshotSheet settings|ledger` opens key sheets without tapping chrome.
        switch UserDefaults.standard.string(forKey: "screenshotSheet") {
        case "settings":
            showSettings = true
        case "ledger":
            showLedger = true
        default:
            break
        }
        applyVoiceLockScreenshotOverrideIfNeeded()
        #endif
    }

    #if DEBUG
    /// CI / media capture: `-screenshotVoiceLock hold|hint|locked|cancel`
    private func applyVoiceLockScreenshotOverrideIfNeeded() {
        guard let mode = UserDefaults.standard.string(forKey: "screenshotVoiceLock")?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
              !mode.isEmpty
        else { return }
        micSession.reset()
        switch mode {
        case "hold":
            _ = micSession.touchBegan()
        case "hint":
            _ = micSession.touchBegan()
            _ = micSession.touchMoved(translation: CGSize(width: MicHoldSession.lockThreshold * 0.55, height: 0))
        case "locked":
            _ = micSession.beginLocked()
        case "cancel":
            _ = micSession.touchBegan()
            _ = micSession.touchMoved(translation: CGSize(width: -MicHoldSession.cancelThreshold * 0.85, height: 0))
        default:
            break
        }
    }
    #endif

    private func runDebugSelfChecksIfNeeded() {
        #if DEBUG
        // Never crash Debug launches — self-checks are diagnostics only
        // (CloudKit schema / TestFlight prep needs a stable Debug run).
        let fails = VoiceParser.debugSelfCheck(categories: categories)
        if !fails.isEmpty {
            print("⚠️ VoiceParser self-check failed (\(fails.count)): \(fails.joined(separator: " | "))")
        }
        let balanceFails = InitialBalanceStore.debugSelfCheck()
        if !balanceFails.isEmpty {
            print("⚠️ InitialBalanceStore self-check failed (\(balanceFails.count)): \(balanceFails.joined(separator: " | "))")
        }
        let ledgerFails = AccountLedger.debugSelfCheck()
        if !ledgerFails.isEmpty {
            print("⚠️ AccountLedger self-check failed (\(ledgerFails.count)): \(ledgerFails.joined(separator: " | "))")
        }
        #endif
    }

    @ViewBuilder
    private func confirmDraftSheet(for box: PendingDraftBox) -> some View {
        ConfirmDraftSheet(
            draft: box.draft,
            categories: categories,
            accounts: accounts,
            categoryId: Binding(
                get: { overrideCategoryId ?? box.draft.categoryId ?? "" },
                set: { overrideCategoryId = $0 }
            ),
            accountId: Binding(
                get: {
                    overrideAccountId
                        ?? box.draft.accountId
                        ?? VoiceLedgerDestination.seedSelectionId(
                            sharedActive: sharedBudgetMutable,
                            sharedAccounts: sharedVoiceAccounts,
                            personalAccounts: accounts,
                            spokenAccountId: nil
                        )
                },
                set: { overrideAccountId = $0 }
            ),
            toAccountId: Binding(
                get: {
                    overrideToAccountId
                        ?? box.draft.transferToAccountId
                        ?? accounts.first(where: {
                            $0.id != (overrideAccountId ?? box.draft.accountId) && !$0.isArchived
                        })?.id
                        ?? ""
                },
                set: { overrideToAccountId = $0 }
            ),
            sharedActive: sharedBudgetMutable,
            sharedAccounts: sharedVoiceAccounts,
            onCancel: {
                pendingDraft = nil
                overrideAccountId = nil
                overrideToAccountId = nil
            },
            onSave: { categoryId, accountId in
                if box.draft.isAccountTransfer {
                    saveAccountTransfer(
                        box.draft,
                        fromAccountId: accountId,
                        toAccountId: overrideToAccountId ?? box.draft.transferToAccountId
                    )
                } else {
                    save(box.draft, categoryId: categoryId, accountId: accountId)
                }
            }
        )
        .presentationDetents(categories.count > 6 ? [.large, .medium] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(AppTheme.radiusPanel)
    }
}

// MARK: - Confirm sheet

struct ConfirmDraftSheet: View {
    let draft: VoiceDraft
    let categories: [MoneyCategory]
    let accounts: [MoneyAccount]
    @Binding var categoryId: String
    @Binding var accountId: String
    var toAccountId: Binding<String> = .constant("")
    var sharedActive: Bool = false
    var sharedAccounts: [SharedBudgetAccount] = []
    var sharedOnly: Bool = false
    var onCancel: () -> Void
    var onSave: (_ categoryId: String, _ accountId: String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false
    @State private var showAllCategories = false
    @Namespace private var chipGlide

    private var typedCats: [MoneyCategory] {
        CategoryMatcher.categories(for: draft.type ?? .expense, in: categories)
    }

    private var cats: [MoneyCategory] {
        if showAllCategories || typedCats.isEmpty { return categories }
        return typedCats
    }

    private var canSave: Bool {
        if draft.isAccountTransfer {
            return !accountId.isEmpty && !toAccountId.wrappedValue.isEmpty
                && accountId != toAccountId.wrappedValue
        }
        return !categoryId.isEmpty && !cats.isEmpty && !accountId.isEmpty
    }

    private var confirmAmountLabel: String {
        let code = draft.currency ?? CurrencySettings.shared.entryCurrency
        let amount = draft.amount ?? 0
        if draft.isAccountTransfer {
            return MoneyFormat.currency(amount, code: code)
        }
        return MoneyFormat.signed(amount, type: draft.type ?? .expense, code: code)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.spaceGroup) {
                    Group {
                        VStack(alignment: .leading, spacing: 8) {
                            BynText(
                                confirmAmountLabel,
                                style: .title, weight: .semibold, design: .rounded, monospacedDigit: true
                            )
                            Text(draft.rawText)
                                .font(AppTheme.TypeScale.footnote)
                                .foregroundStyle(.secondary)
                            if !draft.note.isEmpty {
                                Text(draft.note)
                                    .font(AppTheme.TypeScale.subheadline.weight(.medium))
                            }
                        }
                    }
                    .opacity(revealed || reduceMotion ? 1 : 0)
                    .offset(y: revealed || reduceMotion ? 0 : 10)

                    VoiceAccountPicker(
                        personalAccounts: accounts,
                        sharedActive: sharedActive,
                        sharedAccounts: sharedAccounts,
                        selectedId: $accountId,
                        label: draft.isAccountTransfer
                            ? L10n.string("accounts.transferFrom")
                            : L10n.string("field.account"),
                        sharedOnly: sharedOnly
                    )
                        .opacity(revealed || reduceMotion ? 1 : 0)

                    if draft.isAccountTransfer {
                        VoiceAccountPicker(
                            personalAccounts: accounts.filter { $0.id != accountId },
                            sharedActive: false,
                            sharedAccounts: [],
                            selectedId: toAccountId,
                            label: L10n.string("accounts.transferTo"),
                            remembersSelection: false
                        )
                        .opacity(revealed || reduceMotion ? 1 : 0)
                    } else {
                    QuietSectionLabel(text: L10n.string("field.category"))
                        .opacity(revealed || reduceMotion ? 1 : 0)

                    if cats.isEmpty {
                        ContentUnavailableView(
                            L10n.string("confirm.noCategories"),
                            systemImage: "folder.badge.questionmark",
                            description: L10n.text("confirm.noCategoriesHint")
                        )
                        .frame(minHeight: 120)
                    } else {
                        if categoryId.isEmpty {
                            L10n.text("confirm.pickCategory")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        LazyVGrid(
                            columns: [GridItem(.flexible()), GridItem(.flexible())],
                            spacing: 10
                        ) {
                            ForEach(Array(cats.enumerated()), id: \.element.id) { index, cat in
                                Button {
                                    guard categoryId != cat.id else { return }
                                    Haptics.selection()
                                    withAnimation(reduceMotion ? nil : AppTheme.springSnappy) {
                                        categoryId = cat.id
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        CategoryGlyph(
                                            symbolName: cat.symbolName,
                                            colorHex: cat.colorHex,
                                            size: 28
                                        )
                                        Text(cat.displayName())
                                            .font(AppTheme.TypeScale.subheadline.weight(.medium))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(10)
                                    .frame(minHeight: AppTheme.touchMin)
                                    .glassChip(selected: categoryId == cat.id, glideIn: chipGlide, groupId: "category")
                                }
                                .quietPress()
                                .accessibilityLabel(cat.displayName())
                                .opacity(chipVisible(index) ? 1 : 0)
                                .offset(y: chipVisible(index) ? 0 : 12)
                                .animation(
                                    AppTheme.springFluid.delay(reduceMotion ? 0 : 0.05 + Double(index) * 0.045),
                                    value: revealed
                                )
                            }
                        }
                        if !showAllCategories, typedCats.count < categories.count {
                            Button(L10n.string("confirm.showAllCategories")) {
                                showAllCategories = true
                            }
                            .font(.caption.weight(.semibold))
                            .frame(minHeight: AppTheme.touchMin)
                        }
                    }
                    }

                    // Primary Save matches batch confirm (filled accent), toolbar keeps shortcut.
                    HStack(spacing: 10) {
                        Button(action: onCancel) {
                            Text(L10n.string("common.cancel"))
                                .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: AppTheme.touchMin)
                                .modifier(QuietConfirmButtonChrome(emphasized: false, destructive: false))
                        }
                        .quietPress()

                        Button {
                            guard canSave else { return }
                            Haptics.tap()
                            onSave(categoryId, accountId)
                        } label: {
                            Text(L10n.string("common.save"))
                                .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: AppTheme.touchMin)
                                .modifier(QuietConfirmButtonChrome(emphasized: true, destructive: false, filled: true))
                        }
                        .quietPress()
                        .disabled(!canSave)
                        .opacity(canSave ? 1 : 0.45)
                        .accessibilityHint(
                            canSave
                                ? L10n.string("common.save")
                                : L10n.string("confirm.pickCategory")
                        )
                    }
                    .padding(.top, 8)
                }
                .padding(20)
                .animation(AppTheme.springFluid, value: revealed)
            }
            .liquidScreen()
            .navigationTitle(L10n.string("common.confirm"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel"), action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) {
                        guard canSave else { return }
                        onSave(categoryId, accountId)
                    }
                    .disabled(!canSave)
                    .fontWeight(.semibold)
                    .accessibilityHint(
                        canSave
                            ? L10n.string("common.save")
                            : L10n.string("confirm.pickCategory")
                    )
                }
            }
            .onAppear {
                Haptics.prepare()
                if typedCats.isEmpty { showAllCategories = true }
                if reduceMotion {
                    revealed = true
                } else {
                    revealed = false
                    DispatchQueue.main.async {
                        withAnimation(AppTheme.springFluid) { revealed = true }
                    }
                }
            }
        }
    }

    private func chipVisible(_ index: Int) -> Bool {
        reduceMotion || revealed
    }
}

private struct PendingDraftBox: Identifiable {
    let id: UUID
    let draft: VoiceDraft

    init(draft: VoiceDraft) {
        self.id = UUID()
        self.draft = draft
    }
}

/// Enough fields to move a just-saved shared voice expense back to the personal ledger.
private struct SharedVoiceMoveSnapshot {
    var amount: Double
    var type: TransactionType
    var categoryId: String
    var note: String
    var currency: AppCurrency
    var date: Date
}

/// Soft top scroll edge — Liquid Glass soft fade on iOS 26+, quiet canvas veil earlier.

/// Side bearing of the balance amount: distance from the text frame's leading edge to the first
/// inked pixel, measured with the same face the label uses (rounded semibold, tabular digits).
private enum BalanceInk {
    /// Glyph-path bounds are costly and Home re-renders often with the same balance string.
    @MainActor private static var cache: [String: CGFloat] = [:]

    @MainActor
    static func leadingInset(_ text: String, size: CGFloat, rightToLeft: Bool) -> CGFloat {
        let key = "\(size)|\(rightToLeft)|\(text)"
        if let cached = cache[key] { return cached }
        let inset = measure(text, size: size, rightToLeft: rightToLeft)
        if cache.count > 32 { cache.removeAll() }
        cache[key] = inset
        return inset
    }

    private static func measure(_ text: String, size: CGFloat, rightToLeft: Bool) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let base = UIFont.systemFont(ofSize: size, weight: .semibold).fontDescriptor
        let rounded = base.withDesign(.rounded) ?? base
        let tabular = rounded.addingAttributes([
            .featureSettings: [[
                UIFontDescriptor.FeatureKey.type: kNumberSpacingType,
                UIFontDescriptor.FeatureKey.selector: kMonospacedNumbersSelector,
            ]],
        ])
        let font = UIFont(descriptor: tabular, size: size)
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: text, attributes: [.font: font])
        )
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        guard ink.width > 0 else { return 0 }
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let inset = rightToLeft ? width - ink.maxX : ink.minX
        return min(max(0, inset), size * 0.25)
    }
}
