import SwiftUI
import SwiftData
import CloudKit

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
    @State private var confirmLeave = false
    @State private var confirmClear = false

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
            .sheet(isPresented: $shareService.showSharingSheet) {
                if let share = shareService.pendingShare {
                    CloudSharingView(
                        share: share,
                        container: CKContainer(identifier: DataStore.cloudKitContainerID),
                        onShareUpdated: { updated in
                            shareService.sharingControllerDidUpdate(updated)
                            if updated == nil {
                                Task { await shareService.leaveOrStopSharing() }
                            }
                        },
                        onDismiss: { shareService.showSharingSheet = false }
                    )
                    .ignoresSafeArea()
                }
            }
            .overlay {
                if confirmLeave {
                    QuietConfirmOverlay(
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
                                ? "share.action.stop"
                                : "share.action.leave"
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
                    QuietConfirmOverlay(
                        title: L10n.string("share.confirm.clearTitle"),
                        message: L10n.string("share.confirm.clearBody"),
                        confirmTitle: L10n.string("share.action.clear"),
                        confirmDestructive: true,
                        onConfirm: {
                            confirmClear = false
                            shareService.clearLocalAfterDisconnect()
                        },
                        onCancel: { confirmClear = false }
                    )
                }
            }
            .onAppear {
                shareService.refreshAccountAndBootstrap()
            }
        }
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
                    Text(L10n.string("share.create.nameLabel"))
                        .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                    TextField(L10n.string("share.create.namePlaceholder"), text: $draftName)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel(L10n.string("share.create.nameLabel"))
                }

                Button {
                    let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalName = name.isEmpty ? L10n.string("share.defaultName") : name
                    Task {
                        await shareService.createBudget(name: finalName, currency: .byn)
                    }
                } label: {
                    Text(L10n.string("share.create.cta"))
                        .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: AppTheme.touchMin)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)
                .disabled(shareService.isBusy || syncMonitor.accountStatus == .noAccount)
                .accessibilityHint(L10n.string("share.create.hint"))

                if syncMonitor.accountStatus == .noAccount || syncMonitor.accountStatus == .restricted {
                    Text(L10n.string("share.status.unavailable"))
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
        ScrollView {
            VStack(alignment: .leading, spacing: AppTheme.spaceGroup) {
                statusBanner(
                    title: L10n.string("share.status.disconnected"),
                    detail: L10n.string("share.disconnected.body"),
                    systemImage: "person.2.slash"
                )
                Button {
                    confirmClear = true
                } label: {
                    Text(L10n.string("share.action.clear"))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: AppTheme.touchMin)
                }
                .buttonStyle(.bordered)
                Button {
                    draftName = ""
                    shareService.clearLocalAfterDisconnect()
                } label: {
                    Text(L10n.string("share.create.cta"))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: AppTheme.touchMin)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)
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
                    systemImage: statusSymbol(for: state.status)
                )
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(Color.clear)

                LabeledContent(L10n.string("share.field.name")) {
                    Text(state.name)
                        .themeSecondary()
                }
                LabeledContent(L10n.string("share.field.role")) {
                    Text(L10n.string(state.role == .owner ? "share.role.owner" : "share.role.participant"))
                        .themeSecondary()
                }
                LabeledContent(L10n.string("share.field.balance")) {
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
            } header: {
                Text(L10n.string("share.section.budget"))
            } footer: {
                Text(L10n.string("share.privacy.footer"))
            }

            if state.role == .owner {
                Section {
                    Button {
                        Task { await shareService.prepareInviteSheet() }
                    } label: {
                        Label(
                            L10n.string(state.status == .inviting ? "share.action.invite" : "share.action.manage"),
                            systemImage: "square.and.arrow.up"
                        )
                    }
                    .accessibilityIdentifier("share.invite")
                    .disabled(shareService.isBusy)
                } footer: {
                    Text(L10n.string("share.invite.footer"))
                }
            }

            if state.status == .active || state.status == .inviting {
                Section {
                    Picker(L10n.string("share.field.type"), selection: $isExpense) {
                        Text(L10n.string("type.expense")).tag(true)
                        Text(L10n.string("type.income")).tag(false)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel(L10n.string("share.field.type"))

                    TextField(L10n.string("share.field.amount"), text: $amountText)
                        .keyboardType(.decimalPad)
                        .accessibilityLabel(L10n.string("share.field.amount"))

                    TextField(L10n.string("share.field.note"), text: $noteText)
                        .accessibilityLabel(L10n.string("share.field.note"))

                    Button {
                        Task { await submitTransaction() }
                    } label: {
                        Text(L10n.string("share.action.addTx"))
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: AppTheme.touchMin)
                    }
                    .disabled(shareService.isBusy || parsedAmount() == nil)
                    .accessibilityIdentifier("share.addTx")
                } header: {
                    Text(L10n.string("share.section.add"))
                }
            }

            Section {
                if state.transactions.isEmpty {
                    Text(L10n.string("share.empty.transactions"))
                        .font(AppTheme.TypeScale.footnote)
                        .themeSecondary()
                        .accessibilityIdentifier("share.emptyTx")
                } else {
                    ForEach(state.transactions) { tx in
                        transactionRow(tx, currency: state.currency)
                    }
                }
            } header: {
                Text(L10n.string("share.section.transactions"))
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

            if let error = state.lastError, state.status == .error {
                Section {
                    Text(error)
                        .font(AppTheme.TypeScale.footnote)
                        .foregroundStyle(AppTheme.expense)
                        .accessibilityIdentifier("share.error")
                } header: {
                    Text(L10n.string("share.status.error"))
                }
            }
        }
        .listStyle(.insetGrouped)
        .metalListScreen()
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
                Text(L10n.string("share.privacy.title"))
                    .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                Text(L10n.string("share.privacy.body"))
                    .font(AppTheme.TypeScale.footnote)
                    .themeSecondary()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func statusBanner(title: String, detail: String, systemImage: String) -> some View {
        GlassPanel {
            HStack(alignment: .top, spacing: AppTheme.spaceItem) {
                Image(systemName: systemImage)
                    .font(.title2)
                    .foregroundStyle(AppTheme.accent)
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
        case .inviting:
            return L10n.string("share.status.inviting.detail")
        case .active:
            return L10n.string("share.status.active.detail")
        case .unavailable:
            return L10n.string("share.status.unavailable")
        case .error:
            return state.lastError ?? L10n.string("share.status.error")
        case .disconnected:
            return L10n.string("share.disconnected.body")
        case .idle:
            return L10n.string("share.intro.body")
        }
    }

    private func statusSymbol(for status: SharedBudgetShareStatus) -> String {
        switch status {
        case .idle: return "person.2"
        case .inviting: return "envelope"
        case .active: return "checkmark.icloud"
        case .disconnected: return "person.2.slash"
        case .unavailable: return "icloud.slash"
        case .error: return "exclamationmark.triangle"
        }
    }

    private func parsedAmount() -> Double? {
        let normalized = amountText
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(normalized), value > 0 else { return nil }
        return value
    }

    private func submitTransaction() async {
        guard let amount = parsedAmount() else { return }
        await shareService.addTransaction(
            amount: amount,
            type: isExpense ? .expense : .income,
            note: noteText.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            categoryName: L10n.string("share.uncategorized")
        )
        if !reduceMotion { Haptics.saved() }
        amountText = ""
        noteText = ""
    }

    private func transactionA11y(_ tx: SharedBudgetTransaction, currency: AppCurrency) -> String {
        let kind = L10n.string(tx.type == .income ? "type.income" : "type.expense")
        let amount = MoneyFormat.currency(tx.amount, code: currency)
        let cat = tx.categoryName.isEmpty ? L10n.string("share.uncategorized") : tx.categoryName
        return "\(kind), \(amount), \(cat), \(tx.createdByDisplay)"
    }
}

private extension String {
    var nilIfEmpty: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
