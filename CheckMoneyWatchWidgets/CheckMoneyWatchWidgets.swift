import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Shared entry

struct WatchGlanceEntry: TimelineEntry {
    let date: Date
    let todayExpense: Double
    let balance: Double
    let currency: SharedCurrencyCode
    let budgetEnabled: Bool
    let budgetAmount: Double
    let budgetSpent: Double
    let budgetCurrency: SharedCurrencyCode

    var dailyRemaining: Double? {
        WatchDailyLimit.remainingToday(
            budgetEnabled: budgetEnabled,
            budgetAmount: budgetAmount,
            todayExpense: todayExpense
        )
    }

    var dailyAllotment: Double {
        WatchDailyLimit.dailyAllotment(budgetAmount: budgetAmount)
    }

    var todayProgress: Double {
        WatchDailyLimit.todayProgress(
            budgetEnabled: budgetEnabled,
            budgetAmount: budgetAmount,
            todayExpense: todayExpense
        )
    }

    static func fromSnapshot(_ snap: WatchSnapshot) -> WatchGlanceEntry {
        WatchGlanceEntry(
            date: .now,
            todayExpense: snap.todayExpense,
            balance: snap.balance,
            currency: snap.displayCurrency,
            budgetEnabled: snap.budgetEnabled,
            budgetAmount: snap.budgetAmount,
            budgetSpent: snap.budgetSpent,
            budgetCurrency: snap.budgetCurrency
        )
    }

    static var placeholder: WatchGlanceEntry {
        WatchGlanceEntry(
            date: .now,
            todayExpense: 42,
            balance: 180,
            currency: .byn,
            budgetEnabled: true,
            budgetAmount: 930,
            budgetSpent: 210,
            budgetCurrency: .byn
        )
    }
}

enum WatchWidgetCopy {
    static func today(_ code: String) -> String {
        if code.hasPrefix("en") { return "Today" }
        if code.hasPrefix("be") { return "Сёння" }
        return "Сегодня"
    }

    static func remaining(_ code: String) -> String {
        if code.hasPrefix("en") { return "Left today" }
        if code.hasPrefix("be") { return "Рэшта" }
        return "Остаток"
    }

    static func spent(_ code: String) -> String {
        if code.hasPrefix("en") { return "Spent" }
        if code.hasPrefix("be") { return "Патрачана" }
        return "Потрачено"
    }

    static func dictate(_ code: String) -> String {
        if code.hasPrefix("en") { return "Dictate" }
        if code.hasPrefix("be") { return "Дыктоўка" }
        return "Диктовка"
    }

    static func limitOff(_ code: String) -> String {
        if code.hasPrefix("en") { return "No limit" }
        if code.hasPrefix("be") { return "Без ліміту" }
        return "Без лимита"
    }

    static var lang: String {
        // Same key as WatchL10n.syncedLanguageDefaultsKey (Watch app writes it).
        if let synced = UserDefaults.standard.string(forKey: "watch.ui.languageCode"),
           !synced.isEmpty {
            return synced
        }
        if let code = LocalSyncStore.readSnapshot()?.languageCode, !code.isEmpty {
            return code
        }
        return Locale.current.language.languageCode?.identifier ?? "ru"
    }
}

private enum WatchWidgetFormat {
    static func shortAmount(_ value: Double) -> String {
        let absValue = abs(value)
        if absValue >= 1000 {
            return String(format: "%.1fk", value / 1000)
        }
        if value == floor(value) {
            return String(Int(value))
        }
        return String(format: "%.0f", value)
    }
}

private struct WatchGlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchGlanceEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (WatchGlanceEntry) -> Void) {
        completion(makeEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchGlanceEntry>) -> Void) {
        let entry = makeEntry()
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: .now) ?? .now
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    func snapshot(in context: Context) async -> WatchGlanceEntry { makeEntry() }

    func timeline(in context: Context) async -> Timeline<WatchGlanceEntry> {
        let entry = makeEntry()
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: .now) ?? .now
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func makeEntry() -> WatchGlanceEntry {
        WatchGlanceEntry.fromSnapshot(LocalSyncStore.readSnapshot() ?? .empty)
    }
}

// MARK: - Today spend

struct TodaySpendWidgetView: View {
    var entry: WatchGlanceEntry
    @Environment(\.widgetFamily) private var family

    private var lang: String { WatchWidgetCopy.lang }

