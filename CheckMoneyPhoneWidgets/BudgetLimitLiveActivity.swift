import ActivityKit
import SwiftUI
import WidgetKit

// MARK: - Theme (Cinema Void dark / Paper Editorial light)

private enum LiveActivityLook {
    case cinema
    case paper

    static func resolve(_ scheme: ColorScheme) -> LiveActivityLook {
        scheme == .dark ? .cinema : .paper
    }
}

private enum LiveActivityTheme {
    static let accent = Color(red: 83 / 255, green: 153 / 255, blue: 153 / 255)
    static let paperAccent = Color(red: 63 / 255, green: 122 / 255, blue: 122 / 255)

    static func accent(for look: LiveActivityLook) -> Color {
        look == .cinema ? accent : paperAccent
    }

    static func primary(scheme: ColorScheme, increased: Bool) -> Color {
        if increased {
            return scheme == .dark ? Color.white : Color(red: 10 / 255, green: 12 / 255, blue: 14 / 255)
        }
        return scheme == .dark
            ? Color(red: 241 / 255, green: 245 / 255, blue: 244 / 255)
            : Color(red: 20 / 255, green: 28 / 255, blue: 26 / 255)
    }

    static func secondary(scheme: ColorScheme, increased: Bool) -> Color {
        if increased {
            return scheme == .dark
                ? Color(red: 242 / 255, green: 245 / 255, blue: 247 / 255)
                : Color(red: 42 / 255, green: 49 / 255, blue: 55 / 255)
        }
        return scheme == .dark
            ? Color(red: 138 / 255, green: 150 / 255, blue: 146 / 255)
            : Color(red: 106 / 255, green: 118 / 255, blue: 114 / 255)
    }

    static func spend(
        scheme: ColorScheme,
        differentiateWithoutColor: Bool,
        increased: Bool
    ) -> Color {
        if differentiateWithoutColor {
            return primary(scheme: scheme, increased: increased)
        }
        if scheme == .dark {
            return increased
                ? Color(red: 1, green: 128 / 255, blue: 128 / 255)
                : Color(red: 1, green: 122 / 255, blue: 122 / 255)
        }
        return increased
            ? Color(red: 104 / 255, green: 31 / 255, blue: 31 / 255)
            : Color(red: 139 / 255, green: 46 / 255, blue: 40 / 255)
    }

    static func track(scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.12) : Color(red: 216 / 255, green: 226 / 255, blue: 224 / 255)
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

    static func dayLimit(_ lang: String) -> String {
        switch lang {
        case "en": return "Day limit"
        case "be": return "Ліміт дня"
        default: return "Лимит дня"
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

    static func spent(_ lang: String) -> String {
        switch lang {
        case "en": return "spent"
        case "be": return "патрачана"
        default: return "потрачено"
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

    static func widgetSpend(_ value: Double, code: String) -> String {
        CurrencyAmountFormat.widgetLabel(
            symbol: CurrencyAmountFormat.plainSymbol(code: code),
            value: value,
            spendMinus: true,
            systemSafe: true
        )
    }

    static func widgetAmount(_ value: Double, code: String) -> String {
        CurrencyAmountFormat.widgetLabel(
            symbol: CurrencyAmountFormat.plainSymbol(code: code),
            value: value,
            spendMinus: false,
            systemSafe: true
        )
    }

    static func short(_ value: Double) -> String {
        let n = abs(value)
        if n >= 1000 { return String(format: "%.1fk", n / 1000) }
        if n == floor(n) { return String(format: "%.0f", n) }
        return String(format: "%.0f", n.rounded())
    }
}

// MARK: - Lock Screen / banner

struct BudgetLimitLockScreenView: View {
    let state: BudgetLimitAttributes.ContentState

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var look: LiveActivityLook { .resolve(colorScheme) }
    private var increased: Bool { contrast == .increased }
    private var lang: String { state.languageCode }
    private var primary: Color { LiveActivityTheme.primary(scheme: colorScheme, increased: increased) }
    private var secondary: Color { LiveActivityTheme.secondary(scheme: colorScheme, increased: increased) }
    private var accent: Color { LiveActivityTheme.accent(for: look) }
    private var spend: Color {
        LiveActivityTheme.spend(
            scheme: colorScheme,
            differentiateWithoutColor: differentiateWithoutColor,
            increased: increased
        )
    }

    var body: some View {
        Group {
            switch look {
            case .cinema:
                cinemaBanner
            case .paper:
                paperBanner
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a11yLabel)
    }

    private var cinemaBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LiveActivityCopy.today(lang))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(secondary)
                        .textCase(.uppercase)
                        .tracking(0.4)
                    Text(LiveActivityFormat.widgetSpend(state.todaySpent, code: state.currencyCode))
                        .font(.title3.monospacedDigit().weight(.bold))
                        .foregroundStyle(spend)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .privacySensitive()
                        .modifier(NumericMotion(enabled: !reduceMotion, value: state.todaySpent))
                    if state.budgetEnabled {
                        Text("\(LiveActivityCopy.dayLeft(lang)) \(LiveActivityFormat.widgetAmount(state.dailyRemaining, code: state.currencyCode))")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .privacySensitive()
                    }
                }

                Spacer(minLength: 4)

                dayRing(progress: state.dailyProgress, label: LiveActivityFormat.short(state.dailyRemaining), glow: true)
                    .frame(width: 52, height: 52)
            }

            if state.budgetEnabled {
                HStack {
                    Text(LiveActivityCopy.dayLimit(lang))
                        .font(.caption2)
                        .foregroundStyle(secondary)
                    Spacer()
                    Text("\(LiveActivityCopy.weekLeft(lang)) \(LiveActivityFormat.widgetAmount(state.weeklyRemaining, code: state.currencyCode))")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .privacySensitive()
                }
            } else {
                Text(LiveActivityCopy.noBudget(lang))
                    .font(.caption2)
                    .foregroundStyle(secondary)
            }
        }
    }

