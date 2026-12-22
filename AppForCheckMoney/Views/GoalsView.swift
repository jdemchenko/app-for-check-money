import SwiftUI
import SwiftData

struct GoalsView: View {
    private enum CreateFocus: Hashable {
        case name, amount
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \MoneyGoal.createdAt, order: .reverse) private var goals: [MoneyGoal]
    @Query(sort: \MoneyAccount.sortOrder) private var accounts: [MoneyAccount]
    @Query private var transactions: [MoneyTransaction]
    @EnvironmentObject private var settings: AppSettingsStore
    @ObservedObject private var shareService = SharedBudgetService.shared

    @State private var name = ""
    @State private var targetText = ""
    @State private var accountId: String = AccountIDs.cashBYN
    /// Top-up / edit / delete by store identity — never hold a SwiftData model in `@State`
    /// (CloudKit replace after save can delete the stale reference). Prefer `persistentModelID`
    /// over the mutable business `id` string (CM-79 / CM-189 / CM-191).
    @State private var topUpPersistentID: PersistentIdentifier?
    @State private var topUpText = ""
    @State private var contributeSharedGoal: SharedBudgetGoal?
    @State private var contributeText = ""
    @State private var editingPersistentID: PersistentIdentifier?
    @State private var pendingDeletePersistentID: PersistentIdentifier?
    @State private var pendingDeleteShared: SharedBudgetGoal?
    @State private var saveError: String?
    @State private var showCreate = false
    @State private var showCreateShared = false
    @State private var sharedGoalName = ""
    @State private var sharedGoalTargetText = ""
    @FocusState private var createFocus: CreateFocus?

    private let createFields: [CreateFocus] = [.name, .amount]

    private var canCreateSharedGoal: Bool {
        ProductFeatures.sharedBudgetEnabled && shareService.state?.canMutateLedger == true
    }

    private var sharedGoals: [SharedBudgetGoal] {
        guard canCreateSharedGoal else { return [] }
        return shareService.state?.goals ?? []
    }

