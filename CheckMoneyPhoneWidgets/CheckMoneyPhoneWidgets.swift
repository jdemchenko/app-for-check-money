import WidgetKit
import SwiftUI
import AppIntents

struct CheckMoneyProvider: TimelineProvider {
    func placeholder(in context: Context) -> CheckMoneyEntry {
        CheckMoneyEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (CheckMoneyEntry) -> Void) {
        completion(CheckMoneyEntry(date: .now, snapshot: loadSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CheckMoneyEntry>) -> Void) {
        let entry = CheckMoneyEntry(date: .now, snapshot: loadSnapshot())
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: .now) ?? .now
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    func snapshot(in context: Context) async -> CheckMoneyEntry {
        CheckMoneyEntry(date: .now, snapshot: loadSnapshot())
    }

    func timeline(in context: Context) async -> Timeline<CheckMoneyEntry> {
        let entry = CheckMoneyEntry(date: .now, snapshot: loadSnapshot())
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: .now) ?? .now
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func loadSnapshot() -> SharedWidgetSnapshot {
        SharedWidgetSnapshotStore.load() ?? .empty
    }
}

struct CheckMoneyEntry: TimelineEntry {
    let date: Date
    let snapshot: SharedWidgetSnapshot
}

private extension SharedWidgetSnapshot {
    static var placeholder: SharedWidgetSnapshot {
        .init(
            updatedAt: .now,
            todayExpense: 42,
            monthBalance: 320,
            monthExpense: 180,
            currencySymbol: BynCurrencySymbol.character,
            budgetEnabled: true,
            budgetAmount: 1000,
            budgetSpent: 420,
            recentDailyExpenses: [12, 28, 8, 45, 22, 35, 42],
            appearanceRaw: "system",
            languageCode: "ru"
        )
    }
}

// MARK: - Theme (manual - widgets do not inherit app window override)

private struct WidgetPalette {
    let canvas: Color
    let primary: Color
    let secondary: Color
    let tertiary: Color
    let accent: Color
    let buttonFill: Color
    let buttonStroke: Color

    static func resolve(appearanceRaw: String, systemScheme: ColorScheme) -> WidgetPalette {
        let dark: Bool = {
            switch appearanceRaw {
            case "light": return false
            case "dark": return true
            default: return systemScheme == .dark
            }
        }()
        let accent = Color(red: 58 / 255, green: 107 / 255, blue: 110 / 255)
        if dark {
            return WidgetPalette(
                canvas: Color(red: 0.11, green: 0.13, blue: 0.14),
                primary: Color(red: 0.93, green: 0.95, blue: 0.94),
                secondary: Color(red: 0.72, green: 0.78, blue: 0.76),
                tertiary: Color(red: 0.52, green: 0.58, blue: 0.56),
                accent: accent,
                buttonFill: Color.white.opacity(0.10),
                buttonStroke: Color.white.opacity(0.14)
            )
        }
        return WidgetPalette(
            canvas: Color(red: 0.96, green: 0.97, blue: 0.96),
            primary: Color(red: 0.14, green: 0.18, blue: 0.17),
            secondary: Color(red: 0.35, green: 0.42, blue: 0.40),
            tertiary: Color(red: 0.52, green: 0.58, blue: 0.56),
            accent: accent,
            buttonFill: Color.white.opacity(0.55),
            buttonStroke: Color.black.opacity(0.06)
        )
    }
}

private enum WidgetCopy {
    static func thisMonth(_ lang: String) -> String {
        switch lang {
        case "en": return "This month"
        case "be": return "У гэтым месяцы"
        default: return "В этом месяце"
        }
    }

    static func voice(_ lang: String) -> String {
        switch lang {
        case "en": return "Voice"
        case "be": return "Голас"
        default: return "Голос"
        }
    }

    static func text(_ lang: String) -> String {
        switch lang {
        case "en": return "Text"
        case "be": return "Тэкст"
        default: return "Текст"
        }
    }
}

// MARK: - Views

struct CheckMoneyWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var systemScheme
    var entry: CheckMoneyEntry

    private var palette: WidgetPalette {
        WidgetPalette.resolve(appearanceRaw: entry.snapshot.appearanceRaw, systemScheme: systemScheme)
    }

    private var lang: String { entry.snapshot.languageCode }

    var body: some View {
        Group {
            switch family {
            case .systemLarge:
                largeLayout
            case .systemMedium:
                homeMediumLayout
            default:
                homeSmallLayout
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(for: .widget) {
            palette.canvas
        }
    }

    // MARK: Small (~158×158) — logo+title top, amount center, buttons bottom

    private var homeSmallLayout: some View {
        VStack(spacing: 4) {
            headerRow(titleSize: 10, logoSize: 22)
            Spacer(minLength: 2)
            monthAmount(size: 22)
                .frame(maxWidth: .infinity)
            Spacer(minLength: 2)
            actionRow(showLabels: false)
        }
    }

    // MARK: Medium (~338×158)

    private var homeMediumLayout: some View {
        VStack(spacing: 6) {
            headerRow(titleSize: 11, logoSize: 26)
            Spacer(minLength: 4)
            monthAmount(size: 30)
                .frame(maxWidth: .infinity)
            Spacer(minLength: 4)
            actionRow(showLabels: true)
        }
    }

    private func headerRow(titleSize: CGFloat, logoSize: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 8) {
            logo(size: logoSize)
            Text(WidgetCopy.thisMonth(lang))
                .font(.system(size: titleSize, weight: .semibold))
                .foregroundStyle(palette.tertiary)
                .textCase(.uppercase)
                .tracking(0.3)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
    }

    // MARK: Large - keep glance + sparkline

    private var largeLayout: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("CheckMoney")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.accent.opacity(0.9))
                    Spacer()
                    logo(size: 24)
                }

