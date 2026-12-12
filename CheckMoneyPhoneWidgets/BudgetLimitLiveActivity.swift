import ActivityKit
import SwiftUI
import WidgetKit

// MARK: - Theme tokens (mirror AppTheme.metalMoneyInk / accent — widget target has no Theme.swift)

private enum LiveActivityTheme {
    static let accent = Color(red: 83 / 255, green: 153 / 255, blue: 153 / 255)

    static func metalPrimary(scheme: ColorScheme, increased: Bool) -> Color {
        if increased {
            return scheme == .dark ? Color.white : Color(red: 10 / 255, green: 12 / 255, blue: 14 / 255)
        }
        return scheme == .dark ? .white : Color(red: 17 / 255, green: 20 / 255, blue: 23 / 255)
    }

    static func metalSecondary(scheme: ColorScheme, increased: Bool) -> Color {
        if increased {
            return scheme == .dark
                ? Color(red: 242 / 255, green: 245 / 255, blue: 247 / 255)
                : Color(red: 42 / 255, green: 49 / 255, blue: 55 / 255)
        }
        return scheme == .dark
            ? Color(red: 221 / 255, green: 227 / 255, blue: 232 / 255)
            : Color(red: 63 / 255, green: 71 / 255, blue: 78 / 255)
    }

    /// Same hex family as `AppTheme.metalExpense` / `metalIncome`.
    static func metalMoneyInk(
        isExpense: Bool,
        scheme: ColorScheme,
        differentiateWithoutColor: Bool,
        increased: Bool
    ) -> Color {
        if differentiateWithoutColor {
            return metalPrimary(scheme: scheme, increased: increased)
        }
        if isExpense {
            if scheme == .dark {
                return increased
                    ? Color(red: 1, green: 128 / 255, blue: 128 / 255)
                    : Color(red: 1, green: 107 / 255, blue: 107 / 255)
            }
            return increased
                ? Color(red: 104 / 255, green: 31 / 255, blue: 31 / 255)
                : Color(red: 155 / 255, green: 28 / 255, blue: 20 / 255)
        }
        if scheme == .dark {
            return increased
                ? Color(red: 111 / 255, green: 224 / 255, blue: 160 / 255)
                : Color(red: 90 / 255, green: 224 / 255, blue: 138 / 255)
        }
        return increased
            ? Color(red: 15 / 255, green: 72 / 255, blue: 40 / 255)
            : Color(red: 20 / 255, green: 90 / 255, blue: 50 / 255)
    }

    static func trackFill(scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08)
    }
}

private enum LiveActivityCopy {
    static func today(_ lang: String) -> String {
        switch lang {
        case "en": return "Today"
        case "be": return "Сёння"
        default: return "Сегодня"
        }
    }

    static func dayLeft(_ lang: String) -> String {
        switch lang {
        case "en": return "Day left"
        case "be": return "Дзень"
        default: return "День"
        }
    }

    static func weekLeft(_ lang: String) -> String {
        switch lang {
        case "en": return "Week left"
        case "be": return "Тыдзень"
        default: return "Неделя"
        }
    }

    static func dayOver(_ lang: String) -> String {
        switch lang {
        case "en": return "Day over"
        case "be": return "Дзень звыш"
        default: return "День сверх"
        }
    }

    static func weekOver(_ lang: String) -> String {
        switch lang {
        case "en": return "Week over"
        case "be": return "Тыдзень звыш"
        default: return "Неделя сверх"
        }
    }

    static func noBudget(_ lang: String) -> String {
        switch lang {
        case "en": return "No monthly limit"
        case "be": return "Без месячнага ліміту"
        default: return "Без месячного лимита"
        }
    }

    static func a11ySummary(
        _ lang: String,
        today: String,
        dayRemaining: String,
        weekRemaining: String,
        budgetEnabled: Bool,
        isDayOver: Bool,
        isWeekOver: Bool
    ) -> String {
        if !budgetEnabled {
            switch lang {
            case "en": return "CheckMoney. Spent today \(today)."
            case "be": return "CheckMoney. Патрачана сёння \(today)."
            default: return "CheckMoney. Потрачено сегодня \(today)."
            }
        }
        let dayLabel = isDayOver ? dayOver(lang) : dayLeft(lang)
        let weekLabel = isWeekOver ? weekOver(lang) : weekLeft(lang)
        switch lang {
        case "en":
            return "CheckMoney. Spent today \(today). \(dayLabel) \(dayRemaining). \(weekLabel) \(weekRemaining)."
        case "be":
            return "CheckMoney. Патрачана сёння \(today). \(dayLabel) \(dayRemaining). \(weekLabel) \(weekRemaining)."
        default:
            return "CheckMoney. Потрачено сегодня \(today). \(dayLabel) \(dayRemaining). \(weekLabel) \(weekRemaining)."
        }
    }
}

