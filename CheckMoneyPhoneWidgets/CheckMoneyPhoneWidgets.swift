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
        completion(Timeline(entries: [entry], policy: reloadPolicy()))
    }

    func snapshot(in context: Context) async -> CheckMoneyEntry {
        CheckMoneyEntry(date: .now, snapshot: loadSnapshot())
    }

    func timeline(in context: Context) async -> Timeline<CheckMoneyEntry> {
        let entry = CheckMoneyEntry(date: .now, snapshot: loadSnapshot())
        return Timeline(entries: [entry], policy: reloadPolicy())
    }

    private func reloadPolicy(now: Date = .now, calendar: Calendar = .current) -> TimelineReloadPolicy {
        let soon = calendar.date(byAdding: .minute, value: 15, to: now) ?? now
        let startOfTomorrow = calendar.startOfDay(
            for: calendar.date(byAdding: .day, value: 1, to: now) ?? now
        )
        return .after(min(soon, startOfTomorrow))
    }

    private func loadSnapshot() -> SharedWidgetSnapshot {
        var snap = SharedWidgetSnapshotStore.load() ?? .empty
        // Overnight without app open: zero "today" until the next ledger publish.
        if !Calendar.current.isDateInToday(snap.updatedAt) {
            snap.todayExpense = 0
        }
        return snap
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
            totalBalance: 1_250.50,
            monthBalance: 140,
            monthExpense: 180,
            currencySymbol: BynCurrencySymbol.character,
            currencyCode: "BYN",
            budgetEnabled: true,
            budgetAmount: 1000,
            budgetSpent: 420,
            recentDailyExpenses: [12, 28, 8, 45, 22, 35, 42],
            recentExpenses: [
                .init(title: "Кофе", amount: 8.5, colorHex: "C47A4A", symbolName: "cup.and.saucer.fill"),
                .init(title: "Такси", amount: 12, colorHex: "4A7EC4", symbolName: "car.fill"),
                .init(title: "Продукты", amount: 21.5, colorHex: "4AA87A", symbolName: "bag.fill"),
            ],
            appearanceRaw: "system",
            languageCode: "ru",
            isLocked: false
        )
    }
}

// MARK: - Themes (Cinema Void ↔ Paper Editorial via colorScheme / appearanceRaw)

private enum WidgetLook {
    case cinema
    case paper

    static func resolve(appearanceRaw: String, systemScheme: ColorScheme) -> WidgetLook {
        switch appearanceRaw {
        case "light": return .paper
        case "dark": return .cinema
        default: return systemScheme == .dark ? .cinema : .paper
        }
    }
}

private struct WidgetPalette {
    let look: WidgetLook
    let canvas: Color
    let primary: Color
    let secondary: Color
    let tertiary: Color
    let accent: Color
    let spend: Color
    let buttonFill: Color
    let buttonStroke: Color
    let track: Color
    let stampFill: Color

    static func resolve(appearanceRaw: String, systemScheme: ColorScheme) -> WidgetPalette {
        let look = WidgetLook.resolve(appearanceRaw: appearanceRaw, systemScheme: systemScheme)
        let teal = Color(red: 83 / 255, green: 153 / 255, blue: 153 / 255)
        switch look {
        case .cinema:
            return WidgetPalette(
                look: .cinema,
                canvas: Color(red: 12 / 255, green: 16 / 255, blue: 18 / 255),
                primary: Color(red: 241 / 255, green: 245 / 255, blue: 244 / 255),
                secondary: Color(red: 138 / 255, green: 150 / 255, blue: 146 / 255),
                tertiary: Color(red: 138 / 255, green: 150 / 255, blue: 146 / 255),
                accent: teal,
                spend: Color(red: 1, green: 122 / 255, blue: 122 / 255),
                buttonFill: teal.opacity(0.20),
                buttonStroke: teal.opacity(0.40),
                track: Color.white.opacity(0.10),
                stampFill: Color.white.opacity(0.06)
            )
        case .paper:
            let paperAccent = Color(red: 63 / 255, green: 122 / 255, blue: 122 / 255)
            return WidgetPalette(
                look: .paper,
                canvas: Color(red: 255 / 255, green: 254 / 255, blue: 251 / 255),
                primary: Color(red: 20 / 255, green: 28 / 255, blue: 26 / 255),
                secondary: Color(red: 106 / 255, green: 118 / 255, blue: 114 / 255),
                tertiary: Color(red: 106 / 255, green: 118 / 255, blue: 114 / 255),
                accent: paperAccent,
                spend: Color(red: 139 / 255, green: 46 / 255, blue: 40 / 255),
                buttonFill: Color(red: 232 / 255, green: 238 / 255, blue: 235 / 255),
                buttonStroke: Color.black.opacity(0.06),
                track: Color(red: 213 / 255, green: 222 / 255, blue: 220 / 255),
                stampFill: Color(red: 243 / 255, green: 240 / 255, blue: 232 / 255)
            )
        }
    }
}

