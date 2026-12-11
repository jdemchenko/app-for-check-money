import SwiftUI
import SwiftData

struct RecurringListView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Query(sort: \RecurringRule.nextFireDate) private var rules: [RecurringRule]
    @Query(sort: \MoneyCategory.sortOrder) private var categories: [MoneyCategory]

    @State private var showCreate = false
    @State private var pendingDelete: RecurringRule?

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
                }
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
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
            .confirmationDialog(
                L10n.string("recurring.deleteConfirm"),
                isPresented: Binding(
                    get: { pendingDelete != nil },
                    set: { if !$0 { pendingDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button(L10n.string("common.delete"), role: .destructive) {
                    if let rule = pendingDelete {
                        modelContext.delete(rule)
                        try? modelContext.save()
                    }
                    pendingDelete = nil
                }
                Button(L10n.string("common.cancel"), role: .cancel) {
                    pendingDelete = nil
                }
            } message: {
                Text(L10n.string("common.deleteHint"))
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
        return HStack(spacing: 12) {
            CategoryGlyph(
                symbolName: cat?.symbolName ?? "arrow.triangle.2.circlepath",
                colorHex: cat?.colorHex ?? "8E8E93",
                size: 36
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(cat?.displayName() ?? L10n.string("category.unknown"))
                    .font(.body.weight(.medium))
                Text(rule.frequency.title + " · " + rule.nextFireDate.formatted(.dateTime.year().month().day().locale(locale)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            BynText(MoneyFormat.signed(rule.amount, type: rule.type, code: rule.currency), style: .subheadline, weight: .semibold, monospacedDigit: true)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Toggle("", isOn: Binding(
                get: { rule.isActive },
                set: {
                    rule.isActive = $0
                    try? modelContext.save()
                }
            ))
            .labelsHidden()
        }
        .padding(.vertical, 4)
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
                    Picker(L10n.string("field.type"), selection: $type) {
                        Text(L10n.string("type.expense")).tag(TransactionType.expense)
                        Text(L10n.string("type.income")).tag(TransactionType.income)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: type) { _, _ in
                        categoryId = available.first?.id ?? ""
                    }
                    Picker(L10n.string("field.category"), selection: $categoryId) {
                        ForEach(available, id: \.id) { cat in
                            Text(cat.displayName()).tag(cat.id)
                        }
                    }
                    Picker(L10n.string("recurring.frequency"), selection: $frequency) {
                        ForEach(RecurringFrequency.allCases) { f in
                            Text(f.title).tag(f)
                        }
                    }
                    .pickerStyle(.segmented)
                    DatePicker(L10n.string("recurring.next"), selection: $nextFire, displayedComponents: .date)
                    Picker(L10n.string("field.payment"), selection: $paymentMethod) {
                        ForEach(PaymentMethod.allCases) { m in
                            Text(m.title).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    AccountPickerField(accounts: accounts, selectedId: $accountId)
                    TextField(L10n.string("field.notePlaceholder"), text: $note)
                        .submitLabel(.done)
                        .focused($focus, equals: .note)
                        .onSubmit {
                            focus = nil
                            CheckMoneyKeyboard.dismiss()
                        }
                }
            }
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
        try? modelContext.save()
        _ = RecurringEngine.applyDue(in: modelContext)
        PhoneWatchSync.shared.pushSnapshot()
        dismiss()
    }
}
