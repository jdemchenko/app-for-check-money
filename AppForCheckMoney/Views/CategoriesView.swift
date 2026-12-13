import SwiftUI
import SwiftData

struct CategoriesView: View {
    @Environment(\.modelContext) private var modelContext
    /// Re-evaluate `L10n.string` chrome when the in-app language changes (root sets `\.locale`).
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \MoneyCategory.sortOrder) private var categories: [MoneyCategory]

    @State private var editor: EditorState?
    @State private var showRestoreConfirm = false
    @State private var pendingDelete: MoneyCategory?
    @State private var pendingDeleteCount = 0
    /// Set from the editor; confirmed after the sheet dismisses.
    @State private var deleteAfterDismiss: MoneyCategory?

    private var defaults: [MoneyCategory] { categories.filter(\.isDefault) }
    private var custom: [MoneyCategory] { categories.filter { !$0.isDefault } }

    var body: some View {
        let _ = locale
        NavigationStack {
            List {
                if !defaults.isEmpty {
                    Section {
                        ForEach(defaults, id: \.id) { cat in
                            categoryButton(cat, canDelete: false)
                        }
                    } header: {
                        L10n.text("categories.defaults")
                    }
                }

                Section {
                    if custom.isEmpty {
                        L10n.text("categories.customEmpty")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .listRowBackground(Color.clear)
                    } else {
                        ForEach(custom, id: \.id) { cat in
                            categoryButton(cat, canDelete: true)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        requestDelete(cat)
                                    } label: {
                                        Label(L10n.string("common.delete"), systemImage: "trash")
                                    }
                                }
                        }
                    }
                } header: {
                    L10n.text("categories.custom")
                }
            }
            .listStyle(.insetGrouped)
            .metalListScreen()
            .tabRootScrollFit()
            .accessibilityRotor(L10n.string("a11y.rotor.categories")) {
                ForEach(categories, id: \.id) { cat in
                    AccessibilityRotorEntry(cat.displayName(), id: cat.id)
                }
            }
            .navigationTitle(L10n.string("tab.categories"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            editor = .create
                        } label: {
                            Label(L10n.string("categories.add"), systemImage: "plus")
                        }
                        Button(role: .destructive) {
                            showRestoreConfirm = true
                        } label: {
                            Label(L10n.string("categories.restore"), systemImage: "arrow.counterclockwise")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel(L10n.string("a11y.menu"))
                }
            }
            .sheet(item: $editor, onDismiss: {
                if let cat = deleteAfterDismiss {
                    deleteAfterDismiss = nil
                    requestDelete(cat)
                }
            }) { state in
                CategoryEditorSheet(
                    state: state,
                    onRequestDelete: { cat in
                        deleteAfterDismiss = cat
                        editor = nil
                    }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .overlay {
                if showRestoreConfirm {
                    AppConfirmationDialog(
                        title: L10n.string("categories.restoreConfirm"),
                        message: L10n.string("categories.restoreHint"),
                        confirmTitle: L10n.string("common.restore"),
                        confirmDestructive: true,
                        onConfirm: {
                            showRestoreConfirm = false
                            SeedData.restoreDefaults(in: modelContext)
                            PhoneWatchSync.shared.pushSnapshot()
                        },
                        onCancel: { showRestoreConfirm = false }
                    )
                } else if pendingDelete != nil {
                    AppConfirmationDialog(
                        title: pendingDelete.map {
                            String(format: L10n.string("categories.deleteConfirm"), $0.displayName())
                        } ?? L10n.string("categories.delete"),
                        message: deleteMessage,
                        confirmTitle: L10n.string("common.delete"),
                        confirmDestructive: true,
                        onConfirm: { confirmPendingDelete() },
                        onCancel: { pendingDelete = nil }
                    )
                }
            }
            .animation(.easeOut(duration: 0.2), value: pendingDelete?.id)
            .animation(.easeOut(duration: 0.2), value: showRestoreConfirm)
        }
    }

    private var deleteMessage: String {
        if pendingDeleteCount > 0 {
            return L10n.deleteReassignCount(pendingDeleteCount)
        }
        return L10n.string("categories.deleteReassign")
    }

    private func categoryButton(_ cat: MoneyCategory, canDelete: Bool) -> some View {
        Button {
            Haptics.tap()
            editor = .edit(cat)
        } label: {
            categoryRow(cat)
        }
        .buttonStyle(.plain)
        .listRowBackground(ListRowGlassBackground())
        .accessibilityAction(named: L10n.string("common.edit")) {
            editor = .edit(cat)
        }
        .accessibilityAction(named: L10n.string("common.delete")) {
            if canDelete { requestDelete(cat) }
        }
        .contextMenu {
            if canDelete {
                Button(role: .destructive) {
                    requestDelete(cat)
                } label: {
                    Label(L10n.string("common.delete"), systemImage: "trash")
                }
            }
        }
    }

    private func categoryRow(_ cat: MoneyCategory) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                categoryAccessibilityRow(cat)
            } else {
                categoryRegularRow(cat)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(categorySpokenLabel(cat))
        .accessibilityHint(L10n.string("a11y.row.editHint"))
        .accessibilityValue(cat.isDefault ? L10n.string("categories.defaults") : L10n.string("categories.custom"))
        .accessibilityInputLabels([
            cat.displayName(),
            L10n.string("tab.categories"),
            L10n.string("a11y.voice.category"),
        ])
    }

    private func categoryRegularRow(_ cat: MoneyCategory) -> some View {
        HStack(spacing: 12) {
            CategoryGlyph(symbolName: cat.symbolName, colorHex: cat.colorHex, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(cat.displayName())
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Text(cat.keywords.prefix(3).joined(separator: ", ").nilIfEmpty ?? "-")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
    }

    private func categoryAccessibilityRow(_ cat: MoneyCategory) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: AppTheme.spaceTight) {
                CategoryGlyph(symbolName: cat.symbolName, colorHex: cat.colorHex, size: 36)
                Text(cat.displayName())
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(cat.keywords.prefix(5).joined(separator: ", ").nilIfEmpty ?? "-")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduceMotion ? nil : AppTheme.springSoft, value: dynamicTypeSize)
    }

    private func categorySpokenLabel(_ cat: MoneyCategory) -> String {
        var parts = [cat.displayName()]
        let keywords = cat.keywords.prefix(3).joined(separator: ", ")
        if !keywords.isEmpty {
            parts.append(keywords)
        }
        return parts.joined(separator: ", ")
    }

    private func requestDelete(_ cat: MoneyCategory) {
        guard !cat.isDefault else { return }
        pendingDeleteCount = SeedData.transactionCount(forCategoryId: cat.id, in: modelContext)
        pendingDelete = cat
    }

    private func confirmPendingDelete() {
        guard let cat = pendingDelete else { return }
        let catId = cat.id
        pendingDelete = nil
        AppSettingsStore.shared.setCategoryBudget(nil, for: catId)
        _ = SeedData.deleteUserCategory(cat, in: modelContext)
        PhoneWatchSync.shared.pushSnapshot()
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

enum EditorState: Identifiable {
    case create
    case edit(MoneyCategory)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let cat): return cat.id
        }
    }
}

