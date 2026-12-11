import SwiftUI
import UIKit

/// Qalta-like multi-tx voice confirm: wallet chip, quoted phrase, day groups,
/// dual amounts (display + original), Отмена / Сохранить.
/// Save stays blocked until every row has an explicit category (keyword match
/// or user pick) — never silent-assign the first category.
struct VoiceBatchConfirmView: View {
    let phrase: String
    let drafts: [VoiceDraft]
    let categories: [MoneyCategory]
    let accounts: [MoneyAccount]
    let displayCurrency: AppCurrency
    let entryCurrency: AppCurrency
    let onConfirm: ([VoiceDraft]) -> Void
    let onCancel: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false
    @State private var editableDrafts: [VoiceDraft] = []
    @State private var pickingRow: Int?
    @State private var selectedAccountId: String = AccountIDs.cashBYN

    private var wallet: MoneyAccount? {
        accounts.first(where: { $0.id == selectedAccountId && !$0.isArchived })
            ?? AccountCatalog.primary(in: accounts)
    }

    private var canSave: Bool {
        !editableDrafts.isEmpty
            && editableDrafts.allSatisfy { draft in
                guard let id = draft.categoryId, !id.isEmpty else { return false }
                guard let amount = draft.amount, amount > 0, amount.isFinite else { return false }
                return true
            }
    }

    private var needsCategoryPick: Bool {
        editableDrafts.contains { $0.categoryId == nil || ($0.categoryId?.isEmpty ?? true) }
    }

    private var dayGroups: [(day: Date, label: String, indices: [Int], totalDisplay: Double)] {
        let cal = Calendar.current
        var buckets: [Date: [Int]] = [:]
        var order: [Date] = []
        for (index, draft) in editableDrafts.enumerated() {
            let day = cal.startOfDay(for: draft.resolvedDate())
            if buckets[day] == nil {
                order.append(day)
                buckets[day] = []
            }
            buckets[day, default: []].append(index)
        }
        return order.map { day in
            let indices = buckets[day] ?? []
            let total = indices.reduce(0.0) { partial, index in
                let draft = editableDrafts[index]
                let native = draft.amount ?? 0
                let code = draft.currency ?? entryCurrency
                let converted = CurrencyConverter.convert(native, from: code, to: displayCurrency)
                let signed = (draft.type ?? .expense) == .income ? converted : -converted
                return partial + signed
            }
            return (day, dayHeader(day), indices, total)
        }
    }