    var body: some View {
        switch family {
        case .accessoryInline:
            BynText(
                "−\(SharedMoneyFormat.currency(entry.todayExpense, code: entry.currency))",
                style: .body
            )
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                if entry.budgetEnabled, entry.dailyAllotment > 0 {
                    Gauge(value: min(1, max(0, entry.todayExpense / entry.dailyAllotment))) {
                        Text("↓")
                    } currentValueLabel: {
                        Text(WatchWidgetFormat.shortAmount(entry.todayExpense))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .minimumScaleFactor(0.5)
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                } else {
                    VStack(spacing: 1) {
                        Text("↓")
                            .font(.caption2)
                        Text(WatchWidgetFormat.shortAmount(entry.todayExpense))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .minimumScaleFactor(0.5)
                    }
                }
            }
        default:
            VStack(alignment: .leading, spacing: 4) {
                Text(WatchWidgetCopy.today(lang))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                BynText(
                    "−\(SharedMoneyFormat.currency(entry.todayExpense, code: entry.currency))",
                    style: .headline,
                    monospacedDigit: true
                )
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                BynText(
                    SharedMoneyFormat.currency(entry.balance, code: entry.currency),
                    style: .caption2
                )
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(WatchWidgetCopy.spent(lang))
            .accessibilityValue(
                CurrencyAmountFormat.plainFormat(entry.todayExpense, code: entry.currency.code)
            )
        }
    }
}

struct TodaySpendWidget: Widget {
    let kind = "TodaySpendWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WatchGlanceProvider()) { entry in
            TodaySpendWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(
            LocalizedStringResource("watch.widget.today.name", defaultValue: "Today spend")
        )
        .description(
            LocalizedStringResource(
                "watch.widget.today.description",
                defaultValue: "Today’s expenses from CheckMoney."
            )
        )
        .supportedFamilies([.accessoryCircular, .accessoryInline, .accessoryRectangular])
    }
}

// MARK: - Daily remaining

struct DailyRemainingWidgetView: View {
    var entry: WatchGlanceEntry
    @Environment(\.widgetFamily) private var family

    private var lang: String { WatchWidgetCopy.lang }

    private var amount: Double {
        entry.dailyRemaining ?? entry.balance
    }

    private var label: String {
        if entry.dailyRemaining != nil {
            return WatchWidgetCopy.remaining(lang)
        }
        return WatchWidgetCopy.limitOff(lang)
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            BynText(
                SharedMoneyFormat.currency(amount, code: entry.currency),
                style: .body,
                monospacedDigit: true
            )
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Gauge(value: entry.budgetEnabled ? entry.todayProgress : 0) {
                    Text(WatchWidgetCopy.remaining(lang))
                } currentValueLabel: {
                    Text(WatchWidgetFormat.shortAmount(amount))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .minimumScaleFactor(0.5)
                }
                .gaugeStyle(.accessoryCircularCapacity)
            }
            .accessibilityLabel(label)
            .accessibilityValue(
                CurrencyAmountFormat.plainFormat(amount, code: entry.currency.code)
            )
        default:
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                BynText(
                    SharedMoneyFormat.currency(amount, code: entry.currency),
                    style: .headline,
                    monospacedDigit: true
                )
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                BynText(
                    "−\(SharedMoneyFormat.currency(entry.todayExpense, code: entry.currency))",
                    style: .caption2
                )
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label)
            .accessibilityValue(
                CurrencyAmountFormat.plainFormat(amount, code: entry.currency.code)
            )
        }
    }
}

struct DailyRemainingWidget: Widget {
    let kind = "DailyRemainingWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WatchGlanceProvider()) { entry in
            DailyRemainingWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(
            LocalizedStringResource("watch.widget.remaining.name", defaultValue: "Daily remaining")
        )
        .description(
            LocalizedStringResource(
                "watch.widget.remaining.description",
                defaultValue: "Soft daily limit left from the month budget."
            )
        )
        .supportedFamilies([.accessoryCircular, .accessoryInline, .accessoryRectangular])
    }
}

// MARK: - Dictate shortcut

struct DictateComplicationView: View {
    @Environment(\.widgetFamily) private var family
    private var lang: String { WatchWidgetCopy.lang }

    var body: some View {
        Button(intent: WatchOpenDictateIntent()) {
            switch family {
            case .accessoryRectangular:
                HStack(spacing: 6) {
                    Image(systemName: "mic.fill")
                        .font(.title3.weight(.semibold))
                        .widgetAccentable()
                    Text(WatchWidgetCopy.dictate(lang))
                        .font(.headline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            case .accessoryInline:
                Label(WatchWidgetCopy.dictate(lang), systemImage: "mic.fill")
            default:
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "mic.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .widgetAccentable()
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(WatchWidgetCopy.dictate(lang))
    }
}

private struct DictatePlaceholderProvider: TimelineProvider {
    struct Entry: TimelineEntry { let date: Date }
    func placeholder(in context: Context) -> Entry { Entry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: .now)], policy: .never))
    }
}

struct DictateComplicationWidget: Widget {
    let kind = "DictateComplicationWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DictatePlaceholderProvider()) { _ in
            DictateComplicationView()
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(
            LocalizedStringResource("watch.widget.dictate.name", defaultValue: "Dictate")
        )
        .description(
            LocalizedStringResource(
                "watch.widget.dictate.description",
                defaultValue: "Start voice expense entry on Apple Watch."
            )
        )
        .supportedFamilies([.accessoryCircular, .accessoryInline, .accessoryRectangular])
    }
}

// MARK: - Bundle

@main
struct CheckMoneyWatchWidgets: WidgetBundle {
    init() {
        BynCurrencySymbol.registerFontIfNeeded()
    }

    var body: some Widget {
        TodaySpendWidget()
        DailyRemainingWidget()
        DictateComplicationWidget()
    }
}