private enum WidgetCopy {
    static var preferredLanguage: String {
        if let code = SharedWidgetSnapshotStore.load()?.languageCode {
            let short = code.lowercased()
            if short.hasPrefix("be") { return "be" }
            if short.hasPrefix("ru") { return "ru" }
            if short.hasPrefix("en") { return "en" }
        }
        let code = Locale.preferredLanguages.first?.lowercased() ?? "en"
        if code.hasPrefix("be") { return "be" }
        if code.hasPrefix("ru") { return "ru" }
        return "en"
    }

    static func appName(_ lang: String) -> String {
        _ = lang
        return "CheckMoney"
    }

    static func balance(_ lang: String) -> String {
        switch lang {
        case "en": return "Balance"
        case "be": return "Баланс"
        default: return "Баланс"
        }
    }

    static func unlock(_ lang: String) -> String {
        switch lang {
        case "en": return "Unlock CheckMoney"
        case "be": return "Разблакіруйце CheckMoney"
        default: return "Разблокируйте CheckMoney"
        }
    }

    static func thisMonth(_ lang: String) -> String {
        switch lang {
        case "en": return "Month"
        case "be": return "Месяц"
        default: return "Месяц"
        }
    }

    static func voice(_ lang: String) -> String {
        switch lang {
        case "en": return "Record expense"
        case "be": return "Запісаць выдатак"
        default: return "Записать расход"
        }
    }

    static func voiceShort(_ lang: String) -> String {
        switch lang {
        case "en": return "Voice"
        case "be": return "Голас"
        default: return "Голос"
        }
    }

    static func voiceCTA(_ lang: String) -> String {
        switch lang {
        case "en": return "Record by voice →"
        case "be": return "Запісаць голасам →"
        default: return "Записать голосом →"
        }
    }

    static func voiceControlDescription(_ lang: String) -> String {
        switch lang {
        case "en": return "Open CheckMoney and start voice expense entry"
        case "be": return "Адкрыць CheckMoney і пачаць галасавы ўвод выдатку"
        default: return "Открыть CheckMoney и начать голосовой ввод расхода"
        }
    }

    static func homeWidgetDescription(_ lang: String) -> String {
        switch lang {
        case "en": return "Balance, week spark, recent spend, voice"
        case "be": return "Баланс, тыдзень, апошнія траты, голас"
        default: return "Баланс, неделя, последние траты, голос"
        }
    }

    static func lockMicDescription(_ lang: String) -> String {
        switch lang {
        case "en": return "Mic on Lock Screen"
        case "be": return "Мікрафон на экране блакіроўкі"
        default: return "Микрофон на экране блокировки"
        }
    }

    static func lockBalanceDescription(_ lang: String) -> String {
        switch lang {
        case "en": return "Total balance on Lock Screen"
        case "be": return "Агульны баланс на экране блакіроўкі"
        default: return "Общий баланс на экране блокировки"
        }
    }

    static func text(_ lang: String) -> String {
        switch lang {
        case "en": return "Text"
        case "be": return "Тэкст"
        default: return "Текст"
        }
    }

