import SwiftUI
import SwiftData

/// Per-category expense limits — pushed from Settings summary row (keeps Settings short).
struct CategoryBudgetsView: View {
    @EnvironmentObject private var settings: AppSettingsStore
    @Query(sort: \MoneyCategory.sortOrder) private var categories: [MoneyCategory]
    @Binding var categoryBudgetTexts: [String: String]
    @FocusState private var focusedCategoryId: String?

    private var expenseCategories: [MoneyCategory] {
        categories.filter { $0.kind.matches(.expense) }
    }

    private var focusOrder: [String] {
        expenseCategories.map(\.id)
    }

    var body: some View {
        Form {
            Section {
                if expenseCategories.isEmpty {
                    ContentUnavailableView(
                        L10n.string("settings.categoryBudgetsEmpty"),
                        systemImage: "tag",
                        description: L10n.text("settings.categoryBudgetsEmptyHint")
                    )
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(expenseCategories, id: \.id) { cat in
                        HStack {
                            Text(cat.displayName())
                            Spacer(minLength: 8)
                            TextField(
                                L10n.string("budget.amount"),
                                text: Binding(
                                    get: { categoryBudgetTexts[cat.id] ?? "" },
                                    set: { newValue in
                                        categoryBudgetTexts[cat.id] = newValue
                                        let normalized = newValue
                                            .replacingOccurrences(of: ",", with: ".")
                                            .trimmingCharacters(in: .whitespaces)
                                        if normalized.isEmpty {
                                            settings.setCategoryBudget(nil, for: cat.id)
                                        } else if let value = Double(normalized) {
                                            // 0 / non-positive clears; invalid parse leaves prior until valid input.
                                            if value > 0 {
                                                settings.setCategoryBudget(value, for: cat.id)
                                            } else {
                                                settings.setCategoryBudget(nil, for: cat.id)
                                            }
                                        }
                                    }
                                )
                            )
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 120)
                            .focused($focusedCategoryId, equals: cat.id)
                        }
                        .frame(minHeight: AppTheme.touchMin)
                    }
                }
            } footer: {
                L10n.text("settings.categoryBudgetsHint")
            }
        }
        .metalListScreen()
        .checkMoneyFormKeyboard(focus: $focusedCategoryId, orderedFields: focusOrder)
        .navigationTitle(L10n.string("settings.categoryBudgets"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            bootstrapMissingTexts()
            // Do not auto-pop the keyboard on a long category list.
        }
    }

    private func bootstrapMissingTexts() {
        for cat in expenseCategories where categoryBudgetTexts[cat.id] == nil {
            if let limit = settings.categoryBudget(for: cat.id) {
                categoryBudgetTexts[cat.id] = String(format: "%g", limit)
            } else {
                categoryBudgetTexts[cat.id] = ""
            }
        }
    }
}