struct CategoryEditorSheet: View {
    private enum FocusField: Hashable {
        case nameRu, nameEn, keywords, colorHex, symbol
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let state: EditorState
    var onRequestDelete: ((MoneyCategory) -> Void)?

    @State private var nameRu = ""
    @State private var nameEn = ""
    @State private var kind: CategoryKind = .expense
    @State private var keywordsText = ""
    @State private var colorHex = "8E8E93"
    @State private var symbolName = "circle.fill"
    @State private var symbolSuggestions: [String] = []

    /// Track last auto-fill; treat field as user-edited only when it diverges.
    @State private var lastAutoKeywords = ""
    @State private var suggestTask: Task<Void, Never>?
    @State private var symbolLocked = false
    @FocusState private var focus: FocusField?

    private let fields: [FocusField] = [.nameRu, .nameEn, .keywords, .colorHex, .symbol]

    private var editingCustom: MoneyCategory? {
        if case .edit(let cat) = state, !cat.isDefault { return cat }
        return nil
    }

    private var canSave: Bool {
        !nameRu.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var keywordsAreAutoSynced: Bool {
        let trimmed = keywordsText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == lastAutoKeywords
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.spaceGroup) {
                    Group {
                        VStack(alignment: .leading, spacing: 14) {
                            field(
                                L10n.string("categories.nameRu"),
                                text: $nameRu,
                                equals: .nameRu
                            )
                            field(
                                L10n.string("categories.nameEn"),
                                text: $nameEn,
                                equals: .nameEn
                            )
                        }
                    }

                    QuietSectionLabel(text: L10n.string("field.type"))
                    Picker(selection: $kind) {
                        L10n.text("type.expense").tag(CategoryKind.expense)
                        L10n.text("type.income").tag(CategoryKind.income)
                        L10n.text("type.both").tag(CategoryKind.both)
                    } label: {
                        L10n.text("field.type")
                    }
                    .pickerStyle(.segmented)

                    Group {
                        VStack(alignment: .leading, spacing: 8) {
                            L10n.text("categories.keywords")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            TextField(L10n.string("categories.keywordsHint"), text: $keywordsText, axis: .vertical)
                                .lineLimit(2...6)
                                .submitLabel(.next)
                                .focused($focus, equals: .keywords)
                                .onSubmit {
                                    CheckMoneyKeyboard.submitMoveNext(
                                        current: focus,
                                        orderedFields: fields,
                                        set: { focus = $0 }
                                    )
                                }
                            L10n.text("categories.keywordsAuto")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }

                    Group {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                TextField(L10n.string("categories.colorHex"), text: $colorHex)
                                    .submitLabel(.next)
                                    .focused($focus, equals: .colorHex)
                                    .onSubmit {
                                        CheckMoneyKeyboard.submitMoveNext(
                                        current: focus,
                                        orderedFields: fields,
                                        set: { focus = $0 }
                                    )
                                    }
                                TextField(L10n.string("categories.symbol"), text: $symbolName)
                                    .submitLabel(.done)
                                    .focused($focus, equals: .symbol)
                                    .onSubmit {
                                        symbolLocked = true
                                        focus = nil
                                        CheckMoneyKeyboard.dismiss()
                                    }
                            }
                            CategoryGlyph(symbolName: symbolName, colorHex: colorHex, size: 56)
                                .frame(maxWidth: .infinity)

                            if !symbolSuggestions.isEmpty {
                                L10n.text("categories.symbolSuggest")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(symbolSuggestions, id: \.self) { symbol in
                                            Button {
                                                symbolName = symbol
                                                symbolLocked = true
                                            } label: {
                                                Image(systemName: symbol)
                                                    .font(.body.weight(.medium))
                                                    .foregroundStyle(
                                                        symbolName == symbol ? Color.primary : Color.secondary
                                                    )
                                                    .frame(width: 40, height: 40)
                                                    .background {
                                                        Circle()
                                                            .fill(.thinMaterial)
                                                            .overlay {
                                                                Circle()
                                                                    .strokeBorder(
                                                                        symbolName == symbol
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
                    }

                    if let cat = editingCustom {
                        Button(role: .destructive) {
                            onRequestDelete?(cat)
                        } label: {
                            L10n.text("categories.delete")
                                .font(.body.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(AppTheme.expense)
                    }
                }
                .padding(20)
            }
            .liquidScreen()
            .checkMoneyFormKeyboard(focus: $focus, orderedFields: fields)
            .navigationTitle(
                {
                    switch state {
                    case .create: return L10n.string("categories.add")
                    case .edit: return L10n.string("common.edit")
                    }
                }()
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("common.save")) { save() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .onAppear {
                load()
                focus = .nameRu
            }
            .onChange(of: nameRu) { _, _ in scheduleSuggest() }
            .onChange(of: nameEn) { _, _ in scheduleSuggest() }
            .onChange(of: kind) { _, _ in scheduleSuggest() }
            .onDisappear { suggestTask?.cancel() }
        }
    }

    private func field(
        _ title: String,
        text: Binding<String>,
        equals: FocusField
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField(title, text: text)
                .submitLabel(.next)
                .focused($focus, equals: equals)
                .onSubmit {
                    applySuggest(immediate: true)
                    CheckMoneyKeyboard.submitMoveNext(
                        current: focus,
                        orderedFields: fields,
                        set: { focus = $0 }
                    )
                }
        }
    }

    private func load() {
        if case .edit(let cat) = state {
            nameRu = cat.nameRu
            nameEn = cat.nameEn
            kind = cat.kind
            keywordsText = cat.keywords.joined(separator: ", ")
            lastAutoKeywords = keywordsText
            colorHex = cat.colorHex
            symbolName = cat.symbolName
            symbolLocked = true
        } else {
            lastAutoKeywords = ""
            symbolLocked = false
        }
        refreshSymbolSuggestions()
        if keywordsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            applySuggest(immediate: true)
        }
    }

    private func scheduleSuggest() {
        suggestTask?.cancel()
        suggestTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 280_000_000)
            guard !Task.isCancelled else { return }
            applySuggest(immediate: false)
        }
    }

    private func applySuggest(immediate: Bool) {
        if immediate {
            suggestTask?.cancel()
        }
        refreshSymbolSuggestions()

        let csv = KeywordSuggester.suggestCSV(
            nameRu: nameRu,
            nameEn: nameEn,
            symbolName: symbolName,
            kind: kind
        )
        if !csv.isEmpty, keywordsAreAutoSynced {
            // Compare-to-lastAuto avoids the SwiftUI onChange race that used to lock keywords.
            keywordsText = csv
            lastAutoKeywords = csv
        }

        if !symbolLocked, let first = symbolSuggestions.first {
            symbolName = first
        }
    }

    private func refreshSymbolSuggestions() {
        symbolSuggestions = SymbolSuggester.suggest(nameRu: nameRu, nameEn: nameEn)
    }

    private func save() {
        let ru = nameRu.trimmingCharacters(in: .whitespacesAndNewlines)
        let en = nameEn.trimmingCharacters(in: .whitespacesAndNewlines)
        let keywords = keywordsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let hex = colorHex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")

        switch state {
        case .create:
            let nextOrder = ((try? modelContext.fetch(FetchDescriptor<MoneyCategory>())) ?? [])
                .map(\.sortOrder).max() ?? 0
            let cat = MoneyCategory(
                nameRu: ru,
                nameEn: en.isEmpty ? ru : en,
                kind: kind,
                keywords: keywords,
                colorHex: hex.isEmpty ? "8E8E93" : hex,
                symbolName: symbolName.isEmpty ? "circle.fill" : symbolName,
                isDefault: false,
                sortOrder: nextOrder + 1
            )
            modelContext.insert(cat)
        case .edit(let cat):
            let nextEn = en.isEmpty ? ru : en
            let previousKind = cat.kind
            if let seed = cat.effectiveSeedKey {
                let customized = !SharedCategoryLocalization.matchesSeedLabels(
                    seedKey: seed,
                    nameRu: ru,
                    nameEn: nextEn
                )
                cat.nameCustomized = customized
                cat.seedKey = seed
                // Detect presentation edits vs seed catalog so launch refresh keeps them.
                if let item = SeedData.seedPresentation(for: seed) {
                    let keywordsCSV = keywords.joined(separator: ",")
                    cat.presentationCustomized =
                        kind != item.kind
                        || (hex.isEmpty ? "8E8E93" : hex) != item.colorHex
                        || (symbolName.isEmpty ? "circle.fill" : symbolName) != item.symbolName
                        || keywordsCSV != item.keywords.joined(separator: ",")
                } else {
                    cat.presentationCustomized = true
                }
            } else {
                cat.seedKey = ""
                cat.nameCustomized = false
                cat.presentationCustomized = false
            }
            cat.nameRu = ru
            cat.nameEn = nextEn
            cat.kind = kind
            cat.keywords = keywords
            cat.colorHex = hex.isEmpty ? "8E8E93" : hex
            cat.symbolName = symbolName.isEmpty ? "circle.fill" : symbolName
            // Income-only categories cannot keep an expense budget row.
            if previousKind.matches(.expense), !kind.matches(.expense) {
                AppSettingsStore.shared.setCategoryBudget(nil, for: cat.id)
            }
        }
        do {
            try modelContext.save()
            PhoneWatchSync.shared.pushSnapshot()
            dismiss()
        } catch {
            // Keep the editor open so the user can retry.
        }
    }
}
