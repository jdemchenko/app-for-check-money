import SwiftUI
import SwiftData

struct RecurringListView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Query(sort: \RecurringRule.nextFireDate) private var rules: [RecurringRule]
    @Query(sort: \MoneyCategory.sortOrder) private var categories: [MoneyCategory]

    @State private var showCreate = false
    @State private var pendingDelete: RecurringRule?
    @State private var saveError: String?

    var body: some View {
        let _ = locale
        NavigationStack {
            Group {
                if rules.isEmpty {
                    ScrollView {
                        QuietEmptyPanel(
                            title: L10n.string("recurring.empty"),
                            systemImage: "arrow.triangle.2.circlepath",
                            description: L10n.string("recurring.emptyHint")
                        )
                        .padding(.horizontal, AppTheme.pageInset)
                        .padding(.vertical, AppTheme.spaceGroup)
                    }
                    .liquidScreen()
                } else {
                    List {
                        ForEach(rules, id: \.id) { rule in
                            recurringRow(rule)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        pendingDelete = rule
                                    } label: {
                                        Label(L10n.string("common.delete"), systemImage: "trash")
                                    }
                                }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .metalListScreen()
                }
            }
            .navigationTitle(L10n.string("recurring.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showCreate = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(L10n.string("recurring.add"))
                    .frame(minWidth: AppTheme.touchMin, minHeight: AppTheme.touchMin)
                }
            }
            .overlay {
                if pendingDelete != nil {
                    AppConfirmationDialog(
                        title: L10n.string("recurring.deleteConfirm"),
                        message: L10n.string("common.deleteHint"),
                        confirmTitle: L10n.string("common.delete"),
                        confirmDestructive: true,
                        onConfirm: {
                            if let rule = pendingDelete {
                                modelContext.delete(rule)
                                do {
                                    try modelContext.save()
                                    saveError = nil
                                    PhoneWatchSync.shared.pushSnapshot()
                                } catch {
                                    modelContext.insert(rule)
                                    saveError = L10n.string("store.saveFailed")
                                }
                            }
                            pendingDelete = nil
                        },
                        onCancel: { pendingDelete = nil }
                    )
                }
            }
            .animation(.easeOut(duration: 0.2), value: pendingDelete?.id)
            .alert(
                L10n.string("store.saveFailed"),
                isPresented: Binding(
                    get: { saveError != nil },
                    set: { if !$0 { saveError = nil } }
                )
            ) {
                Button(L10n.string("common.ok"), role: .cancel) { saveError = nil }
            } message: {
                Text(saveError ?? "")
            }
            .sheet(isPresented: $showCreate) {
                RecurringEditorSheet(categories: categories)
                    .presentationDetents([.large, .medium])
                    .presentationDragIndicator(.visible)
            }
            .onAppear {
                _ = RecurringEngine.applyDue(in: modelContext)
            }
        }
    }

    private func recurringRow(_ rule: RecurringRule) -> some View {
        let cat = categories.first { $0.id == rule.categoryId }
        let title = cat?.displayName() ?? L10n.string("category.unknown")
        let when = rule.frequency.title + " · " + rule.nextFireDate.formatted(.dateTime.year().month().day().locale(locale))
        return HStack(spacing: 12) {
            CategoryGlyph(
                symbolName: cat?.symbolName ?? "arrow.triangle.2.circlepath",
                colorHex: cat?.colorHex ?? "8E8E93",
                size: 36
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                Text(when)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            BynText(MoneyFormat.signed(rule.amount, type: rule.type, code: rule.currency), style: .subheadline, weight: .semibold, monospacedDigit: true)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Toggle("", isOn: Binding(
                get: { rule.isActive },
                set: { next in
                    let previous = rule.isActive
                    rule.isActive = next
                    do {
                        try modelContext.save()
                        saveError = nil
                        PhoneWatchSync.shared.pushSnapshot()
                    } catch {
                        rule.isActive = previous
                        saveError = L10n.string("store.saveFailed")
                    }
                }
            ))
            .labelsHidden()
            .accessibilityLabel(
                rule.isActive
                    ? L10n.string("recurring.active")
                    : L10n.string("recurring.paused")
            )
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            CurrencyAmountFormat.plainifying(
                [
                    title,
                    L10n.string(rule.type == .income ? "a11y.income" : "a11y.expense"),
                    MoneyFormat.spoken(rule.amount, code: rule.currency),
                    when.replacingOccurrences(of: " · ", with: ", "),
                ].joined(separator: ", ")
            )
        )
        .accessibilityHint(L10n.string("a11y.feature.swipeDelete"))
        .accessibilityAction(named: L10n.string("common.delete")) {
            pendingDelete = rule
        }
    }
}

