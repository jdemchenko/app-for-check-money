import SwiftUI
import SwiftData

struct StatsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    /// Re-evaluate `L10n.string` chrome when the in-app language changes (root sets `\.locale`).
    @Environment(\.locale) private var locale
    @Query(sort: \MoneyTransaction.date, order: .reverse)
    private var transactions: [MoneyTransaction]
    @Query(sort: \MoneyCategory.sortOrder)
    private var categories: [MoneyCategory]

    @ObservedObject private var currencySettings = CurrencySettings.shared
    @State private var period: StatsPeriod = Self.initialPeriod()
    /// 0 = current calendar month; negative = past months (gesture / a11y).
    @State private var monthOffset: Int = 0
    /// Collapsed by default — month card stays quiet until tapped.
    @State private var monthCardExpanded = false
    @State private var sharePayload: MonthSummaryShareImage?
    @ScaledMetric(relativeTo: .title) private var totalsSize: CGFloat = 36

    /// How far back the month card may browse.
    private static let maxPastMonths = 24

    private var snapshot: StatsSnapshot {
        StatsEngine.snapshot(
            transactions: transactions,
            categories: categories,
            period: period,
            displayCurrency: currencySettings.displayCurrency
        )
    }

    /// Calendar-month snapshot for the interactive «Month summary» card.
    private var monthSnapshot: StatsSnapshot {
        StatsEngine.monthSnapshot(
            transactions: transactions,
            categories: categories,
            displayCurrency: currencySettings.displayCurrency,
            monthOffset: monthOffset
        )
    }

    private var monthReferenceDate: Date {
        StatsEngine.calendarMonthRange(offset: monthOffset)?.start ?? .now
    }

    /// Month card + share only in the Month segment (never Week / All).
    private var showsMonthSummary: Bool { period == .month }

    private var canShareMonth: Bool {
        showsMonthSummary
            && (
                monthSnapshot.transactionCount > 0
                    || monthSnapshot.expense > 0
                    || monthSnapshot.income > 0
                    || monthOffset < 0
            )
    }

    private var hasShareableMonthData: Bool {
        monthSnapshot.transactionCount > 0
            || monthSnapshot.expense > 0
            || monthSnapshot.income > 0
    }

    /// CI: `-screenshotStatsPeriod week|month|all` (with `-screenshotTab stats`).
    private static func initialPeriod() -> StatsPeriod {
        #if DEBUG
        if let raw = UserDefaults.standard.string(forKey: "screenshotStatsPeriod"),
           let value = StatsPeriod(rawValue: raw) {
            return value
        }
        #endif
        return .month
    }

    private var shareRenderToken: String {
        [
            period.rawValue,
            currencySettings.displayCurrency.rawValue,
            colorScheme == .dark ? "d" : "l",
            contrast == .increased ? "c" : "n",
            differentiateWithoutColor ? "w" : "c",
            String(monthOffset),
            String(monthSnapshot.transactionCount),
            String(Int(monthSnapshot.expense * 100)),
            String(Int(monthSnapshot.income * 100)),
        ].joined(separator: "|")
    }

    var body: some View {
        let _ = locale
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    Group { statsSections }
                        .listRowBackground(GlassRowFill())
                }
                .listStyle(.insetGrouped)
                .onScrollPhaseChange { _, phase in
                    MetalTiltMotion.shared.setScrolling(phase.isScrolling)
                }
                .onDisappear { MetalTiltMotion.shared.setScrolling(false) }
                #if DEBUG
                .task { await scrollForScreenshot(proxy) }
                #endif
            }
            .metalListScreen()
            .navigationTitle(L10n.string("tab.stats"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar { monthShareToolbar }
            .task(id: shareRenderToken) {
                guard canShareMonth, hasShareableMonthData else {
                    sharePayload = nil
                    return
                }
                sharePayload = MonthSummaryShare.makeImage(
                    snapshot: monthSnapshot,
                    colorScheme: colorScheme,
                    referenceDate: monthReferenceDate
                )
            }
            .onChange(of: period) { _, next in
                if next != .month {
                    monthCardExpanded = false
                    monthOffset = 0
                }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.15) : AppTheme.springFluid, value: period)
            .animation(reduceMotion ? .easeOut(duration: 0.15) : AppTheme.springFluid, value: monthOffset)
            .animation(reduceMotion ? .easeOut(duration: 0.15) : AppTheme.springSoft, value: monthCardExpanded)
            .id(currencySettings.displayCurrency.rawValue + period.rawValue)
        }
    }

    @ToolbarContentBuilder
    private var monthShareToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if let sharePayload, canShareMonth, hasShareableMonthData {
                ShareLink(
                    item: sharePayload,
                    preview: SharePreview(
                        L10n.string("stats.monthSummary"),
                        image: Image(uiImage: sharePayload.image)
                    )
                ) {
                    Image(systemName: "square.and.arrow.up")
                        .frame(minWidth: AppTheme.touchMin, minHeight: AppTheme.touchMin)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(L10n.string("stats.shareMonth"))
                .accessibilityHint(L10n.string("stats.shareMonthHint"))
            }
        }
    }

    private static let dailyRowID = "stats.daily"
    private static let monthSummaryRowID = "stats.monthSummary"

    #if DEBUG
    /// CI: `-screenshotScroll daily` / `-screenshotMonthExpanded 1`.
    private func scrollForScreenshot(_ proxy: ScrollViewProxy) async {
        let expandMonth = UserDefaults.standard.bool(forKey: "screenshotMonthExpanded")
        let scrollDaily = UserDefaults.standard.string(forKey: "screenshotScroll") == "daily"
        guard expandMonth || scrollDaily else { return }
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        if expandMonth, period == .month {
            monthCardExpanded = true
            try? await Task.sleep(nanoseconds: 400_000_000)
            proxy.scrollTo(Self.monthSummaryRowID, anchor: .center)
        }
        if scrollDaily {
            proxy.scrollTo(Self.dailyRowID, anchor: .center)
        }
    }
    #endif

    @ViewBuilder
    private var statsSections: some View {
        Section {
            Picker(selection: $period) {
                ForEach(StatsPeriod.allCases) { p in
                    Text(verbatim: p.title).tag(p)
                }
            } label: {
                L10n.text("stats.period")
            }
            .pickerStyle(.segmented)
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        }

        Section {
            totalsCard
                .listRowBackground(MetalCardBackground())
        } header: {
            L10n.text("stats.overview")
        }

        if showsMonthSummary {
            Section {
                monthSummaryCompact
                    .listRowBackground(MetalCardBackground())
                    .id(Self.monthSummaryRowID)
            }
        }

        if snapshot.expenseCount > 0 || snapshot.income > 0 {
            Section {
                insightsRows
            } header: {
                L10n.text("stats.insights")
            }
        }

        if snapshot.transactionCount == 0 {
            Section {
                QuietEmptyPanel(
                    title: L10n.string("stats.empty"),
                    systemImage: "chart.bar",
                    description: L10n.string("stats.emptyHint")
                )
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        } else if snapshot.categoryBreakdown.isEmpty && snapshot.dailySpend.isEmpty {
            Section {
                QuietEmptyPanel(
                    title: L10n.string("stats.emptyIncomeOnly"),
                    systemImage: "chart.bar",
                    description: L10n.string("stats.emptyIncomeOnlyHint")
                )
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        } else {
            if !snapshot.dailySpend.isEmpty {
                Section {
                    dailyChartContent
                        .listRowBackground(MetalCardBackground())
                        .id(Self.dailyRowID)
                } header: {
                    L10n.text("stats.daily")
                }
            }
            if !snapshot.top3.isEmpty {
                Section {
                    ForEach(Array(snapshot.top3.enumerated()), id: \.element.id) { index, row in
                        HStack(spacing: 10) {
                            Text("\(index + 1)")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.tertiary)
                                .frame(width: 16, alignment: .trailing)
                            Image(systemName: row.symbolName)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                            Text(row.name)
                                .font(.body)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            BynText(percentLabel(row.share), style: .caption, weight: .medium, monospacedDigit: true)
                                .foregroundStyle(.secondary)
                            BynText(MoneyFormat.currency(row.amount, code: snapshot.displayCurrency), style: .body, weight: .semibold, monospacedDigit: true)
                        }
                        .frame(minHeight: AppTheme.touchMin)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(statsRowSpokenLabel(rank: index + 1, row: row, currency: snapshot.displayCurrency))
                    }
                } header: {
                    L10n.text("stats.top3")
                }
            }
            if !snapshot.categoryBreakdown.isEmpty {
                Section {
                    ForEach(snapshot.categoryBreakdown.prefix(8)) { row in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                Image(systemName: row.symbolName)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 22)
                                Text(row.name)
                                    .font(.body)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                BynText(percentLabel(row.share), style: .caption, weight: .medium, monospacedDigit: true)
                                    .foregroundStyle(.secondary)
                                BynText(MoneyFormat.currency(row.amount, code: snapshot.displayCurrency), style: .body, weight: .semibold, monospacedDigit: true)
                            }
                            ProgressView(value: min(max(row.share, 0), 1))
                                .tint(AppTheme.accent)
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(statsRowSpokenLabel(rank: nil, row: row, currency: snapshot.displayCurrency))
                    }
                } header: {
                    L10n.text("stats.byCategory")
                }
            }
        }

        Section {
            Text(CurrencyConverter.ratesFootnote)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    /// Quiet disclosure: title row + always-visible Share; delta/top-3 when expanded.
    private var monthSummaryCompact: some View {
        let increased = contrast == .increased
        return VStack(alignment: .leading, spacing: AppTheme.spaceItem) {
            Button {
                toggleMonthCardExpanded()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: monthCardExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
                        .frame(width: 12)
                    VStack(alignment: .leading, spacing: 2) {
                        L10n.text("stats.monthSummary")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.metalPrimary(colorScheme, increased: increased))
                        Text(monthReferenceDate.formatted(.dateTime.month(.wide).year().locale(L10n.uiLocale)))
                            .font(.caption)
                            .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 4)
                }
                .frame(maxWidth: .infinity, minHeight: AppTheme.touchMin, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.string("stats.monthSummary"))
            .accessibilityValue(
                monthCardExpanded
                    ? L10n.string("stats.monthExpanded")
                    : L10n.string("stats.monthCollapsed")
            )
            .accessibilityHint(L10n.string("stats.monthToggleHint"))

            // Explicit Share/Export — always visible (collapsed + expanded), icon + label.
            monthShareExportButton

            if monthCardExpanded {
                VStack(alignment: .leading, spacing: AppTheme.spaceItem) {
                    HStack(spacing: 8) {
                        Button {
                            shiftMonth(by: -1)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.body.weight(.semibold))
                                .frame(minWidth: AppTheme.touchMin, minHeight: AppTheme.touchMin)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(monthOffset <= -Self.maxPastMonths)
                        .accessibilityLabel(L10n.string("stats.monthPrevious"))

                        Spacer(minLength: 4)

                        Text(monthReferenceDate.formatted(.dateTime.month(.wide).year().locale(L10n.uiLocale)))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .accessibilityAddTraits(.isHeader)

                        Spacer(minLength: 4)

                        Button {
                            shiftMonth(by: 1)
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.body.weight(.semibold))
                                .frame(minWidth: AppTheme.touchMin, minHeight: AppTheme.touchMin)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(monthOffset >= 0)
                        .accessibilityLabel(L10n.string("stats.monthNext"))
                    }

                    MonthSummaryCardView(
                        snapshot: monthSnapshot,
                        referenceDate: monthReferenceDate,
                        shareLayout: false,
                        colorScheme: colorScheme,
                        animateEntrance: !reduceMotion,
                        quietInApp: true
                    )
                    .id(monthOffset)
                }
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .move(edge: .top))
                )
            }
        }
        .padding(.vertical, 2)
        .gesture(
            DragGesture(minimumDistance: 28)
                .onEnded { value in
                    guard monthCardExpanded else { return }
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard abs(dx) > abs(dy), abs(dx) > 40 else { return }
                    if dx > 0 {
                        shiftMonth(by: -1)
                    } else {
                        shiftMonth(by: 1)
                    }
                }
        )
        .accessibilityAction(named: L10n.text("stats.monthPrevious")) {
            shiftMonth(by: -1)
        }
        .accessibilityAction(named: L10n.text("stats.monthNext")) {
            shiftMonth(by: 1)
        }
    }

    /// Labeled ShareLink on the card — hard to miss in both collapsed and expanded states.
    @ViewBuilder
    private var monthShareExportButton: some View {
        if let sharePayload, hasShareableMonthData {
            ShareLink(
                item: sharePayload,
                preview: SharePreview(
                    L10n.string("stats.monthSummary"),
                    image: Image(uiImage: sharePayload.image)
                )
            ) {
                Label(L10n.string("stats.exportMonth"), systemImage: "square.and.arrow.up")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: AppTheme.touchMin, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.string("stats.shareMonth"))
            .accessibilityHint(L10n.string("stats.shareMonthHint"))
        } else {
            Label(L10n.string("stats.exportMonth"), systemImage: "square.and.arrow.up")
                .font(.body.weight(.semibold))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, minHeight: AppTheme.touchMin, alignment: .leading)
                .accessibilityLabel(L10n.string("stats.shareMonth"))
                .accessibilityHint(L10n.string("stats.shareMonthUnavailable"))
        }
    }

    private func toggleMonthCardExpanded() {
        if reduceMotion {
            monthCardExpanded.toggle()
        } else {
            withAnimation(AppTheme.springSoft) { monthCardExpanded.toggle() }
        }
        Haptics.selection()
    }

    private func shiftMonth(by delta: Int) {
        let next = min(0, max(-Self.maxPastMonths, monthOffset + delta))
        guard next != monthOffset else { return }
        if reduceMotion {
            monthOffset = next
        } else {
            withAnimation(AppTheme.springFluid) { monthOffset = next }
        }
        Haptics.selection()
    }

    private var totalsCard: some View {
        let increased = contrast == .increased
        return VStack(alignment: .leading, spacing: AppTheme.spaceItem) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                BynText(
                    MoneyFormat.currency(snapshot.balance, code: snapshot.displayCurrency),
                    size: totalsSize,
                    weight: .semibold,
                    design: .rounded,
                    monospacedDigit: true
                )
                    .foregroundStyle(AppTheme.metalPrimary(colorScheme, increased: increased))
                    .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.7 : 0.55)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                Spacer(minLength: 8)
                Text("\(snapshot.transactionCount) \(L10n.string("stats.ops"))")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 16) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        L10n.text("home.income")
                            .font(.caption)
                            .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
                        BynText(MoneyFormat.currency(snapshot.income, code: snapshot.displayCurrency), style: .subheadline, weight: .semibold, monospacedDigit: true)
                            .foregroundStyle(
                                AppTheme.metalMoneyInk(
                                    isIncome: true,
                                    scheme: colorScheme,
                                    differentiateWithoutColor: differentiateWithoutColor,
                                    increased: increased
                                )
                            )
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                } icon: {
                    Image(systemName: AppTheme.moneyKindSymbol(isIncome: true))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(
                            AppTheme.metalMoneyInk(
                                isIncome: true,
                                scheme: colorScheme,
                                differentiateWithoutColor: differentiateWithoutColor,
                                increased: increased
                            )
                        )
                }
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        L10n.text("home.expense")
                            .font(.caption)
                            .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
                        BynText(MoneyFormat.currency(snapshot.expense, code: snapshot.displayCurrency), style: .subheadline, weight: .semibold, monospacedDigit: true)
                            .foregroundStyle(
                                AppTheme.metalMoneyInk(
                                    isIncome: false,
                                    scheme: colorScheme,
                                    differentiateWithoutColor: differentiateWithoutColor,
                                    increased: increased
                                )
                            )
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                } icon: {
                    Image(systemName: AppTheme.moneyKindSymbol(isIncome: false))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(
                            AppTheme.metalMoneyInk(
                                isIncome: false,
                                scheme: colorScheme,
                                differentiateWithoutColor: differentiateWithoutColor,
                                increased: increased
                            )
                        )
                }
                Spacer(minLength: 0)
            }
            .labelStyle(.titleAndIcon)

            if let delta = snapshot.expenseDelta, period != .all {
                let priorLabel = period == .week
                    ? L10n.string("stats.vsLastWeek")
                    : L10n.string("stats.vsLastMonth")
                let sign = delta > 0 ? "+" : ""
                let deltaIsExpenseUp = delta > 0
                Label {
                    BynText("\(priorLabel) \(sign)\(MoneyFormat.currency(delta, code: snapshot.displayCurrency))", style: .caption, monospacedDigit: true)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } icon: {
                    Image(systemName: AppTheme.moneyKindSymbol(isIncome: !deltaIsExpenseUp))
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(
                    AppTheme.metalMoneyInk(
                        isIncome: !deltaIsExpenseUp,
                        scheme: colorScheme,
                        differentiateWithoutColor: differentiateWithoutColor,
                        increased: increased
                    )
                )
                .labelStyle(.titleAndIcon)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var insightsRows: some View {
        if let delta = snapshot.expenseDelta, period != .all {
            let priorLabel = period == .week
                ? L10n.string("stats.vsLastWeek")
                : L10n.string("stats.vsLastMonth")
            let pct: String = {
                guard let prior = snapshot.priorExpense, prior > 0 else { return "" }
                let share = (snapshot.expense - prior) / prior
                let label = CurrencyAmountFormat.percent(share)
                let sign = share > 0 ? "+" : ""
                // percent() already includes a minus for negative shares via NumberFormatter.
                if share < 0 { return " \(label)" }
                return " \(sign)\(label)"
            }()
            insightRow(
                title: priorLabel,
                value: {
                    let sign = delta > 0 ? "+" : ""
                    return "\(sign)\(MoneyFormat.currency(delta, code: snapshot.displayCurrency))\(pct)"
                }(),
                emphasizeExpense: delta > 0
            )
        }
        if snapshot.dailyAverage > 0 {
            insightRow(
                title: L10n.string("stats.dailyAvg"),
                value: MoneyFormat.currency(snapshot.dailyAverage, code: snapshot.displayCurrency)
            )
        }
        if snapshot.averageCheck > 0 {
            insightRow(
                title: L10n.string("stats.avgCheck"),
                value: MoneyFormat.currency(snapshot.averageCheck, code: snapshot.displayCurrency)
            )
        }
        if let largest = snapshot.largestExpense {
            insightRow(
                title: L10n.string("stats.largestExpense"),
                value: "\(largest.name) · \(MoneyFormat.currency(largest.amount, code: snapshot.displayCurrency))",
                emphasizeExpense: true
            )
        }
        if let name = snapshot.largestIncomeName,
           let amount = snapshot.largestIncomeAmount {
            insightRow(
                title: L10n.string("stats.largestIncome"),
                value: "\(name) · \(MoneyFormat.currency(amount, code: snapshot.displayCurrency))",
                emphasizeExpense: false
            )
        }
        ForEach(CashflowInsights.lines(from: snapshot)) { line in
            insightRow(title: line.title, value: line.detail)
        }
    }

    private var dailyChartContent: some View {
        let increased = contrast == .increased
        let days = Array(snapshot.dailySpend.suffix(14))
        let maxExpense = max(days.map(\.expense).max() ?? 1, 1)
        return Group {
            if days.isEmpty {
                L10n.text("stats.dailyEmpty")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.metalSecondary(colorScheme))
            } else if days.count == 1, let only = days.first {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(only.day.formatted(.dateTime.year().month().day().locale(locale)))
                            .font(.subheadline.weight(.medium))
                        Spacer(minLength: 8)
                        BynText(MoneyFormat.currency(only.expense, code: snapshot.displayCurrency), style: .subheadline, weight: .semibold, monospacedDigit: true)
                    }
                    .foregroundStyle(AppTheme.metalPrimary(colorScheme))
                    ProgressView(value: only.expense / maxExpense)
                        .tint(AppTheme.metalExpense(colorScheme, increased: increased))
                }
            } else {
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(days) { day in
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(AppTheme.metalExpense(colorScheme, increased: increased))
                                .frame(
                                    width: days.count <= 4 ? 22 : nil,
                                    height: max(4, CGFloat(day.expense / maxExpense) * 88)
                                )
                            Text(day.day.formatted(.dateTime.day()))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(AppTheme.metalSecondary(colorScheme))
                        }
                        .frame(maxWidth: days.count <= 4 ? 28 : .infinity)
                    }
                    if days.count <= 4 {
                        Spacer(minLength: 0)
                    }
                }
                .frame(height: 110, alignment: .bottom)
                .padding(.vertical, 4)
            }
        }
    }

    private func insightRow(title: String, value: String, emphasizeExpense: Bool? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.body)
                .foregroundStyle(AppTheme.labelSecondary(colorScheme, increased: contrast == .increased))
            Spacer(minLength: 8)
            if let emphasizeExpense {
                Image(systemName: AppTheme.moneyKindSymbol(isIncome: !emphasizeExpense))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(
                        AppTheme.moneyInk(
                            isIncome: !emphasizeExpense,
                            differentiateWithoutColor: differentiateWithoutColor
                        )
                    )
                    .accessibilityHidden(true)
            }
            BynText(value, style: .body, weight: .semibold, monospacedDigit: true)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(
                    emphasizeExpense == nil
                        ? Color.primary
                        : AppTheme.moneyInk(
                            isIncome: emphasizeExpense == false,
                            differentiateWithoutColor: differentiateWithoutColor
                        )
                )
        }
        .frame(minHeight: AppTheme.touchMin)
    }

    private func percentLabel(_ share: Double) -> String {
        CurrencyAmountFormat.percent(share)
    }

    private func statsRowSpokenLabel(
        rank: Int?,
        row: CategorySpend,
        currency: AppCurrency
    ) -> String {
        var parts: [String] = []
        if let rank {
            parts.append("\(rank)")
        }
        parts.append(row.name)
        parts.append(MoneyFormat.spoken(row.amount, code: currency))
        parts.append(percentLabel(row.share))
        return CurrencyAmountFormat.plainifying(parts.joined(separator: ", "))
    }
}