private enum LiveActivityFormat {
    static func amount(_ value: Double, code: String) -> String {
        CurrencyAmountFormat.plainFormat(value, code: code)
    }

    static func spend(_ value: Double, code: String) -> String {
        "−" + amount(value, code: code)
    }
}

// MARK: - Lock Screen / banner

struct BudgetLimitLockScreenView: View {
    let state: BudgetLimitAttributes.ContentState

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var increased: Bool { contrast == .increased }
    private var lang: String { state.languageCode }
    private var primary: Color { LiveActivityTheme.metalPrimary(scheme: colorScheme, increased: increased) }
    private var secondary: Color { LiveActivityTheme.metalSecondary(scheme: colorScheme, increased: increased) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(expenseInk)
                    .accessibilityHidden(true)
                Text(LiveActivityCopy.today(lang))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(secondary)
                Spacer(minLength: 8)
                Text(LiveActivityFormat.spend(state.todaySpent, code: state.currencyCode))
                    .font(.headline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(expenseInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .modifier(NumericMotion(enabled: !reduceMotion, value: state.todaySpent))
            }

            if state.budgetEnabled {
                paceRow(
                    title: state.isDailyOver ? LiveActivityCopy.dayOver(lang) : LiveActivityCopy.dayLeft(lang),
                    remaining: state.dailyRemaining,
                    progress: state.dailyProgress,
                    over: state.isDailyOver
                )
                paceRow(
                    title: state.isWeeklyOver ? LiveActivityCopy.weekOver(lang) : LiveActivityCopy.weekLeft(lang),
                    remaining: state.weeklyRemaining,
                    progress: state.weeklyProgress,
                    over: state.isWeeklyOver
                )
            } else {
                Text(LiveActivityCopy.noBudget(lang))
                    .font(.caption2)
                    .foregroundStyle(secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a11yLabel)
    }

    private var expenseInk: Color {
        LiveActivityTheme.metalMoneyInk(
            isExpense: true,
            scheme: colorScheme,
            differentiateWithoutColor: differentiateWithoutColor,
            increased: increased
        )
    }

    private var okInk: Color {
        LiveActivityTheme.metalMoneyInk(
            isExpense: false,
            scheme: colorScheme,
            differentiateWithoutColor: differentiateWithoutColor,
            increased: increased
        )
    }

    private var a11yLabel: String {
        LiveActivityCopy.a11ySummary(
            lang,
            today: LiveActivityFormat.amount(state.todaySpent, code: state.currencyCode),
            dayRemaining: LiveActivityFormat.amount(state.dailyRemaining, code: state.currencyCode),
            weekRemaining: LiveActivityFormat.amount(state.weeklyRemaining, code: state.currencyCode),
            budgetEnabled: state.budgetEnabled,
            isDayOver: state.isDailyOver,
            isWeekOver: state.isWeeklyOver
        )
    }

    private func paceRow(title: String, remaining: Double, progress: Double, over: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(secondary)
                Spacer(minLength: 8)
                Text(LiveActivityFormat.amount(remaining, code: state.currencyCode))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(over ? expenseInk : primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(LiveActivityTheme.trackFill(scheme: colorScheme))
                    Capsule(style: .continuous)
                        .fill(over ? expenseInk : LiveActivityTheme.accent.opacity(increased ? 0.95 : 0.75))
                        .frame(width: max(increased ? 6 : 4, geo.size.width * progress))
                    if over, differentiateWithoutColor {
                        Capsule(style: .continuous)
                            .strokeBorder(primary.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                            .frame(width: max(6, geo.size.width * progress))
                    }
                }
            }
            .frame(height: increased ? 5 : 4)
            .accessibilityHidden(true)
        }
    }
}

private struct NumericMotion: ViewModifier {
    let enabled: Bool
    let value: Double