    static func today(_ lang: String) -> String {
        switch lang {
        case "en": return "Today"
        case "be": return "Сёння"
        default: return "Сегодня"
        }
    }

    static func todayLower(_ lang: String) -> String {
        switch lang {
        case "en": return "today"
        case "be": return "сёння"
        default: return "сегодня"
        }
    }

    static func lastSevenDays(_ lang: String) -> String {
        switch lang {
        case "en": return "7 days"
        case "be": return "7 дзён"
        default: return "7 дней"
        }
    }

    static func week(_ lang: String) -> String {
        switch lang {
        case "en": return "Week"
        case "be": return "Тыдзень"
        default: return "Неделя"
        }
    }
}

private enum WidgetFormat {
    static func balanceLabel(symbol: String, value: Double, systemSafe: Bool = false) -> String {
        CurrencyAmountFormat.widgetLabel(
            symbol: symbol,
            value: value,
            spendMinus: false,
            systemSafe: systemSafe
        )
    }

    static func spendLabel(symbol: String, value: Double, systemSafe: Bool = false) -> String {
        CurrencyAmountFormat.widgetLabel(
            symbol: symbol,
            value: value,
            spendMinus: true,
            systemSafe: systemSafe
        )
    }

    static func paddedDays(_ values: [Double], count: Int) -> [Double] {
        if values.count >= count {
            return Array(values.suffix(count))
        }
        return Array(repeating: 0, count: count - values.count) + values
    }

    static func color(hex: String) -> Color {
        var raw = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if raw.hasPrefix("#") { raw.removeFirst() }
        guard raw.count == 6, let value = UInt64(raw, radix: 16) else {
            return Color(red: 83 / 255, green: 153 / 255, blue: 153 / 255)
        }
        return Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

// MARK: - Shared chrome

private struct BudgetRing: View {
    let progress: Double
    let lineWidth: CGFloat
    let track: Color
    let accent: Color
    var glow: Bool = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(min(1, max(0, progress))))
                .stroke(
                    AngularGradient(
                        colors: glow
                            ? [accent.opacity(0.85), accent, accent.opacity(0.65)]
                            : [accent, accent],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
        }
    }
}

private struct WidgetSparkline: View {
    let values: [Double]
    let stroke: Color
    var markLast: Bool = true

    var body: some View {
        GeometryReader { geo in
            let pts = points(in: geo.size)
            ZStack {
                if pts.count > 1 {
                    Path { path in
                        path.move(to: CGPoint(x: pts[0].x, y: geo.size.height))
                        for p in pts { path.addLine(to: p) }
                        path.addLine(to: CGPoint(x: pts.last!.x, y: geo.size.height))
                        path.closeSubpath()
                    }
                    .fill(stroke.opacity(0.18))

                    Path { path in
                        path.move(to: pts[0])
                        for p in pts.dropFirst() { path.addLine(to: p) }
                    }
                    .stroke(stroke, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                    if markLast, let last = pts.last {
                        Circle()
                            .fill(stroke)
                            .frame(width: 6, height: 6)
                            .position(last)
                        Circle()
                            .stroke(stroke.opacity(0.35), lineWidth: 1)
                            .frame(width: 12, height: 12)
                            .position(last)
                    }
                }
            }
        }
    }

    private func points(in size: CGSize) -> [CGPoint] {
        guard !values.isEmpty else { return [] }
        let maxV = max(values.max() ?? 1, 1)
        let minV = min(values.min() ?? 0, 0)
        let span = max(maxV - minV, 1)
        return values.enumerated().map { index, value in
            let x = values.count == 1
                ? size.width / 2
                : CGFloat(index) / CGFloat(values.count - 1) * max(size.width - 4, 1) + 2
            let y = size.height - 4 - CGFloat((value - minV) / span) * max(size.height - 10, 1)
            return CGPoint(x: x, y: y)
        }
    }
}

private struct WeekBarsChart: View {
    let values: [Double]
    let dim: Color
    let hot: Color

