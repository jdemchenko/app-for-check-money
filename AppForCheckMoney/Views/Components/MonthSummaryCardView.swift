import SwiftUI

/// Quiet metal period-summary card for Statistics export bitmaps (and legacy in-app use).
/// Never includes personal account names - categories and totals only.
///
/// Share PNG path (`shareLayout == true`) stays static for ImageRenderer and
/// **must not** use `GeometryReader` — ImageRenderer gives it a zero size and
/// historically produced blank share sheets.
struct MonthSummaryCardView: View {
    let snapshot: StatsSnapshot
    /// Calendar reference for month titles / filenames.
    var referenceDate: Date = .now
    /// Visible period headline (week / month name / all-time).
    var periodTitle: String? = nil
    /// Fixed layout for ImageRenderer share bitmaps; flexible for in-app list.
    var shareLayout: Bool = false
    var colorScheme: ColorScheme = .dark
    /// Optional override for ImageRenderer share PNGs (`\.colorSchemeContrast` is not writable).
    var forceIncreasedContrast: Bool? = nil
    /// Share PNG cannot set DwC via environment (KeyPath is not writable) - pass explicitly.
    var forceDifferentiateWithoutColor: Bool? = nil
    /// When true (in-app), play a quiet entrance; ignored for share bitmaps.
    var animateEntrance: Bool = true
    /// In-app only: skip Overview-duplicating totals; keep delta + top categories.
    var quietInApp: Bool = false

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale

    /// 0 = hidden, 1 = header, 2 = totals, 3 = delta + top categories (bars fill).
    @State private var revealStep: Int = 0
    @State private var barProgress: CGFloat = 0
    @State private var entranceGeneration: Int = 0

    private var increased: Bool { forceIncreasedContrast ?? (contrast == .increased) }
    private var differentiate: Bool {
        forceDifferentiateWithoutColor ?? differentiateWithoutColor
    }
    private var shouldAnimate: Bool { animateEntrance && !shareLayout && !reduceMotion }
    private var showsTotals: Bool { shareLayout || !quietInApp }

    /// Fixed bar track width inside the 720pt share canvas (padding 28*2).
    private var shareBarTrackWidth: CGFloat { MonthSummaryShare.canvasSize.width - 56 }

