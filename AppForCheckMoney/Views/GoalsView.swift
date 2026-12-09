import SwiftUI
import SwiftData

struct GoalsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \MoneyGoal.createdAt, order: .reverse) private var goals: [MoneyGoal]
    @Query(sort: \MoneyAccount.sortOrder) private var accounts: [MoneyAccount]
    @Query private var transactions: [MoneyTransaction]
    @EnvironmentObject private var settings: AppSettingsStore

    @State private var name = ""
    @State private var targetText = ""
    @State private var accountId: String = AccountIDs.cashBYN
    @State private var topUpGoal: MoneyGoal?
    @State private var topUpText = ""
    @State private var editingGoal: MoneyGoal?
    @State private var pendingDelete: MoneyGoal?
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if goals.isEmpty {
                        ContentUnavailableView(
                            L10n.string("goals.empty"),
                            systemImage: "target"
                        )
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                    } else {
                        ForEach(goals, id: \.id) { goal in
                            goalCard(goal)
                        }
                    }
                }

                Section {
                    TextField(L10n.string("goals.name"), text: $name)
                    TextField(L10n.string("goals.target"), text: $targetText)
                        .keyboardType(.decimalPad)
                    AccountPickerField(
                        accounts: accounts,
                        selectedId: $accountId,
                        label: L10n.string("goals.sourceAccount")
                    )
                    Button(L10n.string("goals.create")) { createGoal() }
                        .disabled(
                            name.trimmingCharacters(in: .whitespaces).isEmpty
                                || (Double(targetText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0
                        )
                } header: {
                    Text(L10n.string("goals.add"))
                }

                if let saveError {
                    Section {
                        Text(saveError).foregroundStyle(AppTheme.expense)
                    }
                }
            }
            .checkMoneyDecimalKeyboardDismiss()
            .navigationTitle(L10n.string("goals.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
            .confirmationDialog(
                L10n.string("goals.deleteConfirm"),
                isPresented: Binding(
                    get: { pendingDelete != nil },
                    set: { if !$0 { pendingDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button(L10n.string("common.delete"), role: .destructive) {
                    if let pendingDelete {
                        deleteGoal(pendingDelete)
                    }
                    pendingDelete = nil
                }
                Button(L10n.string("common.cancel"), role: .cancel) {
                    pendingDelete = nil
                }
            } message: {
                Text(L10n.string("common.deleteHint"))
            }
            .onAppear {
                accountId = AccountCatalog.primaryId(in: accounts)
            }
            .sheet(isPresented: Binding(
                get: { topUpGoal != nil },
                set: { if !$0 { topUpGoal = nil; topUpText = "" } }
            )) {
                if let topUpGoal {
                    topUpSheet(topUpGoal)
                }
            }
            .sheet(isPresented: Binding(
                get: { editingGoal != nil },
                set: { if !$0 { editingGoal = nil } }
            )) {
                if let editingGoal {
                    GoalEditSheet(goal: editingGoal, accounts: accounts)
                }
            }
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

                HStack(spacing: 12) {
                    Button(L10n.string("goals.topUp")) {
                        topUpGoal = goal
                        topUpText = ""
                    }
                    .font(.caption.weight(.semibold))
                    Button(L10n.string("common.edit")) { editingGoal = goal }
                        .font(.caption.weight(.semibold))
                    Spacer()
                    if !goal.isCompleted, progress.ratio >= 1 {
                        Button(L10n.string("goals.markDone")) {
                            goal.isCompleted = true
                            try? modelContext.save()
                        }
                        .font(.caption.weight(.semibold))
                    }
                    Button(L10n.string("common.delete"), role: .destructive) {
                        pendingDelete = goal
                    }
                    .font(.caption.weight(.semibold))
                }
            }
        }
    }

    private func topUpSheet(_ goal: MoneyGoal) -> some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text(goal.name).font(.headline)
                TextField(L10n.string("goals.topUpAmount"), text: $topUpText)
                    .keyboardType(.decimalPad)
                Text(
                    String(
                        format: L10n.string("goals.topUpHint"),
                        accounts.first { $0.id == goal.accountId }?.name ?? ""
                    )
                )
                .font(.footnote)
                .themeTertiary()
                Spacer()
            }
            .padding(20)
            .checkMoneyDecimalKeyboardDismiss()
            .navigationTitle(L10n.string("goals.topUp"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) {
                        topUpGoal = nil
                        topUpText = ""
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) {
                        confirmTopUp(goal)
                    }
                    .disabled((Double(topUpText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0)
                }
            }
        }
        .presentationDetents([.medium])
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
        modelContext.insert(MoneyGoal(
            name: trimmed,
            accountId: resolvedAccount,
            targetAmount: target,
            currency: currency
        ))
        guard persist() else { return }
        name = ""
        targetText = ""
    }

    private func confirmTopUp(_ goal: MoneyGoal) {
        let amount = Double(topUpText.replacingOccurrences(of: ",", with: ".")) ?? 0
        guard amount > 0 else { return }
        let tx = AccountLedger.makeGoalTopUpTransaction(goal: goal, amount: amount)
        modelContext.insert(tx)
        guard persist() else {
            modelContext.delete(tx)
            return
        }
        PhoneWatchSync.shared.pushSnapshot()
        if let account = accounts.first(where: { $0.id == goal.accountId }) {
            let all = (try? modelContext.fetch(FetchDescriptor<MoneyTransaction>())) ?? transactions
            Task {
                await AccountLimitService.evaluateAndNotify(
                    account: account,
                    transactions: all,
                    settings: settings
                )
            }
        }
        topUpGoal = nil
        topUpText = ""
    }

    private func deleteGoal(_ goal: MoneyGoal) {
        // Keep History rows; clear links so progress no longer attaches.
        for tx in transactions where tx.linkKind == .goal && tx.linkId == goal.id {
            tx.linkKind = .none
            tx.linkId = ""
        }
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

private struct GoalEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Bindable var goal: MoneyGoal
    let accounts: [MoneyAccount]

    @State private var name = ""
    @State private var targetText = ""
    @State private var accountId = AccountIDs.cashBYN

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                TextField(L10n.string("goals.name"), text: $name)
                    
                TextField(L10n.string("goals.target"), text: $targetText)
                    .keyboardType(.decimalPad)
                    
                AccountPickerField(
                    accounts: accounts,
                    selectedId: $accountId,
                    label: L10n.string("goals.sourceAccount")
                )
                Spacer()
            }
            .padding(20)
            .checkMoneyDecimalKeyboardDismiss()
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
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let target = Double(targetText.replacingOccurrences(of: ",", with: ".")), target > 0,
              !trimmed.isEmpty
        else { return }
        goal.name = trimmed
        goal.targetAmount = target
        goal.accountId = accounts.contains(where: { $0.id == accountId && !$0.isArchived })
            ? accountId
            : AccountCatalog.primaryId(in: accounts)
        if let account = accounts.first(where: { $0.id == goal.accountId }) {
            goal.currency = account.currency
        }
        try? modelContext.save()
        PhoneWatchSync.shared.pushSnapshot()
        dismiss()
    }
}