    var body: some View {
        GeometryReader { geo in
            let maxV = max(values.max() ?? 1, 1)
            let gap: CGFloat = 4
            let count = max(values.count, 1)
            let barW = max(3, (geo.size.width - gap * CGFloat(count - 1)) / CGFloat(count))
            HStack(alignment: .bottom, spacing: gap) {
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                        .fill(index == values.count - 1 ? hot : dim)
                        .frame(
                            width: barW,
                            height: max(3, CGFloat(value / maxV) * geo.size.height)
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}

private struct WaveformMarks: View {
    let color: Color
    var barCount: Int = 11

    private let heights: [CGFloat] = [4, 8, 14, 22, 16, 26, 18, 12, 20, 10, 6, 14, 8]

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(0..<min(barCount, heights.count), id: \.self) { i in
                Capsule()
                    .fill(color.opacity(0.45 + Double(i % 5) * 0.1))
                    .frame(width: 2.2, height: heights[i] * 0.55)
            }
        }
    }
}

// MARK: - Home Screen views

struct CheckMoneyWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var systemScheme
    var entry: CheckMoneyEntry

    private var palette: WidgetPalette {
        WidgetPalette.resolve(appearanceRaw: entry.snapshot.appearanceRaw, systemScheme: systemScheme)
    }

    private var lang: String { entry.snapshot.languageCode }
    private var snap: SharedWidgetSnapshot { entry.snapshot }

    var body: some View {
        Group {
            if snap.isLocked {
                lockedLayout
            } else {
                switch family {
                case .systemLarge:
                    largeLayout
                case .systemMedium:
                    mediumLayout
                case .accessoryCircular:
                    accessoryCircular
                case .accessoryRectangular:
                    accessoryRectangular
                case .accessoryInline:
                    accessoryInline
                default:
                    smallLayout
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(for: .widget) {
            switch family {
            case .accessoryCircular, .accessoryRectangular, .accessoryInline:
                Color.clear
            default:
                palette.canvas
            }
        }
    }

    private var lockedLayout: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(WidgetCopy.appName(lang))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(palette.tertiary)
            Text(WidgetCopy.unlock(lang))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.primary)
                .minimumScaleFactor(0.8)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(family == .systemSmall ? 12 : 16)
        .accessibilityLabel(WidgetCopy.unlock(lang))
    }

    // MARK: Small

    @ViewBuilder
    private var smallLayout: some View {
        switch palette.look {
        case .cinema:
            cinemaSmall
        case .paper:
            paperSmall
        }
    }

    private var cinemaSmall: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Text(WidgetCopy.balance(lang))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.tertiary)
                    .textCase(.uppercase)
                    .tracking(0.4)
                Spacer(minLength: 4)
                BudgetRing(
                    progress: snap.budgetProgress,
                    lineWidth: 3,
                    track: palette.track,
                    accent: palette.accent,
                    glow: true
                )
                .frame(width: 36, height: 36)
            }
            heroMoney(size: 24, compact: true)
            HStack(spacing: 6) {
                Text(WidgetCopy.today(lang))
                    .font(.caption2)
                    .foregroundStyle(palette.tertiary)
                spendText(snap.todayExpense, style: .caption)
            }
            HStack(spacing: 8) {
                iconAction(intent: WidgetOpenVoiceIntent(), systemImage: "mic.fill", filled: true)
                iconAction(intent: WidgetOpenTextIntent(), systemImage: "waveform", filled: false)
                Spacer(minLength: 0)
            }
        }
        .padding(2)
    }

