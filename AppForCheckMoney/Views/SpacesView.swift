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

    @State private var draftName = ""
    @State private var amountText = ""
    @State private var noteText = ""
    @State private var isExpense = true
    @State private var goalName = ""
    @State private var goalTargetText = ""
    @State private var accountName = ""
    @State private var accountOpeningText = ""
    @State private var selectedAccountId: String = ""
    @State private var contributeGoal: SharedBudgetGoal?
    @State private var contributeText = ""
    @State private var confirmLeave = false
    @State private var confirmClear = false
    @State private var showVoiceEntry = false

    private var canAddSharedVoice: Bool {
        guard let status = shareService.state?.status else { return false }
        return status == .active || status == .inviting || status == .ready
    }

    var body: some View {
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
            .navigationTitle(L10n.string("share.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    HStack(spacing: 12) {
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
            // UICloudSharingController is presented from UIKit (CloudSharingPresenter),
            // not a nested SwiftUI sheet — avoids the blank/black flash Ivan recorded.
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
                            Task { await shareService.leaveOrStopSharing() }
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
            }
            .sheet(item: $contributeGoal) { goal in
                contributeSheet(goal)
            }
            .onAppear {
                shareService.refreshAccountAndBootstrap()
            }
        }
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
                    sharedAccountRow(account, state: state)
                }
            }

            TextField(L10n.string("share.account.name"), text: $accountName)
                .textInputAutocapitalization(.sentences)
                .accessibilityLabel(L10n.string("share.account.name"))
            TextField(L10n.string("share.account.opening"), text: $accountOpeningText)
                .keyboardType(.decimalPad)
                .accessibilityLabel(L10n.string("share.account.opening"))
            Button {
                Task { await createSharedAccount() }
            } label: {
                L10n.text("share.account.create")
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: AppTheme.touchMin)
            }
            .disabled(shareService.isBusy || accountName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("share.account.create")
        } header: {
            L10n.text("share.account.section")
        }
    }

    private func sharedAccountRow(_ account: SharedBudgetAccount, state: SharedBudgetState) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(account.name)
                .font(AppTheme.TypeScale.body.weight(.medium))
            Spacer()
            BynText(
                MoneyFormat.currency(account.balance(in: state.transactions), code: state.currency),
                style: .body,
                weight: .semibold,
                monospacedDigit: true
            )
        }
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
                }
            }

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
            Button {
                Task { await createSharedGoal() }
            } label: {
                L10n.text("share.goal.create")
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: AppTheme.touchMin)
            }
            .disabled(shareService.isBusy || parsedGoalTarget() == nil || goalName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("share.goal.create")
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

            Text(
                String(
                    format: L10n.string("share.goal.createdBy"),
                    goal.createdByDisplay.isEmpty ? L10n.string("share.role.participant") : goal.createdByDisplay
                )
            )
            .font(AppTheme.TypeScale.caption2)
            .themeTertiary()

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
                } footer: {
                    L10n.text("share.goal.contributeFooter")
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

    // MARK: - Empty / create

    private var emptyContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppTheme.spaceGroup) {
                statusBanner(
                    title: L10n.string("share.status.idle"),
                    detail: L10n.string("share.intro.body"),
                    systemImage: "person.2"
                )

                privacyCard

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
                .accessibilityHint(L10n.string("share.create.hint"))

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

    // MARK: - Active

    @ViewBuilder
    private func activeContent(_ state: SharedBudgetState) -> some View {
        List {
            Section {
                statusBanner(
                    title: L10n.string(state.status.titleKey),
                    detail: statusDetail(for: state),
                    systemImage: statusSymbol(for: state.status),
                    tint: state.status == .error ? AppTheme.expense : AppTheme.accent
                )
                .listRowInsets(EdgeInsets(
                    top: AppTheme.spaceTight,
                    leading: AppTheme.pageInset,
                    bottom: AppTheme.spaceTight,
                    trailing: AppTheme.pageInset
                ))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                budgetFactsCard(state)
                    .listRowInsets(EdgeInsets(
                        top: 0,
                        leading: AppTheme.pageInset,
                        bottom: AppTheme.spaceTight,
                        trailing: AppTheme.pageInset
                    ))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } header: {
                L10n.text("share.section.budget")
            } footer: {
                L10n.text("share.privacy.footer")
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
                } footer: {
                    L10n.text("share.invite.footer")
                }

                if state.status == .inviting || !state.participants.filter({ !$0.isOwner }).isEmpty {
                    participantsSection(state)
                }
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

            if state.status == .active || state.status == .inviting || state.status == .ready {
                sharedAccountsSection(state)
                sharedGoalsSection(state)

                Section {
                    Picker(selection: $isExpense) {
                        L10n.text("type.expense").tag(true)
                        L10n.text("type.income").tag(false)
                    } label: {
                        L10n.text("share.field.type")
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel(L10n.string("share.field.type"))

                    if !state.accounts.isEmpty {
                        Picker(selection: $selectedAccountId) {
                            L10n.verbatim(L10n.string("share.account.none")).tag("")
                            ForEach(state.accounts) { account in
                                Text(account.name).tag(account.id)
                            }
                        } label: {
                            L10n.text("share.account.picker")
                        }
                        .accessibilityLabel(L10n.string("share.account.picker"))
                    }

                    TextField(L10n.string("share.field.amount"), text: $amountText)
                        .keyboardType(.decimalPad)
                        .accessibilityLabel(L10n.string("share.field.amount"))

                    TextField(L10n.string("share.field.note"), text: $noteText)
                        .accessibilityLabel(L10n.string("share.field.note"))

                    Button {
                        Task { await submitTransaction() }
                    } label: {
                        L10n.text("share.action.addTx")
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: AppTheme.touchMin)
                    }
                    .disabled(shareService.isBusy || parsedAmount() == nil)
                    .accessibilityIdentifier("share.addTx")
                } header: {
                    L10n.text("share.section.add")
                }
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
            } footer: {
                Text(
                    L10n.string(
                        state.role == .owner ? "share.stop.footer" : "share.leave.footer"
                    )
                )
            }
        }
        .listStyle(.insetGrouped)
        .metalListScreen()
    }

    private func budgetFactsCard(_ state: SharedBudgetState) -> some View {
        GlassPanel(padding: AppTheme.spaceGroup, corner: AppTheme.radiusGroup) {
            VStack(spacing: 0) {
                budgetFactRow(title: L10n.string("share.field.name")) {
                    Text(state.name)
                        .font(AppTheme.TypeScale.body)
                        .themeSecondary()
                        .multilineTextAlignment(.trailing)
                }
                Divider().opacity(0.35)
                budgetFactRow(title: L10n.string("share.field.role")) {
                    L10n.verbatim(L10n.string(state.role == .owner ? "share.role.owner" : "share.role.participant"))
                        .font(AppTheme.TypeScale.body)
                        .themeSecondary()
                }
                Divider().opacity(0.35)
                budgetFactRow(title: L10n.string("share.field.balance")) {
                    BynText(
                        MoneyFormat.currency(state.balance, code: state.currency),
                        style: .body,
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
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func budgetFactRow<Value: View>(
        title: String,
        @ViewBuilder value: () -> Value
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.spaceItem) {
            Text(title)
                .font(AppTheme.TypeScale.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: AppTheme.spaceTight)
            value()
        }
        .padding(.vertical, AppTheme.spaceTight)
        .frame(minHeight: AppTheme.touchMin - 8)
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
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(BrandPrimaryButtonStyle(isDestructive: false, secondary: false))
        .disabled(shareService.isBusy || shareService.isPresentingShareUI)
        .accessibilityIdentifier("share.invite")
        .accessibilityHint(L10n.string("share.invite.footer"))
    }

    @ViewBuilder
    private func participantsSection(_ state: SharedBudgetState) -> some View {
        let others = state.participants.filter { !$0.isOwner }
        Section {
            if others.isEmpty {
                L10n.text("share.participant.empty")
                    .font(AppTheme.TypeScale.footnote)
                    .themeSecondary()
                    .accessibilityIdentifier("share.participants.empty")
            } else {
                ForEach(others) { person in
                    HStack {
                        Text(person.displayName)
                            .font(AppTheme.TypeScale.body)
                        Spacer()
                        Text(L10n.string(person.acceptanceTitleKey))
                            .font(AppTheme.TypeScale.footnote)
                            .themeSecondary()
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(
                        "\(person.displayName), \(L10n.string(person.acceptanceTitleKey))"
                    )
                }
            }
        } header: {
            L10n.text("share.participant.section")
        }
    }

    private func transactionRow(_ tx: SharedBudgetTransaction, currency: AppCurrency) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.spaceTight) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tx.categoryName.isEmpty ? L10n.string("share.uncategorized") : tx.categoryName)
                    .font(AppTheme.TypeScale.body)
                HStack(spacing: 6) {
                    Text(tx.createdByDisplay)
                        .font(AppTheme.TypeScale.caption)
                        .themeSecondary()
                    if let note = tx.note, !note.isEmpty {
                        Text("·")
                            .font(AppTheme.TypeScale.caption)
                            .themeTertiary()
                            .accessibilityHidden(true)
                        Text(note)
                            .font(AppTheme.TypeScale.caption)
                            .themeSecondary()
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 8)
            BynText(
                MoneyFormat.signed(tx.amount, type: tx.type, code: currency),
                style: .callout,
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
        .accessibilityInputLabels([
            tx.categoryName.isEmpty ? L10n.string("share.uncategorized") : tx.categoryName,
            L10n.string("share.section.transactions"),
            L10n.string("a11y.voice.sharedTxn"),
        ])
    }

    // MARK: - Pieces

    private var privacyCard: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: AppTheme.spaceTight) {
                L10n.text("share.privacy.title")
                    .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                L10n.text("share.privacy.body")
                    .font(AppTheme.TypeScale.footnote)
                    .themeSecondary()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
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

    private func statusDetail(for state: SharedBudgetState) -> String {
        switch state.status {
        case .ready:
            return L10n.string("share.status.ready.detail")
        case .inviting:
            if state.role == .participant {
                return L10n.string("share.accept.inProgress")
            }
            return L10n.string("share.status.inviting.detail")
        case .active:
            return L10n.string("share.status.active.detail")
        case .unavailable:
            return L10n.string("share.status.unavailable")
        case .error:
            return state.lastError ?? L10n.string("share.error.generic")
        case .disconnected:
            return L10n.string("share.disconnected.body")
        case .idle:
            return L10n.string("share.intro.body")
        }
    }

    private func statusSymbol(for status: SharedBudgetShareStatus) -> String {
        switch status {
        case .idle: return "person.2"
        case .ready: return "person.badge.plus"
        case .inviting: return "envelope"
        case .active: return "checkmark.icloud"
        case .disconnected: return "person.2.slash"
        case .unavailable: return "icloud.slash"
        case .error: return "exclamationmark.triangle"
        }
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

    private func submitTransaction() async {
        guard let amount = parsedAmount() else { return }
        let accountId = selectedAccountId.isEmpty ? nil : selectedAccountId
        await shareService.addTransaction(
            amount: amount,
            type: isExpense ? .expense : .income,
            note: noteText.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            categoryName: L10n.string("share.uncategorized"),
            accountId: accountId
        )
        if !reduceMotion { Haptics.saved() }
        amountText = ""
        noteText = ""
    }

    private func createSharedAccount() async {
        let name = accountName.trimmingCharacters(in: .whitespacesAndNewlines)
        let opening = parsedAccountOpening() ?? 0
        await shareService.createAccount(name: name, openingBalance: opening)
        if !reduceMotion { Haptics.saved() }
        accountName = ""
        accountOpeningText = ""
    }

    private func createSharedGoal() async {
        guard let target = parsedGoalTarget() else { return }
        let name = goalName.trimmingCharacters(in: .whitespacesAndNewlines)
        await shareService.createGoal(name: name, targetAmount: target)
        if !reduceMotion { Haptics.saved() }
        goalName = ""
        goalTargetText = ""
    }

    private func parsedAccountOpening() -> Double? {
        let normalized = accountOpeningText
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.isEmpty { return 0 }
        guard let value = Double(normalized), value >= 0 else { return nil }
        return value
    }

    private func submitContribution(_ goal: SharedBudgetGoal) async {
        guard let amount = parsedContributeAmount() else { return }
        await shareService.contribute(toGoalId: goal.id, amount: amount)
        if !reduceMotion { Haptics.saved() }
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
