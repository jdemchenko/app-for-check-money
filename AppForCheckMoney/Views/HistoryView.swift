import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct HistoryView: View {
    @Environment(\.modelContext) private var modelContext
    /// Re-evaluate `L10n.string` chrome when the in-app language changes (root sets `\.locale`).
    @Environment(\.locale) private var locale
    @Query(sort: \MoneyTransaction.date, order: .reverse)
    private var transactions: [MoneyTransaction]
    @Query(sort: \MoneyCategory.sortOrder)
    private var categories: [MoneyCategory]
    @Query(sort: \MoneyAccount.sortOrder)
    private var accounts: [MoneyAccount]
    @Query(sort: \MoneyDebt.createdAt, order: .reverse)
    private var debts: [MoneyDebt]
    @Query(sort: \MoneyGoal.createdAt, order: .reverse)
    private var goals: [MoneyGoal]
    @Query(sort: \RecurringRule.createdAt, order: .reverse)
    private var recurringRules: [RecurringRule]

    @State private var query = ""
    @State private var typeFilter: TypeFilter = .all
    @State private var categoryFilter: String = "all"
    @State private var accountFilter: String = "all"
    @State private var paymentFilter: PaymentFilter = .all
    @State private var fromDate: Date?
    @State private var toDate: Date?
    @State private var showFilters = false
    @State private var showManualAdd = false
    @State private var selected: MoneyTransaction?
    @State private var editing: MoneyTransaction?
    @State private var shareItem: ExportSharePayload?
    @State private var isPreparingExport = false
    @State private var showExportSpinner = false
    @State private var exportError: String?
    @State private var importMessage: String?
    @State private var showImporter = false
    @State private var pendingImportPayload: LedgerBackup.Payload?
    @State private var pendingCSVRows: [CSVImportRow]?
    @State private var showImportModePicker = false
    @State private var pendingDelete: MoneyTransaction?
    @State private var saveError: String?
    @FocusState private var searchFocused: Bool
    @ObservedObject private var currencySettings = CurrencySettings.shared
    @State private var exportSpinnerTask: Task<Void, Never>?

    enum TypeFilter: String, CaseIterable, Identifiable {
        case all, expense, income
        var id: String { rawValue }
    }

    enum PaymentFilter: String, CaseIterable, Identifiable {
        case all, cash, card, unspecified
        var id: String { rawValue }
    }

    private var filtered: [MoneyTransaction] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return transactions.filter { tx in
            if typeFilter == .expense, tx.type != .expense { return false }
            if typeFilter == .income, tx.type != .income { return false }
            if categoryFilter != "all", tx.categoryId != categoryFilter { return false }
            if accountFilter != "all" {
                let aid = tx.accountId.isEmpty ? AccountIDs.cashBYN : tx.accountId
                if aid != accountFilter { return false }
            }
            switch paymentFilter {
            case .all: break
            case .cash: if tx.paymentMethod != .cash { return false }
            case .card: if tx.paymentMethod != .card { return false }
            case .unspecified: if tx.paymentMethod != .unspecified { return false }
            }
            var rangeFrom = fromDate
            var rangeTo = toDate
            if let a = rangeFrom, let b = rangeTo, a > b {
                swap(&rangeFrom, &rangeTo)
            }
            if let fromDate = rangeFrom {
                let start = Calendar.current.startOfDay(for: fromDate)
                if tx.date < start { return false }
            }
            if let toDate = rangeTo {
                let end = Calendar.current.date(
                    bySettingHour: 23, minute: 59, second: 59, of: toDate
                ) ?? toDate
                if tx.date > end { return false }
            }
            if !q.isEmpty {
                let cat = categories.first { $0.id == tx.categoryId }
                let amountPlain = String(format: "%g", tx.amount)
                let amountFixed = String(format: "%.2f", tx.amount)
                let amountComma = amountFixed.replacingOccurrences(of: ".", with: ",")
                let queryNorm = q.replacingOccurrences(of: ",", with: ".")
                let typeTitle = L10n.string(tx.type == .income ? "type.income" : "type.expense")
                let hay = (
                    [tx.note ?? ""]
                        + (cat.map(categorySearchNames) ?? [])
                        + [
                            amountPlain,
                            amountFixed,
                            amountComma,
                            tx.currency.code,
                            tx.currency.displaySymbol,
                            tx.currency.plainSymbol,
                            tx.paymentMethod.title,
                            tx.type.rawValue,
                            typeTitle,
                            accounts.first { $0.id == (tx.accountId.isEmpty ? AccountIDs.cashBYN : tx.accountId) }?.name ?? "",
                        ]
                ).joined(separator: " ").lowercased()
                if !hay.contains(q), !hay.contains(queryNorm) { return false }
            }
            return true
        }
        .sorted {
            if Calendar.current.isDate($0.date, inSameDayAs: $1.date) {
                return $0.createdAt > $1.createdAt
            }
            return $0.date > $1.date
        }
    }

    private var grouped: [(day: Date, items: [MoneyTransaction])] {
        let cal = Calendar.current
        var map: [Date: [MoneyTransaction]] = [:]
        for tx in filtered {
            let day = cal.startOfDay(for: tx.date)
            map[day, default: []].append(tx)
        }
        return map.keys.sorted(by: >).map { day in
            (day, map[day] ?? [])
        }
    }

    var body: some View {
        let _ = locale
        NavigationStack {
            Group {
                if grouped.isEmpty {
                    ScrollView {
                        VStack(spacing: AppTheme.spaceSection) {
                            if transactions.isEmpty {
                                QuietEmptyPanel(
                                    title: L10n.string("history.emptyLedger"),
                                    systemImage: "tray",
                                    description: L10n.string("history.emptyLedgerHint")
                                )
                            } else {
                                QuietEmptyPanel(
                                    title: L10n.string("history.empty"),
                                    systemImage: "magnifyingglass",
                                    description: L10n.string("history.emptyHint")
                                )
                            }
                        }
                        .padding(.horizontal, AppTheme.pageInset)
                        .padding(.vertical, AppTheme.spaceGroup)
                        .frame(maxWidth: .infinity)
                    }
                    .tabRootScrollFit()
                } else {
                    historyList
                        .tabRootScrollFit()
                }
            }
            .background { MetalCanvasBackground(extendUnderTabBar: true) }
            .navigationTitle(L10n.string("tab.history"))
            // Same pinned glass row as Home; list slides under an opaque metal strip.
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                historyTopBar
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(L10n.string("common.done")) {
                        searchFocused = false
                    }
                }
            }
            .sheet(isPresented: $showManualAdd) {
                NavigationStack {
                    AddTransactionView(embeddedInSheet: true)
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(AppTheme.radiusPanel)
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.json, .commaSeparatedText, .plainText, .utf8PlainText],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first { importFile(from: url) }
                case .failure:
                    importMessage = L10n.string("import.failed")
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .checkMoneyImportCSVText)) { note in
                guard AppLockService.allowsDataWrites else { return }
                if let text = note.object as? String {
                    importCSV(text: text)
                }
            }
            .sheet(isPresented: $showFilters) {
                filtersSheet
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $selected) { tx in
                transactionDetail(tx)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $editing) { tx in
                EditTransactionView(transaction: tx)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.url])
            }
            .overlay {
                if showExportSpinner {
                    ProgressView()
                        .padding(20)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .accessibilityLabel(L10n.string("export.share"))
                }
            }
            .confirmationDialog(
                L10n.string("import.modeTitle"),
                isPresented: $showImportModePicker,
                titleVisibility: .visible
            ) {
                Button(L10n.string("import.modeMerge")) {
                    commitPendingImport(mode: .merge)
                }
                Button(L10n.string("import.modeReplace"), role: .destructive) {
                    commitPendingImport(mode: .replace)
                }
                Button(L10n.string("common.cancel"), role: .cancel) {
                    pendingImportPayload = nil
                    pendingCSVRows = nil
                }
            } message: {
                L10n.text("import.modeHint")
            }
            .alert(
                L10n.string("export.share"),
                isPresented: Binding(
                    get: { exportError != nil },
                    set: { if !$0 { exportError = nil } }
                )
            ) {
                Button(L10n.string("common.ok"), role: .cancel) { exportError = nil }
            } message: {
                Text(exportError ?? "")
            }
            .alert(
                L10n.string("import.title"),
                isPresented: Binding(
                    get: { importMessage != nil },
                    set: { if !$0 { importMessage = nil } }
                )
            ) {
                Button(L10n.string("common.ok"), role: .cancel) { importMessage = nil }
            } message: {
                Text(importMessage ?? "")
            }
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
            .overlay {
                if let pendingDelete {
                    let isTransferPair = pendingDelete.linkKind == .transfer
                        && !pendingDelete.linkId.isEmpty
                    AppConfirmationDialog(
                        title: L10n.string(
                            isTransferPair ? "history.deleteTransferConfirm" : "history.deleteConfirm"
                        ),
                        message: L10n.string(
                            isTransferPair ? "history.deleteTransferHint" : "history.deleteHint"
                        ),
                        confirmTitle: L10n.string("common.delete"),
                        confirmDestructive: true,
                        onConfirm: { confirmPendingDelete() },
                        onCancel: { self.pendingDelete = nil }
                    )
                }
            }
            .animation(.easeOut(duration: 0.2), value: pendingDelete?.id)
        }
    }

    private var historyTopBar: some View {
        VStack(spacing: AppTheme.spaceTight) {
            HStack(spacing: AppTheme.spaceTight) {
                L10n.text("tab.history")
                    .font(.largeTitle.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: AppTheme.spaceTight)
                historyActions
            }
            .frame(minHeight: AppTheme.touchMin)
            .padding(.leading, AppTheme.pageInset)
            .padding(.trailing, AppTheme.pageInset - 4)
            historySearchField
        }
        .padding(.top, 4)
        .background {
            MetalCanvasBackground()
                .ignoresSafeArea(edges: .top)
        }
    }

    private var historyActions: some View {
        HStack(spacing: AppTheme.spaceTight) {
            GlassCircleButton(
                systemImage: hasFilterSelection
                    ? "line.3.horizontal.decrease.circle.fill"
                    : "line.3.horizontal.decrease",
                label: L10n.string("history.filters"),
                value: hasFilterSelection ? L10n.string("history.filtersActive") : nil
            ) {
                showFilters = true
            }
            GlassCircleMenu(
                systemImage: "arrow.up.arrow.down",
                label: L10n.string("history.dataMenu")
            ) {
                Button {
                    showImporter = true
                } label: {
                    Label(L10n.string("import.title"), systemImage: "square.and.arrow.down")
                }
                Button {
                    exportJSONBackup()
                } label: {
                    Label(L10n.string("export.json"), systemImage: "square.and.arrow.up")
                }
                Button {
                    exportCSV()
                } label: {
                    Label(L10n.string("export.csv"), systemImage: "tablecells")
                }
            }
            GlassCircleButton(
                systemImage: "plus",
                label: L10n.string("home.addExpense")
            ) {
                showManualAdd = true
            }
        }
        .layoutPriority(1)
    }

    /// Sheet filters only (search has its own field).
    private var hasFilterSelection: Bool {
        typeFilter != .all
            || categoryFilter != "all"
            || accountFilter != "all"
            || paymentFilter != .all
            || fromDate != nil
            || toDate != nil
    }

    private var historySearchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.body.weight(.medium))
                .themeTertiary()
            TextField(L10n.string("history.searchHint"), text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($searchFocused)
                .submitLabel(.search)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .themeTertiary()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.string("history.reset"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background {
            GlassCardBackground(corner: AppTheme.radiusControl)
        }
        .padding(.horizontal, AppTheme.pageInset)
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L10n.string("history.search"))
    }

    private func confirmPendingDelete() {
        guard let tx = pendingDelete else { return }
        // Transfer legs share linkId — delete both so account balances stay paired.
        if tx.linkKind == .transfer, !tx.linkId.isEmpty {
            let linkId = tx.linkId
            let legs = transactions.filter { $0.linkKind == .transfer && $0.linkId == linkId }
            for leg in legs {
                modelContext.delete(leg)
            }
        } else {
            modelContext.delete(tx)
        }
        do {
            try modelContext.save()
            PhoneWatchSync.shared.pushSnapshot()
            if selected?.id == tx.id { selected = nil }
            pendingDelete = nil
        } catch {
            modelContext.rollback()
            importMessage = L10n.string("store.saveFailed")
            pendingDelete = nil
        }
    }

    private var historyList: some View {
        List {
            ForEach(grouped, id: \.day) { group in
                Section {
                    ForEach(group.items, id: \.id) { tx in
                        historyRow(tx)
                    }
                } header: {
                    dayHeader(group.day, items: group.items)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .accessibilityRotor(L10n.string("a11y.rotor.transactions")) {
            ForEach(filtered, id: \.id) { tx in
                AccessibilityRotorEntry(historyRotorLabel(tx), id: tx.id)
            }
        }
        .accessibilityRotor(L10n.string("a11y.rotor.income")) {
            ForEach(filtered.filter { $0.type == .income }, id: \.id) { tx in
                AccessibilityRotorEntry(historyRotorLabel(tx), id: tx.id)
            }
        }
        .accessibilityRotor(L10n.string("a11y.rotor.expense")) {
            ForEach(filtered.filter { $0.type == .expense }, id: \.id) { tx in
                AccessibilityRotorEntry(historyRotorLabel(tx), id: tx.id)
            }
        }
    }

    @ViewBuilder
    private func historyRow(_ tx: MoneyTransaction) -> some View {
        Button {
            Haptics.tap()
            selected = tx
        } label: {
            TransactionRowView(
                transaction: tx,
                category: categories.first { $0.id == tx.categoryId },
                displayCurrency: currencySettings.displayCurrency
            )
        }
        .buttonStyle(.plain)
        .listRowBackground(ListRowGlassBackground())
        .accessibilityHint(historyRowHint)
        .accessibilityInputLabels([
            categories.first { $0.id == tx.categoryId }?.displayName() ?? L10n.string("category.unknown"),
            L10n.string("tab.history"),
            L10n.string("a11y.voice.transaction"),
        ])
        .accessibilityAction(named: L10n.string("common.edit")) {
            editing = tx
        }
        .accessibilityAction(named: L10n.string("common.delete")) {
            pendingDelete = tx
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                pendingDelete = tx
            } label: {
                Label(L10n.string("common.delete"), systemImage: "trash")
            }
            .tint(AppTheme.expense)
        }
    }

    private var historyRowHint: String {
        L10n.string("a11y.row.openHint") + " " + L10n.string("a11y.feature.swipeDelete")
    }

    private func historyRotorLabel(_ tx: MoneyTransaction) -> String {
        let cat = categories.first { $0.id == tx.categoryId }?.displayName()
            ?? L10n.string("category.unknown")
        let kind = L10n.string(tx.type == .income ? "a11y.income" : "a11y.expense")
        return CurrencyAmountFormat.plainifying(
            [cat, kind, MoneyFormat.spoken(tx.amount, code: tx.currency)].joined(separator: ", ")
        )
    }

    private var hasActiveFilters: Bool {
        typeFilter != .all
            || categoryFilter != "all"
            || accountFilter != "all"
            || paymentFilter != .all
            || fromDate != nil
            || toDate != nil
            || !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func exportCSV() {
        // Active filters with zero matches must not fall back to the whole ledger.
        let source = hasActiveFilters ? filtered : transactions
        guard !source.isEmpty else {
            exportError = L10n.string("export.empty")
            return
        }
        let csv = CSVExport.makeCSV(
            transactions: source,
            categories: categories,
            from: hasActiveFilters ? fromDate : nil,
            to: hasActiveFilters ? toDate : nil
        )
        let name = ExportFileNames.suggestedName(
            periodRaw: hasActiveFilters ? "filtered" : "operations",
            date: .now,
            ext: "csv"
        )
        presentShareAfterBuilding {
            try CSVExport.writeTempFile(csv: csv, name: name)
        }
    }

    private func exportJSONBackup() {
        let payload = LedgerBackup.makePayload(
            accounts: accounts,
            categories: categories,
            transactions: transactions,
            debts: debts,
            goals: goals,
            recurring: recurringRules
        )
        let name = ExportFileNames.suggestedName(periodRaw: "backup", date: .now, ext: "json")
        presentShareAfterBuilding {
            try LedgerBackup.writeTempFile(payload, name: name)
        }
    }

    /// Build the file first, then open `.sheet(item:)`. Spinner only if work is slow.
    private func presentShareAfterBuilding(_ build: @escaping () throws -> URL) {
        guard !isPreparingExport else { return }
        isPreparingExport = true
        showExportSpinner = false
        exportSpinnerTask?.cancel()
        exportSpinnerTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, isPreparingExport else { return }
            showExportSpinner = true
        }
        Task { @MainActor in
            defer {
                exportSpinnerTask?.cancel()
                exportSpinnerTask = nil
                isPreparingExport = false
                showExportSpinner = false
            }
            do {
                let url = try build()
                let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
                let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
                guard size > 0 else {
                    exportError = L10n.string("export.failed")
                    return
                }
                shareItem = ExportSharePayload(url: url)
            } catch {
                exportError = L10n.string("export.failed")
            }
        }
    }

    private func importFile(from url: URL) {
        guard AppLockService.allowsDataWrites else {
            importMessage = L10n.string("lock.unlockToSave")
            return
        }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let ext = url.pathExtension.lowercased()
        if ext == "json" {
            do {
                pendingImportPayload = try LedgerBackup.decodeFile(url: url)
                pendingCSVRows = nil
                showImportModePicker = true
            } catch {
                importMessage = (error as? LocalizedError)?.errorDescription
                    ?? L10n.string("import.failed")
            }
            return
        }

        do {
            let rows = try CSVImport.parseFile(url: url)
            pendingCSVRows = rows
            pendingImportPayload = nil
            showImportModePicker = true
        } catch {
            importMessage = (error as? LocalizedError)?.errorDescription
                ?? L10n.string("import.failed")
        }
    }

    private func importCSV(text: String) {
        guard AppLockService.allowsDataWrites else {
            importMessage = L10n.string("lock.unlockToSave")
            return
        }
        do {
            let rows = try CSVImport.parse(text: text)
            pendingCSVRows = rows
            pendingImportPayload = nil
            showImportModePicker = true
        } catch {
            importMessage = (error as? LocalizedError)?.errorDescription
                ?? L10n.string("import.failed")
        }
    }

    private func commitPendingImport(mode: LedgerBackup.Mode) {
        if let payload = pendingImportPayload {
            applyBackup(payload, mode: mode)
        } else if let rows = pendingCSVRows {
            applyCSVImport(rows, mode: mode)
        }
        pendingImportPayload = nil
        pendingCSVRows = nil
    }

    private func applyBackup(_ payload: LedgerBackup.Payload, mode: LedgerBackup.Mode) {
        do {
            let result = try LedgerBackup.apply(
                payload,
                mode: mode,
                in: modelContext,
                existingAccounts: accounts,
                existingCategories: categories,
                existingTransactions: transactions,
                existingDebts: debts,
                existingGoals: goals,
                existingRecurring: recurringRules
            )
            PhoneWatchSync.shared.pushSnapshot()
            importMessage = String(
                format: L10n.string("import.backupSuccessFormat"),
                result.accounts,
                result.categories,
                result.transactions,
                result.debts,
                result.goals,
                result.recurring,
                result.skippedDuplicates
            )
        } catch {
            importMessage = (error as? LocalizedError)?.errorDescription
                ?? L10n.string("import.failed")
        }
    }

    private func applyCSVImport(_ rows: [CSVImportRow], mode: LedgerBackup.Mode) {
        if mode == .replace {
            for tx in transactions {
                modelContext.delete(tx)
            }
        }

        let existingIds = mode == .replace
            ? Set<String>()
            : Set(transactions.map(\.id))
        var inserted = 0
        var skipped = 0

        for row in rows {
            // CSV export includes id in the last column when present — CSVImportRow has no id,
            // so duplicate detection is note+date+amount+account for merge.
            let categoryId = resolveCategoryId(name: row.categoryName, type: row.type)
            let accountId = resolveAccountId(row.account)
            let duplicate = transactions.contains { tx in
                existingIds.contains(tx.id)
                    && abs(tx.amount - row.amount) < 0.001
                    && tx.currency == row.currency
                    && Calendar.current.isDate(tx.date, inSameDayAs: row.date)
                    && abs(tx.date.timeIntervalSince(row.date)) < 60
                    && (tx.note ?? "") == (row.note ?? "")
                    && (tx.accountId.isEmpty ? AccountIDs.cashBYN : tx.accountId) == accountId
            }
            if mode == .merge, duplicate {
                skipped += 1
                continue
            }
            let tx = MoneyTransaction(
                amount: row.amount,
                type: row.type,
                categoryId: categoryId,
                note: row.note,
                date: row.date,
                source: .manual,
                currency: row.currency,
                paymentMethod: row.payment,
                accountId: accountId
            )
            modelContext.insert(tx)
            inserted += 1
        }
        do {
            try modelContext.save()
            PhoneWatchSync.shared.pushSnapshot()
            if skipped > 0 {
                importMessage = String(
                    format: L10n.string("import.successWithSkipFormat"),
                    inserted,
                    skipped
                )
            } else {
                importMessage = String(format: L10n.string("import.successFormat"), inserted)
            }
        } catch {
            // Roll back deletes + inserts together so a failed replace cannot wipe later.
            modelContext.rollback()
            importMessage = L10n.string("store.saveFailed")
        }
    }

    private func categorySearchNames(_ cat: MoneyCategory) -> [String] {
        var names = [cat.displayName(), cat.nameRu, cat.nameEn]
        if let key = cat.effectiveSeedKey,
           let be = SharedCategoryLocalization.name(seedKey: key, languageCode: "be") {
            names.append(be)
        }
        return names.filter { !$0.isEmpty }
    }

    private func resolveCategoryId(name: String, type: TransactionType) -> String {
        let norm = TextNormalizer.normalize(name)
        if !norm.isEmpty {
            if let match = categories.first(where: {
                categorySearchNames($0).contains { TextNormalizer.normalize($0) == norm }
            }) {
                return match.id
            }
            if let fuzzy = categories.first(where: {
                categorySearchNames($0).contains {
                    let n = TextNormalizer.normalize($0)
                    return n.contains(norm) || norm.contains(n)
                }
            }) {
                return fuzzy.id
            }
        }
        return CategoryMatcher.categories(for: type, in: categories).first?.id
            ?? categories.first?.id
            ?? "other"
    }

    private func resolveAccountId(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return AccountCatalog.primaryId(in: accounts) }
        if accounts.contains(where: { $0.id == trimmed && !$0.isArchived }) {
            return trimmed
        }
        let norm = TextNormalizer.normalize(trimmed)
        if let byName = accounts.first(where: {
            !$0.isArchived && TextNormalizer.normalize($0.name) == norm
        }) {
            return byName.id
        }
        return AccountCatalog.primaryId(in: accounts)
    }

    private func dayHeader(_ day: Date, items: [MoneyTransaction]) -> some View {
        let daySpend = items
            .filter { $0.type == .expense && !$0.isLedgerTransfer }
            .reduce(0.0) { $0 + $1.amountIn(currencySettings.displayCurrency) }
        return HStack {
            Text(MoneyFormat.dayLabel(day))
            Spacer(minLength: 8)
            if daySpend > 0 {
                BynText("−" + MoneyFormat.currency(daySpend, code: currencySettings.displayCurrency), style: .caption, weight: .semibold, monospacedDigit: true)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .font(.subheadline.weight(.semibold))
        .themeSecondary()
        .textCase(nil)
    }

    private var filtersSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    QuietSectionLabel(text: L10n.string("field.type"))
                    AppSheetSegmentedPicker(selection: $typeFilter) {
                        L10n.text("filter.all").tag(TypeFilter.all)
                        L10n.text("type.expense").tag(TypeFilter.expense)
                        L10n.text("type.income").tag(TypeFilter.income)
                    }

                    QuietSectionLabel(text: L10n.string("field.payment"))
                    AppSheetSegmentedPicker(selection: $paymentFilter) {
                        L10n.text("filter.all").tag(PaymentFilter.all)
                        L10n.text("payment.cash").tag(PaymentFilter.cash)
                        L10n.text("payment.card").tag(PaymentFilter.card)
                        L10n.text("payment.unspecified").tag(PaymentFilter.unspecified)
                    }

                    Group {
                        VStack(alignment: .leading, spacing: 8) {
                            L10n.text("field.category")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Picker(selection: $categoryFilter) {
                                L10n.text("filter.all").tag("all")
                                ForEach(categories, id: \.id) { cat in
                                    Text(verbatim: cat.displayName()).tag(cat.id)
                                }
                            } label: {
                                L10n.text("field.category")
                            }
                            .labelsHidden()
                        }
                    }

                    Group {
                        VStack(alignment: .leading, spacing: 8) {
                            L10n.text("accounts.title")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Picker(selection: $accountFilter) {
                                L10n.text("filter.all").tag("all")
                                ForEach(accounts.filter { !$0.isArchived }, id: \.id) { account in
                                    Text(verbatim: "\(account.name) · \(account.currency.code)").tag(account.id)
                                }
                            } label: {
                                L10n.text("accounts.title")
                            }
                            .labelsHidden()
                        }
                    }

                    Group {
                        VStack(alignment: .leading, spacing: 12) {
                            QuietSectionLabel(text: L10n.string("history.dateRange"))
                            Toggle(isOn: Binding(
                                get: { fromDate != nil },
                                set: { fromDate = $0 ? (fromDate ?? Date.now) : nil }
                            )) {
                                L10n.text("history.useFrom")
                            }
                            if fromDate != nil {
                                DatePicker(
                                    selection: Binding(
                                        get: { fromDate ?? Date.now },
                                        set: { fromDate = $0 }
                                    ),
                                    displayedComponents: .date
                                ) {
                                    L10n.text("history.from")
                                }
                            }
                            Toggle(isOn: Binding(
                                get: { toDate != nil },
                                set: { toDate = $0 ? (toDate ?? Date.now) : nil }
                            )) {
                                L10n.text("history.useTo")
                            }
                            if toDate != nil {
                                DatePicker(
                                    selection: Binding(
                                        get: { toDate ?? Date.now },
                                        set: { toDate = $0 }
                                    ),
                                    displayedComponents: .date
                                ) {
                                    L10n.text("history.to")
                                }
                            }
                        }
                    }

                    GlassActionButton(title: L10n.string("common.done")) {
                        showFilters = false
                    }
                }
                .padding(AppTheme.pageInset)
            }
            .liquidScreen()
            .navigationTitle(L10n.string("history.filters"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    AppSheetToolbarButton(L10n.string("common.close"), role: .cancel) {
                        showFilters = false
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    AppSheetToolbarButton(
                        L10n.string("history.reset"),
                        role: .cancel,
                        disabled: !hasFilterSelection
                    ) {
                        typeFilter = .all
                        categoryFilter = "all"
                        accountFilter = "all"
                        paymentFilter = .all
                        fromDate = nil
                        toDate = nil
                    }
                }
            }
        }
    }

    private func transactionDetail(_ tx: MoneyTransaction) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Group {
                        VStack(alignment: .leading, spacing: 8) {
                            TransactionRowView(
                                transaction: tx,
                                category: categories.first { $0.id == tx.categoryId },
                                displayCurrency: currencySettings.displayCurrency
                            )
                            Text(verbatim: L10n.string("field.currency") + ": " + tx.currency.code)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if tx.paymentMethod != .unspecified {
                        Text(verbatim: L10n.string("field.payment") + ": " + tx.paymentMethod.title)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let note = tx.note, !note.isEmpty {
                        Group {
                            VStack(alignment: .leading, spacing: 6) {
                                L10n.text("field.note")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                Text(note)
                                    .font(.body)
                            }
                        }
                    }
                    GlassActionButton(title: L10n.string("common.edit"), systemImage: "pencil") {
                        editing = tx
                        selected = nil
                    }
                    GlassActionButton(
                        title: L10n.string("common.delete"),
                        systemImage: "trash",
                        isDestructive: true
                    ) {
                        // Dismiss detail first so the quiet glass confirm isn’t buried under the sheet.
                        selected = nil
                        pendingDelete = tx
                    }
                }
                .padding(AppTheme.pageInset)
            }
            .liquidScreen()
            .navigationTitle(L10n.string("history.detail"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close")) { selected = nil }
                }
            }
        }
    }
}
