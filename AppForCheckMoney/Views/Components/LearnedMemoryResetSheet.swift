import SwiftUI

/// Kind of on-device memory shown in the selective-reset sheet.
enum LearnedMemoryKind: String, Identifiable, Hashable {
    case categoryTokens
    case merchantRules

    var id: String { rawValue }
}

/// Multi-select list of remembered words or stores → category, with Reset (N).
struct LearnedMemoryResetSheet: View {
    let kind: LearnedMemoryKind
    var categoryName: (String) -> String
    var onFinished: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var entries: [Row] = []
    @State private var selected: Set<String> = []
    @State private var confirmSelected = false

    private struct Row: Identifiable, Hashable {
        let id: String
        let title: String
        let categoryId: String
        let detail: String
    }

    var body: some View {
        NavigationStack {
            Group {
                if entries.isEmpty {
                    ContentUnavailableView {
                        Label(emptyTitle, systemImage: emptySymbol)
                    } description: {
                        Text(emptyBody)
                    }
                } else {
                    List(selection: $selected) {
                        ForEach(entries) { row in
                            rowLabel(row)
                                .tag(row.id)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        remove(ids: [row.id])
                                    } label: {
                                        Label(L10n.string("common.reset"), systemImage: "trash")
                                    }
                                }
                        }
                    }
                    .environment(\.editMode, .constant(.active))
                }
            }
            .navigationTitle(pickerTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if !entries.isEmpty {
                        Button(selectToggleTitle) {
                            if selected.count == entries.count {
                                selected.removeAll()
                            } else {
                                selected = Set(entries.map(\.id))
                            }
                        }
                    }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Spacer()
                    Button {
                        confirmSelected = true
                    } label: {
                        Text(resetCountTitle)
                            .fontWeight(.semibold)
                    }
                    .disabled(selected.isEmpty)
                    .tint(AppTheme.expense)
                }
            }
            .overlay {
                if confirmSelected {
                    QuietConfirmOverlay(
                        title: confirmTitle,
                        message: confirmBody,
                        confirmTitle: L10n.string("common.reset"),
                        confirmDestructive: true,
                        onConfirm: {
                            confirmSelected = false
                            remove(ids: selected)
                        },
                        onCancel: { confirmSelected = false }
                    )
                }
            }
            .animation(.easeOut(duration: 0.2), value: confirmSelected)
            .onAppear(perform: reload)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func rowLabel(_ row: Row) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(row.title)
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
            HStack(spacing: 6) {
                Text(categoryName(row.categoryId))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("·")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                Text(row.detail)
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var pickerTitle: String {
        switch kind {
        case .categoryTokens: return L10n.string("category.learning.pickerTitle")
        case .merchantRules: return L10n.string("applePay.merchantRules.pickerTitle")
        }
    }

    private var emptyTitle: String {
        switch kind {
        case .categoryTokens: return L10n.string("category.learning.pickerEmpty")
        case .merchantRules: return L10n.string("applePay.merchantRules.pickerEmpty")
        }
    }

    private var emptyBody: String {
        switch kind {
        case .categoryTokens: return L10n.string("category.learning.confirmBody")
        case .merchantRules: return L10n.string("applePay.merchantRules.confirmBody")
        }
    }

    private var emptySymbol: String {
        switch kind {
        case .categoryTokens: return "text.badge.checkmark"
        case .merchantRules: return "storefront"
        }
    }

    private var confirmTitle: String {
        switch kind {
        case .categoryTokens: return L10n.string("category.learning.confirmTitle")
        case .merchantRules: return L10n.string("applePay.merchantRules.confirmTitle")
        }
    }

    private var confirmBody: String {
        switch kind {
        case .categoryTokens: return L10n.string("category.learning.confirmBody")
        case .merchantRules: return L10n.string("applePay.merchantRules.confirmBody")
        }
    }

    private var selectToggleTitle: String {
        selected.count == entries.count && !entries.isEmpty
            ? L10n.string("common.deselectAll")
            : L10n.string("common.selectAll")
    }

    private var resetCountTitle: String {
        String(format: L10n.string("common.resetCount"), selected.count)
    }

    private func reload() {
        switch kind {
        case .categoryTokens:
            entries = SharedCategoryLearning.allEntries().map { entry in
                Row(
                    id: entry.token,
                    title: entry.token,
                    categoryId: entry.categoryId,
                    detail: weightDetail(entry.weight)
                )
            }
        case .merchantRules:
            entries = MerchantCategoryRules.allEntries().map { entry in
                Row(
                    id: entry.key,
                    title: entry.key,
                    categoryId: entry.categoryId,
                    detail: dateDetail(entry.updatedAt)
                )
            }
        }
        selected = selected.intersection(Set(entries.map(\.id)))
    }

    private func remove(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        switch kind {
        case .categoryTokens:
            SharedCategoryLearning.removeTokens(ids)
            PhoneWatchSync.shared.pushSnapshot()
        case .merchantRules:
            MerchantCategoryRules.removeKeys(ids)
        }
        selected.subtract(ids)
        reload()
        onFinished()
        if entries.isEmpty {
            dismiss()
        }
    }

    private func weightDetail(_ weight: Double) -> String {
        let rounded = Int(weight.rounded())
        return String(format: L10n.string("category.learning.weight"), rounded)
    }

    private func dateDetail(_ date: Date) -> String {
        date.formatted(.relative(presentation: .named))
    }
}