    func body(content: Content) -> some View {
        if enabled {
            content.contentTransition(.numericText(value: value))
        } else {
            content
        }
    }
}

// MARK: - Dynamic Island pieces

private struct IslandCompactLeading: View {
    let state: BudgetLimitAttributes.ContentState
    @Environment(\.accessibilityDifferentiateWithoutColor) private var dwc
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "arrow.up.right")
                .font(.caption2.weight(.bold))
            Text(compactAmount(state.todaySpent))
                .font(.caption2.monospacedDigit().weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .foregroundStyle(
            LiveActivityTheme.metalMoneyInk(
                isExpense: true,
                scheme: scheme,
                differentiateWithoutColor: dwc,
                increased: contrast == .increased
            )
        )
        .accessibilityLabel(LiveActivityCopy.today(state.languageCode))
        .accessibilityValue(LiveActivityFormat.amount(state.todaySpent, code: state.currencyCode))
    }

    private func compactAmount(_ value: Double) -> String {
        let n = abs(value)
        if n >= 1000 {
            return String(format: "%.1fk", n / 1000)
        }
        if n == floor(n) {
            return String(format: "%.0f", n)
        }
        return String(format: "%.0f", n.rounded())
    }
}

private struct IslandCompactTrailing: View {
    let state: BudgetLimitAttributes.ContentState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var dwc

    var body: some View {
        Group {
            if state.budgetEnabled {
                Text(compactRemaining)
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(
                        state.isDailyOver
                            ? LiveActivityTheme.metalMoneyInk(
                                isExpense: true,
                                scheme: scheme,
                                differentiateWithoutColor: dwc,
                                increased: contrast == .increased
                            )
                            : LiveActivityTheme.accent
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            } else {
                Image(systemName: "chart.bar.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(LiveActivityTheme.accent)
            }
        }
        .accessibilityLabel(
            state.budgetEnabled
                ? (state.isDailyOver
                    ? LiveActivityCopy.dayOver(state.languageCode)
                    : LiveActivityCopy.dayLeft(state.languageCode))
                : LiveActivityCopy.noBudget(state.languageCode)
        )
        .accessibilityValue(
            state.budgetEnabled
                ? LiveActivityFormat.amount(state.dailyRemaining, code: state.currencyCode)
                : ""
        )
    }

    private var compactRemaining: String {
        let n = state.dailyRemaining
        if n >= 1000 { return String(format: "%.1fk", n / 1000) }
        return String(format: "%.0f", n.rounded())
    }
}

private struct IslandMinimal: View {
    let state: BudgetLimitAttributes.ContentState
    @Environment(\.accessibilityDifferentiateWithoutColor) private var dwc
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Image(systemName: state.isDailyOver ? "exclamationmark" : "arrow.up.right")
            .font(.caption2.weight(.bold))
            .foregroundStyle(
                LiveActivityTheme.metalMoneyInk(
                    isExpense: true,
                    scheme: scheme,
                    differentiateWithoutColor: dwc,
                    increased: contrast == .increased
                )
            )
            .accessibilityLabel(LiveActivityCopy.today(state.languageCode))
            .accessibilityValue(LiveActivityFormat.amount(state.todaySpent, code: state.currencyCode))
    }
}

private struct IslandExpanded: View {
    let state: BudgetLimitAttributes.ContentState

    var body: some View {
        BudgetLimitLockScreenView(state: state)
            .padding(.vertical, 4)
    }
}

// MARK: - Widget

struct BudgetLimitLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BudgetLimitAttributes.self) { context in
            BudgetLimitLockScreenView(state: context.state)
                .activityBackgroundTint(Color.clear)
                .activitySystemActionForegroundColor(LiveActivityTheme.accent)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "arrow.up.right")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(LiveActivityTheme.accent)
                        .padding(.leading, 4)
                        .accessibilityHidden(true)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("CheckMoney")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    IslandExpanded(state: context.state)
                }
            } compactLeading: {
                IslandCompactLeading(state: context.state)
            } compactTrailing: {
                IslandCompactTrailing(state: context.state)
            } minimal: {
                IslandMinimal(state: context.state)
            }
            .widgetURL(URL(string: "checkmoney://home"))
        }
    }
}