struct RecurringEditorSheet: View {
    private enum FocusField: Hashable {
        case amount, note
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    let categories: [MoneyCategory]
    @Query(sort: \MoneyAccount.sortOrder) private var accounts: [MoneyAccount]

    @State private var amountText = ""
    @State private var type: TransactionType = .expense
    @State private var categoryId: String = ""
    @State private var note = ""
    @State private var currency: AppCurrency = CurrencySettings.shared.entryCurrency
    @State private var paymentMethod: PaymentMethod = .unspecified
    @State private var frequency: RecurringFrequency = .monthly
    @State private var nextFire = Date.now
    @State private var accountId: String = AccountIDs.cashBYN
    @FocusState private var focus: FocusField?

    private let fields: [FocusField] = [.amount, .note]

    private var available: [MoneyCategory] {
        CategoryMatcher.categories(for: type, in: categories)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.string("field.amount"), text: $amountText)
                        .keyboardType(.decimalPad)
                        .focused($focus, equals: .amount)
                    Picker(selection: $type) {
                        L10n.text("type.expense").tag(TransactionType.expense)
                        L10n.text("type.income").tag(TransactionType.income)
                    } label: {
                        L10n.text("field.type")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: type) { _, _ in
                        categoryId = available.first?.id ?? ""
                    }
                    Picker(selection: $categoryId) {
                        ForEach(available, id: \.id) { cat in
                            Text(verbatim: cat.displayName()).tag(cat.id)
                        }
                    } label: {
                        L10n.text("field.category")
                    }
                    Picker(selection: $frequency) {
                        ForEach(RecurringFrequency.allCases) { f in
                            Text(verbatim: f.title).tag(f)
                        }
                    } label: {
                        L10n.text("recurring.frequency")
                    }
                    .pickerStyle(.segmented)
                    DatePicker(selection: $nextFire, displayedComponents: .date) {
                        L10n.text("recurring.next")
                    }
                    Picker(selection: $paymentMethod) {
                        ForEach(PaymentMethod.allCases) { m in
                            Text(verbatim: m.title).tag(m)
                        }
                    } label: {
                        L10n.text("field.payment")
                    }
                    .pickerStyle(.segmented)
                    AccountPickerField(accounts: accounts, selectedId: $accountId)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.string("field.currency"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        CurrencyChipPicker(selection: $currency)
                    }
                    TextField(L10n.string("field.notePlaceholder"), text: $note)
                        .submitLabel(.done)
                        .focused($focus, equals: .note)
                        .onSubmit {
                            focus = nil
                            CheckMoneyKeyboard.dismiss()
                        }
                }
            }
            .metalListScreen()
            .checkMoneyFormKeyboard(focus: $focus, orderedFields: fields)
            .navigationTitle(L10n.string("recurring.add"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) { save() }
                        .fontWeight(.semibold)
                        .disabled(
                            (Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0
                                || categoryId.isEmpty
                        )
                }
            }
            .onAppear {
                if categoryId.isEmpty {
                    categoryId = available.first?.id ?? ""
                }
                accountId = AccountCatalog.primaryId(in: accounts)
                focus = .amount
            }
        }
    }

    private func save() {
        let normalized = amountText.replacingOccurrences(of: ",", with: ".")
        guard let amount = Double(normalized), amount > 0, !categoryId.isEmpty else { return }
        let resolvedAccount = accounts.contains(where: { $0.id == accountId && !$0.isArchived })
            ? accountId
            : AccountCatalog.primaryId(in: accounts)
        let rule = RecurringRule(
            amount: (amount * 100).rounded() / 100,
            type: type,
            categoryId: categoryId,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note,
            currency: currency,
            paymentMethod: paymentMethod,
            frequency: frequency,
            nextFireDate: Calendar.current.startOfDay(for: nextFire),
            accountId: resolvedAccount
        )
        modelContext.insert(rule)
        do {
            try modelContext.save()
            _ = RecurringEngine.applyDue(in: modelContext)
            PhoneWatchSync.shared.pushSnapshot()
            dismiss()
        } catch {
            modelContext.delete(rule)
        }
    }
}
