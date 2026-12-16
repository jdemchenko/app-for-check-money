import SwiftUI
import SwiftData
import CloudKit
import UIKit

/// Family / couple shared budget via CloudKit CKShare (not SwiftData shared DB).
struct SpacesView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @ObservedObject private var shareService = SharedBudgetService.shared
    @ObservedObject private var syncMonitor = CloudKitSyncMonitor.shared
    @Query(sort: \MoneyCategory.sortOrder) private var categories: [MoneyCategory]

    @State private var draftName = ""
    @State private var amountText = ""
    @State private var noteText = ""
    @State private var isExpense = true
    @State private var selectedCategoryId: String = ""
    @State private var goalName = ""
    @State private var goalTargetText = ""
    @State private var accountName = ""
    @State private var accountOpeningText = ""
    @State private var accountSymbol = "banknote"
    @State private var selectedAccountId: String = ""
    @State private var contributeGoal: SharedBudgetGoal?
    @State private var contributeText = ""
    @State private var editingAccount: SharedBudgetAccount?
    @State private var pendingDeleteAccount: SharedBudgetAccount?
    @State private var pendingDeleteGoal: SharedBudgetGoal?
    @State private var confirmLeave = false
    @State private var confirmClear = false
    @State private var showVoiceEntry = false
    @State private var showAddAccount = false
    @State private var showAddGoal = false
    @State private var showAddTx = false
    @State private var actionError: String?

    private var canMutateShared: Bool {
        shareService.state?.canMutateLedger == true
    }

    private var txCategories: [MoneyCategory] {
        let type: TransactionType = isExpense ? .expense : .income
        return categories.filter { $0.kind.matches(type) }
    }

    private var canAddSharedVoice: Bool { canMutateShared }

    var body: some View {
        if ProductFeatures.sharedBudgetEnabled {
            spacesChrome
        } else {
            EmptyView()
        }
    }

    @ViewBuilder
    private var spacesChrome: some View {
        let _ = locale
        NavigationStack {
            Group {
                if let state = shareService.state, state.status != .disconnected {
                    activeContent(state)
                } else if shareService.state?.status == .disconnected {
                    disconnectedContent
                } else {
                    emptyContent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom) {
                if let actionError {
                    Text(actionError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(.ultraThinMaterial)
                        .accessibilityIdentifier("share.actionError")
                }
            }
            .navigationTitle(L10n.string("share.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    HStack(spacing: 12) {
                        if canMutateShared {
                            Menu {
                                Button {
                                    resetAccountDraft()
                                    showAddAccount = true
                                } label: {
                                    Label(L10n.string("share.account.create"), systemImage: "creditcard")
                                }
                                Button {
                                    goalName = ""
                                    goalTargetText = ""
                                    showAddGoal = true
                                } label: {
                                    Label(L10n.string("share.goal.create"), systemImage: "target")
                                }
                                Button {
                                    amountText = ""
                                    noteText = ""
                                    isExpense = true
                                    selectedAccountId = ""
                                    selectedCategoryId = txCategories.first?.id ?? ""
                                    showAddTx = true
                                } label: {
                                    Label(L10n.string("share.action.addTx"), systemImage: "plus.circle")
                                }
                            } label: {
                                Image(systemName: "plus")
                            }
                            .accessibilityLabel(L10n.string("common.add"))
                            .accessibilityIdentifier("share.add.menu")
                        }
                        if canAddSharedVoice {
                            Button {
                                showVoiceEntry = true
                            } label: {
                                Image(systemName: "mic.fill")
                            }
                            .accessibilityLabel(L10n.string("home.quickEntry"))
                            .accessibilityIdentifier("share.voice.open")
                        }
                        if shareService.state != nil, shareService.state?.status != .disconnected {
                            Button {
                                shareService.syncFromCloud()
                            } label: {
                                Image(systemName: "arrow.clockwise")
                            }
                            .accessibilityLabel(L10n.string("share.refresh"))
                            .disabled(shareService.isBusy)
                        }
                    }
                }
            }
            .sheet(isPresented: $showVoiceEntry) {
                SharedBudgetVoiceEntryView()
                    .presentationDetents([.large, .medium])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(AppTheme.radiusPanel)
            }
            .sheet(isPresented: $showAddAccount) {
                sharedAccountEditorSheet(existing: nil)
            }
            .sheet(item: $editingAccount) { account in
                sharedAccountEditorSheet(existing: account)
            }
            .sheet(isPresented: $showAddGoal) {
                sharedGoalCreateSheet
            }
            .sheet(isPresented: $showAddTx) {
                sharedTxCreateSheet
            }
            .sheet(item: $contributeGoal) { goal in
                contributeSheet(goal)
            }
            .overlay {
                if confirmLeave {
                    AppConfirmationDialog(
                        title: L10n.string(
                            shareService.state?.role == .owner
                                ? "share.confirm.stopTitle"
                                : "share.confirm.leaveTitle"
                        ),
                        message: L10n.string(
                            shareService.state?.role == .owner
                                ? "share.confirm.stopBody"
                                : "share.confirm.leaveBody"
                        ),
                        confirmTitle: L10n.string(
                            shareService.state?.role == .owner
                                ? "common.disconnect"
                                : "common.leave"
                        ),
                        confirmDestructive: true,
                        onConfirm: {
                            confirmLeave = false
                            Task {
                                let left = await shareService.leaveOrStopSharing()
                                await MainActor.run {
                                    if left {
                                        actionError = nil
                                    } else {
                                        actionError = shareService.state?.lastError
                                            ?? L10n.string("store.saveFailed")
                                    }
                                }
                            }
                        },
                        onCancel: { confirmLeave = false }
                    )
                }
                if confirmClear {
                    AppConfirmationDialog(
                        title: L10n.string("share.confirm.clearTitle"),
                        message: L10n.string("share.confirm.clearBody"),
                        confirmTitle: L10n.string("common.clear"),
                        confirmDestructive: true,
                        onConfirm: {
                            confirmClear = false
                            shareService.clearLocalAfterDisconnect()
                        },
                        onCancel: { confirmClear = false }
                    )
                }
                if let pendingDeleteAccount {
                    AppConfirmationDialog(
                        title: String(
                            format: L10n.string("share.account.deleteConfirm"),
                            pendingDeleteAccount.name
                        ),
                        message: L10n.string("common.deleteHint"),
                        confirmTitle: L10n.string("common.delete"),
                        confirmDestructive: true,
                        onConfirm: {
                            let id = pendingDeleteAccount.id
                            self.pendingDeleteAccount = nil
                            Task {
                                let ok = await shareService.deleteAccount(id: id)
                                await MainActor.run {
                                    if ok {
                                        actionError = nil
                                    } else {
                                        actionError = shareService.state?.lastError
                                            ?? L10n.string("store.saveFailed")
                                    }
                                }
                            }
                        },
                        onCancel: { self.pendingDeleteAccount = nil }
                    )
                }
                if let pendingDeleteGoal {
                    AppConfirmationDialog(
                        title: String(
                            format: L10n.string("share.goal.deleteConfirm"),
                            pendingDeleteGoal.name
                        ),
                        message: L10n.string("common.deleteHint"),
                        confirmTitle: L10n.string("common.delete"),
                        confirmDestructive: true,
                        onConfirm: {
                            let id = pendingDeleteGoal.id
                            self.pendingDeleteGoal = nil
                            Task {
                                let ok = await shareService.deleteGoal(id: id)
                                await MainActor.run {
                                    if ok {
                                        actionError = nil
                                    } else {
                                        actionError = shareService.state?.lastError
                                            ?? L10n.string("store.saveFailed")
                                    }
                                }
                            }
                        },
                        onCancel: { self.pendingDeleteGoal = nil }
                    )
                }
            }
            .onAppear {
                shareService.refreshAccountAndBootstrap()
            }
        }
    }

    // MARK: - Active

    @ViewBuilder
    private func activeContent(_ state: SharedBudgetState) -> some View {
        List {
            Section {
                budgetFactsCard(state)
                    .listRowInsets(EdgeInsets(
                        top: AppTheme.spaceTight,
                        leading: AppTheme.pageInset,
                        bottom: AppTheme.spaceTight,
                        trailing: AppTheme.pageInset
                    ))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            if state.role == .owner {
                Section {
                    inviteAccessButton(for: state)
                        .listRowInsets(EdgeInsets(
                            top: AppTheme.spaceTight,
                            leading: AppTheme.pageInset,
                            bottom: AppTheme.spaceTight,
                            trailing: AppTheme.pageInset
                        ))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }

            if state.status == .inviting
                || state.status == .active
                || !state.participants.filter({ !$0.isOwner }).isEmpty
            {
                participantsSection(state)
            }

            if state.status == .error {
                Section {
                    GlassActionButton(
                        title: L10n.string("share.action.retry"),
                        systemImage: "arrow.clockwise",
                        prominent: true
                    ) {
                        shareService.syncFromCloud()
                    }
                    .disabled(shareService.isBusy)
                    .accessibilityIdentifier("share.retry")
                    .listRowInsets(EdgeInsets(
                        top: AppTheme.spaceTight,
                        leading: AppTheme.pageInset,
                        bottom: AppTheme.spaceTight,
                        trailing: AppTheme.pageInset
                    ))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(state.lastError ?? L10n.string("share.error.generic"))
                            .accessibilityIdentifier("share.error")
                        if let diagnostic = shareService.lastAcceptDiagnostic, !diagnostic.isEmpty {
                            Text(diagnostic)
                                .font(AppTheme.TypeScale.caption)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("share.accept.diagnostic")
                        }
                    }
                }
            }

            if canMutateShared {
                sharedAccountsSection(state)
                sharedGoalsSection(state)
            }

            Section {
                if state.transactions.isEmpty {
                    L10n.text("share.empty.transactions")
                        .font(AppTheme.TypeScale.footnote)
                        .themeSecondary()
                        .accessibilityIdentifier("share.emptyTx")
                } else {
                    ForEach(state.transactions) { tx in
                        transactionRow(tx, currency: state.currency)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    Task {
                                        let ok = await shareService.deleteTransaction(id: tx.id)
                                        await MainActor.run {
                                            if ok {
                                                actionError = nil
                                            } else {
                                                actionError = shareService.state?.lastError
                                                    ?? L10n.string("store.saveFailed")
                                            }
                                        }
                                    }
                                } label: {
                                    Label(L10n.string("common.delete"), systemImage: "trash")
                                }
                            }
                    }
                }
            } header: {
                L10n.text("share.section.transactions")
            }

            Section {
                Button(role: .destructive) {
                    confirmLeave = true
                } label: {
                    Label(
                        L10n.string(state.role == .owner ? "share.action.stop" : "share.action.leave"),
                        systemImage: "xmark.circle"
                    )
                }
                .accessibilityIdentifier("share.leave")
            }
        }
        .listStyle(.insetGrouped)
        .metalListScreen()
    }

    /// Quiet name + balance card (keeps `budgetFactsCard` id for selftests).
    private func budgetFactsCard(_ state: SharedBudgetState) -> some View {
        GlassPanel(padding: AppTheme.spaceGroup, corner: AppTheme.radiusGroup) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(state.name)
                        .font(AppTheme.TypeScale.headline)
                    Spacer(minLength: 8)
                    if state.status != .active {
                        // Explicit keys so Spaces stays wired for ready/inviting/error (selftests).
                        Text(L10n.string(compactStatusTitleKey(state.status)))
                            .font(AppTheme.TypeScale.caption.weight(.semibold))
                            .foregroundStyle(
                                state.status == .error ? AppTheme.expense : AppTheme.accent
                            )
                    }
                }
                if state.status == .inviting, state.role == .participant {
                    L10n.text("share.accept.inProgress")
                        .font(AppTheme.TypeScale.footnote)
                        .themeSecondary()
                }
                BynText(
                    MoneyFormat.currency(state.balance, code: state.currency),
                    style: .title2,
                    weight: .semibold,
                    monospacedDigit: true
                )
                .foregroundStyle(
                    AppTheme.moneyInk(
                        isIncome: state.balance >= 0,
                        differentiateWithoutColor: differentiateWithoutColor
                    )
                )
                .accessibilityLabel(
                    String(
                        format: L10n.string("share.a11y.balance"),
                        MoneyFormat.currency(state.balance, code: state.currency)
                    )
                )
                Text(
                    L10n.string(
                        state.role == .owner ? "share.role.owner" : "share.role.participant"
                    )
                )
                .font(AppTheme.TypeScale.caption)
                .themeTertiary()
                let unassigned = unassignedBalance(in: state)
                if abs(unassigned) >= 0.005 {
                    HStack(spacing: 4) {
                        L10n.text("share.account.unassigned")
                            .font(AppTheme.TypeScale.caption)
                            .themeSecondary()
                        BynText(
                            MoneyFormat.currency(unassigned, code: state.currency),
                            style: .caption,
                            monospacedDigit: true
                        )
                        .themeSecondary()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func sharedAccountsSection(_ state: SharedBudgetState) -> some View {
        Section {
            if state.accounts.isEmpty {
                L10n.text("share.account.empty")
                    .font(AppTheme.TypeScale.footnote)
                    .themeSecondary()
                    .accessibilityIdentifier("share.account.empty")
            } else {
                ForEach(state.accounts) { account in
                    Button {
                        loadAccountDraft(account)
                        editingAccount = account
                    } label: {
                        sharedAccountRow(account, state: state)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            pendingDeleteAccount = account
                        } label: {
                            Label(L10n.string("common.delete"), systemImage: "trash")
                        }
                    }
                }
            }
        } header: {
            L10n.text("share.account.section")
        }
    }

    private func sharedAccountRow(_ account: SharedBudgetAccount, state: SharedBudgetState) -> some View {
        HStack(spacing: 12) {
            Image(systemName: account.symbolName)
                .font(.body.weight(.semibold))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 28, alignment: .center)
                .accessibilityHidden(true)
            Text(account.name)
                .font(AppTheme.TypeScale.body.weight(.medium))
                .foregroundStyle(.primary)
            Spacer()
            BynText(
                MoneyFormat.currency(account.balance(in: state.transactions), code: state.currency),
                style: .body,
                weight: .semibold,
                monospacedDigit: true
            )
        }
        .frame(minHeight: AppTheme.touchMin - 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("share.account.row")
    }

    @ViewBuilder
    private func sharedGoalsSection(_ state: SharedBudgetState) -> some View {
        Section {
            if state.goals.isEmpty {
                L10n.text("share.goal.empty")
                    .font(AppTheme.TypeScale.footnote)
                    .themeSecondary()
                    .accessibilityIdentifier("share.goal.empty")
            } else {
                ForEach(state.goals) { goal in
                    sharedGoalRow(goal, currency: state.currency)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                pendingDeleteGoal = goal
                            } label: {
                                Label(L10n.string("common.delete"), systemImage: "trash")
                            }
                        }
                }
            }
        } header: {
            L10n.text("share.goal.section")
        }
    }

    private func sharedGoalRow(_ goal: SharedBudgetGoal, currency: AppCurrency) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(goal.name)
                    .font(AppTheme.TypeScale.body.weight(.semibold))
                Spacer()
                if goal.isCompleted {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(AppTheme.accent)
                        .accessibilityHidden(true)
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
                    .themeTertiary()
                BynText(
                    MoneyFormat.currency(goal.targetAmount, code: currency),
                    style: .caption,
                    monospacedDigit: true
                )
                Spacer()
                Text("\(Int((goal.progressRatio * 100).rounded()))%")
                    .font(AppTheme.TypeScale.caption)
                    .themeTertiary()
            }
            .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Button(L10n.string("share.goal.contribute")) {
                    contributeGoal = goal
                    contributeText = ""
                }
                .font(.caption.weight(.semibold))
                .disabled(goal.isCompleted)
                Spacer()
                if !goal.isCompleted, goal.progressRatio >= 1 {
                    Button(L10n.string("share.goal.markDone")) {
                        Task { await shareService.markGoalCompleted(goal.id) }
                    }
                    .font(.caption.weight(.semibold))
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(sharedGoalA11y(goal, currency: currency))
        .accessibilityInputLabels([
            goal.name,
            L10n.string("share.goal.section"),
            L10n.string("a11y.voice.sharedGoal"),
        ])
        .accessibilityAction(named: L10n.string("share.goal.contribute")) {
            guard !goal.isCompleted else { return }
            contributeGoal = goal
            contributeText = ""
        }
        .accessibilityAction(named: L10n.string("share.goal.markDone")) {
            guard !goal.isCompleted, goal.progressRatio >= 1 else { return }
            Task { await shareService.markGoalCompleted(goal.id) }
        }
    }

    private func contributeSheet(_ goal: SharedBudgetGoal) -> some View {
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
                        .accessibilityLabel(L10n.string("share.goal.contributeAmount"))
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
                        contributeGoal = nil
                        contributeText = ""
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("share.goal.contribute")) {
                        Task { await submitContribution(goal) }
                    }
                    .disabled(shareService.isBusy || parsedContributeAmount() == nil)
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - Sheets (create / edit)

    private func sharedAccountEditorSheet(existing: SharedBudgetAccount?) -> some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.string("share.account.name"), text: $accountName)
                        .textInputAutocapitalization(.sentences)
                        .accessibilityLabel(L10n.string("share.account.name"))
                    TextField(L10n.string("share.account.opening"), text: $accountOpeningText)
                        .keyboardType(.decimalPad)
                        .accessibilityLabel(L10n.string("share.account.opening"))
                    symbolPickerRow
                }
                if existing != nil {
                    Section {
                        Button(L10n.string("common.delete"), role: .destructive) {
                            if let existing {
                                editingAccount = nil
                                pendingDeleteAccount = existing
                            }
                        }
                    }
                }
            }
            .metalListScreen()
            .navigationTitle(
                L10n.string(existing == nil ? "share.account.create" : "common.edit")
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) {
                        showAddAccount = false
                        editingAccount = nil
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) {
                        Task { await saveSharedAccount(existing: existing) }
                    }
                    .disabled(
                        shareService.isBusy
                            || accountName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || parsedAccountOpening() == nil
                    )
                    .accessibilityIdentifier("share.account.create")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var symbolPickerRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            L10n.text("share.account.icon")
                .font(.footnote)
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(SharedBudgetAccount.symbolChoices, id: \.self) { symbol in
                        Button {
                            accountSymbol = symbol
                        } label: {
                            Image(systemName: symbol)
                                .font(.body.weight(.medium))
                                .foregroundStyle(accountSymbol == symbol ? Color.primary : Color.secondary)
                                .frame(width: 40, height: 40)
                                .background {
                                    Circle()
                                        .fill(.thinMaterial)
                                        .overlay {
                                            Circle()
                                                .strokeBorder(
                                                    accountSymbol == symbol
                                                        ? Color.primary.opacity(0.35)
                                                        : Color.primary.opacity(0.08),
                                                    lineWidth: 0.8
                                                )
                                        }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(symbol)
                    }
                }
            }
        }
    }

    private var sharedGoalCreateSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.string("share.goal.name"), text: $goalName)
                        .textInputAutocapitalization(.sentences)
                        .accessibilityLabel(L10n.string("share.goal.name"))
                        .accessibilityInputLabels([
                            L10n.string("share.goal.name"),
                            L10n.string("a11y.voice.sharedGoal"),
                        ])
                    TextField(L10n.string("share.goal.target"), text: $goalTargetText)
                        .keyboardType(.decimalPad)
                        .accessibilityLabel(L10n.string("share.goal.target"))
                }
            }
            .metalListScreen()
            .navigationTitle(L10n.string("share.goal.create"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { showAddGoal = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) {
                        Task { await createSharedGoal() }
                    }
                    .disabled(
                        shareService.isBusy
                            || parsedGoalTarget() == nil
                            || goalName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                    .accessibilityIdentifier("share.goal.create")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var sharedTxCreateSheet: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(selection: $isExpense) {
                        L10n.text("type.expense").tag(true)
                        L10n.text("type.income").tag(false)
                    } label: {
                        L10n.text("share.field.type")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: isExpense) { _, _ in
                        if !txCategories.contains(where: { $0.id == selectedCategoryId }) {
                            selectedCategoryId = txCategories.first?.id ?? ""
                        }
                    }

                    if !txCategories.isEmpty {
                        Picker(selection: $selectedCategoryId) {
                            ForEach(txCategories, id: \.id) { cat in
                                Text(cat.displayName()).tag(cat.id)
                            }
                        } label: {
                            L10n.text("share.field.category")
                        }
                        .accessibilityIdentifier("share.tx.category")
                    }

                    if let accounts = shareService.state?.accounts, !accounts.isEmpty {
                        Picker(selection: $selectedAccountId) {
                            L10n.verbatim(L10n.string("share.account.none")).tag("")
                            ForEach(accounts) { account in
                                Text(account.name).tag(account.id)
                            }
                        } label: {
                            L10n.text("share.account.picker")
                        }
                    }

                    TextField(L10n.string("share.field.amount"), text: $amountText)
                        .keyboardType(.decimalPad)
                    TextField(L10n.string("share.field.note"), text: $noteText)
                }
            }
            .metalListScreen()
            .navigationTitle(L10n.string("share.action.addTx"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { showAddTx = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) {
                        Task { await submitTransaction() }
                    }
                    .disabled(shareService.isBusy || parsedAmount() == nil)
                    .accessibilityIdentifier("share.addTx")
                }
            }
            .onAppear {
                if selectedCategoryId.isEmpty {
                    selectedCategoryId = txCategories.first?.id ?? ""
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Empty / create

    private var emptyContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppTheme.spaceGroup) {
                VStack(alignment: .leading, spacing: AppTheme.spaceTight) {
                    L10n.text("share.create.nameLabel")
                        .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                    TextField(L10n.string("share.create.namePlaceholder"), text: $draftName)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel(L10n.string("share.create.nameLabel"))
                }

                Button {
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder),
                        to: nil,
                        from: nil,
                        for: nil
                    )
                    let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalName = name.isEmpty ? L10n.string("share.defaultName") : name
                    Task {
                        await shareService.createBudget(name: finalName, currency: .byn)
                    }
                } label: {
                    HStack(spacing: 8) {
                        if shareService.isBusy {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        }
                        L10n.text("share.create.cta")
                            .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: AppTheme.touchMin)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)
                .disabled(shareService.isBusy || syncMonitor.accountStatus == .noAccount)
                .accessibilityIdentifier("share.create")

                if syncMonitor.accountStatus == .noAccount || syncMonitor.accountStatus == .restricted {
                    L10n.text("share.status.unavailable")
                        .font(AppTheme.TypeScale.footnote)
                        .themeSecondary()
                        .accessibilityIdentifier("share.unavailable")
                }
            }
            .padding(AppTheme.pageInset)
        }
        .liquidScreen()
    }

    private var disconnectedContent: some View {
        let zoneGone = shareService.state?.lastError == L10n.string("share.error.missingZone")
        return ScrollView {
            VStack(alignment: .leading, spacing: AppTheme.spaceGroup) {
                statusBanner(
                    title: L10n.string(
                        zoneGone ? "share.status.unavailableBudget" : "share.status.disconnected"
                    ),
                    detail: L10n.string(
                        zoneGone ? "share.disconnected.zoneGone" : "share.disconnected.body"
                    ),
                    systemImage: "person.2.slash"
                )
                Button {
                    confirmClear = true
                } label: {
                    L10n.text("share.action.clear")
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: AppTheme.touchMin)
                }
                .buttonStyle(.bordered)
                Button {
                    draftName = ""
                    shareService.clearLocalAfterDisconnect()
                } label: {
                    L10n.text(zoneGone ? "share.action.recreate" : "share.create.cta")
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: AppTheme.touchMin)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)
                .accessibilityIdentifier(zoneGone ? "share.recreate" : "share.create")
            }
            .padding(AppTheme.pageInset)
        }
        .liquidScreen()
    }

    private func compactStatusTitleKey(_ status: SharedBudgetShareStatus) -> String {
        switch status {
        case .ready: return "share.status.ready"
        case .inviting: return "share.status.inviting"
        case .active: return "share.status.active"
        case .disconnected: return "share.status.disconnected"
        case .unavailable: return "share.status.unavailable"
        case .error: return "share.status.error"
        case .idle: return "share.status.idle"
        }
    }

    private func inviteAccessButton(for state: SharedBudgetState) -> some View {
        let needsInvite = state.status == .ready
            || state.status == .inviting
            || state.status == .error
            || state.status == .idle
        let title = L10n.string(needsInvite ? "share.action.invite" : "share.action.shareAccess")
        let symbol = needsInvite ? "person.badge.plus" : "square.and.arrow.up"
        return Button {
            Task { await shareService.prepareInviteSheet() }
        } label: {
            HStack(spacing: 8) {
                if shareService.isBusy {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: symbol)
                }
                Text(title)
                    .font(AppTheme.TypeScale.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: AppTheme.touchMin)
        }
        .buttonStyle(.borderedProminent)
        .tint(AppTheme.accent)
        .disabled(shareService.isBusy)
        .accessibilityIdentifier("share.invite")
    }

    private func participantsSection(_ state: SharedBudgetState) -> some View {
        Section {
            let others = state.participants.filter { !$0.isOwner }
            if others.isEmpty {
                L10n.text("share.participant.empty")
                    .font(AppTheme.TypeScale.footnote)
                    .themeSecondary()
            } else {
                ForEach(others) { person in
                    HStack {
                        Text(person.displayName)
                        Spacer()
                        L10n.text(person.acceptanceTitleKey)
                            .font(AppTheme.TypeScale.caption)
                            .themeTertiary()
                    }
                }
            }
        } header: {
            L10n.text("share.participant.section")
        }
    }

    private func transactionRow(_ tx: SharedBudgetTransaction, currency: AppCurrency) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tx.note?.nilIfEmpty ?? tx.categoryName)
                    .font(AppTheme.TypeScale.body.weight(.medium))
                HStack(spacing: 6) {
                    Text(tx.createdByDisplay)
                    if tx.categoryName != (tx.note?.nilIfEmpty ?? tx.categoryName) {
                        Text("·")
                        Text(tx.categoryName)
                    }
                }
                .font(AppTheme.TypeScale.caption2)
                .themeTertiary()
            }
            Spacer()
            BynText(
                MoneyFormat.signed(tx.amount, type: tx.type, code: currency),
                style: .body,
                weight: .semibold,
                monospacedDigit: true
            )
            .foregroundStyle(
                AppTheme.moneyInk(
                    isIncome: tx.type == .income,
                    differentiateWithoutColor: differentiateWithoutColor
                )
            )
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(transactionA11y(tx, currency: currency))
    }

    private func statusBanner(
        title: String,
        detail: String,
        systemImage: String,
        tint: Color = AppTheme.accent
    ) -> some View {
        GlassPanel(padding: AppTheme.spaceGroup, corner: AppTheme.radiusGroup) {
            HStack(alignment: .top, spacing: AppTheme.spaceItem) {
                Image(systemName: systemImage)
                    .font(.title2)
                    .foregroundStyle(tint)
                    .frame(width: 28, alignment: .center)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(AppTheme.TypeScale.headline)
                    Text(detail)
                        .font(AppTheme.TypeScale.footnote)
                        .themeSecondary()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(detail)")
    }

    // MARK: - Actions

    private func resetAccountDraft() {
        accountName = ""
        accountOpeningText = ""
        accountSymbol = "banknote"
    }

    private func loadAccountDraft(_ account: SharedBudgetAccount) {
        accountName = account.name
        accountOpeningText = abs(account.openingBalance) < 0.000_05
            ? ""
            : String(format: "%g", account.openingBalance)
        accountSymbol = account.symbolName.isEmpty ? "banknote" : account.symbolName
    }

    private func parsedAmount() -> Double? {
        parsePositiveAmount(amountText)
    }

    private func parsedGoalTarget() -> Double? {
        parsePositiveAmount(goalTargetText)
    }

    private func parsedContributeAmount() -> Double? {
        parsePositiveAmount(contributeText)
    }

    private func parsePositiveAmount(_ text: String) -> Double? {
        let normalized = text
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(normalized), value > 0 else { return nil }
        return value
    }

    private func parsedAccountOpening() -> Double? {
        let normalized = accountOpeningText
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.isEmpty { return 0 }
        guard let value = Double(normalized), value >= 0 else { return nil }
        return value
    }

    private func submitTransaction() async {
        guard let amount = parsedAmount() else { return }
        let accountId = selectedAccountId.isEmpty ? nil : selectedAccountId
        let categoryName = categories.first(where: { $0.id == selectedCategoryId })?.displayName()
            ?? L10n.string("share.uncategorized")
        let savedId = await shareService.addTransaction(
            amount: amount,
            type: isExpense ? .expense : .income,
            note: noteText.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            categoryName: categoryName,
            accountId: accountId
        )
        guard savedId != nil else {
            if !reduceMotion { Haptics.error() }
            actionError = shareService.state?.lastError ?? L10n.string("store.saveFailed")
            return
        }
        if !reduceMotion { Haptics.saved() }
        actionError = nil
        amountText = ""
        noteText = ""
        selectedCategoryId = ""
        showAddTx = false
    }

    private func unassignedBalance(in state: SharedBudgetState) -> Double {
        let delta = state.transactions.reduce(0.0) { partial, tx in
            guard tx.accountId == nil || tx.accountId?.isEmpty == true else { return partial }
            return partial + (tx.type == .income ? tx.amount : -tx.amount)
        }
        return ((delta) * 100).rounded() / 100
    }

    private func saveSharedAccount(existing: SharedBudgetAccount?) async {
        let name = accountName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let opening = parsedAccountOpening() else { return }
        let ok: Bool
        if var existing {
            existing.name = name
            existing.openingBalance = opening
            existing.symbolName = accountSymbol
            ok = await shareService.updateAccount(existing)
            if ok { editingAccount = nil }
        } else {
            ok = await shareService.createAccount(
                name: name,
                openingBalance: opening,
                symbolName: accountSymbol
            )
            if ok { showAddAccount = false }
        }
        guard ok else {
            if !reduceMotion { Haptics.error() }
            actionError = shareService.state?.lastError ?? L10n.string("store.saveFailed")
            return
        }
        if !reduceMotion { Haptics.saved() }
        actionError = nil
        resetAccountDraft()
    }

    private func createSharedGoal() async {
        guard let target = parsedGoalTarget() else { return }
        let name = goalName.trimmingCharacters(in: .whitespacesAndNewlines)
        let ok = await shareService.createGoal(name: name, targetAmount: target)
        guard ok else {
            if !reduceMotion { Haptics.error() }
            actionError = shareService.state?.lastError ?? L10n.string("store.saveFailed")
            return
        }
        if !reduceMotion { Haptics.saved() }
        actionError = nil
        goalName = ""
        goalTargetText = ""
        showAddGoal = false
    }

    private func createSharedAccount() async {
        await saveSharedAccount(existing: nil)
    }

    private func submitContribution(_ goal: SharedBudgetGoal) async {
        guard let amount = parsedContributeAmount() else { return }
        let savedId = await shareService.contribute(toGoalId: goal.id, amount: amount)
        guard savedId != nil else {
            if !reduceMotion { Haptics.error() }
            actionError = shareService.state?.lastError ?? L10n.string("store.saveFailed")
            return
        }
        if !reduceMotion { Haptics.saved() }
        actionError = nil
        contributeGoal = nil
        contributeText = ""
    }

    private func transactionA11y(_ tx: SharedBudgetTransaction, currency: AppCurrency) -> String {
        let kind = L10n.string(tx.type == .income ? "type.income" : "type.expense")
        let amount = MoneyFormat.currency(tx.amount, code: currency)
        let cat = tx.categoryName.isEmpty ? L10n.string("share.uncategorized") : tx.categoryName
        return "\(kind), \(amount), \(cat), \(tx.createdByDisplay)"
    }

    private func sharedGoalA11y(_ goal: SharedBudgetGoal, currency: AppCurrency) -> String {
        var parts = [
            goal.name,
            MoneyFormat.spoken(goal.currentAmount, code: currency),
            MoneyFormat.spoken(goal.targetAmount, code: currency),
            "\(Int((goal.progressRatio * 100).rounded()))%",
        ]
        if goal.isCompleted {
            parts.append(L10n.string("share.goal.markDone"))
        }
        return CurrencyAmountFormat.plainifying(parts.joined(separator: ", "))
    }
}

private extension String {
    var nilIfEmpty: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
