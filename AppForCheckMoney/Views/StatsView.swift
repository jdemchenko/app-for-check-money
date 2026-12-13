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
    @State private var showExportSheet = false
    @ScaledMetric(relativeTo: .title) private var totalsSize: CGFloat = 36

    private var snapshot: StatsSnapshot {
        StatsEngine.snapshot(
            transactions: transactions,
            categories: categories,
            period: period,
            displayCurrency: currencySettings.displayCurrency
        )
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
            // Soft top edge + translucent large title lets saturated chart bars
            // ghost through the nav blur when scrolled; keep chrome opaque.
            .opaqueNavScrollEdge()
            .navigationTitle(L10n.string("tab.stats"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar { exportToolbar }
            .sheet(isPresented: $showExportSheet) {
                StatsExportPreviewSheet(
                    snapshot: snapshot,
                    transactions: transactions,
                    categories: categories,
                    colorScheme: colorScheme,
                    referenceDate: .now
                )
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
            .animation(reduceMotion ? .easeOut(duration: 0.15) : AppTheme.springFluid, value: period)
            .id(currencySettings.displayCurrency.rawValue + period.rawValue)
            #if DEBUG
            .task {
                if UserDefaults.standard.bool(forKey: "screenshotStatsExport") {
                    try? await Task.sleep(nanoseconds: 900_000_000)
                    showExportSheet = true
                }
            }
            #endif
        }
    }

    @ToolbarContentBuilder
    private var exportToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showExportSheet = true
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .frame(minWidth: AppTheme.touchMin, minHeight: AppTheme.touchMin)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.string("stats.exportShare"))
            .accessibilityHint(L10n.string("stats.exportShareHint"))
            .accessibilityIdentifier("stats.export.share")
        }
    }

    private static let dailyRowID = "stats.daily"

    #if DEBUG
    /// CI: `-screenshotScroll daily` / `-screenshotStatsExport 1`.
    private func scrollForScreenshot(_ proxy: ScrollViewProxy) async {
        let scrollDaily = UserDefaults.standard.string(forKey: "screenshotScroll") == "daily"
        guard scrollDaily else { return }
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        proxy.scrollTo(Self.dailyRowID, anchor: .center)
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
                let p = ((snapshot.expense - prior) / prior * 1000).rounded() / 10
                let sign = p > 0 ? "+" : ""
                return " \(sign)\(p)%"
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
                // Keep bar fills inside the row so they cannot rasterize under nav blur.
                .clipped()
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
