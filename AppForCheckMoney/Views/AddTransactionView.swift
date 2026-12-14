import SwiftUI
import SwiftData

struct AddTransactionView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case manual
        case voice
        var id: String { rawValue }
    }

    /// When true, presented from Home sheet — hide duplicate large chrome.
    var embeddedInSheet: Bool = false

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var chipGlide
    @Query(sort: \MoneyCategory.sortOrder) private var categories: [MoneyCategory]
    @Query(sort: \MoneyAccount.sortOrder) private var accounts: [MoneyAccount]

    @State private var mode: Mode = .manual
    @State private var amountText = ""
    @State private var type: TransactionType = .expense
    @State private var categoryId: String?
    @State private var note = ""
    @State private var date = Date.now
    @State private var autoAssigned = false
    @State private var draft: VoiceDraft?
    @State private var micSession = MicHoldSession()
    @State private var entryCurrency: AppCurrency = CurrencySettings.shared.entryCurrency
    @State private var paymentMethod: PaymentMethod = .unspecified
    @State private var accountId: String = AccountIDs.cashBYN
    @StateObject private var speech = SpeechRecognizer()
    @ObservedObject private var currencySettings = CurrencySettings.shared
    @EnvironmentObject private var settings: AppSettingsStore
    @FocusState private var formFocus: FormFocus?

    private enum FormFocus: Hashable {
        case amount, note
    }

    private let formFields: [FormFocus] = [.amount, .note]

    private var availableCategories: [MoneyCategory] {
        CategoryMatcher.categories(for: type, in: categories)
    }

    private var canSave: Bool {
        let amount = Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0
        return amount > 0 && categoryId != nil
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    AppSheetSegmentedPicker(selection: $mode) {
                        L10n.text("add.manual").tag(Mode.manual)
                        L10n.text("add.voice").tag(Mode.voice)
                    }

                    if mode == .voice {
                        voiceBlock
                    }

                    formBlock
                }
                .padding(20)
                .padding(.bottom, 24)
                // Keyboard (+ «Далее/Готово» accessory) otherwise covers the category grid
                // in this ScrollView sheet; Form-based editors already avoid the keyboard.
                .checkMoneyKeyboardScrollPadding()
            }
            .liquidScreen()
            .checkMoneyFormKeyboard(focus: $formFocus, orderedFields: formFields)
            .onChange(of: formFocus) { _, focus in
                guard let focus else { return }
                // Wait a beat for the keyboard inset to land, then pin the active field.
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 50_000_000)
                    withAnimation(reduceMotion ? nil : AppTheme.springSnappy) {
                        proxy.scrollTo(focus, anchor: .top)
                    }
                }
            }
        }
        .navigationTitle(L10n.string("tab.add"))
        .navigationBarTitleDisplayMode(embeddedInSheet ? .inline : .large)
        .toolbar {
            if embeddedInSheet {
                ToolbarItem(placement: .cancellationAction) {
                    AppSheetToolbarButton(L10n.string("common.cancel"), role: .cancel) {
                        dismiss()
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                AppSheetToolbarButton(
                    mode == .voice
                        ? L10n.string("common.confirm")
                        : L10n.string("common.save"),
                    role: .confirm,
                    disabled: !canSave
                ) {
                    save()
                }
            }
        }
        .onAppear {
            speech.allowsSilenceFinish = false
            speech.silenceFinishNanoseconds = MicHoldSession.defaultSilenceNanoseconds
            speech.onUtteranceFinished = { _ in
                if micSession.isHolding { return }
                micSession.reset()
                speech.allowsSilenceFinish = false
                speech.silenceFinishNanoseconds = MicHoldSession.defaultSilenceNanoseconds
            }
            speech.onEngineAbandoned = {
                if micSession.isHolding { return }
                micSession.reset()
                speech.allowsSilenceFinish = false
                speech.silenceFinishNanoseconds = MicHoldSession.defaultSilenceNanoseconds
            }
            speech.recoverStaleFailedStatus()
            entryCurrency = currencySettings.entryCurrency
            accountId = AccountCatalog.primaryId(in: accounts)
            // Category stays nil until the user picks (or voice assigns) — audit T6.
            // Defer focus until the sheet settle animation finishes - avoids keyboard
            // fighting the presentation spring.
            if mode == .manual {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 380_000_000)
                    guard mode == .manual, formFocus == nil else { return }
                    formFocus = .amount
                }
            }
            Task {
                await speech.prepare()
                speech.prewarmAudioPath()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                abandonMicForBackground()
            case .active:
                speech.recoverStaleFailedStatus()
                // Recheck foreign audio and pick light vs full prewarm.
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
        .onChange(of: type) { _, _ in
            if let categoryId,
               availableCategories.contains(where: { $0.id == categoryId }) {
                return
            }
            // Do not auto-pick the first category — Save stays disabled until chosen.
            categoryId = nil
            autoAssigned = false
        }
        .onChange(of: note) { _, newValue in
            guard mode == .manual else { return }
            guard !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                autoAssigned = false
                return
            }
            if let match = CategoryMatcher.autoAssign(
                text: newValue,
                categories: categories,
                preferredType: type
            ) {
                categoryId = match.id
                autoAssigned = true
            }
        }
        .onChange(of: speech.transcript) { _, text in
            guard !text.isEmpty else { return }
            let parsed = VoiceParser.parse(rawText: text, categories: categories, accounts: accounts)
            draft = parsed
            if let amount = parsed.amount {
                amountText = String(format: "%g", amount)
            }
            if let parsedType = parsed.type {
                type = parsedType
            }
            if let id = parsed.categoryId {
                categoryId = id
                // Only show «Авто» when a keyword actually matched — never for blind «Другое».
                autoAssigned = parsed.categoryMatchedByKeyword
            }
            if !parsed.note.isEmpty {
                note = parsed.note
            }
            if let currency = parsed.currency {
                entryCurrency = currency
            }
            if let spokenAccount = parsed.accountId {
                // Shared token is not a personal SwiftData account — strip so Save stays personal
                // (shared path lives on Home / Spaces; audit V2).
                if VoiceLedgerDestination.isSharedSelection(spokenAccount) {
                    accountId = AccountCatalog.primaryId(in: accounts)
                } else {
                    accountId = spokenAccount
                }
            }
        }
    }

    private var addMicGlyphName: String {
        if micSession.isLocked { return "stop.fill" }
        if speech.isListening { return "waveform" }
        return "mic.fill"
    }

    private func handleMicSessionEvent(_ event: MicHoldSession.Event) {
        switch event {
        case .began:
            speech.recoverStaleFailedStatus()
            Haptics.prepare()
            applySilencePolicyForCurrentSession()
            // Always restart so a quick re-press cancels a prior release-tail.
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
            clearVoiceFilledFields()
            Haptics.warning()
        }
    }

    private func clearVoiceFilledFields() {
        draft = nil
        amountText = ""
        note = ""
        autoAssigned = false
        speech.clearTranscript()
    }

    private func abandonMicForBackground() {
        guard micSession.isActive || speech.isListening else {
            speech.recoverStaleFailedStatus()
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
            speech.armSilenceFinishIfNeeded()
        } else {
            speech.allowsSilenceFinish = false
            speech.silenceFinishNanoseconds = MicHoldSession.defaultSilenceNanoseconds
        }
    }

    private var addMicGestureDisabled: Bool {
        if case .unavailable = speech.status { return true }
        if case .requestingPermission = speech.status { return true }
        return false
    }

    private var voiceBlock: some View {
        Group {
            VStack(spacing: 16) {
                if case .unavailable(let message) = speech.status {
                    Label(message, systemImage: "mic.slash.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                } else {
                    // Coach copy lives in onboarding / Settings «Show intro»;
                    // Add keeps only live transcript / errors under the mic.
                    HoldToTalkMicControl(
                        session: $micSession,
                        disabled: addMicGestureDisabled,
                        listening: speech.isListening,
                        compact: true,
                        onEvent: handleMicSessionEvent
                    ) {
                        Image(systemName: addMicGlyphName)
                            .font(.system(size: 28, weight: .medium))
                            .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                            .symbolEffect(
                                .pulse,
                                isActive: speech.isListening && !micSession.isLocked && !reduceMotion
                            )
                            .quietInteractiveGlassCircle(
                                listening: speech.isListening || micSession.isLocked,
                                diameter: 84
                            )
                            .animation(reduceMotion ? nil : AppTheme.springSnappy, value: speech.isListening)
                            .animation(reduceMotion ? nil : AppTheme.springSnappy, value: micSession.isLocked)
                    }
                    .accessibilityValue(
                        micSession.isLocked
                            ? L10n.string("voice.locked")
                            : (speech.isListening ? L10n.string("voice.listening") : "")
                    )

                    if case .failed(let message) = speech.status {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    } else if !speech.transcript.isEmpty {
                        Text("“\(speech.transcript)”")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    if draft != nil {
                        Button(L10n.string("voice.clear")) {
                            clearVoiceFilledFields()
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var formBlock: some View {
        Group {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    L10n.text("field.amount")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    TextField("0", text: $amountText)
                        .keyboardType(.decimalPad)
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .focused($formFocus, equals: .amount)
                }
                .id(FormFocus.amount)

                VStack(alignment: .leading, spacing: 6) {
                    L10n.text("field.currency")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    CurrencyChipPicker(selection: $entryCurrency)
                }

                VStack(alignment: .leading, spacing: 6) {
                    L10n.text("field.type")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        typeChip(.expense, title: L10n.string("type.expense"))
                        typeChip(.income, title: L10n.string("type.income"))
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        L10n.text("field.category")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if autoAssigned {
                            L10n.text("category.auto")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(.thinMaterial, in: AppTheme.continuousRect(AppTheme.radiusControl))
                                .foregroundStyle(.secondary)
                                .accessibilityLabel(L10n.string("category.hint.learned"))
                        }
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(availableCategories, id: \.id) { cat in
                            Button {
                                if categoryId != cat.id { Haptics.selection() }
                                withAnimation(reduceMotion ? nil : AppTheme.springSnappy) {
                                    categoryId = cat.id
                                }
                                autoAssigned = false
                            } label: {
                                HStack(spacing: 8) {
                                    CategoryGlyph(
                                        symbolName: cat.symbolName,
                                        colorHex: cat.colorHex,
                                        size: 26
                                    )
                                    Text(cat.displayName())
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(8)
                                .glassChip(selected: categoryId == cat.id, glideIn: chipGlide, groupId: "category")
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if autoAssigned {
                        L10n.text("category.hint.learned")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("add.category.hint")
                    }
                }
                .id("add.categories")

                VStack(alignment: .leading, spacing: 6) {
                    L10n.text("field.payment")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    AppSheetSegmentedPicker(selection: $paymentMethod) {
                        ForEach(PaymentMethod.allCases) { method in
                            Text(verbatim: method.title).tag(method)
                        }
                    }
                }

                AccountPickerField(accounts: accounts, selectedId: $accountId)

                VStack(alignment: .leading, spacing: 6) {
                    L10n.text("field.note")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    TextField(L10n.string("field.notePlaceholder"), text: $note, axis: .vertical)
                        .lineLimit(2...4)
                        .submitLabel(.done)
                        .focused($formFocus, equals: .note)
                        .onSubmit {
                            formFocus = nil
                            CheckMoneyKeyboard.dismiss()
                        }
                }
                .id(FormFocus.note)

                DatePicker(selection: $date, displayedComponents: .date) {
                        L10n.text("field.date")
                    }
                .datePickerStyle(.compact)
            }
        }
    }

    private func typeChip(_ value: TransactionType, title: String) -> some View {
        Button {
            if type != value { Haptics.selection() }
            withAnimation(reduceMotion ? nil : AppTheme.springSnappy) {
                type = value
            }
            autoAssigned = false
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .frame(minHeight: AppTheme.sheetControlHeight)
                .glassChip(selected: type == value, glideIn: chipGlide, groupId: "type")
                .foregroundStyle(type == value ? Color.primary : Color.secondary)
        }
        .buttonStyle(.plain)
    }

    private func save() {
        let normalized = amountText.replacingOccurrences(of: ",", with: ".")
        guard let amount = Double(normalized), amount > 0 else { return }
        guard let categoryId else { return }

        let resolvedAccount = accounts.contains(where: { $0.id == accountId && !$0.isArchived })
            ? accountId
            : AccountCatalog.primaryId(in: accounts)
        let tx = MoneyTransaction(
            amount: (amount * 100).rounded() / 100,
            type: type,
            categoryId: categoryId,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            date: date,
            source: mode == .voice ? .voice : .manual,
            currency: entryCurrency,
            paymentMethod: paymentMethod,
            accountId: resolvedAccount
        )
        modelContext.insert(tx)
        guard (try? modelContext.save()) != nil else {
            modelContext.delete(tx)
            Haptics.error()
            return
        }
        Haptics.saved()
        rememberSmartCategory(
            note: tx.note ?? "",
            phrase: draft?.rawText ?? "",
            chosenCategoryId: categoryId,
            wasAutoAssigned: autoAssigned
        )
        PhoneWatchSync.shared.pushSnapshot()
        if type == .expense, let account = accounts.first(where: { $0.id == resolvedAccount }) {
            let all = (try? modelContext.fetch(FetchDescriptor<MoneyTransaction>())) ?? []
            Task {
                await AccountLimitService.evaluateAndNotify(
                    account: account,
                    transactions: all,
                    settings: settings
                )
            }
        }

        amountText = ""
        note = ""
        draft = nil
        autoAssigned = false
        speech.clearTranscript()
        if embeddedInSheet {
            dismiss()
        }
    }

    /// On-device «word / merchant → category» (CM-7). No network, geo, or Wallet API.
    private func rememberSmartCategory(
        note: String,
        phrase: String,
        chosenCategoryId: String,
        wasAutoAssigned: Bool
    ) {
        guard chosenCategoryId != "savings" else { return }
        let corpus = [phrase, note]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !corpus.isEmpty else { return }
        let allowed = Set(categories.map(\.id))
        if wasAutoAssigned {
            SharedCategoryLearning.rememberObservation(
                text: corpus,
                categoryId: chosenCategoryId,
                allowedCategoryIds: allowed
            )
        } else {
            SharedCategoryLearning.rememberCorrection(
                text: corpus,
                categoryId: chosenCategoryId,
                allowedCategoryIds: allowed
            )
        }
        let merchantSource = note.isEmpty ? phrase : note
        if MerchantCategoryRules.key(for: merchantSource) != nil {
            MerchantCategoryRules.remember(merchant: merchantSource, categoryId: chosenCategoryId)
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