    private var listIsEmpty: Bool {
        goals.isEmpty && sharedGoals.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if listIsEmpty {
                        ContentUnavailableView(
                            L10n.string("goals.empty"),
                            systemImage: "target",
                            description: L10n.text("goals.emptyHint")
                        )
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                    } else {
                        ForEach(sharedGoals) { goal in
                            sharedGoalCard(goal)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        requestDeleteShared(goal)
                                    } label: {
                                        Label(L10n.string("common.delete"), systemImage: "trash")
                                    }
                                }
                                .contextMenu {
                                    Button {
                                        beginContributeShared(goal)
                                    } label: {
                                        Label(L10n.string("share.goal.contribute"), systemImage: "plus.circle")
                                    }
                                    .disabled(goal.isCompleted)
                                    Button(role: .destructive) {
                                        requestDeleteShared(goal)
                                    } label: {
                                        Label(L10n.string("common.delete"), systemImage: "trash")
                                    }
                                }
                        }
                        ForEach(goals, id: \.persistentModelID) { goal in
                            goalCard(goal)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        requestDelete(goal)
                                    } label: {
                                        Label(L10n.string("common.delete"), systemImage: "trash")
                                    }
                                }
                                .contextMenu {
                                    Button {
                                        beginTopUp(goal)
                                    } label: {
                                        Label(L10n.string("goals.topUp"), systemImage: "plus.circle")
                                    }
                                    Button {
                                        beginEdit(goal)
                                    } label: {
                                        Label(L10n.string("common.edit"), systemImage: "pencil")
                                    }
                                    Button(role: .destructive) {
                                        requestDelete(goal)
                                    } label: {
                                        Label(L10n.string("common.delete"), systemImage: "trash")
                                    }
                                }
                        }
                    }
                }

                if let saveError {
                    Section {
                        Text(saveError).foregroundStyle(AppTheme.expense)
                    }
                }
            }
            .metalListScreen()
            .navigationTitle(L10n.string("goals.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if canCreateSharedGoal {
                        Menu {
                            Button {
                                name = ""
                                targetText = ""
                                accountId = AccountCatalog.primaryId(in: accounts)
                                showCreate = true
                            } label: {
                                Label(L10n.string("goals.add"), systemImage: "target")
                            }
                            Button {
                                sharedGoalName = ""
                                sharedGoalTargetText = ""
                                showCreateShared = true
                            } label: {
                                Label(L10n.string("goals.addShared"), systemImage: "person.2")
                            }
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel(L10n.string("goals.add"))
                    } else {
                        Button {
                            name = ""
                            targetText = ""
                            accountId = AccountCatalog.primaryId(in: accounts)
                            showCreate = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel(L10n.string("goals.add"))
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
            .overlay {
                if let pendingDeletePersistentID,
                   let goal = liveGoal(pendingDeletePersistentID) {
                    AppConfirmationDialog(
                        title: L10n.string("goals.deleteConfirm"),
                        message: L10n.string("common.deleteHint"),
                        confirmTitle: L10n.string("common.delete"),
                        confirmDestructive: true,
                        onConfirm: {
                            self.pendingDeletePersistentID = nil
                            deleteGoal(goal)
                        },
                        onCancel: { self.pendingDeletePersistentID = nil }
                    )
                } else if let pendingDeleteShared {
                    AppConfirmationDialog(
                        title: String(
                            format: L10n.string("share.goal.deleteConfirm"),
                            pendingDeleteShared.name
                        ),
                        message: L10n.string("common.deleteHint"),
                        confirmTitle: L10n.string("common.delete"),
                        confirmDestructive: true,
                        onConfirm: {
                            let id = pendingDeleteShared.id
                            self.pendingDeleteShared = nil
                            Task { await shareService.deleteGoal(id: id) }
                        },
                        onCancel: { self.pendingDeleteShared = nil }
                    )
                }
            }
            .animation(.easeOut(duration: 0.2), value: pendingDeletePersistentID)
            .animation(.easeOut(duration: 0.2), value: pendingDeleteShared?.id)
            .sheet(isPresented: $showCreate) {
                goalCreateSheet
            }
            .sheet(isPresented: $showCreateShared) {
                sharedGoalCreateSheet
            }
            .sheet(isPresented: Binding(
                get: { topUpPersistentID != nil },
                set: { if !$0 { topUpPersistentID = nil; topUpText = "" } }
            )) {
                if let topUpPersistentID,
                   let goal = liveGoal(topUpPersistentID) {
                    topUpSheet(goal)
                }
            }
            .sheet(item: $contributeSharedGoal) { goal in
                sharedContributeSheet(goal)
            }
            .sheet(isPresented: Binding(
                get: { editingPersistentID != nil },
                set: { if !$0 { editingPersistentID = nil } }
            )) {
                if let editingPersistentID,
                   let goal = liveGoal(editingPersistentID) {
                    GoalEditSheet(goal: goal, accounts: accounts)
                }
            }
        }
    }

    private var goalCreateSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.string("goals.name"), text: $name)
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
                    TextField(L10n.string("goals.target"), text: $targetText)
                        .keyboardType(.decimalPad)
                        .focused($createFocus, equals: .amount)
                    AccountPickerField(
                        accounts: accounts,
                        selectedId: $accountId,
                        label: L10n.string("goals.sourceAccount")
                    )
                }
            }
            .metalListScreen()
            .checkMoneyFormKeyboard(focus: $createFocus, orderedFields: createFields)
            .navigationTitle(L10n.string("goals.add"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { showCreate = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) {
                        createGoal()
                        showCreate = false
                    }
                    .disabled(
                        name.trimmingCharacters(in: .whitespaces).isEmpty
                            || (Double(targetText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0
                    )
                }
            }
            .onAppear { createFocus = .name }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var sharedGoalCreateSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.string("share.goal.name"), text: $sharedGoalName)
                        .textInputAutocapitalization(.sentences)
                    TextField(L10n.string("share.goal.target"), text: $sharedGoalTargetText)
                        .keyboardType(.decimalPad)
                }
            }
            .metalListScreen()
            .navigationTitle(L10n.string("goals.addShared"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { showCreateShared = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) {
                        Task { await createSharedGoalFromGoalsView() }
                    }
                    .disabled(
                        sharedGoalName.trimmingCharacters(in: .whitespaces).isEmpty
                            || (Double(sharedGoalTargetText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0
                            || shareService.isBusy
                    )
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func createSharedGoalFromGoalsView() async {
        let target = Double(sharedGoalTargetText.replacingOccurrences(of: ",", with: ".")) ?? 0
        let trimmed = sharedGoalName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard target > 0, !trimmed.isEmpty else { return }
        await shareService.createGoal(name: trimmed, targetAmount: target)
        showCreateShared = false
        sharedGoalName = ""
        sharedGoalTargetText = ""
    }

    private func sharedGoalCard(_ goal: SharedBudgetGoal) -> some View {
        let currency = shareService.state?.currency ?? .byn
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(goal.name).font(.subheadline.weight(.semibold))
                Text(L10n.string("goals.sharedBadge"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AppTheme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background {
                        Capsule().fill(AppTheme.accent.opacity(0.12))
                    }
                    .accessibilityLabel(L10n.string("goals.sharedBadge"))
                Spacer()
                if goal.isCompleted {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }
            ProgressView(value: goal.progressRatio)
                .tint(AppTheme.accent)
            HStack {
                BynText(
                    MoneyFormat.currency(goal.currentAmount, code: currency),
                    style: .caption,
                    monospacedDigit: true
                )
                Text("/")
                BynText(
                    MoneyFormat.currency(goal.targetAmount, code: currency),
                    style: .caption,
                    monospacedDigit: true
                )
                Spacer()
                Text("\(Int((goal.progressRatio * 100).rounded()))%")
                    .font(.caption)
                    .themeTertiary()
            }
            .foregroundStyle(.secondary)

            // Contribute / mark-done only — never put Delete next to Contribute in a Form
            // HStack (destructive role can steal taps / surface confirm too early).
            // Delete is swipe, context menu, or VoiceOver action → QuietConfirm only.
            HStack(spacing: 12) {
                Button(L10n.string("share.goal.contribute")) {
                    beginContributeShared(goal)
                }
                .buttonStyle(.borderless)
                .font(.caption.weight(.semibold))
                .disabled(goal.isCompleted)
                Spacer()
                if !goal.isCompleted, goal.progressRatio >= 1 {
                    Button(L10n.string("share.goal.markDone")) {
                        Task { await shareService.markGoalCompleted(goal.id) }
                    }
                    .buttonStyle(.borderless)
                    .font(.caption.weight(.semibold))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            [
                goal.name,
                L10n.string("goals.sharedBadge"),
                MoneyFormat.spoken(goal.currentAmount, code: currency),
                MoneyFormat.spoken(goal.targetAmount, code: currency),
            ].joined(separator: ", ")
        )
        .accessibilityAction(named: L10n.string("share.goal.contribute")) {
            guard !goal.isCompleted else { return }
            beginContributeShared(goal)
        }
        .accessibilityAction(named: L10n.string("common.delete")) {
            requestDeleteShared(goal)
        }
    }

    private func goalCard(_ goal: MoneyGoal) -> some View {
        let progress = AccountLedger.goalProgress(
            goal: goal,
            accounts: accounts,
            transactions: transactions
        )
        let source = accounts.first { $0.id == goal.accountId }
        return Group {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(goal.name).font(.subheadline.weight(.semibold))
                    Spacer()
                    if goal.isCompleted {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
                ProgressView(value: progress.ratio)
                    .tint(.primary)
                HStack {
                    BynText(MoneyFormat.currency(progress.current, code: goal.currency), style: .caption, monospacedDigit: true)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("/")
                    BynText(MoneyFormat.currency(goal.targetAmount, code: goal.currency), style: .caption, monospacedDigit: true)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer()
                    Text("\(Int((progress.ratio * 100).rounded()))%")
                        .font(.caption)
                        .themeTertiary()
                }
                .foregroundStyle(.secondary)

                Text(
                    String(
                        format: L10n.string("goals.sourceFormat"),
                        source?.name ?? L10n.string("accounts.title")
                    )
                )
                .font(.caption2)
                .themeTertiary()

                // Top-up / edit / mark-done only — never put Delete next to Top up in a Form
                // HStack (destructive role can steal taps / surface confirm too early).
                // Delete is swipe, context menu, or VoiceOver action → QuietConfirm only.
                HStack(spacing: 12) {
                    Button(L10n.string("goals.topUp")) {
                        beginTopUp(goal)
                    }
                    .buttonStyle(.borderless)
                    .font(.caption.weight(.semibold))
                    Button(L10n.string("common.edit")) { beginEdit(goal) }
                        .buttonStyle(.borderless)
                        .font(.caption.weight(.semibold))
                    Spacer()
                    if !goal.isCompleted, progress.ratio >= 1 {
                        Button(L10n.string("goals.markDone")) {
                            markGoalDone(goal)
                        }
                        .buttonStyle(.borderless)
                        .font(.caption.weight(.semibold))
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(goalSpokenLabel(goal, progress: progress, sourceName: source?.name))
            .accessibilityHint(L10n.string("a11y.row.openHint"))
            .accessibilityInputLabels([
                goal.name,
                L10n.string("goals.title"),
                L10n.string("a11y.voice.goal"),
            ])
            .accessibilityAction(named: L10n.string("goals.topUp")) {
                beginTopUp(goal)
            }
            .accessibilityAction(named: L10n.string("common.edit")) {
                beginEdit(goal)
            }
            .accessibilityAction(named: L10n.string("common.delete")) {
                requestDelete(goal)
            }
        }
    }

    private func goalSpokenLabel(
        _ goal: MoneyGoal,
        progress: (current: Double, ratio: Double),
        sourceName: String?
    ) -> String {
        var parts = [goal.name]
        parts.append(MoneyFormat.spoken(progress.current, code: goal.currency))
        parts.append(MoneyFormat.spoken(goal.targetAmount, code: goal.currency))
        parts.append("\(Int((progress.ratio * 100).rounded()))%")
        if goal.isCompleted {
            parts.append(L10n.string("goals.markDone"))
        }
        if let sourceName {
            parts.append(String(format: L10n.string("goals.sourceFormat"), sourceName))
        }
        return CurrencyAmountFormat.plainifying(parts.joined(separator: ", "))
    }

    private func topUpSheet(_ goal: MoneyGoal) -> some View {
        GoalTopUpSheet(
            goal: goal,
            accountName: accounts.first { $0.id == goal.accountId }?.name ?? "",
            topUpText: $topUpText,
            onCancel: {
                topUpPersistentID = nil
                topUpText = ""
            },
            onSave: { confirmTopUp(goal) }
        )
    }

    private func sharedContributeSheet(_ goal: SharedBudgetGoal) -> some View {
        NavigationStack {
            Form {
                Section {
                    BynText(
                        MoneyFormat.currency(goal.currentAmount, code: shareService.state?.currency ?? .byn)
                            + " / "
                            + MoneyFormat.currency(goal.targetAmount, code: shareService.state?.currency ?? .byn),
                        style: .body,
                        weight: .semibold,
                        monospacedDigit: true
                    )
                    TextField(L10n.string("share.goal.contributeAmount"), text: $contributeText)
                        .keyboardType(.decimalPad)
                } header: {
                    Text(goal.name)
                }
            }
            .metalListScreen()
            .navigationTitle(L10n.string("share.goal.contribute"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) {
                        contributeSharedGoal = nil
                        contributeText = ""
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("share.goal.contribute")) {
                        Task { await submitSharedContribution(goal) }
                    }
                    .disabled(
                        shareService.isBusy
                            || (Double(contributeText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0
                    )
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func liveGoal(_ id: PersistentIdentifier) -> MoneyGoal? {
        goals.first { $0.persistentModelID == id && !$0.isDeleted }
    }

    private func beginTopUp(_ goal: MoneyGoal) {
        // Top-up and delete confirms must never overlap (CM-191).
        pendingDeletePersistentID = nil
        editingPersistentID = nil
        topUpText = ""
        topUpPersistentID = goal.persistentModelID
    }

    private func beginEdit(_ goal: MoneyGoal) {
        pendingDeletePersistentID = nil
        topUpPersistentID = nil
        topUpText = ""
        editingPersistentID = goal.persistentModelID
    }

    private func requestDelete(_ goal: MoneyGoal) {
        topUpPersistentID = nil
        topUpText = ""
        editingPersistentID = nil
        pendingDeletePersistentID = goal.persistentModelID
    }

    private func beginContributeShared(_ goal: SharedBudgetGoal) {
        pendingDeleteShared = nil
        contributeText = ""
        contributeSharedGoal = goal
    }

    private func requestDeleteShared(_ goal: SharedBudgetGoal) {
        contributeSharedGoal = nil
        contributeText = ""
        pendingDeleteShared = goal
    }

    private func markGoalDone(_ goal: MoneyGoal) {
        guard !goal.isDeleted else { return }
        goal.isCompleted = true
        do {
            try modelContext.save()
            saveError = nil
            QuietMilestoneService.noteGoalAchieved(
                goalId: goal.id,
                goalName: goal.name
            )
        } catch {
            goal.isCompleted = false
            saveError = L10n.string("store.saveFailed")
        }
    }

    private func createGoal() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let target = Double(targetText.replacingOccurrences(of: ",", with: ".")), target > 0,
              !trimmed.isEmpty
        else { return }
        let resolvedAccount = accounts.contains(where: { $0.id == accountId && !$0.isArchived })
            ? accountId
            : AccountCatalog.primaryId(in: accounts)
        let currency = accounts.first { $0.id == resolvedAccount }?.currency ?? .byn
        let goal = MoneyGoal(
            name: trimmed,
            accountId: resolvedAccount,
            targetAmount: ((target * 100).rounded()) / 100,
            currency: currency
        )
        modelContext.insert(goal)
        guard persist() else {
            modelContext.delete(goal)
            Haptics.error()
            return
        }
        Haptics.saved()
        name = ""
        targetText = ""
    }

    private func confirmTopUp(_ goal: MoneyGoal) {
        let amount = Double(topUpText.replacingOccurrences(of: ",", with: ".")) ?? 0
        guard amount > 0 else { return }
        // Top-up only adds funds. Never delete, unlink, or recreate the goal (CM-191).
        guard !goal.isDeleted else { return }
        let liveAccountId = accounts.first(where: { $0.id == goal.accountId && !$0.isArchived })?.id
            ?? AccountCatalog.primaryId(in: accounts)
        if goal.accountId != liveAccountId {
            goal.accountId = liveAccountId
        }
        let tx = AccountLedger.makeGoalTopUpTransaction(goal: goal, amount: amount)
        modelContext.insert(tx)
        guard persist() else {
            modelContext.delete(tx)
            Haptics.error()
            return
        }
        Haptics.saved()
        PhoneWatchSync.shared.pushSnapshot()
        let all = (try? modelContext.fetch(FetchDescriptor<MoneyTransaction>())) ?? transactions
        if let account = accounts.first(where: { $0.id == goal.accountId }) {
            Task {
                await AccountLimitService.evaluateAndNotify(
                    account: account,
                    transactions: all,
                    settings: settings
                )
            }
        }
        let progress = AccountLedger.goalProgress(
            goal: goal,
            accounts: accounts,
            transactions: all
        )
        if progress.ratio >= 1 {
            QuietMilestoneService.noteGoalAchieved(goalId: goal.id, goalName: goal.name)
        }
        topUpPersistentID = nil
        topUpText = ""
    }

    private func submitSharedContribution(_ goal: SharedBudgetGoal) async {
        let amount = Double(contributeText.replacingOccurrences(of: ",", with: ".")) ?? 0
        guard amount > 0 else { return }
        let accountId = shareService.state?.accounts.first?.id
        let savedId = await shareService.contribute(toGoalId: goal.id, amount: amount, accountId: accountId)
        if savedId != nil {
            Haptics.saved()
            contributeSharedGoal = nil
            contributeText = ""
            saveError = nil
        } else {
            Haptics.error()
            saveError = shareService.state?.lastError ?? L10n.string("store.saveFailed")
        }
    }

    private func deleteGoal(_ goal: MoneyGoal) {
        // Keep linkKind=.goal so top-ups stay out of ordinary cashflow / Stats after goal delete.
        guard !goal.isDeleted else { return }
        modelContext.delete(goal)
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

private struct GoalTopUpSheet: View {
    let goal: MoneyGoal
    let accountName: String
    @Binding var topUpText: String
    let onCancel: () -> Void
    let onSave: () -> Void

    @FocusState private var amountFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(goal.name).font(.headline)
                    TextField(L10n.string("goals.topUpAmount"), text: $topUpText)
                        .keyboardType(.decimalPad)
                        .focused($amountFocused)
                    Text(String(format: L10n.string("goals.topUpHint"), accountName))
                        .font(.footnote)
                        .themeTertiary()
                }
                // Top-up sheet is Save/Cancel only. Do not put Delete here —
                // adding money must never offer to delete the goal (CM-191).
            }
            .metalListScreen()
            .checkMoneyDecimalKeyboardDismiss()
            .navigationTitle(L10n.string("goals.topUp"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel"), action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save"), action: onSave)
                        .disabled((Double(topUpText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0)
                }
            }
            .onAppear { amountFocused = true }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct GoalEditSheet: View {
    private enum FocusField: Hashable {
        case name, amount
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Bindable var goal: MoneyGoal
    let accounts: [MoneyAccount]

    @State private var name = ""
    @State private var targetText = ""
    @State private var accountId = AccountIDs.cashBYN
    @FocusState private var focus: FocusField?

    private let fields: [FocusField] = [.name, .amount]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.string("goals.name"), text: $name)
                        .textInputAutocapitalization(.sentences)
                        .submitLabel(.next)
                        .focused($focus, equals: .name)
                        .onSubmit {
                            CheckMoneyKeyboard.submitMoveNext(
                                current: focus,
                                orderedFields: fields,
                                set: { focus = $0 }
                            )
                        }
                    TextField(L10n.string("goals.target"), text: $targetText)
                        .keyboardType(.decimalPad)
                        .focused($focus, equals: .amount)
                    AccountPickerField(
                        accounts: accounts,
                        selectedId: $accountId,
                        label: L10n.string("goals.sourceAccount")
                    )
                }
                // Edit sheet is Save/Cancel only. Do not put Delete here —
                // rename/edit must never offer delete (CM-191).
            }
            .metalListScreen()
            .checkMoneyFormKeyboard(focus: $focus, orderedFields: fields)
            .navigationTitle(L10n.string("common.edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) { save() }
                        .disabled(
                            name.trimmingCharacters(in: .whitespaces).isEmpty
                                || (Double(targetText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0
                        )
                }
            }
            .onAppear {
                name = goal.name
                targetText = String(format: "%g", goal.targetAmount)
                accountId = goal.accountId
                focus = .name
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let target = Double(targetText.replacingOccurrences(of: ",", with: ".")), target > 0,
              !trimmed.isEmpty
        else { return }
        guard !goal.isDeleted else { return }
        // Capture identity before mutations — rename / save must never
        // regenerate id, delete, or reinsert the model (CM-79 / CM-191).
        let businessId = goal.id
        let storeID = goal.persistentModelID
        goal.name = trimmed
        goal.targetAmount = target
        goal.accountId = accounts.contains(where: { $0.id == accountId && !$0.isArchived })
            ? accountId
            : AccountCatalog.primaryId(in: accounts)
        if let account = accounts.first(where: { $0.id == goal.accountId }) {
            goal.currency = account.currency
        }
        if goal.id != businessId {
            goal.id = businessId
        }
        do {
            try modelContext.save()
            let fetched = (try? modelContext.fetch(FetchDescriptor<MoneyGoal>())) ?? []
            let stillThere = fetched.contains {
                ($0.persistentModelID == storeID || $0.id == businessId) && !$0.isDeleted
            }
            guard stillThere else { return }
            PhoneWatchSync.shared.pushSnapshot()
            dismiss()
        } catch {
            // Stay on the editor; parent list surfaces store.saveFailed when presented again.
        }
    }
}