    private var paperBanner: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(LiveActivityCopy.dayLimit(lang))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(secondary)
                    .textCase(.uppercase)
                    .tracking(0.7)
                Text(LiveActivityFormat.widgetAmount(state.dailyRemaining, code: state.currencyCode))
                    .font(.title2.monospacedDigit().weight(.bold))
                    .foregroundStyle(primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .privacySensitive()
                    .modifier(NumericMotion(enabled: !reduceMotion, value: state.dailyRemaining))
                Text("\(LiveActivityCopy.spent(lang)) \(LiveActivityFormat.widgetSpend(state.todaySpent, code: state.currencyCode))")
                    .font(.caption)
                    .foregroundStyle(secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .privacySensitive()
            }

            Spacer(minLength: 4)

            ZStack {
                dayRing(progress: state.dailyProgress, label: nil, glow: false)
                Text("\(Int((state.dailyProgress * 100).rounded()))")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(primary)
            }
            .frame(width: 58, height: 58)
        }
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

    private func dayRing(progress: Double, label: String?, glow: Bool) -> some View {
        ZStack {
            Circle()
                .stroke(LiveActivityTheme.track(scheme: colorScheme), lineWidth: glow ? 4.5 : 5)
            Circle()
                .trim(from: 0, to: CGFloat(min(1, max(0, progress))))
                .stroke(
                    accent,
                    style: StrokeStyle(lineWidth: glow ? 4.5 : 5, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            if let label {
                Text(label)
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(primary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .privacySensitive()
            }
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

// MARK: - Dynamic Island

private struct IslandCompactLeading: View {
    let state: BudgetLimitAttributes.ContentState

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "mic.fill")
                .font(.caption2.weight(.bold))
            ProgressView(value: state.budgetEnabled ? state.dailyProgress : 0)
                .tint(LiveActivityTheme.accent)
                .frame(width: 36)
        }
        .accessibilityLabel(LiveActivityCopy.today(state.languageCode))
        .accessibilityValue(LiveActivityFormat.amount(state.todaySpent, code: state.currencyCode))
    }
}

private struct IslandCompactTrailing: View {
    let state: BudgetLimitAttributes.ContentState

    var body: some View {
        Text(LiveActivityFormat.short(state.budgetEnabled ? state.dailyRemaining : state.todaySpent))
            .font(.caption2.monospacedDigit().weight(.bold))
            .foregroundStyle(LiveActivityTheme.accent)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .privacySensitive()
            .accessibilityLabel(
                state.budgetEnabled
                    ? (state.isDailyOver
                        ? LiveActivityCopy.dayOver(state.languageCode)
                        : LiveActivityCopy.dayLeft(state.languageCode))
                    : LiveActivityCopy.today(state.languageCode)
            )
            .accessibilityValue(
                LiveActivityFormat.amount(
                    state.budgetEnabled ? state.dailyRemaining : state.todaySpent,
                    code: state.currencyCode
                )
            )
    }
}

private struct IslandMinimal: View {
    let state: BudgetLimitAttributes.ContentState

    var body: some View {
        Image(systemName: state.isDailyOver ? "exclamationmark" : "mic.fill")
            .font(.caption2.weight(.bold))
            .foregroundStyle(LiveActivityTheme.accent)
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
                    Image(systemName: "mic.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(LiveActivityTheme.accent)
                        .padding(.leading, 4)
                        .accessibilityHidden(true)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(LiveActivityFormat.short(context.state.dailyRemaining))
                        .font(.caption.monospacedDigit().weight(.bold))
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
