import SwiftUI
import WatchKit

/// Tap mic → system dictation → SharedVoiceParser.parseMany → confirm when needed → sync.
struct WatchDictateView: View {
    @EnvironmentObject private var store: WatchStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var speech = WatchSpeechRecognizer()

    @State private var statusLine: String = ""
    @State private var flashSaved = false
    @State private var sheetText = ""
    @State private var showFallbackSheet = false
    @State private var pendingDrafts: [SharedVoiceDraft] = []
    @State private var showBatchConfirm = false
    @State private var confirmHapticTick = 0
    @FocusState private var sheetFocused: Bool

    private var languageCode: String { WatchStore.uiLanguageCode }
    private var isRussian: Bool { WatchL10n.usesSlavicCategoryNames }

    private var categories: [SharedCategoryDTO] {
        store.snapshot.categories.isEmpty
            ? SharedSeed.defaultExpenseCategories
            : store.snapshot.categories
    }

    /// Idle recent rows under the mic (up to 3) — multi-item saves stay visible as separate lines.
    private var recentPreviewLines: [String] {
        Array(store.snapshot.recent.prefix(3)).map { tx in
            WatchExpenseLine.format(tx: tx, categories: categories, languageCode: languageCode)
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            Text(WatchL10n.tr(ru: "CheckMoney", be: "CheckMoney", en: "CheckMoney"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

            Spacer(minLength: 2)

            micButton

            Spacer(minLength: 2)

            if flashSaved, !store.lastSavedLines.isEmpty {
                VStack(spacing: 2) {
                    ForEach(Array(store.lastSavedLines.enumerated()), id: \.offset) { _, line in
                        BynText(line, style: .caption, weight: .semibold, monospacedDigit: true)
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .transition(.opacity)
            } else if !statusLine.isEmpty {
                Text(statusLine)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.85)
            } else if !recentPreviewLines.isEmpty {
                VStack(spacing: 1) {
                    ForEach(Array(recentPreviewLines.enumerated()), id: \.offset) { _, line in
                        BynText(line, style: .caption2, monospacedDigit: true)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
            } else {
                Text(WatchL10n.tr(ru: "Пока пусто", be: "Пакуль пуста", en: "Nothing yet"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 4)
        .task {
            speech.onUtteranceFinished = { text in
                handleFinished(text)
            }
            await speech.prepare()
            #if DEBUG
            let fails = SharedVoiceParser.debugSelfCheck(categories: categories)
            if !fails.isEmpty {
                print("⚠️ Watch SharedVoiceParser self-check failed (\(fails.count)): \(fails.joined(separator: " | "))")
            }
            #endif
        }
        .onAppear {
            if WatchQuickAction.consume() == .dictate {
                startDictation()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .watchStartDictate)) { _ in
            // Warm Action Button path: clear the cold-launch flag so next relaunch
            // does not auto-start an orphan dictate.
            _ = WatchQuickAction.consume()
            startDictation()
        }
        .sensoryFeedback(.success, trigger: confirmHapticTick)
        .sheet(isPresented: $showFallbackSheet, onDismiss: {
            // Swipe-down without Готово used to leave presentSystemDictation=true → stuck mic.
            if speech.presentSystemDictation || speech.isListening {
                speech.cancelPresentation()
            }
        }) {
            NavigationStack {
                Form {
                    TextField(
                        WatchL10n.tr(ru: "Сумма и категория...", be: "Сума і катэгорыя...", en: "Amount and category..."),
                        text: $sheetText
                    )
                    .focused($sheetFocused)
                    .textInputAutocapitalization(.never)
                }
                .navigationTitle(WatchL10n.tr(ru: "Диктовка", be: "Дыктоўка", en: "Dictate"))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(WatchL10n.tr(ru: "Готово", be: "Гатова", en: "Done")) {
                            let text = sheetText
                            showFallbackSheet = false
                            speech.complete(with: text)
                        }
                        .disabled(sheetText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .onAppear { sheetFocused = true }
        }
        .sheet(isPresented: $showBatchConfirm) {
            WatchBatchConfirmView(
                drafts: pendingDrafts,
                categories: categories,
                displayCurrency: store.snapshot.displayCurrency,
                languageCode: languageCode,
                isRussian: isRussian,
                onConfirm: { drafts in
                    showBatchConfirm = false
                    commitDrafts(drafts)
                },
                onCancel: {
                    showBatchConfirm = false
                    pendingDrafts = []
                    statusLine = WatchL10n.tr(ru: "Отменено", be: "Адменена", en: "Cancelled")
                }
            )
        }
        .onChange(of: speech.presentSystemDictation) { _, presenting in
            if presenting {
                Task {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    if speech.needsSwiftUIFallback {
                        sheetText = ""
                        showFallbackSheet = true
                    }
                }
            } else {
                showFallbackSheet = false
            }
        }
    }

    private var micButton: some View {
        ZStack {
            Circle()
                .fill(speech.isListening
                      ? Color.red.opacity(0.85)
                      : Color.accentColor.opacity(0.9))
                .frame(width: 88, height: 88)
                .scaleEffect(reduceMotion ? 1.0 : (speech.isListening ? 1.06 : 1.0))

            Image(systemName: speech.isListening ? "waveform" : "mic.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
        }
        .accessibilityLabel(WatchL10n.tr(ru: "Диктовка", be: "Дыктоўка", en: "Dictate"))
        .accessibilityHint(
            WatchL10n.tr(
                ru: "Записать трату голосом",
                be: "Запісаць трату голасам",
                en: "Record an expense by voice"
            )
        )
        .onTapGesture { startDictation() }
        .sensoryFeedback(.impact(weight: .medium), trigger: speech.isListening)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: speech.isListening)
    }

    private func startDictation() {
        guard !speech.isListening else { return }
        flashSaved = false
        statusLine = WatchL10n.tr(ru: "Говорите...", be: "Гаварыце...", en: "Listening...")
        WKInterfaceDevice.current().play(.start)
        speech.start()
    }

    private func handleFinished(_ text: String) {
        showFallbackSheet = false
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusLine = WatchL10n.tr(ru: "Не расслышала, еще раз", be: "Не расчула, яшчэ раз", en: "Didn't catch that, retry")
            return
        }

        // Same multi-item path as iPhone (`VoiceParser.parseMany` → SharedVoiceParser).
        var drafts = SharedVoiceParser.parseMany(
            rawText: trimmed,
            categories: categories,
            bareRubleCurrency: store.snapshot.bareRubleCurrencyRaw
        )
        SharedVoiceParser.applyAccountMention(
            to: &drafts,
            accounts: store.snapshot.accounts
        )
        SharedVoiceParser.applyTransferMention(
            to: &drafts,
            accounts: store.snapshot.accounts
        )
        let usable = drafts.filter { draft in
            guard let amount = draft.amount else { return false }
            return amount > 0 && amount.isFinite
        }
        guard !usable.isEmpty else {
            statusLine = WatchL10n.tr(ru: "Нет суммы, повторите", be: "Няма сумы, паўтарыце", en: "No amount, try again")
            return
        }

        if usable.count >= 2 {
            pendingDrafts = usable
            showBatchConfirm = true
            statusLine = ""
            return
        }

        let first = usable[0]
        if first.isAutosaveReady {
            commitDrafts([first])
            return
        }
        // Single row without a confident category — still confirm on Watch (tiny preview).
        pendingDrafts = [first]
        showBatchConfirm = true
        statusLine = ""
    }

    private func commitDrafts(_ drafts: [SharedVoiceDraft]) {
        let count = store.saveDrafts(drafts, defaultCurrency: store.snapshot.displayCurrency)
        pendingDrafts = []
        guard count > 0 else {
            statusLine = WatchL10n.tr(ru: "Нет суммы, повторите", be: "Няма сумы, паўтарыце", en: "No amount, try again")
            return
        }
        flashSaved = true
        statusLine = ""
        confirmHapticTick &+= 1
        WKInterfaceDevice.current().play(.success)
        Task {
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            flashSaved = false
        }
    }
}

/// Compact multi-row confirm — one list row per draft (amount first).
private struct WatchBatchConfirmView: View {
    let drafts: [SharedVoiceDraft]
    let categories: [SharedCategoryDTO]
    let displayCurrency: SharedCurrencyCode
    let languageCode: String
    let isRussian: Bool
    let onConfirm: ([SharedVoiceDraft]) -> Void
    let onCancel: () -> Void

    private var batchTotal: Double {
        drafts.reduce(0) { partial, draft in
            let amount = draft.amount ?? 0
            return partial + ((draft.typeRaw ?? "expense") == "income" ? amount : amount)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(drafts.enumerated()), id: \.offset) { _, draft in
                        VStack(alignment: .leading, spacing: 2) {
                            // Amounts may include currency; BYN is `"Br"` on watchOS
                            // (CurrencyAmountFormat) — BynText plainifies any leftover PUA.
                            BynText(rowTitle(for: draft), style: .headline, monospacedDigit: true)
                                .lineLimit(2)
                                .minimumScaleFactor(0.8)
                            if !secondaryNote(for: draft).isEmpty {
                                Text(secondaryNote(for: draft))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .accessibilityLabel(
                            CurrencyAmountFormat.plainifying(rowTitle(for: draft))
                        )
                    }
                } header: {
                    Text(WatchL10n.tr(
                          ru: "Сохранить \(drafts.count)?",
                          be: "Захаваць \(drafts.count)?",
                          en: "Save \(drafts.count)?"))
                } footer: {
                    HStack(spacing: 4) {
                        Text(WatchL10n.tr(ru: "Всего -", be: "Усяго -", en: "Total -"))
                            .font(.caption2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        BynText(
                            SharedMoneyFormat.currency(batchTotal, code: displayCurrency),
                            style: .caption2,
                            monospacedDigit: true
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(WatchL10n.tr(ru: "Отмена", be: "Адмена", en: "Cancel"), action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(WatchL10n.tr(ru: "Сохранить", be: "Захаваць", en: "Save")) {
                        onConfirm(drafts)
                    }
                }
            }
        }
    }

    private func rowTitle(for draft: SharedVoiceDraft) -> String {
        WatchExpenseLine.format(
            amount: draft.amount ?? 0,
            typeRaw: draft.typeRaw ?? "expense",
            currencyRaw: draft.currencyRaw,
            defaultCurrency: displayCurrency,
            categoryId: draft.categoryId,
            note: draft.note,
            categories: categories,
            languageCode: languageCode
        )
    }

    /// Extra note only when the title already used the category name (note empty / same).
    private func secondaryNote(for draft: SharedVoiceDraft) -> String {
        let note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty else { return "" }
        let label = WatchExpenseLine.displayLabel(
            categoryId: draft.categoryId,
            note: note,
            categories: categories,
            languageCode: languageCode
        )
        // Title already includes the note — skip duplicate subtitle.
        if rowTitle(for: draft).localizedCaseInsensitiveContains(label) {
            return ""
        }
        return note
    }
}