    var body: some View {
        let _ = locale
        VStack(alignment: .leading, spacing: shareLayout ? 20 : AppTheme.spaceItem) {
            if !quietInApp || shareLayout {
                header
                    .opacity(opacity(for: 1))
                    .offset(y: offset(for: 1))
            }

            if showsTotals {
                totals
                    .opacity(opacity(for: 2))
                    .offset(y: offset(for: 2))
            }

            if let delta = snapshot.expenseDelta {
                deltaRow(delta)
                    .opacity(opacity(for: 3))
                    .offset(y: offset(for: 3))
            }
            if !snapshot.top3.isEmpty {
                topCategories
                    .opacity(opacity(for: 3))
                    .offset(y: offset(for: 3))
            } else if shareLayout, snapshot.transactionCount == 0 {
                emptyShareHint
                    .opacity(opacity(for: 3))
            }
            if shareLayout {
                Spacer(minLength: 0)
                brandFooter
            }
        }
        .padding(shareLayout ? 28 : 4)
        .frame(
            maxWidth: shareLayout ? .infinity : nil,
            maxHeight: shareLayout ? .infinity : nil,
            alignment: .topLeading
        )
        .background {
            if shareLayout {
                sharePlate
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spokenSummary)
        .onAppear { runEntranceIfNeeded() }
        .onChange(of: snapshotToken) { _, _ in
            runEntranceIfNeeded(reset: true)
        }
    }

    private var snapshotToken: String {
        [
            resolvedPeriodTitle,
            String(snapshot.transactionCount),
            String(Int(snapshot.expense * 100)),
            String(Int(snapshot.income * 100)),
            snapshot.top3.map(\.id).joined(separator: ","),
        ].joined(separator: "|")
    }

    private func opacity(for step: Int) -> Double {
        if shareLayout || !shouldAnimate || revealStep >= step { return 1 }
        return 0
    }

    private func offset(for step: Int) -> CGFloat {
        if shareLayout || !shouldAnimate || revealStep >= step { return 0 }
        return 8
    }

    private func runEntranceIfNeeded(reset: Bool = false) {
        if shareLayout || !animateEntrance || reduceMotion {
            revealStep = 3
            barProgress = 1
            return
        }
        if reset {
            revealStep = 0
            barProgress = 0
        }
        entranceGeneration += 1
        let generation = entranceGeneration
        Task { @MainActor in
            withAnimation(AppTheme.springSoft) { revealStep = 1 }
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard generation == entranceGeneration else { return }
            withAnimation(AppTheme.springFluid) { revealStep = 2 }
            try? await Task.sleep(nanoseconds: 110_000_000)
            guard generation == entranceGeneration else { return }
            withAnimation(AppTheme.springFluid) {
                revealStep = 3
                barProgress = 1
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            BrandMark(size: shareLayout ? 28 : 22, exportSafe: shareLayout)
            VStack(alignment: .leading, spacing: 2) {
                Text(summaryHeadline)
                    .font(shareLayout ? .title3.weight(.semibold) : .headline)
                    .foregroundStyle(AppTheme.metalPrimary(colorScheme, increased: increased))
                Text(resolvedPeriodTitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 8)
            if !shareLayout {
                Text("\(snapshot.transactionCount) \(L10n.string("stats.ops"))")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .contentTransition(shouldAnimate ? .numericText() : .opacity)
            }
        }
    }

    private var totals: some View {
        VStack(alignment: .leading, spacing: shareLayout ? 14 : 10) {
            BynText(
                MoneyFormat.currency(snapshot.balance, code: snapshot.displayCurrency),
                size: shareLayout ? 44 : 32,
                weight: .semibold,
                design: .rounded,
                monospacedDigit: true
            )
            .foregroundStyle(AppTheme.metalPrimary(colorScheme, increased: increased))
            .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.7 : 0.6)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
            .contentTransition(shouldAnimate ? .numericText() : .opacity)

            HStack(spacing: 18) {
                moneyColumn(
                    title: L10n.string("home.income"),
                    amount: snapshot.income,
                    isIncome: true
                )
                moneyColumn(
                    title: L10n.string("home.expense"),
                    amount: snapshot.expense,
                    isIncome: false
                )
                Spacer(minLength: 0)
            }
        }
    }

    private func moneyColumn(title: String, amount: Double, isIncome: Bool) -> some View {
        let ink = AppTheme.metalMoneyInk(
            isIncome: isIncome,
            scheme: colorScheme,
            differentiateWithoutColor: differentiate,
            increased: increased
        )
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: AppTheme.moneyKindSymbol(isIncome: isIncome))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ink)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
            }
            BynText(
                MoneyFormat.currency(amount, code: snapshot.displayCurrency),
                style: shareLayout ? .title3 : .subheadline,
                weight: .semibold,
                monospacedDigit: true
            )
            .foregroundStyle(ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .contentTransition(shouldAnimate ? .numericText() : .opacity)
        }
    }

    private func deltaRow(_ delta: Double) -> some View {
        let up = delta > 0
        let sign = delta > 0 ? "+" : ""
        let ink = AppTheme.metalMoneyInk(
            isIncome: !up,
            scheme: colorScheme,
            differentiateWithoutColor: differentiate,
            increased: increased
        )
        return Label {
            BynText(
                "\(deltaLabel) \(sign)\(MoneyFormat.currency(delta, code: snapshot.displayCurrency))",
                style: .caption,
                monospacedDigit: true
            )
            .lineLimit(2)
            .minimumScaleFactor(0.75)
        } icon: {
            Image(systemName: AppTheme.moneyKindSymbol(isIncome: !up))
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(ink)
        .labelStyle(.titleAndIcon)
    }

    private var topCategories: some View {
        VStack(alignment: .leading, spacing: 8) {
            L10n.text("stats.top3")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
            ForEach(Array(snapshot.top3.enumerated()), id: \.element.id) { index, row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("\(index + 1)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
                            .frame(width: 14, alignment: .trailing)
                        Image(systemName: row.symbolName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
                            .frame(width: 18)
                        Text(row.name)
                            .font(shareLayout ? .callout : .subheadline)
                            .foregroundStyle(AppTheme.metalPrimary(colorScheme, increased: increased))
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        BynText(
                            MoneyFormat.currency(row.amount, code: snapshot.displayCurrency),
                            style: .caption,
                            weight: .semibold,
                            monospacedDigit: true
                        )
                        .foregroundStyle(AppTheme.metalPrimary(colorScheme, increased: increased))
                        .contentTransition(shouldAnimate ? .numericText() : .opacity)
                    }
                    categoryBar(share: row.share)
                }
            }
        }
    }

    @ViewBuilder
    private func categoryBar(share: Double) -> some View {
        let fillFraction = CGFloat(min(max(share, 0), 1)) * barProgress
        if shareLayout {
            // Fixed width — ImageRenderer cannot size GeometryReader.
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(increased ? 0.14 : 0.08))
                    .frame(width: shareBarTrackWidth, height: increased ? 6 : 4)
                Capsule(style: .continuous)
                    .fill(AppTheme.metalExpense(colorScheme, increased: increased))
                    .frame(width: max(0, shareBarTrackWidth * fillFraction), height: increased ? 6 : 4)
                if differentiate {
                    Capsule(style: .continuous)
                        .strokeBorder(
                            Color.primary.opacity(increased ? 0.45 : 0.28),
                            style: StrokeStyle(lineWidth: increased ? 1.5 : 1, dash: [3, 2])
                        )
                        .frame(width: max(0, shareBarTrackWidth * fillFraction), height: increased ? 6 : 4)
                }
            }
            .frame(width: shareBarTrackWidth, height: increased ? 6 : 4, alignment: .leading)
            .accessibilityHidden(true)
        } else {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(increased ? 0.14 : 0.08))
                    Capsule(style: .continuous)
                        .fill(AppTheme.metalExpense(colorScheme, increased: increased))
                        .frame(width: max(0, geo.size.width * fillFraction))
                    if differentiate {
                        Capsule(style: .continuous)
                            .strokeBorder(
                                Color.primary.opacity(increased ? 0.45 : 0.28),
                                style: StrokeStyle(lineWidth: increased ? 1.5 : 1, dash: [3, 2])
                            )
                            .frame(width: max(0, geo.size.width * fillFraction))
                    }
                }
            }
            .frame(height: increased ? 6 : 4)
            .accessibilityHidden(true)
        }
    }

    private var emptyShareHint: some View {
        VStack(alignment: .leading, spacing: 6) {
            L10n.text("stats.exportEmptyTitle")
                .font(.callout.weight(.semibold))
                .foregroundStyle(AppTheme.metalPrimary(colorScheme, increased: increased))
            L10n.text("stats.exportEmptyHint")
                .font(.caption)
                .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }

    private var brandFooter: some View {
        HStack(spacing: 8) {
            L10n.text("app.name")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
            Spacer(minLength: 0)
            L10n.text("stats.shareMonthFooter")
                .font(.caption2)
                .foregroundStyle(AppTheme.metalSecondary(colorScheme, increased: increased))
                .multilineTextAlignment(.trailing)
        }
        .padding(.top, 8)
    }

    private var sharePlate: some View {
        RoundedRectangle(cornerRadius: AppTheme.radiusPanel, style: .continuous)
            .fill(
                LinearGradient(
                    colors: AppTheme.metalPlateStops(colorScheme),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay {
                RoundedRectangle(cornerRadius: AppTheme.radiusPanel, style: .continuous)
                    .strokeBorder(
                        Color.primary.opacity(increased ? 0.28 : 0.12),
                        lineWidth: increased ? 1.5 : 1
                    )
            }
    }

    private var summaryHeadline: String {
        switch snapshot.period {
        case .week: return L10n.string("stats.weekSummary")
        case .month: return L10n.string("stats.monthSummary")
        case .all: return L10n.string("stats.allSummary")
        }
    }

    private var resolvedPeriodTitle: String {
        if let periodTitle, !periodTitle.isEmpty { return periodTitle }
        return MonthSummaryShare.defaultPeriodTitle(for: snapshot.period, referenceDate: referenceDate)
    }

    private var deltaLabel: String {
        switch snapshot.period {
        case .week: return L10n.string("stats.vsLastWeek")
        case .month: return L10n.string("stats.vsLastMonth")
        case .all: return L10n.string("stats.vsLastMonth")
        }
    }

    private var spokenSummary: String {
        var parts: [String] = [
            summaryHeadline,
            resolvedPeriodTitle,
            L10n.string("a11y.balance") + " " + MoneyFormat.spoken(snapshot.balance, code: snapshot.displayCurrency),
            L10n.string("home.income") + " " + MoneyFormat.spoken(snapshot.income, code: snapshot.displayCurrency),
            L10n.string("home.expense") + " " + MoneyFormat.spoken(snapshot.expense, code: snapshot.displayCurrency),
        ]
        if let delta = snapshot.expenseDelta {
            let sign = delta > 0 ? "+" : ""
            parts.append(
                deltaLabel + " "
                    + sign + MoneyFormat.spoken(delta, code: snapshot.displayCurrency)
            )
        }
        for (index, row) in snapshot.top3.enumerated() {
            let pct = Int((row.share * 100).rounded())
            parts.append(
                "\(index + 1). \(row.name), \(MoneyFormat.spoken(row.amount, code: snapshot.displayCurrency)), \(pct)%"
            )
        }
        return CurrencyAmountFormat.plainifying(parts.joined(separator: ". "))
    }
}