    private var paperSmall: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(WidgetCopy.balance(lang))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.tertiary)
                    .textCase(.uppercase)
                    .tracking(0.7)
                Spacer()
                Circle()
                    .fill(palette.accent)
                    .frame(width: 8, height: 8)
            }
            paperGiantAmount(large: false)
                .padding(.top, 6)
            Rectangle()
                .fill(Color.black.opacity(0.12))
                .frame(height: 1)
                .padding(.vertical, 8)
            HStack(spacing: 4) {
                Text(WidgetCopy.todayLower(lang))
                    .font(.caption2)
                    .foregroundStyle(palette.tertiary)
                spendText(snap.todayExpense, style: .caption2, weight: .semibold)
            }
            Spacer(minLength: 4)
            Button(intent: WidgetOpenVoiceIntent()) {
                HStack(spacing: 5) {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 12, weight: .semibold))
                    Text(WidgetCopy.voiceShort(lang))
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(palette.accent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(WidgetCopy.voice(lang))
        }
        .padding(2)
    }

    // MARK: Medium

    @ViewBuilder
    private var mediumLayout: some View {
        switch palette.look {
        case .cinema:
            cinemaMedium
        case .paper:
            paperMedium
        }
    }

    private var cinemaMedium: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(WidgetCopy.balance(lang))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.tertiary)
                    .textCase(.uppercase)
                    .tracking(0.4)
                heroMoney(size: 28, compact: false)
                HStack(spacing: 6) {
                    Text(WidgetCopy.today(lang))
                        .font(.caption2)
                        .foregroundStyle(palette.tertiary)
                    spendText(snap.todayExpense, style: .caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 4) {
                Text(WidgetCopy.lastSevenDays(lang))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.tertiary)
                WidgetSparkline(
                    values: WidgetFormat.paddedDays(snap.recentDailyExpenses, count: 7),
                    stroke: palette.accent
                )
                .frame(height: 54)
                Text("\(WidgetCopy.todayLower(lang)) · \(shortNum(snap.todayExpense))")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.accent)
            }
            .frame(width: 120)
        }
        .padding(2)
    }

    private var paperMedium: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(WidgetCopy.today(lang))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.tertiary)
                    .textCase(.uppercase)
                    .tracking(0.7)
                spendText(snap.todayExpense, weight: .bold, size: 30)
                HStack(spacing: 4) {
                    Text(WidgetCopy.balance(lang))
                        .font(.caption)
                        .foregroundStyle(palette.tertiary)
                    balanceText(size: 14, weight: .semibold)
                }
                categoryDots
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 4) {
                Text(WidgetCopy.week(lang))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.tertiary)
                    .textCase(.uppercase)
                    .tracking(0.7)
                WeekBarsChart(
                    values: WidgetFormat.paddedDays(snap.recentDailyExpenses, count: 7),
                    dim: Color(red: 197 / 255, green: 210 / 255, blue: 208 / 255),
                    hot: palette.accent
                )
                .frame(height: 72)
                spendText(weekTotal, style: .caption, weight: .semibold)
            }
            .frame(width: 118)
        }
        .padding(2)
    }

    // MARK: Large

    @ViewBuilder
    private var largeLayout: some View {
        switch palette.look {
        case .cinema:
            cinemaLarge
        case .paper:
            paperLarge
        }
    }

    private var cinemaLarge: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(WidgetCopy.appName(lang))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.accent)
                    heroMoney(size: 30, compact: false)
                    HStack(spacing: 6) {
                        Text(WidgetCopy.thisMonth(lang))
                            .font(.caption2)
                            .foregroundStyle(palette.tertiary)
                        spendText(snap.monthExpense, style: .caption)
                    }
                }
                Spacer(minLength: 4)
                WidgetSparkline(
                    values: WidgetFormat.paddedDays(snap.recentDailyExpenses, count: 7),
                    stroke: palette.accent
                )
                .frame(width: 100, height: 48)
                .padding(.top, 18)
            }

            recentList(cinema: true)

            Button(intent: WidgetOpenVoiceIntent()) {
                HStack(spacing: 10) {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text(WidgetCopy.voice(lang))
                        .font(.caption.weight(.semibold))
                    Spacer(minLength: 4)
                    WaveformMarks(color: palette.accent, barCount: 13)
                }
                .foregroundStyle(palette.primary)
                .padding(.horizontal, 14)
                .frame(height: 40)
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
            .accessibilityLabel(WidgetCopy.voice(lang))
        }
        .padding(4)
    }

    private var paperLarge: some View {
        ZStack(alignment: .topTrailing) {
            BynText(
                CurrencyAmountFormat.systemSafeSymbol(snap.currencySymbol),
                size: 120,
                weight: .bold
            )
                .foregroundStyle(palette.accent.opacity(0.07))
                .offset(x: 18, y: -20)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 10) {
                Text("\(WidgetCopy.appName(lang)) · \(WidgetCopy.balance(lang).lowercased())")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.tertiary)
                    .textCase(.uppercase)
                    .tracking(0.6)

                paperGiantAmount(large: true)

                HStack(spacing: 16) {
                    metaSpend(title: WidgetCopy.thisMonth(lang).lowercased(), value: snap.monthExpense)
                    metaSpend(title: WidgetCopy.todayLower(lang), value: snap.todayExpense)
                }

                Rectangle()
                    .fill(Color.black.opacity(0.14))
                    .frame(height: 1.5)
                    .padding(.vertical, 2)

                recentList(cinema: false)

                Spacer(minLength: 0)

                Button(intent: WidgetOpenVoiceIntent()) {
                    Text(WidgetCopy.voiceCTA(lang))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(WidgetCopy.voice(lang))
            }
        }
        .padding(4)
    }

    // MARK: Lock Screen (no heavy gradients; accentable / vibrant)

    private var accessoryCircular: some View {
        Button(intent: WidgetOpenVoiceIntent()) {
            ZStack {
                AccessoryWidgetBackground()
                if palette.look == .cinema {
                    BudgetRing(
                        progress: 0.82,
                        lineWidth: 3,
                        track: Color.primary.opacity(0.12),
                        accent: Color.primary.opacity(0.55),
                        glow: false
                    )
                    .padding(3)
                }
                Image(systemName: "mic.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .widgetAccentable()
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(WidgetCopy.voice(lang))
    }

    private var accessoryRectangular: some View {
        Group {
            if palette.look == .paper {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(WidgetCopy.balance(lang))
                            .font(.caption2.weight(.bold))
                            .textCase(.uppercase)
                            .tracking(1.2)
                            .widgetAccentable()
                        Rectangle()
                            .fill(Color.primary.opacity(0.25))
                            .frame(height: 1)
                            .frame(maxWidth: .infinity)
                    }
                    Text(
                        WidgetFormat.balanceLabel(
                            symbol: snap.currencySymbol,
                            value: snap.totalBalance,
                            systemSafe: true
                        )
                    )
                    .font(.headline.weight(.bold).monospacedDigit())
                    .privacySensitive()
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    ProgressView(value: snap.budgetProgress)
                        .tint(.primary)
                    Text("\(WidgetCopy.todayLower(lang)) \(WidgetFormat.spendLabel(symbol: snap.currencySymbol, value: snap.todayExpense, systemSafe: true))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .privacySensitive()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(WidgetCopy.balance(lang))
                        .font(.caption2.weight(.semibold))
                        .widgetAccentable()
                    Text(
                        WidgetFormat.balanceLabel(
                            symbol: snap.currencySymbol,
                            value: snap.totalBalance,
                            systemSafe: true
                        )
                    )
                    .font(.headline.weight(.semibold).monospacedDigit())
                    .privacySensitive()
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    ProgressView(value: snap.budgetProgress)
                        .tint(.primary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityLabel(WidgetCopy.balance(lang))
        .accessibilityValue(
            CurrencyAmountFormat.plainFormat(snap.totalBalance, code: snap.currencyCode)
        )
    }

    private var accessoryInline: some View {
        Text(
            WidgetFormat.balanceLabel(
                symbol: snap.currencySymbol,
                value: snap.totalBalance,
                systemSafe: true
            )
        )
        .font(.caption.weight(.semibold).monospacedDigit())
        .privacySensitive()
        .accessibilityLabel(WidgetCopy.balance(lang))
        .accessibilityValue(
            CurrencyAmountFormat.plainFormat(snap.totalBalance, code: snap.currencyCode)
        )
    }

    // MARK: Pieces

    private var weekTotal: Double {
        WidgetFormat.paddedDays(snap.recentDailyExpenses, count: 7).reduce(0, +)
    }

    private var categoryDots: some View {
        let colors = snap.recentExpenses.map(\.colorHex)
        let fallback = ["C47A4A", "4A7EC4", "4AA87A", "8B6BB5"]
        let hexes = colors.isEmpty ? fallback : Array((colors + fallback).prefix(4))
        return HStack(spacing: 5) {
            ForEach(Array(hexes.enumerated()), id: \.offset) { _, hex in
                Circle()
                    .fill(WidgetFormat.color(hex: hex))
                    .frame(width: 10, height: 10)
            }
        }
    }

    private func paperGiantAmount(large: Bool) -> some View {
        let parts = splitAmount(snap.totalBalance)
        let sym = CurrencyAmountFormat.systemSafeSymbol(snap.currencySymbol)
        return VStack(alignment: .leading, spacing: large ? 2 : 0) {
            if !large {
                Text(sym)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.accent)
            }
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                BynText(parts.int, size: large ? 42 : 34, weight: .bold, monospacedDigit: true)
                if !parts.dec.isEmpty {
                    BynText(parts.dec, size: large ? 24 : 18, weight: .semibold, monospacedDigit: true)
                        .foregroundStyle(palette.secondary)
                }
            }
        }
        .foregroundStyle(palette.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.55)
        .privacySensitive()
        .accessibilityLabel(WidgetCopy.balance(lang))
        .accessibilityValue(CurrencyAmountFormat.plainFormat(snap.totalBalance, code: snap.currencyCode))
    }

    private func heroMoney(size: CGFloat, compact: Bool) -> some View {
        BynText(
            WidgetFormat.balanceLabel(symbol: snap.currencySymbol, value: snap.totalBalance),
            size: size,
            weight: .bold,
            monospacedDigit: true
        )
        .foregroundStyle(palette.primary)
        .lineLimit(1)
        .minimumScaleFactor(compact ? 0.55 : 0.65)
        .privacySensitive()
        .accessibilityLabel(WidgetCopy.balance(lang))
        .accessibilityValue(CurrencyAmountFormat.plainFormat(snap.totalBalance, code: snap.currencyCode))
    }

    private func balanceText(size: CGFloat, weight: Font.Weight) -> some View {
        BynText(
            WidgetFormat.balanceLabel(symbol: snap.currencySymbol, value: snap.totalBalance),
            size: size,
            weight: weight,
            monospacedDigit: true
        )
        .foregroundStyle(palette.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .privacySensitive()
    }

    @ViewBuilder
    private func spendText(
        _ value: Double,
        style: Font.TextStyle = .caption,
        weight: Font.Weight = .medium,
        size: CGFloat? = nil
    ) -> some View {
        Group {
            if let size {
                BynText(
                    WidgetFormat.spendLabel(symbol: snap.currencySymbol, value: value),
                    size: size,
                    weight: weight,
                    monospacedDigit: true
                )
            } else {
                BynText(
                    WidgetFormat.spendLabel(symbol: snap.currencySymbol, value: value),
                    style: style,
                    weight: weight,
                    monospacedDigit: true
                )
            }
        }
        .foregroundStyle(palette.spend)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .privacySensitive()
    }

    private func metaSpend(title: String, value: Double) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(palette.tertiary)
            spendText(value, style: .caption2, weight: .semibold)
        }
    }

    private func recentList(cinema: Bool) -> some View {
        let rows = snap.recentExpenses
        return VStack(alignment: .leading, spacing: cinema ? 8 : 10) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: cinema ? 10 : 10) {
                    if cinema {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(WidgetFormat.color(hex: row.colorHex).opacity(0.18))
                            Image(systemName: row.symbolName)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(WidgetFormat.color(hex: row.colorHex))
                        }
                        .frame(width: 28, height: 28)
                    } else {
                        Circle()
                            .fill(WidgetFormat.color(hex: row.colorHex))
                            .frame(width: 8, height: 8)
                    }
                    Text(row.title)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    BynText(
                        WidgetFormat.spendLabel(symbol: snap.currencySymbol, value: row.amount),
                        style: .caption,
                        weight: .semibold,
                        monospacedDigit: true
                    )
                    .foregroundStyle(palette.spend)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .privacySensitive()
                }
            }
        }
    }

    private func iconAction<I: AppIntent>(intent: I, systemImage: String, filled: Bool) -> some View {
        Button(intent: intent) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.primary)
                .frame(width: 34, height: 34)
                .background {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(filled ? palette.buttonFill : palette.stampFill)
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(
                                    filled ? palette.buttonStroke : Color.white.opacity(0.10),
                                    lineWidth: 1
                                )
                        }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(systemImage == "mic.fill" ? WidgetCopy.voice(lang) : WidgetCopy.text(lang))
    }

    private func shortNum(_ value: Double) -> String {
        if value >= 1000 { return String(format: "%.1fk", value / 1000) }
        if value == floor(value) { return String(Int(value)) }
        return String(format: "%.0f", value.rounded())
    }

    private func splitAmount(_ value: Double) -> (int: String, dec: String) {
        let number = CurrencyAmountFormat.formattedNumber(value)
        if let idx = number.lastIndex(where: { $0 == "," || $0 == "." }) {
            let intPart = String(number[..<idx])
            let decPart = String(number[idx...])
            return (intPart, decPart)
        }
        return (number, "")
    }
}