    private var batchTotalDisplay: Double {
        dayGroups.reduce(0) { $0 + $1.totalDisplay }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(colorScheme == .dark ? 0.45 : 0.28)
                .ignoresSafeArea()
                // Require Cancel — backdrop tap was too easy to dismiss a multi-row confirm.

            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: AppTheme.spaceItem) {
                        walletChip
                            .opacity(rowVisible(0) ? 1 : 0)
                            .offset(y: rowVisible(0) ? 0 : 10)
                        quotedPhrase
                            .opacity(rowVisible(1) ? 1 : 0)
                            .offset(y: rowVisible(1) ? 0 : 10)
                        summaryLine
                            .opacity(rowVisible(2) ? 1 : 0)
                            .offset(y: rowVisible(2) ? 0 : 10)
                        if needsCategoryPick {
                            Text(L10n.string("confirm.pickCategory"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .opacity(rowVisible(2) ? 1 : 0)
                        }
                        ForEach(Array(dayGroups.enumerated()), id: \.offset) { index, group in
                            daySection(group)
                                .opacity(rowVisible(3 + index) ? 1 : 0)
                                .offset(y: rowVisible(3 + index) ? 0 : 12)
                                .animation(
                                    AppTheme.springFluid.delay(
                                        reduceMotion ? 0 : 0.06 + Double(3 + index) * 0.05
                                    ),
                                    value: revealed
                                )
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 18)
                    .padding(.bottom, 8)
                    .animation(AppTheme.springFluid, value: revealed)
                }
                .frame(maxHeight: 520)

                Divider().opacity(0.35)

                HStack(spacing: 10) {
                    Button(action: onCancel) {
                        Text(L10n.string("common.cancel"))
                            .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: AppTheme.touchMin)
                            .modifier(BatchConfirmButtonChrome(emphasized: false, destructive: false))
                    }
                    .quietPress()

                    Button {
                        guard canSave else { return }
                        Haptics.tap()
                        let stamped = editableDrafts.map { draft -> VoiceDraft in
                            var copy = draft
                            if copy.accountId == nil || copy.accountId?.isEmpty == true {
                                copy.accountId = selectedAccountId
                            }
                            return copy
                        }
                        onConfirm(stamped)
                    } label: {
                        Text(L10n.string("common.save"))
                            .font(AppTheme.TypeScale.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: AppTheme.touchMin)
                            .modifier(BatchConfirmButtonChrome(emphasized: true, destructive: false))
                    }
                    .quietPress()
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.45)
                    .accessibilityHint(
                        canSave
                            ? L10n.string("voice.batchSave")
                            : L10n.string("confirm.pickCategory")
                    )
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            }
            .modifier(BatchConfirmPanelChrome(
                scheme: colorScheme,
                reduceTransparency: reduceTransparency
            ))
            .padding(.horizontal, AppTheme.pageInset)
            .transition(.scale(scale: 0.97).combined(with: .opacity))
        }
        .animation(AppTheme.springFluid, value: editableDrafts.count)
        .onAppear {
            seedEditableDrafts()
            seedAccountSelection()
            if reduceMotion {
                revealed = true
            } else {
                revealed = false
                DispatchQueue.main.async {
                    withAnimation(AppTheme.springFluid) { revealed = true }
                }
            }
        }
        .onChange(of: drafts) { _, newDrafts in
            // Re-seed only when the incoming batch identity changes.
            if newDrafts.map(\.rawText) != editableDrafts.map(\.rawText) {
                seedEditableDrafts()
            }
        }
    }

    private func seedEditableDrafts() {
        editableDrafts = drafts.map { draft in
            var copy = draft
            // Blind housing / first-category fallbacks are not explicit — clear until pick.
            if !draft.categoryMatchedByKeyword {
                copy.categoryId = nil
            }
            return copy
        }
        pickingRow = editableDrafts.firstIndex { $0.categoryId == nil }
    }

    private func seedAccountSelection() {
        if let spoken = drafts.compactMap(\.accountId).first,
           accounts.contains(where: { $0.id == spoken && !$0.isArchived }) {
            selectedAccountId = spoken
        } else {
            selectedAccountId = AccountCatalog.primaryId(in: accounts)
        }
    }

    private func rowVisible(_ index: Int) -> Bool {
        reduceMotion || revealed
    }

    // MARK: - Pieces

    private var walletChip: some View {
        AccountPickerField(
            accounts: accounts,
            selectedId: $selectedAccountId,
            label: L10n.string("field.account")
        )
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
    }

    private var quotedPhrase: some View {
        Text("«\(phrase)»")
            .font(.subheadline)
            .foregroundStyle(.primary.opacity(0.92))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            
    }

    private var summaryLine: some View {
        let totalText = MoneyFormat.signed(
            abs(batchTotalDisplay),
            type: batchTotalDisplay >= 0 ? .income : .expense,
            code: displayCurrency
        )
        return BynText(
            String(
                format: L10n.string("voice.batchSummary"),
                L10n.batchEntryCount(editableDrafts.count),
                totalText
            )
        , style: .subheadline, weight: .semibold, monospacedDigit: true)
        .foregroundStyle(.primary)
        .lineLimit(2)
        .minimumScaleFactor(0.7)
        .padding(.top, 2)
    }

    private func daySection(
        _ group: (day: Date, label: String, indices: [Int], totalDisplay: Double)
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(group.label)
                    .font(.footnote.weight(.semibold))
                    .themeSecondary()
                Spacer()
                BynText(MoneyFormat.signed(
                    abs(group.totalDisplay),
                    type: group.totalDisplay >= 0 ? .income : .expense,
                    code: displayCurrency
                ), style: .footnote, monospacedDigit: true)
                .themeTertiary()
            }

            ForEach(group.indices, id: \.self) { index in
                draftRow(at: index)
            }
        }
        .padding(.top, 4)
    }

    private func draftRow(at index: Int) -> some View {
        let draft = editableDrafts[index]
        let cat = categories.first { $0.id == draft.categoryId }
        let nativeCode = draft.currency ?? entryCurrency
        let native = draft.amount ?? 0
        let displayAmount = CurrencyConverter.convert(native, from: nativeCode, to: displayCurrency)
        let type = draft.type ?? .expense
        let brandTitle = draft.subscriptionBrandTitle
        let needsPick = draft.categoryId == nil || (draft.categoryId?.isEmpty ?? true)
        let title = brandTitle
            ?? cat?.displayName()
            ?? L10n.string("confirm.pickCategory")
        let note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let subtitle: String = {
            var parts: [String] = []
            if needsPick {
                parts.append(L10n.string("confirm.pickCategory"))
            } else if let brandTitle {
                if let catName = cat?.displayName(), catName != brandTitle {
                    parts.append(catName)
                }
                parts.append(draft.frequency?.title ?? L10n.string("recurring.monthly"))
            } else {
                if !note.isEmpty { parts.append(note) }
                if draft.isRecurring {
                    parts.append(draft.frequency?.title ?? L10n.string("recurring.monthly"))
                }
            }
            if let accountId = draft.accountId,
               let named = accounts.first(where: { $0.id == accountId }) {
                parts.append(named.name)
            } else if let account = wallet {
                parts.append(account.name)
            }
            return parts.joined(separator: " · ")
        }()
        let glyphSymbol = draft.subscriptionBrandSymbol
            ?? cat?.symbolName
            ?? "folder.badge.questionmark"

        return VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(AppTheme.springSnappy) {
                    pickingRow = pickingRow == index ? nil : index
                }
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    CategoryGlyph(
                        symbolName: glyphSymbol,
                        colorHex: cat?.colorHex ?? "8E8E93",
                        size: 36
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.body.weight(.medium))
                            .foregroundStyle(needsPick ? AppTheme.accent : Color.primary)
                            .lineLimit(1)
                        if !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.caption)
                                .themeSecondary()
                                .lineLimit(2)
                        }
                    }

                    Spacer(minLength: 8)

                    VStack(alignment: .trailing, spacing: 2) {
                        BynText(MoneyFormat.signed(displayAmount, type: type, code: displayCurrency), style: .body, weight: .semibold, monospacedDigit: true)
                            .foregroundStyle(type == .income ? AppTheme.income : Color.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        if nativeCode != displayCurrency {
                            BynText(MoneyFormat.signed(native, type: type, code: nativeCode), style: .caption2, monospacedDigit: true)
                                .themeTertiary()
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(batchDraftSpokenLabel(
                title: title,
                type: type,
                amount: native,
                code: nativeCode,
                displayAmount: displayAmount,
                displayCurrency: displayCurrency,
                subtitle: subtitle
            ))
            .accessibilityHint(L10n.string("field.category"))

            if pickingRow == index {
                categoryPicker(for: index, type: type)
            }
        }
        .padding(.vertical, 4)
    }

    private func categoryPicker(for index: Int, type: TransactionType) -> some View {
        let typed = CategoryMatcher.categories(for: type, in: categories)
        let cats = typed.isEmpty ? categories : typed
        return LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: 8
        ) {
            ForEach(cats, id: \.id) { cat in
                Button {
                    guard editableDrafts.indices.contains(index) else { return }
                    editableDrafts[index].categoryId = cat.id
                    editableDrafts[index].categoryMatchedByKeyword = true
                    withAnimation(AppTheme.springSnappy) {
                        pickingRow = editableDrafts.firstIndex {
                            $0.categoryId == nil || ($0.categoryId?.isEmpty ?? true)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        CategoryGlyph(
                            symbolName: cat.symbolName,
                            colorHex: cat.colorHex,
                            size: 24
                        )
                        Text(cat.displayName())
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(8)
                    .glassChip(selected: editableDrafts[index].categoryId == cat.id)
                }
                .buttonStyle(.plain)
                .quietPress()
            }
        }
    }

    private func dayHeader(_ day: Date) -> String {
        let cal = Calendar.current
        let absolute = day.formatted(
            .dateTime.weekday(.abbreviated).day().month(.wide)
        )
        let relative: String
        if cal.isDateInToday(day) {
            relative = L10n.string("date.today")
        } else if cal.isDateInYesterday(day) {
            relative = L10n.string("date.yesterday")
        } else if let before = cal.date(byAdding: .day, value: -2, to: cal.startOfDay(for: .now)),
                  cal.isDate(day, inSameDayAs: before) {
            relative = L10n.string("date.dayBeforeYesterday")
        } else {
            return absolute
        }
        return "\(absolute) · \(relative)"
    }

    private func batchDraftSpokenLabel(
        title: String,
        type: TransactionType,
        amount: Double,
        code: AppCurrency,
        displayAmount: Double,
        displayCurrency: AppCurrency,
        subtitle: String
    ) -> String {
        let kind = L10n.string(type == .income ? "a11y.income" : "a11y.expense")
        var parts = [title, kind + " " + MoneyFormat.spoken(amount, code: code)]
        if code != displayCurrency {
            parts.append(MoneyFormat.spoken(displayAmount, code: displayCurrency))
        }
        if !subtitle.isEmpty {
            parts.append(subtitle.replacingOccurrences(of: " · ", with: ", "))
        }
        return CurrencyAmountFormat.plainifying(parts.joined(separator: ", "))
    }
}

// MARK: - Chrome (mirrors QuietConfirmPanel, kept local to avoid access-level churn)

private struct BatchConfirmButtonChrome: ViewModifier {
    var emphasized: Bool
    var destructive: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = AppTheme.continuousRect(AppTheme.radiusControl)
        if emphasized {
            // Primary filled Save — solid accent (not purple glow).
            content.background {
                shape.fill(destructive ? AppTheme.expense : AppTheme.accent)
            }
        } else if #available(iOS 26.0, *), !reduceTransparency {
            content
                .glassEffect(.regular, in: shape)
                .overlay {
                    shape.strokeBorder(AppTheme.hairline(scheme), lineWidth: AppTheme.borderWidth)
                }
        } else {
            content.background {
                shape
                    .fill(.ultraThinMaterial)
                    .overlay {
                        shape.strokeBorder(AppTheme.hairline(scheme), lineWidth: AppTheme.borderWidth)
                    }
            }
        }
    }
}

private struct BatchConfirmPanelChrome: ViewModifier {
    var scheme: ColorScheme
    var reduceTransparency: Bool

    func body(content: Content) -> some View {
        let shape = AppTheme.continuousRect(AppTheme.radiusPanel)
        if #available(iOS 26.0, *), !reduceTransparency {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background {
                shape
                    .fill(.ultraThinMaterial)
                    .overlay {
                        shape.strokeBorder(AppTheme.hairline(scheme), lineWidth: AppTheme.borderWidth)
                    }
            }
        }
    }
}