                BynText(
                    entry.snapshot.currencySymbol + " " + format(entry.snapshot.monthBalance),
                    size: 34,
                    weight: .semibold,
                    design: .rounded,
                    monospacedDigit: true
                )
                .foregroundStyle(palette.primary)
                .minimumScaleFactor(0.65)
                .lineLimit(1)
                .privacySensitive()

                VStack(alignment: .leading, spacing: 4) {
                    labeledAmount(title: WidgetCopy.thisMonth(lang), value: entry.snapshot.monthExpense)
                    labeledAmount(title: "Today", value: entry.snapshot.todayExpense)
                }

                actionRow(showLabels: false)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            weekBars
                .frame(width: 118)
        }
    }

    private func monthAmount(size: CGFloat) -> some View {
        ViewThatFits(in: .horizontal) {
            BynText(
                "−" + entry.snapshot.currencySymbol + " " + format(entry.snapshot.monthExpense),
                size: size,
                weight: .semibold,
                design: .rounded,
                monospacedDigit: true
            )
            BynText(
                "−" + entry.snapshot.currencySymbol + " " + format(entry.snapshot.monthExpense),
                size: max(16, size - 6),
                weight: .semibold,
                design: .rounded,
                monospacedDigit: true
            )
        }
        .foregroundStyle(palette.primary)
        .minimumScaleFactor(0.55)
        .lineLimit(1)
        .privacySensitive()
        .accessibilityLabel(WidgetCopy.thisMonth(lang))
    }

    private func logo(size: CGFloat) -> some View {
        Image("CheckMoneyLogo")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            .accessibilityHidden(true)
    }

    private func actionRow(showLabels: Bool) -> some View {
        HStack(spacing: 8) {
            actionButton(
                intent: WidgetOpenVoiceIntent(),
                systemImage: "mic.fill",
                title: WidgetCopy.voice(lang),
                showLabel: showLabels
            )
            actionButton(
                intent: WidgetOpenTextIntent(),
                systemImage: "keyboard",
                title: WidgetCopy.text(lang),
                showLabel: showLabels
            )
            Spacer(minLength: 0)
        }
    }

    private func actionButton<I: AppIntent>(
        intent: I,
        systemImage: String,
        title: String,
        showLabel: Bool
    ) -> some View {
        Button(intent: intent) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .semibold))
                if showLabel {
                    Text(title)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .foregroundStyle(palette.primary)
            .frame(minWidth: 44, minHeight: 36)
            .padding(.horizontal, showLabel ? 10 : 0)
            .background {
                Capsule(style: .continuous)
                    .fill(palette.buttonFill)
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(palette.buttonStroke, lineWidth: 1)
                    }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func labeledAmount(title: String, value: Double) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(palette.tertiary)
            BynText(
                "−\(entry.snapshot.currencySymbol) \(format(value))",
                style: .caption,
                weight: .medium,
                monospacedDigit: true
            )
            .foregroundStyle(palette.secondary)
            .privacySensitive()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
    }

    private var weekBars: some View {
        let days = paddedDays(entry.snapshot.recentDailyExpenses, count: 7)
        let maxValue = max(days.max() ?? 0, 1)
        let weekTotal = days.reduce(0, +)

        return VStack(alignment: .trailing, spacing: 8) {
            Text("7 days")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(palette.secondary)
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, value in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(palette.accent.opacity(index == days.count - 1 ? 0.72 : 0.28))
                        .frame(
                            width: 10,
                            height: max(4, CGFloat(value / maxValue) * 72)
                        )
                }
            }
            .frame(height: 76, alignment: .bottom)
            BynText(
                "−\(entry.snapshot.currencySymbol) \(format(weekTotal))",
                style: .caption,
                weight: .semibold,
                monospacedDigit: true
            )
            .foregroundStyle(palette.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
    }

    private func paddedDays(_ values: [Double], count: Int) -> [Double] {
        if values.count >= count {
            return Array(values.suffix(count))
        }
        return Array(repeating: 0, count: count - values.count) + values
    }

    private func format(_ value: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 2
        f.minimumFractionDigits = value.truncatingRemainder(dividingBy: 1) == 0 ? 0 : 2
        return f.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

struct CheckMoneyPhoneWidgets: Widget {
    let kind = "CheckMoneyPhoneWidgets"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CheckMoneyProvider()) { entry in
            CheckMoneyWidgetView(entry: entry)
        }
        .configurationDisplayName("CheckMoney")
        .description("This month spend with quick voice and text actions")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct CheckMoneyPhoneWidgetsBundle: WidgetBundle {
    init() {
        BynCurrencySymbol.registerFontIfNeeded()
    }

    var body: some Widget {
        CheckMoneyPhoneWidgets()
    }
}