// MARK: - Widgets

struct CheckMoneyPhoneWidgets: Widget {
    let kind = "CheckMoneyPhoneWidgets"
    private var lang: String { WidgetCopy.preferredLanguage }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CheckMoneyProvider()) { entry in
            CheckMoneyWidgetView(entry: entry)
        }
        .configurationDisplayName("CheckMoney")
        .description(WidgetCopy.homeWidgetDescription(lang))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct CheckMoneyLockMicWidget: Widget {
    let kind = "CheckMoneyLockMicWidget"
    private var lang: String { WidgetCopy.preferredLanguage }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CheckMoneyProvider()) { entry in
            CheckMoneyWidgetView(entry: entry)
                .widgetAccentable()
        }
        .configurationDisplayName(WidgetCopy.voice(lang))
        .description(WidgetCopy.lockMicDescription(lang))
        .supportedFamilies([.accessoryCircular])
    }
}

struct CheckMoneyLockSpendWidget: Widget {
    let kind = "CheckMoneyLockSpendWidget"
    private var lang: String { WidgetCopy.preferredLanguage }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CheckMoneyProvider()) { entry in
            CheckMoneyWidgetView(entry: entry)
                .widgetAccentable()
        }
        .configurationDisplayName(WidgetCopy.balance(lang))
        .description(WidgetCopy.lockBalanceDescription(lang))
        .supportedFamilies([.accessoryRectangular, .accessoryInline])
    }
}

struct CheckMoneyVoiceControl: ControlWidget {
    static let kind = "com.jdemchenko.CheckMoney.voiceControl"
    private var lang: String { WidgetCopy.preferredLanguage }

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: WidgetOpenVoiceIntent()) {
                Label(WidgetCopy.voice(lang), systemImage: "mic.fill")
            }
        }
        .displayName(LocalizedStringResource(stringLiteral: WidgetCopy.voice(lang)))
        .description(LocalizedStringResource(stringLiteral: WidgetCopy.voiceControlDescription(lang)))
    }
}

@main
struct CheckMoneyPhoneWidgetsBundle: WidgetBundle {
    init() {
        BynCurrencySymbol.registerFontIfNeeded()
    }

    var body: some Widget {
        CheckMoneyPhoneWidgets()
        CheckMoneyLockMicWidget()
        CheckMoneyLockSpendWidget()
        CheckMoneyVoiceControl()
        BudgetLimitLiveActivity()
    }
}
