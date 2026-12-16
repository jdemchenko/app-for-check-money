import SwiftUI
import SwiftData

/// Hold-to-talk sheet that always books onto the active shared budget (no personal choice).
struct SharedBudgetVoiceEntryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \MoneyCategory.sortOrder) private var categories: [MoneyCategory]
    @ObservedObject private var shareService = SharedBudgetService.shared
    @ObservedObject private var currencySettings = CurrencySettings.shared
    @StateObject private var speech = SpeechRecognizer()
    @State private var micSession = MicHoldSession()
    @State private var pendingDraft: VoiceDraft?
    @State private var pendingBatch: [VoiceDraft]?
    @State private var pendingBatchPhrase = ""
    @State private var overrideCategoryId: String?
    @State private var selectedAccountId: String = VoiceLedgerDestination.sharedRootToken
    @State private var statusMessage: String?

    private var sharedAccounts: [SharedBudgetAccount] {
        shareService.state?.accounts ?? []
    }

    private var micGestureDisabled: Bool {
        switch speech.status {
        case .unavailable, .requestingPermission:
            return true
        default:
            return false
        }
    }

    var body: some View {
        if ProductFeatures.sharedBudgetEnabled {
            voiceChrome
        } else {
            EmptyView()
        }
    }

    private var voiceChrome: some View {
        NavigationStack {
            ZStack {
                VStack(spacing: 16) {
                    HoldToTalkMicControl(
                        session: $micSession,
                        disabled: micGestureDisabled,
                        listening: speech.isListening,
                        onEvent: handleMicSessionEvent
                    ) {
                        Image(systemName: micSession.isLocked ? "stop.fill" : "mic.fill")
                            .font(.system(size: 30, weight: .medium))
                            .quietInteractiveGlassCircle(listening: speech.isListening || micSession.isLocked)
                            .frame(minWidth: AppTheme.touchMin, minHeight: AppTheme.touchMin)
                    }
                    .accessibilityIdentifier("share.voice.mic")

                    Text(micTitle)
                        .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)

                    if speech.isListening, !speech.transcript.isEmpty {
                        Text("“\(speech.transcript)”")
                            .font(.footnote)
                            .themeSecondary()
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                    }

                    if let statusMessage {
                        Text(statusMessage)
                            .font(.caption)
                            .themeTertiary()
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let batch = pendingBatch {
                    VoiceBatchConfirmView(
                        phrase: pendingBatchPhrase.isEmpty
                            ? batch.map(\.rawText).joined(separator: " · ")
                            : pendingBatchPhrase,
                        drafts: batch,
                        categories: categories,
                        accounts: [],
                        displayCurrency: shareService.state?.currency ?? currencySettings.displayCurrency,
                        entryCurrency: currencySettings.entryCurrency,
                        sharedActive: true,
                        sharedAccounts: sharedAccounts,
                        sharedOnly: true,
                        onConfirm: { resolved in
                            Task { await saveBatchShared(resolved) }
                        },
                        onCancel: {
                            pendingBatch = nil
                            pendingBatchPhrase = ""
                        }
                    )
                }
            }
            .liquidScreen()
            .navigationTitle(L10n.string("share.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
            .sheet(item: pendingDraftBox) { box in
                ConfirmDraftSheet(
                    draft: box.draft,
                    categories: categories,
                    accounts: [],
                    categoryId: Binding(
                        get: { overrideCategoryId ?? box.draft.categoryId ?? "" },
                        set: { overrideCategoryId = $0 }
                    ),
                    accountId: $selectedAccountId,
                    sharedActive: true,
                    sharedAccounts: sharedAccounts,
                    sharedOnly: true,
                    onCancel: {
                        pendingDraft = nil
                        overrideCategoryId = nil
                    },
                    onSave: { categoryId, accountId in
                        Task { await saveShared(box.draft, categoryId: categoryId, selectionId: accountId) }
                    }
                )
                .presentationDetents(categories.count > 6 ? [.large, .medium] : [.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(AppTheme.radiusPanel)
            }
            .onAppear {
                selectedAccountId = VoiceLedgerDestination.resolvedSharedSelectionId(
                    sharedAccounts: sharedAccounts
                )
                // Do not flip Settings "Voice records to" — Spaces mic is shared-only in-session.
                speech.allowsSilenceFinish = false
                speech.silenceFinishNanoseconds = MicHoldSession.defaultSilenceNanoseconds
                speech.onUtteranceFinished = { text in
                    if micSession.isHolding { return }
                    micSession.reset()
                    handleUtterance(text)
                }
                speech.onEngineAbandoned = {
                    if micSession.isHolding { return }
                    micSession.reset()
                }
                Task(priority: .utility) {
                    await speech.prepare()
                }
            }
        }
    }

    private var micTitle: String {
        if micSession.isLocked { return L10n.string("voice.locked") }
        if speech.isListening { return L10n.string("voice.listening") }
        return L10n.string("home.quickEntry")
    }

    private var pendingDraftBox: Binding<PendingSharedDraftBox?> {
        Binding(
            get: { pendingDraft.map { PendingSharedDraftBox(draft: $0) } },
            set: { pendingDraft = $0?.draft }
        )
    }

    private func handleMicSessionEvent(_ event: MicHoldSession.Event) {
        switch event {
        case .began:
            statusMessage = nil
            speech.recoverStaleFailedStatus()
            Haptics.prepare()
            if micSession.isLocked {
                speech.allowsSilenceFinish = true
                speech.silenceFinishNanoseconds = MicHoldSession.lockedSilenceNanoseconds
            } else {
                speech.allowsSilenceFinish = false
                speech.silenceFinishNanoseconds = MicHoldSession.defaultSilenceNanoseconds
            }
            DispatchQueue.main.async {
                guard self.micSession.isActive else { return }
                self.speech.start()
            }
        case .locked:
            Haptics.micLock()
            speech.allowsSilenceFinish = true
            speech.silenceFinishNanoseconds = MicHoldSession.lockedSilenceNanoseconds
            speech.armSilenceFinishIfNeeded()
        case .finished:
            if speech.isListening {
                speech.stop()
            }
            Haptics.micUp()
        case .cancelled:
            speech.cancel()
            micSession.reset()
            statusMessage = nil
            Haptics.warning()
        }
    }

    private func handleUtterance(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = L10n.string("home.quickEntryEmpty")
            return
        }
        let drafts = VoiceParser.parseMany(
            rawText: trimmed,
            categories: categories,
            accounts: [],
            goals: []
        )
        guard let first = drafts.first else {
            statusMessage = L10n.string("home.quickEntryNoAmount")
            return
        }
        if drafts.count >= 2 {
            pendingBatchPhrase = trimmed
            pendingBatch = drafts
            speech.clearTranscript()
            return
        }
        if first.isAutosaveReady, let categoryId = first.categoryId {
            Task {
                await saveShared(
                    first,
                    categoryId: categoryId,
                    selectionId: selectedAccountId,
                    dismissAfter: true
                )
            }
            return
        }
        if first.amount != nil {
            overrideCategoryId = first.categoryMatchedByKeyword ? first.categoryId : ""
            pendingDraft = first
            speech.clearTranscript()
        } else {
            statusMessage = L10n.string("home.quickEntryNoAmount")
        }
    }

    @discardableResult
    private func saveShared(
        _ draft: VoiceDraft,
        categoryId: String,
        selectionId: String,
        dismissAfter: Bool = true
    ) async -> Bool {
        guard let amount = draft.amount, amount > 0, amount.isFinite else { return false }
        let catName = categories.first(where: { $0.id == categoryId })?.displayName()
            ?? L10n.string("share.uncategorized")
        let from = draft.currency ?? currencySettings.entryCurrency
        let to = shareService.state?.currency ?? .byn
        let converted = (CurrencyConverter.convert(amount, from: from, to: to) * 100).rounded() / 100
        let sharedAccountId = VoiceLedgerDestination.sharedAccountId(from: selectionId)
        VoiceLedgerDestination.remember(selectionId: selectionId)
        let savedId = await shareService.addTransaction(
            amount: converted,
            type: draft.type ?? .expense,
            note: draft.note.isEmpty ? nil : draft.note,
            categoryName: catName,
            date: draft.resolvedDate(),
            accountId: sharedAccountId
        )
        guard savedId != nil else {
            if !reduceMotion { Haptics.error() }
            statusMessage = shareService.state?.lastError ?? L10n.string("store.saveFailed")
            return false
        }
        if !reduceMotion { Haptics.saved() }
        statusMessage = nil
        speech.clearTranscript()
        pendingDraft = nil
        overrideCategoryId = nil
        if dismissAfter {
            pendingBatch = nil
            pendingBatchPhrase = ""
            dismiss()
        }
        return true
    }

    private func saveBatchShared(_ batch: [VoiceDraft]) async {
        // Keep-failed: successful rows persist; failed drafts stay in confirm (not true all-or-nothing) (V4-P2-2).
        var failed: [VoiceDraft] = []
        var savedCount = 0
        for draft in batch {
            guard let categoryId = draft.categoryId, !categoryId.isEmpty else {
                failed.append(draft)
                continue
            }
            let selection = draft.accountId.flatMap { id -> String? in
                VoiceLedgerDestination.isSharedSelection(id) ? id : nil
            } ?? selectedAccountId
            if await saveShared(draft, categoryId: categoryId, selectionId: selection, dismissAfter: false) {
                savedCount += 1
            } else {
                failed.append(draft)
            }
        }
        pendingBatchPhrase = ""
        if failed.isEmpty {
            pendingBatch = nil
            if savedCount > 0 { dismiss() }
            return
        }
        pendingBatch = failed
        if !reduceMotion { Haptics.error() }
        statusMessage = shareService.state?.lastError ?? L10n.string("store.saveFailed")
    }
}

private struct PendingSharedDraftBox: Identifiable {
    let draft: VoiceDraft
    var id: String { draft.rawText + String(draft.amount ?? -1) }
}
