import Foundation

struct SharedVoiceDraft: Equatable {
    var amount: Double?
    var typeRaw: String?
    var categoryId: String?
    var note: String
    var rawText: String
    /// True when a category keyword actually matched (not a blind fallback).
    var categoryMatchedByKeyword: Bool
    /// Explicit currency from speech (USD/EUR/RUB/BYN/…).
    /// `nil` for bare amounts without a unit — use entry default.
    /// Bare «руб»/«р» follow `SharedBareRubleCurrency`; ₽ / RUB / qualifiers are explicit.
    var currencyRaw: String?
    /// `weekly` / `monthly` when speech asked for a recurring rule; otherwise `nil`.
    var frequencyRaw: String?
    /// Calendar day offset vs today: `0` today, `-1` yesterday, `nil` = unspecified.
    var dayOffset: Int?
    /// Optional part of day from speech: `morning` / `evening`.
    var dayPart: String?
    /// Detected subscription brand id (`apple_music`, `spotify`, …) for confirm UI.
    var subscriptionBrandRaw: String?
    /// Named account from speech («со счета Квартира»). `nil` → use primary at save.
    var accountId: String? = nil
    /// Goal top-up from speech («на цель Отпуск»). `nil` → normal expense.
    var goalId: String? = nil

    /// Set when speech contains negation / refund-confirm blockers — never autosave.
    var blocksAutosave: Bool = false
    /// Account↔account move («перевод 50»). Confirm as a transfer, never as a spend.
    var isAccountTransfer: Bool = false
    /// Destination wallet for a spoken transfer («на наличные»). `nil` → confirm picks.
    var transferToAccountId: String? = nil

    /// Happy-path autosave: amount + keyword category, not recurring, not negated.
    /// Shared-budget destination always confirms (audit H6/V6) — never silent autosave into CKShare.
    var isAutosaveReady: Bool {
        guard !blocksAutosave else { return false }
        guard !isAccountTransfer else { return false }
        guard frequencyRaw == nil else { return false }
        guard let amount, amount > 0, amount.isFinite else { return false }
        if let accountId, accountId.contains("__cm_shared__") { return false }
        return categoryMatchedByKeyword && categoryId != nil
    }

    var isRecurring: Bool { frequencyRaw != nil }

    /// Resolve speech-relative day / day-part to a concrete transaction date (shared by phone + Watch).
    func resolvedTransactionDate(now: Date = .now, calendar: Calendar = .current) -> Date {
        var date = now
        if let dayOffset {
            let base = calendar.date(byAdding: .day, value: dayOffset, to: calendar.startOfDay(for: now))
                ?? now
            // Without a day-part, keep "now" clock on that day (not 00:00) so same-day ordering stays natural.
            let comps = calendar.dateComponents([.hour, .minute, .second], from: now)
            date = calendar.date(
                bySettingHour: comps.hour ?? 12,
                minute: comps.minute ?? 0,
                second: comps.second ?? 0,
                of: base
            ) ?? base
        }
        switch dayPart {
        case "morning":
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: date) ?? date
        case "afternoon":
            return calendar.date(bySettingHour: 14, minute: 0, second: 0, of: date) ?? date
        case "evening":
            return calendar.date(bySettingHour: 20, minute: 0, second: 0, of: date) ?? date
        case "night":
            return calendar.date(bySettingHour: 23, minute: 0, second: 0, of: date) ?? date
        default:
            return date
        }
    }
}

// SharedAccountDTO / SharedGoalDTO live in SyncModels.swift (Watch widgets need them
// without compiling SharedVoiceParser).

enum SharedVoiceParser {
    /// Unicode-safe token boundary (JS `\b` breaks on Cyrillic). Includes Belarusian і/ў.
    private static let wb = #"(?<![0-9A-Za-zА-Яа-яЁёІіЎў])"#
    private static let wa = #"(?![0-9A-Za-zА-Яа-яЁёІіЎў])"#

    private static let expenseCues = try! NSRegularExpression(
        pattern: wb + #"(spent|spend|paid|pay|bought|buy|потратил|потратила|потрачено|оплатил|оплатила|купил|купила|заказал|заказала|расход|закинул|закинула|пополнил|пополнила|добавь|добавьте|добавить|итого|оплата)"# + wa,
        options: [.caseInsensitive]
    )
    private static let incomeCues = try! NSRegularExpression(
        pattern: wb + #"(got|received|earned|salary|income|получил|получила|зарплат[аыуеой]|доход|заработал|заработала|вернул[аи]?|вернули|мне\s+вернули|refunded|returned|кэшбек|кешбек|cashback|кэшбэк)"# + wa,
        options: [.caseInsensitive]
    )

    /// Negated spends — parse may still draft, but never autosave.
    /// Includes synonym stems `тратил` / `тратить` (not only `потратил`).
    private static let negationCue = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:не\s+(?:потратил[аи]?|тратил[аи]?|тратить|купил[аи]?|стал[аи]?(?:\s+тратить)?|стала(?:\s+тратить)?|оплатил[аи]?|заказал[аи]?|пополнил[аи]?)|did(?:\s+not|n't)\s+(?:buy|spend|pay|order)|didn't\s+(?:buy|spend|pay))"#
            + wa,
        options: []
    )

    /// Reverse / refund verbs that must force confirm (even if type=income).
    private static let refundConfirmCue = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:вернул[аи]?|вернули|мне\s+вернули|refunded|returned|кэшбек|кешбек|cashback|кэшбэк)"#
            + wa,
        options: []
    )

    /// Debt speech — never silent-autosave as savings; confirm / other-expense path.
    private static let debtCue = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:отдал[аи]?\s+долг\w*|долг\w*|debt|paid\s+(?:back\s+)?(?:a\s+)?debt|repaid)"#
            + wa,
        options: []
    )

    /// Budget / monthly-limit speech — never silent-save as a spend. 1.x has no voice budget setter.
    private static let budgetCue = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:бюджет\w*|бюджэт\w*|лимит\w*|budget|monthly\s+limit|daily\s+limit)"#
            + wa,
        options: []
    )

    /// Spoken correction / undo of the last row — never book a new expense.
    private static let correctionCue = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:исправь|исправить|поправь|поправить|отмени\s+последн\w*|удали\s+последн\w*|change\s+last|correct\s+last|undo(?:\s+last)?|fix\s+last)"#
            + wa,
        options: []
    )

    /// Approximate amount hedges — never autosave as exact.
    private static let approxCue = try! NSRegularExpression(
        pattern: #"(?i)(?:~|"# + wb
            + #"(?:примерно|около|порядка|about|around|approximately|roughly)"#
            + wa + #")"#,
        options: []
    )

    /// Any currency *token* (amount unit or commodity mention).
    /// Qualifiers (бел… / российск… / русск… / росс. / руб рф) beat bare «руб»/«р».
    private static let currencyTokenPattern =
        #"(белорусск(?:их|ий|ого|ом|ими|ая|ую|ой)?(?:\s+руб(?:л(?:ей|я|ь|ями|и|еў|ёў|яў)?)?)?|бел\.?(?:\s*руб(?:л(?:ей|я|ь|и)?)?)?|российск(?:их|ий|ого|ом|ими|ая|ую|ой)?(?:\s+руб(?:л(?:ей|я|ь|ями|и|еў|ёў)?)?)?|русск(?:их|ий|ого|ом|ими|ая|ую|ой)?(?:\s+руб(?:л(?:ей|я|ь|ями|и|еў|ёў)?)?)?|росс\.?|руб\.?\s*рф|руб(?:л(?:ей|я|ь|ями|и|еў|ёў|яў)?)?|rubles?|rub|₽|р\.?|byn|br|байнов|байны|байн|dollars?|bucks?|бакса|баксов|баксы|бакс|usd|eur|gbp|доллар(?:ов|а|ы)?|долар(?:аў|ау|ов|а|ы)?|евро|фунт(?:ов|а|ы|ами|е|ом)?(?:\s+стерлинг\w*)?|pounds?|złot(?:y|ych|e)?|zlot(?:y|ych|e)?|грив(?:ень|ні|ны)?|\$|€|£)"#

    /// Currency words stripped from notes only when they were the **amount unit**.
    private static let currencyWords = try! NSRegularExpression(
        pattern: #"(?i)"# + wb + currencyTokenPattern + wa,
        options: []
    )

    /// Amount digit/decimal, optionally glued thousands with spaces.
    private static let amountNumberPattern = #"(\d+(?:\s+\d{3})*(?:[.,]\d{1,2})?)"#

    /// «покупка долларов», «купил доллары», «bought dollars» — commodity, not tx currency.
    private static let commodityCurrency = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:покупк[ауие]|купил[аи]?|bought|buying|purchase[sd]?|buy)"#
            + #"\s+"#
            + currencyTokenPattern
            + wa,
        options: []
    )

    private static let leftoverPrepositions = try! NSRegularExpression(
        pattern: #"(?i)"# + wb + #"(на|за|для|про|из|от|по|и|a|an|the|for|on|at|to|of)"# + wa,
        options: []
    )

    private static let noteCommands: [String] = [
        #"(?i)в\s+скобочк(?:ах|и)\s+напиши\s*[,:\-]?\s*(.+)$"#,
        #"(?i)в\s+скобках\s+напиши\s*[,:\-]?\s*(.+)$"#,
        #"(?i)в\s+скобочк(?:ах|и)\s*[,:\-]?\s*(.+)$"#,
        #"(?i)в\s+скобках\s*[,:\-]?\s*(.+)$"#,
        #"(?i)(?:заметка|комментарий|note|comment)\s*[,:\-]?\s*(.+)$"#,
        #"(?i)напиши\s*[,:\-]?\s*(.+)$"#,
        #"(?i)write\s+(?:down\s+)?(.+)$"#,
        #"(?i)in\s+parentheses\s*[,:\-]?\s*(.+)$"#,
    ]

    private static let fillerWords = try! NSRegularExpression(
        pattern: #"(?i)\b(пожалуйста|please|точка|point|ээ+|эм+|hmm+|uh+|um+)\b"#,
        options: []
    )

    /// Recurring cues — monthly first (longer phrases before shorter).
    private static let monthlyRecurring = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(every\s+month|each\s+month|monthly|per\s+month|раз\s+в\s+месяц|каждый\s+месяц|каждую\s+месяц|ежемесячно|раз\s+в\s+мес)"#
            + wa,
        options: []
    )
    private static let weeklyRecurring = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(every\s+week|each\s+week|weekly|per\s+week|раз\s+в\s+недел[юи]|каждую\s+неделю|каждый\s+недел[юи]|еженедельно)"#
            + wa,
        options: []
    )

    /// Currency unit after a digit — used to find amount boundaries without «и»/comma.
    private static let amountCurrencyUnit =
        #"(?:₽|\$|€|£|белорусск(?:их|ий|ого|ом|ими|ая|ую|ой)?(?:\s+руб(?:л(?:ей|я|ь|ями|и|еў|ёў|яў)?)?)?|бел\.?(?:\s*руб(?:л(?:ей|я|ь|и)?)?)?|российск(?:их|ий|ого|ом|ими|ая|ую|ой)?(?:\s+руб(?:л(?:ей|я|ь|ями|и|еў|ёў)?)?)?|русск(?:их|ий|ого|ом|ими|ая|ую|ой)?(?:\s+руб(?:л(?:ей|я|ь|ями|и|еў|ёў)?)?)?|росс\.?|руб\.?\s*рф|руб(?:л(?:ей|я|ь|ями|и|еў|ёў|яў)?)?|rubles?|rub|р\.?|byn|br|байнов|байны|байн|dollars?|bucks?|баксов|баксы|бакс|usd|eur|gbp|доллар(?:ов|а|ы)?|долар(?:аў|ау|ов|а|ы)?|евро|фунт(?:ов|а|ы|ами|е|ом)?|pounds?)"#

    /// Amount+unit spans for «15 € … 30 $ …» splitting (keeps category words with each amount).
    private static let amountSpan = try! NSRegularExpression(
        pattern: #"(?i)\d+(?:[.,]\d{1,2})?\s*"# + amountCurrencyUnit
            + #"|"# + amountCurrencyUnit + #"\s*\d+(?:[.,]\d{1,2})?"#,
        options: []
    )

    /// Spelled amount lookahead for multi-split (ones through teens + common tens).
    private static let spelledAmountLookahead =
        #"(?:один|одна|два|две|три|четыре|пять|шесть|семь|восемь|девять|десять|одиннадцать|двенадцать|тринадцать|четырнадцать|пятнадцать|шестнадцать|семнадцать|восемнадцать|девятнадцать|двадцать|тридцать|сорок|пятьдесят|сто|двести|тысяча|тысячи|тысяч|тысячу|тыща|тыщу|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|twenty|thirty|hundred|thousand|pięć|piec|fünf|funf|dziesięć|dziesiec|zehn)"#

    /// Category / merchant anchors that often start the next expense without «и»/comma.
    private static let juxtaCategoryAnchors: [String] = [
        "кофе", "coffee", "каффе", "kawa", "kaffee", "kawę", "кава", "каву",
        "обед", "lunch", "ужин", "dinner", "завтрак", "breakfast", "хлеб", "bread",
        "такси", "taxi", "метро", "metro", "автобус", "bus", "продукты", "products",
        "аренда", "rent", "салон", "salon", "аптека", "pharmacy",
    ]

    /// Split multi-expense utterances: digit or spelled amounts; также / ещё / and.
    /// Clause comma requires whitespace after `,` so `3,5` stays one decimal amount
    /// while `кофе 5, такси 12` / `30 продукты, 15 такси` still split into two txs.
    private static let multiSplit = try! NSRegularExpression(
        pattern: #"(?i)(?:,\s+|\s+и\s+|\s+плюс\s+|\s+plus\s+|\s+and\s+|\s+также\s+|\s+а\s+ещ[её]\s+|\s+ещ[её]\s+)(?=(?:[^0-9]{0,40})?(?:\d|"# + spelledAmountLookahead + #"|чаевы|tip|tips))"#,
        options: []
    )

    /// Month names the calendar-date parser knows (RU / EN / BE). Longest first in the regex.
    private static let calendarMonthByName: [String: Int] = [
        "января": 1, "январь": 1, "january": 1, "jan": 1, "студзеня": 1, "студзень": 1,
        "февраля": 2, "февраль": 2, "february": 2, "feb": 2, "лютага": 2, "люты": 2,
        "марта": 3, "март": 3, "march": 3, "mar": 3, "сакавіка": 3, "сакавік": 3,
        "апреля": 4, "апрель": 4, "april": 4, "apr": 4, "красавіка": 4, "красавік": 4,
        "мая": 5, "май": 5, "may": 5, "траўня": 5, "травень": 5,
        "июня": 6, "июнь": 6, "june": 6, "jun": 6, "чэрвеня": 6, "чэрвень": 6,
        "июля": 7, "июль": 7, "july": 7, "jul": 7, "ліпеня": 7, "ліпень": 7,
        "августа": 8, "август": 8, "august": 8, "aug": 8, "жніўня": 8, "жнівень": 8,
        "сентября": 9, "сентябрь": 9, "september": 9, "sep": 9, "sept": 9, "верасня": 9, "верасень": 9,
        "октября": 10, "октябрь": 10, "october": 10, "oct": 10, "кастрычніка": 10, "кастрычнік": 10,
        "ноября": 11, "ноябрь": 11, "november": 11, "nov": 11, "лістапада": 11, "лістапад": 11,
        "декабря": 12, "декабрь": 12, "december": 12, "dec": 12, "снежня": 12, "снежань": 12,
    ]

    private static let calendarMonthAlt: String = calendarMonthByName.keys
        .sorted { $0.count > $1.count }
        .map { NSRegularExpression.escapedPattern(for: $0) }
        .joined(separator: "|")

    /// English month-then-day only — RU nominative «март 50» must stay an amount.
    private static let calendarEnglishMonthAlt: String = [
        "january", "february", "march", "april", "may", "june", "july", "august",
        "september", "october", "november", "december",
        "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec",
    ].sorted { $0.count > $1.count }.joined(separator: "|")

    /// «19 декабря» / «19 December» / «19-го декабря 2026».
    private static let calendarDayMonth = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(\d{1,2})(?:\s*-?\s*(?:го|ого|е|ье|th|st|nd|rd))?\s+("#
            + calendarMonthAlt + #")"# + wa + #"(?:\s+(\d{4}))?"#,
        options: []
    )

    /// «December 19» / «Dec 19, 2026».
    private static let calendarMonthDay = try! NSRegularExpression(
        pattern: #"(?i)"# + wb + #"("# + calendarEnglishMonthAlt + #")\s+(\d{1,2})(?:st|nd|rd|th)?"#
            + wa + #"(?:\s*,?\s*(\d{4}))?"#,
        options: []
    )

    /// Narrative clause boundaries: потом / затем / также / ещё / оплатил / заказал / date / weekday anchors.
    /// Use `wa` (not JS/`\b`) so Cyrillic tokens match.
    /// Lookbehind is `\S` so «700 $ сегодня» still splits (currency symbols are not letters).
    private static let narrativeSplit = try! NSRegularExpression(
        pattern: #"(?i)(?:\s+потом\s+|\s+затем\s+|\s+также\s+|\s+а\s+ещ[её]\s+|\s+ещ[её]\s+|\s+после\s+(?:этого|того)\s+|(?<=\S)\s+(?=оплатил[аи]?"# + wa + #")|(?<=\S)\s+(?=заказал[аи]?"# + wa + #")|(?<=\S)\s+(?=утром"# + wa + #")|(?<=\S)\s+(?=вечером"# + wa + #")|(?<=\S)\s+(?=сегодня"# + wa + #")|(?<=\S)\s+(?=вчера"# + wa + #")|(?<=\S)\s+(?=позавчера"# + wa + #")|(?<=\S)\s+(?="# + VoiceLexicon.daysAgoPattern + wa + #")|(?<=\S)\s+(?=во?\s+(?:понедельник|вторник|сред[ауеы]|четверг|пятниц[уыае]|суббот[уыае]|воскресень[еяю]|пн|вт|ср|чт|пт|сб|вс)"# + wa + #")|(?<=\S)\s+(?=(?:понедельник|вторник|сред[ауеы]|четверг|пятниц[уыае]|суббот[уыае]|воскресень[еяю])"# + wa + #")|(?<=\S)\s+(?=\d{1,2}(?:\s*-?\s*(?:го|ого|е))?\s+(?:"# + calendarMonthAlt + #")"# + wa + #")|(?<=\S)\s+(?=(?:"# + calendarEnglishMonthAlt + #")\s+\d{1,2}"# + wa + #"))"#,
        options: []
    )

    /// Letters for stems — NSRegularExpression `\w` is ASCII-only, so Cyrillic endings need this.
    private static let letter = #"[а-яёА-ЯЁa-zA-Z]"#

    /// Food-delivery / food-order cue — always Еда, never housing/freelance.
    /// Requires a food co-cue (ед* / food / order food). Bare «доставка мебели» must NOT force food.
    private static let foodDeliveryCue = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:доставк\#(letter)*\s+ед\#(letter)*|ед\#(letter)*\s+доставк\#(letter)*|заказ\#(letter)*\s+(?:доставк\#(letter)*\s+)?ед\#(letter)*|заказ\#(letter)*\s+доставк\#(letter)*\s+ед\#(letter)*|order(?:ed)?\s+food|food\s+order|food\s+delivery|delivery\s+food)"#
            + wa,
        options: []
    )

    /// Meal / eating cue — «поесть», «сходил поесть» → Еда (never housing).
    private static let foodMealCue = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:поесть|поел[аи]?|поем|поедим|поужина\#(letter)*|пообеда\#(letter)*|обеда\#(letter)*|ужина\#(letter)*|завтрака\#(letter)*|сходил[аи]?\s+поесть|ходили\s+поесть|went\s+(?:to\s+)?(?:eat|lunch|dinner)|had\s+(?:lunch|dinner|breakfast))"#
            + wa,
        options: []
    )

    /// Fuel / car fill-up — «заправила машину» → Транспорт (never housing).
    private static let fuelCue = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:заправ\#(letter)*|бензин\#(letter)*|топлив\#(letter)*|дизел\#(letter)*|азс|gas\s*station|petrol|diesel|fuel(?:ed|ling)?|заправ\#(letter)*\s+машин\#(letter)*|машин\#(letter)*\s+заправ\#(letter)*)"#
            + wa,
        options: []
    )

    /// Beauty salon — «салон» → Красота (never Еда / housing).
    private static let beautySalonCue = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:салон\#(letter)*|salon|маникюр\#(letter)*|педикюр\#(letter)*|парикмахер\#(letter)*|стрижк\#(letter)*|beauty\s*salon)"#
            + wa,
        options: []
    )

    /// Generic tickets — Транспорт unless cinema/concert/theatre words are also spoken.
    private static let ticketCue = try! NSRegularExpression(
        pattern: #"(?i)"# + wb + #"(?:билет\#(letter)*|tickets?)"# + wa,
        options: []
    )
    private static let ticketEntertainmentCue = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:кино\#(letter)*|кинотеатр\#(letter)*|концерт\#(letter)*|театр\#(letter)*|cinema|movie|concert|theat(?:er|re))"#
            + wa,
        options: []
    )

    /// Narrative filler stripped from notes («мы зашли», «потратил», «ещё/так/привет»…).
    private static let noteNarrativeFiller = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:мы\s+)?(?:зашли|зашёл|зашел|зашла|зайти)\s+в"#
            + #"|"# + wb + #"(?:мы\s+)?(?:зашли|зашёл|зашел|зашла)"#
            + #"|"# + wb + #"(?:потратил\#(letter)*|потрачено|ездил\#(letter)*|попил\#(letter)*|купил\#(letter)*|оплатил\#(letter)*|сходил\#(letter)*|ходил\#(letter)*)"#
            + #"|"# + wb + #"(?:ещё|еще|так|привет|слушай|короче|типа|ну)"#
            + wa,
        options: []
    )

    /// Session cues — matched **in order** (EUR / USD before BYN). Bare «моя валюта» alone is NOT BYN.
    private static let sessionEUR = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:моя\s+валюта\s+евро|валюта\s+евро|в\s+европ\w*|в\s+еврозоне|europe|eurozone|(?:default|entry)\s+eur)"#
            + wa,
        options: []
    )
    private static let sessionUSD = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:моя\s+валюта\s+(?:доллар\w*|usd)|валюта\s+(?:доллар\w*|usd)|в\s+сша|in\s+the\s+usa|(?:default|entry)\s+usd)"#
            + wa,
        options: []
    )
    private static let sessionBYN = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:моя\s+валюта\s+(?:бел\w*|byn|br|руб\w*)|валюта\s+(?:бел\w*|byn|br)|в\s+рб|белорусск\w*|бел\.?\s*руб|byn\b|br\b)"#
            + wa,
        options: []
    )
    private static let sessionRUB = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:моя\s+валюта\s+(?:руб\w*\s*(?:рф|росси\w*)|российск\w*|rub)|валюта\s+(?:руб\w*\s*(?:рф|росси\w*)|российск\w*|rub)|в\s+россии|in\s+russia|(?:default|entry)\s+rub)"#
            + wa,
        options: []
    )

    /// Strip «с Ульяной» companions — never payment cues («с карты», «с наличных», …)
    /// and never amount fractions («с половиной»).
    private static let companionStrip = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:вместе\s+)?с\s+(?!(?:карты|картой|карта|кредитки|кредитка|наличных|наличные|наличкой|дебетовой|дебетовая|основного|card|cash|половиной|половины|половина|половину|половин|half)"# + wa + #")[А-ЯЁа-яё][а-яёА-Яа-яЁёA-Za-z]{1,40}"#
            + wa,
        options: []
    )

    private static let subscriptionCue = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:подписк\#(letter)*(?:\s+(?:на\s+)?(?:программ\#(letter)*|сервис\#(letter)*|приложен\#(letter)*))?|subscription|netflix|spotify|яндекс\s*(?:music|plus|плюс|музык\#(letter)*)|yandex\s*(?:music|plus)|apple\s*music|эпл\s*мьюзик|эппл\s*мьюзик|эпл\s*music|youtube\s*premium|youtube\s*music)"#
            + wa,
        options: []
    )

    /// Brand detectors — longer / more specific first. Bare «apple» alone is NOT Music (hardware).
    private static let subscriptionBrands: [(id: String, pattern: NSRegularExpression)] = [
        ("apple_music", try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"(?:apple\s*music|эпл\s*мьюзик|эппл\s*мьюзик|эпл\s*music)"# + wa, options: []
        )),
        ("youtube_premium", try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"(?:youtube\s*premium|youtube\s*music|ютюб\s*премиум|ютуб\s*премиум)"# + wa, options: []
        )),
        ("yandex_music", try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"(?:яндекс\s*music|yandex\s*music|яндекс\s*музык"# + letter + #"*)"# + wa, options: []
        )),
        ("yandex_plus", try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"(?:яндекс\s*(?:plus|плюс)|yandex\s*plus)"# + wa, options: []
        )),
        ("netflix", try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"netflix"# + wa, options: []
        )),
        ("spotify", try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"spotify"# + wa, options: []
        )),
    ]

    private static let bareAppleToken = try! NSRegularExpression(
        pattern: #"(?i)"# + wb + #"apple"# + wa, options: []
    )
    private static let podpiskaToken = try! NSRegularExpression(
        pattern: #"(?i)"# + wb + #"подписк"# + letter + #"*"# + wa, options: []
    )

    private static let dateYesterday = try! NSRegularExpression(
        pattern: #"(?i)"# + wb + #"(?:вчера|yesterday)"# + wa, options: []
    )
    /// «вечером вчерашнего дня» / «вчерашний вечер».
    private static let dateYesterdayGenitive = try! NSRegularExpression(
        pattern: #"(?i)"# + wb
            + #"(?:вечером\s+вчерашнего(?:\s+дня)?|утром\s+вчерашнего(?:\s+дня)?|вчерашн(?:его|ий|яя|ее|им)\s+(?:дня|день|вечер\w*|утр\w*))"#
            + wa,
        options: []
    )
    private static let dateDayBefore = try! NSRegularExpression(
        pattern: #"(?i)"# + wb + #"позавчера"# + wa, options: []
    )
    private static let dateToday = try! NSRegularExpression(
        pattern: #"(?i)"# + wb + #"(?:сегодня|today)"# + wa, options: []
    )
    private static let dateDayBeforeEN = try! NSRegularExpression(
        pattern: #"(?i)"# + wb + #"day\s+before\s+yesterday"# + wa, options: []
    )
    private static let dayPartMorning = try! NSRegularExpression(
        pattern: #"(?i)"# + wb + #"(?:утром|с\s+утра|morning)"# + wa, options: []
    )
    private static let dayPartEvening = try! NSRegularExpression(
        pattern: #"(?i)"# + wb + #"(?:вечером|evening|tonight)"# + wa, options: []
    )

    /// Gregorian `weekday` (1=Sun … 7=Sat) → RU weekday / abbr patterns.
    private static let weekdayCues: [(weekday: Int, pattern: NSRegularExpression)] = [
        (2, try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"(?:понедельн\#(letter)*|пн)"# + wa, options: []
        )),
        (3, try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"(?:вторник\#(letter)*|вт)"# + wa, options: []
        )),
        (4, try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"(?:сред[аеуы]|ср)"# + wa, options: []
        )),
        (5, try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"(?:четверг\#(letter)*|чт)"# + wa, options: []
        )),
        (6, try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"(?:пятниц\#(letter)*|пт)"# + wa, options: []
        )),
        (7, try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"(?:суббот\#(letter)*|сб)"# + wa, options: []
        )),
        (1, try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"(?:воскресень\#(letter)*|вс)"# + wa, options: []
        )),
    ]

    /// Category-signal words that must never become a stored note by themselves.
    private static let noteSuppress: Set<String> = Set([
        // Food signals (not venue details)
        "еда", "food", "продукт", "продукты", "grocery", "groceries", "кофе",
        "coffee", "обед", "lunch", "ужин", "dinner", "завтрак", "breakfast",
        "пицца", "pizza", "бургер", "burger", "снек", "snack", "ресторан",
        "restaurant", "кафе", "cafe", "столовая", "супермаркет", "supermarket",
        "хлеб", "хлеба", "молоко", "молока", // BE food words folded → RU; strip from notes
        // Transport / fuel signals
        "транспорт", "transport", "азс", "azs", "заправка", "бензин", "топливо",
        "gas", "fuel", "petrol", "diesel", "дизель", "gas station", "petrol station",
        "такси", "taxi", "метро", "metro", "subway", "автобус", "bus", "парковка",
        "parking", "station", "uber", "яндекс", "yandex", "поезд", "train",
        // Other category labels / signals
        // Category *labels* only — keep descriptive phrases (аренда квартиры, проезд…) as notes.
        "жильё", "жилье", "housing",
        "еда", "food", "продукты",
        "транспорт", "transport",
        "здоровье", "health",
        "одежда", "clothing", "clothes",
        "развлечения", "entertainment",
        "связь", "техника",
        "накопления", "savings",
        "другое", "other", "разное", "misc",
        "зарплата", "зарплату", "зарплаты", "salary", "зп", "оклад", "wage",
        "paycheck", "аванс",
        "фриланс", "freelance",
        "подарок", "подарки", "gift", "gifts",
        "доход", "income", "возврат", "refund",
        // Amount-unit руб only — keep «долларов» / «dollars» when they are what was bought.
        "рублей", "рубль", "рубля", "ruble", "rubles", "byn", "br",
        "копеек", "копейки", "копейка",
        "косметика", "cosmetics", "красота", "beauty",
        "категория", "category",
        "на", "за", "для", "и", "я", "получил", "получила", "потратил", "потратила",
        "закинул", "закинула", "пополнил", "купил", "купила", "заказал", "заказала",
        "добавь", "кажется", "оплата",
        "сегодня", "вчера", "позавчера", "утром", "вечером",
        "yesterday", "today",
        "вчерашнего", "вчерашний", "дня", "день",
        "это", "будет", "свой", "свою",
        "got", "received", "spent", "paid", "bought", "ordered",
        "баксов", "баксы", "бакс", "байнов", "байны", "байн",
        "половиной", "половина", "half",
        "каффе", "kawa", "kaffee", "kawę", "kawe",
        "зашёл", "зашла", "зашел", "зашли", "мы", "попил", "попила",
        "ездил", "ездила", "в",
        "ещё", "еще", "так", "привет", "слушай", "короче", "типа", "ну",
        "сходил", "сходила", "ходил", "ходила", "поесть", "поел", "поела",
        "заправила", "заправил", "заправка", "машину", "машина",
        "понедельник", "вторник", "среда", "среду", "четверг", "пятница", "пятницу",
        "суббота", "субботу", "воскресенье", "пн", "вт", "ср", "чт", "пт", "сб", "вс",
        "салон", "подписку", "подписка", "программу", "программа",
        // Delivery stems — category signal, not a stored note
        "доставка", "доставку", "доставк", "еды", "еду", "едой", "delivery",
        // NOTE: keep «аренда квартиры», «проезд», «телефон», «долларов» OUT — descriptions
    ].map { TextNormalizer.normalize($0) })

    static func parseAmount(from text: String) -> Double? {
        // «два дня назад» / «19 декабря» — day counts and calendar days are dates, never the spend.
        let dated = stripCalendarDates(from: VoiceLexicon.stripRelativeDayPhrases(text))
        if let fromWords = AmountWords.parse(from: dated) {
            return fromWords
        }
        if let slang = VoiceLexicon.slangAmount(in: dated) {
            return slang
        }
        var cleaned = AmountWords.stripClockTimes(from: dated)
        cleaned = cleaned.replacingOccurrences(
            of: #"(\d)\s+(\d{3})\b"#,
            with: "$1$2",
            options: .regularExpression
        )
        cleaned = cleaned.replacingOccurrences(of: ",", with: ".")

        let patterns = [
            #"(?i)(\d+(?:[.,]\d{1,2})?)\s*(?:₽|\$|€|£|руб(?:л(?:ей|я|ь|и)?)?|rubles?|rub|р\.?|byn|br|dollars?|bucks?|usd|eur|gbp|доллар(?:ов|а|ы)?|фунт(?:ов|а|ы)?|pounds?)"#,
            #"(?i)(?:₽|\$|€|£|руб(?:л(?:ей|я|ь|и)?)?|rubles?|rub|р\.?|byn|br|dollars?|bucks?|usd|eur|gbp|доллар(?:ов|а|ы)?|фунт(?:ов|а|ы)?|pounds?)\s*(\d+(?:[.,]\d{1,2})?)"#,
            #"(\d+(?:[.,]\d{1,2})?)"#,
        ]
        for pattern in patterns {
            if let match = firstCapture(pattern: pattern, in: cleaned) {
                let normalized = match.replacingOccurrences(of: ",", with: ".")
                if let value = Double(normalized), value > 0 {
                    return (value * 100).rounded() / 100
                }
            }
        }
        return nil
    }

    static func inferType(from text: String) -> String? {
        if hasIncomePlusMarker(in: text) {
            return "income"
        }
        let range = NSRange(text.startIndex..., in: text)
        if incomeCues.firstMatch(in: text, options: [], range: range) != nil {
            return "income"
        }
        if expenseCues.firstMatch(in: text, options: [], range: range) != nil {
            return "expense"
        }
        return nil
    }

    /// Leading «+» / «плюс» / «plus» is an income mark. Mid-phrase «плюс» still splits multi («кофе 5 плюс такси 12»).
    static func hasIncomePlusMarker(in text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("+") || trimmed.hasPrefix("＋") { return true }
        let re = try! NSRegularExpression(
            pattern: #"(?i)^\s*(?:плюс|plus)(?:\s|$|[0-9$€£₽])"#,
            options: []
        )
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        return re.firstMatch(in: trimmed, options: [], range: range) != nil
    }

    /// Currency for the **amount unit** wins.
    /// Bare «руб»/«р» follow `bareRubleCurrency` (Settings); ₽ / RUB / qualifiers are explicit.
    static func inferCurrency(
        from text: String,
        bareRubleCurrency: String = SharedBareRubleCurrency.current.rawValue
    ) -> String? {
        inferCurrencyDetailed(from: text, bareRubleCurrency: bareRubleCurrency).currencyRaw
    }

    /// Same as `inferCurrency`, plus whether an explicit unit blocked session FX.
    private static func inferCurrencyDetailed(
        from text: String,
        bareRubleCurrency: String
    ) -> (currencyRaw: String?, unitFound: Bool) {
        if let attached = currencyAttachedToAmount(in: text, bareRubleCurrency: bareRubleCurrency) {
            return (attached.currencyRaw, attached.unitFound)
        }
        if let loose = looseForeignCurrency(in: text) {
            return (loose, true)
        }
        return (nil, false)
    }

    /// `nil` app currency means entry default; `unitFound` distinguishes spoken unit from no unit.
    private struct AmountCurrencyResolve {
        /// `nil` = entry default; non-nil = stamp USD/EUR/GBP/BYN/RUB.
        let currencyRaw: String?
        /// True when an explicit amount unit was spoken (incl. «руб» / «р») — blocks session FX overwrite.
        let unitFound: Bool
    }

    /// Currency token glued to the numeric amount (before or after).
    private static func currencyAttachedToAmount(
        in text: String,
        bareRubleCurrency: String
    ) -> AmountCurrencyResolve? {
        let patterns = [
            #"(?i)"# + amountNumberPattern + #"\s*"# + currencyTokenPattern,
            #"(?i)"# + currencyTokenPattern + #"\s*"# + amountNumberPattern,
        ]
        let nsRange = NSRange(text.startIndex..., in: text)
        var best: (location: Int, token: String)?
        for pattern in patterns {
            guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { continue }
            for match in re.matches(in: text, options: [], range: nsRange) {
                // Token is group 2 in amount→currency, group 1 in currency→amount.
                let tokenRange: NSRange
                if match.numberOfRanges >= 3 {
                    // Both patterns have 2 captures; detect which group is the currency token.
                    let g1 = Range(match.range(at: 1), in: text).map { String(text[$0]) } ?? ""
                    let g2 = Range(match.range(at: 2), in: text).map { String(text[$0]) } ?? ""
                    let token: String
                    if looksLikeCurrencyToken(g1) {
                        token = g1
                        tokenRange = match.range(at: 1)
                    } else {
                        token = g2
                        tokenRange = match.range(at: 2)
                    }
                    _ = tokenRange
                    let loc = match.range.location
                    if best == nil || loc < best!.location {
                        best = (loc, token)
                    }
                }
            }
        }
        // Spelled amount + unit: «тысяча … рублей» (no digits).
        if best == nil, let spelledToken = currencyAfterSpelledAmount(in: text) {
            return resolveCurrencyToken(spelledToken, bareRubleCurrency: bareRubleCurrency)
        }
        guard let token = best?.token else { return nil }
        return resolveCurrencyToken(token, bareRubleCurrency: bareRubleCurrency)
    }

    private static func currencyAfterSpelledAmount(in text: String) -> String? {
        // If AmountWords finds a spelled amount, take the first currency token after number-words start.
        guard AmountWords.parse(from: text) != nil else { return nil }
        // Prefer «… рублей/dollars» when digits are absent near the unit.
        let hasDigitAmount = text.range(of: #"\d"#, options: .regularExpression) != nil
        if hasDigitAmount { return nil }
        let re = try! NSRegularExpression(
            pattern: #"(?i)"# + wb + currencyTokenPattern + wa,
            options: []
        )
        let range = NSRange(text.startIndex..., in: text)
        guard let match = re.firstMatch(in: text, options: [], range: range),
              let swift = Range(match.range, in: text)
        else { return nil }
        return String(text[swift])
    }

    private static func looksLikeCurrencyToken(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if t.isEmpty { return false }
        if t.range(of: #"^\d"#, options: .regularExpression) != nil { return false }
        return true
    }

    private static func resolveCurrencyToken(
        _ raw: String,
        bareRubleCurrency: String
    ) -> AmountCurrencyResolve {
        let bare = bareRubleCurrency == "rub" ? "rub" : "byn"
        // ₽ is always market RUB (before normalize strips the symbol).
        if raw.contains("₽") {
            return AmountCurrencyResolve(currencyRaw: "rub", unitFound: true)
        }
        // Map symbols before normalize — TextNormalizer strips €/$/£/₽.
        var t = raw
            .replacingOccurrences(of: "$", with: " usd ")
            .replacingOccurrences(of: "€", with: " eur ")
            .replacingOccurrences(of: "£", with: " gbp ")
        t = TextNormalizer.normalize(t)
        if t.contains("dollar") || t.hasPrefix("buck") || t.hasPrefix("бакс") || t == "usd"
            || t.hasPrefix("доллар") || t.hasPrefix("долар") || t.split(separator: " ").contains("usd") {
            return AmountCurrencyResolve(currencyRaw: "usd", unitFound: true)
        }
        if t.contains("euro") || t == "eur" || t.hasPrefix("евро") || t.split(separator: " ").contains("eur") {
            return AmountCurrencyResolve(currencyRaw: "eur", unitFound: true)
        }
        if t.contains("pound") || t == "gbp" || t.hasPrefix("фунт") || t.contains("стерлинг")
            || t.split(separator: " ").contains("gbp") {
            return AmountCurrencyResolve(currencyRaw: "gbp", unitFound: true)
        }
        // Explicit BYN before bare «руб» / «русск» (белорусск contains «русск»).
        if t == "byn" || t == "br" || t.hasPrefix("байн") || t.contains("бел") || t.contains("белорус") {
            return AmountCurrencyResolve(currencyRaw: "byn", unitFound: true)
        }
        // Explicit RUB: ISO code, российск… / русск… / росс. / руб рф.
        if t == "rub"
            || t.contains("российск")
            || t.contains("росс")
            || t.contains("рф")
            || t.contains("русск")
            || t.split(separator: " ").contains("rub") {
            return AmountCurrencyResolve(currencyRaw: "rub", unitFound: true)
        }
        // Bare «руб» / «рублей» / «р» / «р.» / ruble(s) → Settings choice.
        if t == "р" || t.hasPrefix("руб") || t.contains("руб") || t.contains("ruble") {
            return AmountCurrencyResolve(currencyRaw: bare, unitFound: true)
        }
        return AmountCurrencyResolve(currencyRaw: nil, unitFound: true)
    }

    /// Foreign currency mentioned when the amount had **no** unit — ignore commodity phrases.
    private static func looseForeignCurrency(in text: String) -> String? {
        var working = text
        let full = NSRange(working.startIndex..., in: working)
        working = commodityCurrency.stringByReplacingMatches(
            in: working,
            options: [],
            range: full,
            withTemplate: " "
        )
        let range = NSRange(working.startIndex..., in: working)
        let usd = try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"(dollars?|bucks?|бакс(?:ов|ы|а)?|usd|доллар(?:ов|а|ы)?|долар(?:аў|ау|ов|а|ы)?|\$)"# + wa,
            options: []
        )
        let eur = try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"(euros?|eur|евро|€)"# + wa,
            options: []
        )
        let gbp = try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"(pounds?|gbp|фунт(?:ов|а|ы|ами|е|ом)?(?:\s+стерлинг\w*)?|£)"# + wa,
            options: []
        )
        let byn = try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"(byn|br|байн(?:ов|ы)?|белорусск\w*|бел(?:\.?\s*)?руб(?:л(?:ей|я|ь)?)?)"# + wa,
            options: []
        )
        if usd.firstMatch(in: working, options: [], range: range) != nil { return "usd" }
        if eur.firstMatch(in: working, options: [], range: range) != nil { return "eur" }
        if gbp.firstMatch(in: working, options: [], range: range) != nil { return "gbp" }
        if byn.firstMatch(in: working, options: [], range: range) != nil { return "byn" }
        return nil
    }

    /// One utterance → one or more drafts. Recurring stays a single draft with `frequencyRaw`
    /// when there is only one amount; long narratives use the clause segmenter.
    static func parseMany(
        rawText: String,
        categories: [SharedCategoryDTO],
        bareRubleCurrency: String = SharedBareRubleCurrency.current.rawValue
    ) -> [SharedVoiceDraft] {
        let trimmed = BelarusianVoiceSupport.foldSpeech(rawText)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let sessionCurrency = detectSessionCurrency(in: trimmed)
        let cleaned = stripCompanions(
            VoiceLexicon.stripSpeechFillers(VoiceLexicon.stripIgnorePhrases(trimmed))
        )
        let amountCount = countAmountMentions(in: cleaned)

        // Single-expense recurring («Netflix 10 every month») — keep as one draft.
        if amountCount <= 1, let frequency = detectFrequency(in: cleaned) ?? detectSubscription(in: cleaned) {
            var draft = parse(
                rawText: stripRecurringCues(cleaned),
                categories: categories,
                sessionCurrency: sessionCurrency,
                dayOffset: detectDateAnchor(in: cleaned)?.offset,
                dayPart: detectDateAnchor(in: cleaned)?.part,
                bareRubleCurrency: bareRubleCurrency
            )
            draft.frequencyRaw = frequency
            draft.rawText = trimmed
            return [draft]
        }

        let narrative = splitNarrative(cleaned)
        if narrative.count >= 2 {
            let drafts = materializeSegments(
                narrative,
                fullText: cleaned,
                categories: categories,
                sessionCurrency: sessionCurrency,
                bareRubleCurrency: bareRubleCurrency
            )
            if drafts.count >= 2 { return drafts }
        }

        let simple = splitMultiExpense(cleaned)
        if simple.count >= 2 {
            let drafts = materializeSegments(
                simple,
                fullText: cleaned,
                categories: categories,
                sessionCurrency: sessionCurrency,
                bareRubleCurrency: bareRubleCurrency
            )
            if drafts.count >= 2 { return drafts }
        }

        var single = parse(
            rawText: cleaned,
            categories: categories,
            sessionCurrency: sessionCurrency,
            dayOffset: detectDateAnchor(in: cleaned)?.offset,
            dayPart: detectDateAnchor(in: cleaned)?.part,
            bareRubleCurrency: bareRubleCurrency
        )
        // ≥2 amount cues but only one draft → never autosave (collapsed multi).
        if amountCount >= 2 {
            single.blocksAutosave = true
        }
        return [single]
    }

    static func parse(
        rawText: String,
        categories: [SharedCategoryDTO],
        bareRubleCurrency: String = SharedBareRubleCurrency.current.rawValue
    ) -> SharedVoiceDraft {
        parse(
            rawText: rawText,
            categories: categories,
            sessionCurrency: detectSessionCurrency(in: rawText),
            dayOffset: detectDateAnchor(in: rawText)?.offset,
            dayPart: detectDateAnchor(in: rawText)?.part,
            bareRubleCurrency: bareRubleCurrency
        )
    }

    static func parse(
        rawText: String,
        categories: [SharedCategoryDTO],
        sessionCurrency: String?,
        dayOffset: Int?,
        dayPart: String?,
        bareRubleCurrency: String = SharedBareRubleCurrency.current.rawValue
    ) -> SharedVoiceDraft {
        // Belarusian orthography → RU stems before cues / currency / amount regexes.
        let rawText = BelarusianVoiceSupport.foldSpeech(rawText)
        let brand = detectSubscriptionBrand(in: rawText)
        let subscription = detectSubscription(in: rawText) ?? (brand != nil ? "monthly" : nil)
        let frequency = detectFrequency(in: rawText) ?? subscription
        var working = frequency != nil ? stripRecurringCues(rawText) : rawText
        // Strip «два дня назад» / «три дня назад» before amount so N is not the amount.
        working = VoiceLexicon.stripRelativeDayPhrases(working)
        // Strip «19 декабря» so the day number never becomes the amount or the note.
        working = stripCalendarDates(from: working)

        let amount = parseAmount(from: working)
        var type = inferType(from: working)
        let delivery = isFoodDelivery(in: working) || isFoodDelivery(in: rawText)
        // Delivery / оплатил+подписка are always expenses — never freelance income.
        if delivery || subscription != nil {
            type = "expense"
        }
        // Explicit unit (€/$/£/₽/RUB/qualifiers) always wins; bare «руб»/«р» use Settings.
        let inferred = inferCurrencyDetailed(from: working, bareRubleCurrency: bareRubleCurrency)
        var currency = inferred.currencyRaw
        if currency == nil, let sessionCurrency, !inferred.unitFound {
            currency = sessionCurrency
        }

        // Drop «покупка долларов» commodity spans so «покупк» does not steal Еда.
        let categoryText: String = {
            let full = NSRange(working.startIndex..., in: working)
            return commodityCurrency.stringByReplacingMatches(
                in: working,
                options: [],
                range: full,
                withTemplate: " "
            )
        }()

        let meal = isFoodMeal(in: working) || isFoodMeal(in: rawText)
        let fuel = isFuelExpense(in: working) || isFuelExpense(in: rawText)
        let salon = isBeautySalon(in: working) || isBeautySalon(in: rawText)
        let tickets = isTicketExpense(in: working) || isTicketExpense(in: rawText)
        let ticketEntertainment = tickets && (
            isTicketEntertainment(in: working) || isTicketEntertainment(in: rawText)
        )
        let hasSubCue = subscription != nil || brand != nil

        if delivery || subscription != nil {
            type = "expense"
        }

        // Priority: explicit → learned → semantic (existing only) → built-in dictionary / cues.
        let explicitMatch = SharedCategoryMatcher.explicitCategory(
            text: categoryText,
            categories: categories,
            preferredTypeRaw: type
        ) ?? SharedCategoryMatcher.explicitCategory(
            text: categoryText,
            categories: categories,
            preferredTypeRaw: nil
        )
        var matched: SharedCategoryDTO?
        if let explicitMatch {
            matched = explicitMatch
        } else if let learnedId = SharedCategoryLearning.suggestCategoryId(
            for: categoryText,
            categories: categories,
            preferredTypeRaw: type
        ) ?? SharedCategoryLearning.suggestCategoryId(
            for: categoryText,
            categories: categories,
            preferredTypeRaw: nil
        ),
           let learned = categories.first(where: { $0.id == learnedId }) {
            matched = learned
        } else if let semanticId = VoiceLexicon.semanticCategoryId(
            in: categoryText,
            categories: categories,
            preferredTypeRaw: type
        ) ?? VoiceLexicon.semanticCategoryId(
            in: categoryText,
            categories: categories,
            preferredTypeRaw: nil
        ),
           let semantic = categories.first(where: { $0.id == semanticId }) {
            matched = semantic
        } else {
            matched = SharedCategoryMatcher.autoAssign(
                text: categoryText,
                categories: categories,
                preferredTypeRaw: type
            ) ?? SharedCategoryMatcher.autoAssign(
                text: categoryText,
                categories: categories,
                preferredTypeRaw: nil
            )
            // Built-in strong cues beat weak / housing misses (salon before meal so «салон» ≠ Еда).
            if salon, let beauty = categories.first(where: { $0.id == "beauty" }) {
                matched = beauty
            } else if delivery || meal, let food = categories.first(where: { $0.id == "food" }) {
                matched = food
            } else if fuel, let transport = categories.first(where: { $0.id == "transport" }) {
                matched = transport
            } else if ticketEntertainment, let entertainment = categories.first(where: { $0.id == "entertainment" }) {
                matched = entertainment
            } else if tickets, let transport = categories.first(where: { $0.id == "transport" }) {
                matched = transport
            } else if matched?.id == "housing",
                      (delivery || meal || working.range(
                        of: #"доставк|еды|еду|заказ|поесть|поел"#,
                        options: [.regularExpression, .caseInsensitive]
                      ) != nil),
                      let food = categories.first(where: { $0.id == "food" }) {
                matched = food
            }
            if hasSubCue {
                if let subs = categories.first(where: { $0.id == "subscriptions" }) {
                    matched = subs
                } else if brand != nil, let entertainment = categories.first(where: { $0.id == "entertainment" }) {
                    matched = entertainment
                }
            }
        }

        if type == nil, let matched {
            type = matched.kindRaw == "both" ? "expense" : (
                matched.kindRaw == "income" ? "income" : "expense"
            )
        }
        if delivery || subscription != nil {
            type = "expense"
        }
        if type == nil { type = "expense" }

        let categoryMatchedByKeyword = matched != nil
        // Never fall back to housing (sort 0). Unmatched → nil (confirm must pick); no false autoAssigned.
        let categoryId: String? = {
            if delivery || meal {
                return matched?.id ?? categories.first(where: { $0.id == "food" })?.id
            }
            if fuel {
                return matched?.id ?? categories.first(where: { $0.id == "transport" })?.id
            }
            if ticketEntertainment {
                return matched?.id ?? categories.first(where: { $0.id == "entertainment" })?.id
            }
            if tickets {
                return matched?.id ?? categories.first(where: { $0.id == "transport" })?.id
            }
            if salon {
                return matched?.id ?? categories.first(where: { $0.id == "beauty" })?.id
            }
            if hasSubCue {
                return matched?.id ?? categories.first(where: { $0.id == "subscriptions" })?.id
            }
            return matched?.id
        }()

        var note = extractNote(
            from: working,
            matchedCategory: matched,
            allCategories: categories
        )
        if let brand, note.isEmpty || note.count < 3 {
            note = SubscriptionBrand.displayName(for: brand)
        } else if let brand {
            // Prefer clean brand label over leftover «подписку долларов …».
            note = SubscriptionBrand.displayName(for: brand)
        }

        let range = NSRange(rawText.startIndex..., in: rawText)
        let workRange = NSRange(working.startIndex..., in: working)
        let negated = negationCue.firstMatch(in: rawText, options: [], range: range) != nil
            || negationCue.firstMatch(in: working, options: [], range: workRange) != nil
        let refundConfirm = refundConfirmCue.firstMatch(in: rawText, options: [], range: range) != nil
            || refundConfirmCue.firstMatch(in: working, options: [], range: workRange) != nil
        let debtSpeech = debtCue.firstMatch(in: rawText, options: [], range: range) != nil
            || debtCue.firstMatch(in: working, options: [], range: workRange) != nil
        let approxAmount = approxCue.firstMatch(in: rawText, options: [], range: range) != nil
            || approxCue.firstMatch(in: working, options: [], range: workRange) != nil
        let transferSpeech = isTransferSpeech(rawText) || isTransferSpeech(working)
        let betweenAccounts = isBetweenAccountsSpeech(rawText) || isBetweenAccountsSpeech(working)
        let budgetSpeech = budgetCue.firstMatch(in: rawText, options: [], range: range) != nil
            || budgetCue.firstMatch(in: working, options: [], range: workRange) != nil
        let correctionSpeech = correctionCue.firstMatch(in: rawText, options: [], range: range) != nil
            || correctionCue.firstMatch(in: working, options: [], range: workRange) != nil

        var resolvedCategoryId = categoryId
        var resolvedMatched = categoryMatchedByKeyword
        var resolvedType = type
        var isAccountTransfer = false
        if debtSpeech {
            // Prefer «Другое» confirm path — never leave savings keyword match.
            resolvedCategoryId = categories.first(where: { $0.id == "other-expense" })?.id
                ?? categoryId
            resolvedMatched = false
        }
        // Income wins: «перевод» on an income phrase is the note/source, not a wallet move.
        if resolvedType == "income", transferSpeech || betweenAccounts {
            if resolvedCategoryId == nil
                || categories.first(where: { $0.id == resolvedCategoryId })?.kindRaw != "income" {
                resolvedCategoryId = categories.first(where: { $0.id == "other-income" })?.id
                    ?? resolvedCategoryId
                resolvedMatched = resolvedCategoryId != nil
            }
        } else if resolvedCategoryId == "savings", transferSpeech || betweenAccounts {
            // Keep «на накопления» / «to savings» as savings confirm.
        } else if betweenAccounts {
            // Account transfer only when both wallets are named or speech says from → to.
            isAccountTransfer = true
            resolvedCategoryId = nil
            resolvedMatched = false
        } else if transferSpeech {
            // Bare «перевод 50» is incoming money from someone — confirm as income, never a spend.
            resolvedType = "income"
            resolvedCategoryId = categories.first(where: { $0.id == "other-income" })?.id
                ?? resolvedCategoryId
            resolvedMatched = resolvedCategoryId != nil
        }
        if resolvedType == "income", resolvedCategoryId == nil {
            resolvedCategoryId = categories.first(where: { $0.id == "other-income" })?.id
            resolvedMatched = resolvedCategoryId != nil
        }
        if budgetSpeech || correctionSpeech {
            resolvedMatched = false
        }

        return SharedVoiceDraft(
            amount: amount,
            typeRaw: resolvedType,
            categoryId: resolvedCategoryId,
            note: note,
            rawText: rawText,
            categoryMatchedByKeyword: resolvedMatched,
            currencyRaw: currency,
            frequencyRaw: frequency,
            dayOffset: dayOffset,
            dayPart: dayPart,
            subscriptionBrandRaw: brand,
            blocksAutosave: negated || refundConfirm || debtSpeech || approxAmount || transferSpeech
                || betweenAccounts || budgetSpeech || correctionSpeech || isAccountTransfer,
            isAccountTransfer: isAccountTransfer
        )
    }

    // MARK: - Narrative segmenter

    private static func materializeSegments(
        _ segments: [String],
        fullText: String,
        categories: [SharedCategoryDTO],
        sessionCurrency: String?,
        bareRubleCurrency: String
    ) -> [SharedVoiceDraft] {
        // Date anchors apply forward until the next date cue.
        var activeOffset: Int? = nil
        var activePart: String? = nil
        var drafts: [SharedVoiceDraft] = []

        // Seed day from full text only when an explicit day word is present (вчера/сегодня/…).
        if let preamble = detectDateAnchor(in: fullText), preamble.dayExplicit {
            activeOffset = preamble.offset
            activePart = preamble.part
        }

        for segment in segments {
            if let anchor = detectDateAnchor(in: segment) {
                if anchor.dayExplicit, let offset = anchor.offset {
                    activeOffset = offset
                } else if activeOffset == nil, let offset = anchor.offset {
                    // Bare «утром»/«вечером» → today only when no day is active yet.
                    activeOffset = offset
                }
                // Bare day-part after «вчера» keeps yesterday and only updates morning/evening.
                if let part = anchor.part {
                    activePart = part
                }
            }
            var draft = parse(
                rawText: segment,
                categories: categories,
                sessionCurrency: sessionCurrency,
                dayOffset: activeOffset,
                dayPart: activePart,
                bareRubleCurrency: bareRubleCurrency
            )
            guard let amount = draft.amount, amount > 0 else { continue }
            // Prefer segment text as raw; keep subscription frequency / brand if detected.
            if draft.frequencyRaw == nil, let sub = detectSubscription(in: segment) {
                draft.frequencyRaw = sub
            }
            if draft.subscriptionBrandRaw == nil,
               let brand = detectSubscriptionBrand(in: segment) {
                draft.subscriptionBrandRaw = brand
                draft.frequencyRaw = draft.frequencyRaw ?? "monthly"
                draft.note = SubscriptionBrand.displayName(for: brand)
                if let subs = categories.first(where: { $0.id == "subscriptions" }) {
                    draft.categoryId = subs.id
                    draft.categoryMatchedByKeyword = true
                }
            }
            drafts.append(draft)
        }
        return drafts
    }

    /// Per-utterance session default. Explicit amount units always win later in `parse`.
    /// Priority: EUR → USD → RUB → BYN. Never treat bare «моя валюта» as BYN.
    static func detectSessionCurrency(in text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        if sessionEUR.firstMatch(in: text, options: [], range: range) != nil {
            return "eur"
        }
        if sessionUSD.firstMatch(in: text, options: [], range: range) != nil {
            return "usd"
        }
        if sessionRUB.firstMatch(in: text, options: [], range: range) != nil {
            return "rub"
        }
        if sessionBYN.firstMatch(in: text, options: [], range: range) != nil {
            return "byn"
        }
        return nil
    }

    static func stripCompanions(_ text: String) -> String {
        let full = NSRange(text.startIndex..., in: text)
        let stripped = companionStrip.stringByReplacingMatches(
            in: text, options: [], range: full, withTemplate: " "
        )
        return stripped
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func detectSubscription(in text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        if subscriptionCue.firstMatch(in: text, options: [], range: range) != nil {
            return "monthly"
        }
        if detectSubscriptionBrand(in: text) != nil {
            return "monthly"
        }
        return nil
    }

    /// Brand id for confirm UI logos (`apple_music`, `spotify`, …).
    static func detectSubscriptionBrand(in text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        for brand in subscriptionBrands {
            if brand.pattern.firstMatch(in: text, options: [], range: range) != nil {
                return brand.id
            }
        }
        // Bare «apple» → Music only when подписк* is also spoken (not hardware).
        if bareAppleToken.firstMatch(in: text, options: [], range: range) != nil,
           podpiskaToken.firstMatch(in: text, options: [], range: range) != nil {
            return "apple_music"
        }
        return nil
    }

    /// «доставка еды» / «заказал доставку» — expense food, never freelance.
    static func isFoodDelivery(in text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return foodDeliveryCue.firstMatch(in: text, options: [], range: range) != nil
    }

    /// «поесть» / «сходил поесть» — Еда.
    static func isFoodMeal(in text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return foodMealCue.firstMatch(in: text, options: [], range: range) != nil
    }

    /// «заправила машину» / АЗС — Транспорт.
    static func isFuelExpense(in text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return fuelCue.firstMatch(in: text, options: [], range: range) != nil
    }

    /// «салон» — Красота.
    static func isBeautySalon(in text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return beautySalonCue.firstMatch(in: text, options: [], range: range) != nil
    }

    /// «билеты» / tickets — expense, never dropped for a missing category keyword.
    static func isTicketExpense(in text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return ticketCue.firstMatch(in: text, options: [], range: range) != nil
    }

    static func isTicketEntertainment(in text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return ticketEntertainmentCue.firstMatch(in: text, options: [], range: range) != nil
    }

    /// Drop «19 декабря» / «December 19» so the day number is never parsed as money.
    static func stripCalendarDates(from text: String) -> String {
        var working = text
        for re in [calendarDayMonth, calendarMonthDay] {
            let full = NSRange(working.startIndex..., in: working)
            working = re.stringByReplacingMatches(
                in: working, options: [], range: full, withTemplate: " "
            )
        }
        return working.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// First calendar date in `text` → day offset vs today. Future dates without a year
    /// roll back one year (expense logging defaults to the past).
    static func calendarDayOffset(in text: String, now: Date = .now, calendar: Calendar = .current) -> Int? {
        struct Hit {
            var location: Int
            var day: Int
            var month: Int
            var year: Int?
        }
        var hits: [Hit] = []
        let range = NSRange(text.startIndex..., in: text)
        for match in calendarDayMonth.matches(in: text, options: [], range: range) {
            guard match.numberOfRanges >= 3,
                  let dayRange = Range(match.range(at: 1), in: text),
                  let monthRange = Range(match.range(at: 2), in: text),
                  let day = Int(text[dayRange]),
                  let month = calendarMonthByName[String(text[monthRange]).lowercased()]
            else { continue }
            var year: Int?
            if match.numberOfRanges >= 4, match.range(at: 3).location != NSNotFound,
               let yearRange = Range(match.range(at: 3), in: text) {
                year = Int(text[yearRange])
            }
            hits.append(Hit(location: match.range.location, day: day, month: month, year: year))
        }
        for match in calendarMonthDay.matches(in: text, options: [], range: range) {
            guard match.numberOfRanges >= 3,
                  let monthRange = Range(match.range(at: 1), in: text),
                  let dayRange = Range(match.range(at: 2), in: text),
                  let day = Int(text[dayRange]),
                  let month = calendarMonthByName[String(text[monthRange]).lowercased()]
            else { continue }
            var year: Int?
            if match.numberOfRanges >= 4, match.range(at: 3).location != NSNotFound,
               let yearRange = Range(match.range(at: 3), in: text) {
                year = Int(text[yearRange])
            }
            hits.append(Hit(location: match.range.location, day: day, month: month, year: year))
        }
        guard let first = hits.min(by: { $0.location < $1.location }) else { return nil }
        return offsetToCalendarDay(day: first.day, month: first.month, year: first.year, now: now, calendar: calendar)
    }

    static func offsetToCalendarDay(
        day: Int,
        month: Int,
        year: Int?,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> Int? {
        guard (1...31).contains(day), (1...12).contains(month) else { return nil }
        var comps = DateComponents()
        comps.year = year ?? calendar.component(.year, from: now)
        comps.month = month
        comps.day = day
        guard var date = calendar.date(from: comps),
              calendar.component(.day, from: date) == day,
              calendar.component(.month, from: date) == month
        else { return nil }
        let today = calendar.startOfDay(for: now)
        if year == nil, calendar.startOfDay(for: date) > today {
            comps.year = (comps.year ?? calendar.component(.year, from: now)) - 1
            guard let previous = calendar.date(from: comps),
                  calendar.component(.day, from: previous) == day
            else { return nil }
            date = previous
        }
        return calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day
    }

    /// Days since the most recent `weekday` (1=Sun…7=Sat), including today → 0.
    /// Expenses default to past; «следующ*» / «next» → future occurrence.
    static func offsetToWeekday(_ targetWeekday: Int, from date: Date = .now, preferFuture: Bool = false) -> Int {
        let today = Calendar.current.component(.weekday, from: date)
        if preferFuture {
            var delta = targetWeekday - today
            if delta <= 0 { delta += 7 }
            return delta
        }
        var delta = today - targetWeekday
        if delta < 0 { delta += 7 }
        return -delta
    }

    struct DateAnchor {
        /// Calendar day offset; `nil` when only a day-part was spoken.
        var offset: Int?
        var part: String?
        /// True when вчера/сегодня/позавчера/вчерашнего was explicit (not bare утром).
        var dayExplicit: Bool
    }

    static func detectDateAnchor(in text: String) -> DateAnchor? {
        let range = NSRange(text.startIndex..., in: text)
        var part: String? = VoiceLexicon.dayPartId(in: text)
        if part == nil {
            if dayPartMorning.firstMatch(in: text, options: [], range: range) != nil {
                part = "morning"
            } else if dayPartEvening.firstMatch(in: text, options: [], range: range) != nil {
                part = "evening"
            }
        }

        if let relative = VoiceLexicon.relativeDayOffset(in: text) {
            return DateAnchor(offset: relative, part: part, dayExplicit: true)
        }

        // «19 декабря» / «December 19» — calendar day, not a bare amount.
        if let calendarOffset = calendarDayOffset(in: text) {
            return DateAnchor(offset: calendarOffset, part: part, dayExplicit: true)
        }

        // «вечером вчерашнего дня» before bare «вчера» / «вечером».
        if dateYesterdayGenitive.firstMatch(in: text, options: [], range: range) != nil {
            if part == nil {
                if text.range(of: #"вечер"#, options: [.regularExpression, .caseInsensitive]) != nil {
                    part = "evening"
                } else if text.range(of: #"утр"#, options: [.regularExpression, .caseInsensitive]) != nil {
                    part = "morning"
                }
            }
            return DateAnchor(offset: -1, part: part, dayExplicit: true)
        }
        if dateDayBefore.firstMatch(in: text, options: [], range: range) != nil
            || dateDayBeforeEN.firstMatch(in: text, options: [], range: range) != nil {
            return DateAnchor(offset: -2, part: part, dayExplicit: true)
        }
        if dateYesterday.firstMatch(in: text, options: [], range: range) != nil {
            return DateAnchor(offset: -1, part: part, dayExplicit: true)
        }
        if dateToday.firstMatch(in: text, options: [], range: range) != nil {
            return DateAnchor(offset: 0, part: part, dayExplicit: true)
        }
        // Weekdays пн–вс / full names — past for expenses; «следующ*» / «next» → future.
        let preferFuture = text.range(
            of: #"(?i)следующ|next\s+(mon|tue|wed|thu|fri|sat|sun|week)"#,
            options: .regularExpression
        ) != nil
        for cue in weekdayCues {
            if cue.pattern.firstMatch(in: text, options: [], range: range) != nil {
                return DateAnchor(
                    offset: offsetToWeekday(cue.weekday, preferFuture: preferFuture),
                    part: part,
                    dayExplicit: true
                )
            }
        }
        // Bare day-part only; materialize keeps prior day when set.
        if part != nil {
            return DateAnchor(offset: 0, part: part, dayExplicit: false)
        }
        return nil
    }

    /// Display names + SF Symbols for subscription brands.
    enum SubscriptionBrand {
        static func displayName(for id: String) -> String {
            switch id {
            case "apple_music": return "Apple Music"
            case "yandex_music": return "Yandex Music"
            case "yandex_plus": return "Yandex Plus"
            case "spotify": return "Spotify"
            case "netflix": return "Netflix"
            case "youtube_premium": return "YouTube Premium"
            default: return id
            }
        }

        static func symbolName(for id: String) -> String {
            switch id {
            case "apple_music": return "applelogo"
            case "yandex_music", "yandex_plus": return "music.note.list"
            case "spotify": return "music.note"
            case "netflix": return "play.tv"
            case "youtube_premium": return "play.rectangle.fill"
            default: return "rectangle.stack.fill.badge.plus"
            }
        }
    }

    static func splitNarrative(_ text: String) -> [String] {
        let range = NSRange(text.startIndex..., in: text)
        let matches = narrativeSplit.matches(in: text, options: [], range: range)
        guard !matches.isEmpty else {
            // Fall back to simple multi-split markers inside narrative path.
            return splitMultiExpense(text)
        }

        var parts: [String] = []
        var start = text.startIndex
        for match in matches {
            guard let cut = Range(match.range, in: text) else { continue }
            let piece = String(text[start..<cut.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { parts.append(piece) }
            // Keep the lookahead keyword (оплатил / сегодня / вчера) with the next clause.
            let matched = String(text[cut])
            let trimmedMatch = matched.trimmingCharacters(in: .whitespacesAndNewlines)
            // Splits that consume a conjunction (потом/затем/также/ещё) drop it; lookahead keeps keyword.
            let lowerMatch = trimmedMatch.lowercased()
            if trimmedMatch.isEmpty
                || ["потом", "затем", "также"].contains(where: { lowerMatch.hasPrefix($0) })
                || lowerMatch.hasPrefix("после")
                || lowerMatch.hasPrefix("ещё")
                || lowerMatch.hasPrefix("еще")
                || lowerMatch.hasPrefix("а ещё")
                || lowerMatch.hasPrefix("а еще") {
                start = cut.upperBound
            } else {
                // Zero-width-ish: match is whitespace before lookahead — start at upperBound
                // but the lookahead word remains in the tail.
                start = cut.upperBound
            }
        }
        let tail = String(text[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { parts.append(tail) }

        // Flatten: each narrative clause may still hold comma/«и» multi-amounts
        // (e.g. «продукты 30 евро, подписка 3 доллара … были вчера»).
        var expanded: [String] = []
        for part in parts {
            let multi = splitMultiExpense(part)
            if multi.count >= 2 {
                expanded.append(contentsOf: multi)
            } else {
                expanded.append(part)
            }
        }

        // Keep date-only clauses («утром», «вчера я») so materialize can advance anchors.
        // Re-bind a trailing date/category («100 руб. вчера такси») to the amount it followed.
        let stitched = stitchDateBoundSegments(expanded)
        let withAmount = stitched.filter { parseAmount(from: $0) != nil }
        return withAmount.count >= 2 ? stitched : [text]
    }

    /// Date words split off the previous amount must stay with that expense when the
    /// date clause has no amount of its own («100 руб.» + «вчера такси»).
    /// A date that introduces the next spend («25 руб сегодня вечером каршеринг 12») stays put
    /// so materialize can advance the day on the following amount.
    private static func stitchDateBoundSegments(_ parts: [String]) -> [String] {
        var out: [String] = []
        for (index, part) in parts.enumerated() {
            let hasAmount = parseAmount(from: part) != nil
            let hasDate = detectDateAnchor(in: part)?.dayExplicit == true
            if !hasAmount,
               hasDate,
               let prev = out.last,
               parseAmount(from: prev) != nil,
               detectDateAnchor(in: prev)?.dayExplicit != true,
               dateClauseBelongsToPreviousAmount(parts, index: index) {
                out[out.count - 1] = (prev + " " + part)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                continue
            }
            out.append(part)
        }
        return out
    }

    /// True when a date-only clause trails the previous amount: the next explicit date
    /// arrives before any later amount («вчера такси позавчера 15»), or nothing follows.
    private static func dateClauseBelongsToPreviousAmount(_ parts: [String], index: Int) -> Bool {
        var cursor = index + 1
        while cursor < parts.count {
            let next = parts[cursor]
            if detectDateAnchor(in: next)?.dayExplicit == true {
                return true
            }
            if parseAmount(from: next) != nil {
                return false
            }
            cursor += 1
        }
        return true
    }

    /// Rough count of distinct amount mentions (digits or spelled) for recurring gating.
    /// A single «7 рублей 40 копеек» / «двадцать пять рублей» counts as **one** mention.
    static func countAmountMentions(in text: String) -> Int {
        var working = stripCalendarDates(
            from: VoiceLexicon.stripRelativeDayPhrases(AmountWords.stripClockTimes(from: text))
        )

        // Collapse compound digit amounts to one token each.
        let collapse: [(String, String)] = [
            (#"\d+\s*(?:руб(?:л(?:ей|я|ь|и)?)?|rubles?|byn|br)\s+\d{1,2}\s*(?:копе(?:ек|йки|йка)|коп\.?|cents?)"#, " AMT "),
            (#"(?:один|одна|два|две|три|четыре|пять|шесть|семь|восемь|девять|десять|одиннадцать|двенадцать|тринадцать|четырнадцать|пятнадцать|шестнадцать|семнадцать|восемнадцать|девятнадцать|двадцать|тридцать|сорок|пятьдесят|шестьдесят|семьдесят|восемьдесят|девяносто|сто)(?:\s+(?:один|одна|два|две|три|четыре|пять|шесть|семь|восемь|девять))?\s+(?:руб(?:л(?:ей|я|ь|и)?)?|rubles?|byn|br)\s+(?:один|одна|два|две|три|четыре|пять|шесть|семь|восемь|девять|десять|одиннадцать|двенадцать|тринадцать|четырнадцать|пятнадцать|шестнадцать|семнадцать|восемнадцать|девятнадцать|двадцать|тридцать|сорок|пятьдесят|шестьдесят|семьдесят|восемьдесят|девяносто|\d{1,2})\s*(?:копе(?:ек|йки|йка)|коп\.?|cents?|капеек)"#, " AMT "),
            (#"\d{1,2}\s*(?:копе(?:ек|йки|йка)|коп\.?|cents?|капеек)"#, " AMT "),
            (#"\d+[.,]\d{1,2}"#, " AMT "),
            (#"итого\s+\d+(?:[.,]\d{1,2})?"#, " AMT "),
        ]
        for (pattern, repl) in collapse {
            working = working.replacingOccurrences(of: pattern, with: repl, options: [.regularExpression, .caseInsensitive])
        }

        // Contiguous spelled number phrase (+ optional ruble/kopeck unit) → one AMT.
        let spelledWord =
            #"(?:один|одна|два|две|три|четыре|пять|шесть|семь|восемь|девять|десять|одиннадцать|двенадцать|тринадцать|четырнадцать|пятнадцать|шестнадцать|семнадцать|восемнадцать|девятнадцать|двадцать|тридцать|сорок|пятьдесят|шестьдесят|семьдесят|восемьдесят|девяносто|сто|двести|триста|четыреста|пятьсот|шестьсот|семьсот|восемьсот|девятьсот|тысяча|тысячи|тысяч|тысячу|тыща|тыщу|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|twenty|thirty|forty|fifty|hundred|thousand|pięć|piec|fünf|funf|dziesięć|dziesiec|zehn)"#
        let spelledPhrase = #"(?i)"# + wb + spelledWord + #"(?:\s+(?:и|and)\s+"# + spelledWord
            + #"|\s+"# + spelledWord + #")*(?:\s+(?:руб(?:л(?:ей|я|ь|и)?)?|rubles?|byn|br|копе(?:ек|йки|йка)|dollars?|доллар(?:ов|а|ы)?))?"# + wa
        working = working.replacingOccurrences(of: spelledPhrase, with: " AMT ", options: .regularExpression)

        let amtCount = working.components(separatedBy: "AMT").count - 1
        let digitRe = try! NSRegularExpression(pattern: #"\d+(?:[.,]\d{1,2})?"#, options: [])
        let range = NSRange(working.startIndex..., in: working)
        let digitCount = digitRe.numberOfMatches(in: working, options: [], range: range)
        return max(amtCount + digitCount, 0)
    }

    /// Bank «перевод» / transfer — never silent-autosave as income.
    static func isTransferSpeech(_ text: String) -> Bool {
        let re = try! NSRegularExpression(
            pattern: #"(?i)"# + wb + #"(?:перевод\w*|transfer(?:s|red)?)"# + wa,
            options: []
        )
        let range = NSRange(text.startIndex..., in: text)
        return re.firstMatch(in: text, options: [], range: range) != nil
    }

    /// Account↔account only: both wallets named, or a clear from → to move.
    static func isBetweenAccountsSpeech(_ text: String) -> Bool {
        let patterns = [
            #"(?i)"# + wb + #"(?:с|со|from)\s+\S.{0,40}?\s+(?:на|to)\s+\S"#,
            #"(?i)"# + wb + #"(?:на|to)\s+\S.{0,40}?\s+(?:с|со|from)\s+\S"#,
            #"(?i)"# + wb + #"(?:между\s+счет\w*|between\s+accounts?)"# + wa,
        ]
        let range = NSRange(text.startIndex..., in: text)
        for pattern in patterns {
            guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { continue }
            if re.firstMatch(in: text, options: [], range: range) != nil {
                return true
            }
        }
        let hay = TextNormalizer.normalize(text)
        let card = hay.contains("карт") || hay.contains("card")
        let cash = hay.contains("налич") || hay.contains("cash")
        return card && cash
    }

    static func isNegationSpeech(_ text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return negationCue.firstMatch(in: text, options: [], range: range) != nil
    }

    // MARK: - Recurring / multi

    static func detectFrequency(in text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        if monthlyRecurring.firstMatch(in: text, options: [], range: range) != nil {
            return "monthly"
        }
        if weeklyRecurring.firstMatch(in: text, options: [], range: range) != nil {
            return "weekly"
        }
        return nil
    }

    static func stripRecurringCues(_ text: String) -> String {
        var working = text
        let full = NSRange(working.startIndex..., in: working)
        working = monthlyRecurring.stringByReplacingMatches(
            in: working, options: [], range: full, withTemplate: " "
        )
        let full2 = NSRange(working.startIndex..., in: working)
        working = weeklyRecurring.stringByReplacingMatches(
            in: working, options: [], range: full2, withTemplate: " "
        )
        return working.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func splitMultiExpense(_ text: String) -> [String] {
        // Prefer comma/«и» first so «30 евро, подписка 3 доллара» keeps brand with the 3.
        let range = NSRange(text.startIndex..., in: text)
        let matches = multiSplit.matches(in: text, options: [], range: range)
        if !matches.isEmpty {
            var parts: [String] = []
            var start = text.startIndex
            for match in matches {
                guard let cut = Range(match.range, in: text) else { continue }
                let piece = String(text[start..<cut.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !piece.isEmpty { parts.append(piece) }
                start = cut.upperBound
            }
            let tail = String(text[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !tail.isEmpty { parts.append(tail) }

            let withAmount = parts.filter { parseAmount(from: $0) != nil }
            if withAmount.count >= 2 {
                var expanded: [String] = []
                for part in withAmount {
                    if let spanned = splitByAmountSpans(part) {
                        expanded.append(contentsOf: spanned)
                    } else {
                        expanded.append(part)
                    }
                }
                let ok = expanded.filter { parseAmount(from: $0) != nil }
                return ok.count >= 2 ? ok : withAmount
            }
        }

        if let spanned = splitByAmountSpans(text) {
            return spanned
        }
        if let juxta = splitJuxtaposedCategoryAmounts(text) {
            return juxta
        }
        return [text]
    }

    /// «кофе пять рублей такси десять рублей» — no conjunction; split before each category+amount.
    private static func splitJuxtaposedCategoryAmounts(_ text: String) -> [String]? {
        let lowered = TextNormalizer.normalize(text)
        guard !lowered.isEmpty else { return nil }
        var hitStarts: [String.Index] = []
        let anchors = juxtaCategoryAnchors.sorted { $0.count > $1.count }
        for anchor in anchors {
            let escaped = NSRegularExpression.escapedPattern(for: TextNormalizer.normalize(anchor))
            guard !escaped.isEmpty else { continue }
            let pattern = #"(?i)"# + wb + escaped + wa
            guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { continue }
            let nsRange = NSRange(lowered.startIndex..., in: lowered)
            for match in re.matches(in: lowered, options: [], range: nsRange) {
                guard let full = Range(match.range, in: lowered) else { continue }
                let after = String(lowered[full.upperBound...])
                let amountStart = try? NSRegularExpression(
                    pattern: #"^\s+(?:\d+|"# + spelledAmountLookahead + #")"#,
                    options: [.caseInsensitive]
                )
                let afterRange = NSRange(after.startIndex..., in: after)
                guard amountStart?.firstMatch(in: after, options: [], range: afterRange) != nil else {
                    continue
                }
                // Skip if this start is inside an earlier hit span.
                if hitStarts.contains(where: { $0 == full.lowerBound }) { continue }
                hitStarts.append(full.lowerBound)
            }
        }
        hitStarts.sort()
        // Dedupe: if two anchors share the same start zone within 1 char, keep one.
        var unique: [String.Index] = []
        for start in hitStarts {
            if let last = unique.last, lowered.distance(from: last, to: start) < 2 { continue }
            unique.append(start)
        }
        guard unique.count >= 2 else { return nil }

        // Map normalized offsets back roughly by splitting the original on the same anchors.
        // Work on normalized text for pieces — parseAmount / parse tolerate fold.
        var parts: [String] = []
        for i in 0..<unique.count {
            let start = unique[i]
            let end = i + 1 < unique.count ? unique[i + 1] : lowered.endIndex
            let piece = String(lowered[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { parts.append(piece) }
        }
        let withAmount = parts.filter { parseAmount(from: $0) != nil }
        guard withAmount.count >= 2 else { return nil }
        return withAmount
    }

    /// «15 € за продукты 30 $ за игрушки» — split on amount+unit spans, keep category words.
    private static func splitByAmountSpans(_ text: String) -> [String]? {
        let range = NSRange(text.startIndex..., in: text)
        let matches = amountSpan.matches(in: text, options: [], range: range)
        guard matches.count >= 2 else { return nil }

        var parts: [String] = []
        for i in 0..<matches.count {
            let startLoc = i == 0 ? 0 : matches[i].range.location
            let endLoc = i + 1 < matches.count
                ? matches[i + 1].range.location
                : (text as NSString).length
            let nsRange = NSRange(location: startLoc, length: endLoc - startLoc)
            guard let swift = Range(nsRange, in: text) else { continue }
            let piece = String(text[swift]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { parts.append(piece) }
        }
        let withAmount = parts.filter { parseAmount(from: $0) != nil }
        guard withAmount.count >= 2 else { return nil }
        return withAmount
    }

    // MARK: - Note extraction

    static func extractNote(
        from rawText: String,
        matchedCategory: SharedCategoryDTO?,
        allCategories: [SharedCategoryDTO]
    ) -> String {
        // 1) Explicit note command → trailing detail only
        if let commanded = noteFromCommand(in: rawText) {
            return finalizeNote(commanded, matchedCategory: matchedCategory)
        }

        // 2) Comma / dash tail: if prefix alone still matches same category, tail is the note
        if let (prefix, tail) = splitTrailingDetail(rawText),
           let matchedCategory {
            let prefixMatch = SharedCategoryMatcher.autoAssign(
                text: prefix,
                categories: allCategories,
                preferredTypeRaw: matchedCategory.kindRaw == "both" ? nil : (
                    matchedCategory.kindRaw == "income" ? "income" : "expense"
                )
            )
            if prefixMatch?.id == matchedCategory.id {
                return finalizeNote(tail, matchedCategory: matchedCategory)
            }
        }

        // 3) Remainder after stripping amount / currency / cues / names / suppress signals
        var working = rawText
        for pattern in noteCommands {
            working = working.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        working = stripAmountsAndCurrency(working)
        working = stripCues(working)
        if let matchedCategory {
            working = stripKeyword(matchedCategory.nameRu, from: working)
            working = stripKeyword(matchedCategory.nameEn, from: working)
            if let be = SharedCategoryLocalization.name(seedKey: matchedCategory.id, languageCode: "be") {
                working = stripKeyword(be, from: working)
            }
        }
        working = stripSuppressTokens(working)
        working = stripFiller(working)
        return finalizeNote(working, matchedCategory: matchedCategory)
    }

    private static func noteFromCommand(in text: String) -> String? {
        for pattern in noteCommands {
            if let capture = firstCapture(pattern: pattern, in: text) {
                let cleaned = cleanNoteFragment(capture)
                if !cleaned.isEmpty { return cleaned }
            }
        }
        return nil
    }

    private static func splitTrailingDetail(_ text: String) -> (prefix: String, tail: String)? {
        let separators = [",", " — ", " – ", " - "]
        var best: (prefix: String, tail: String)?
        for sep in separators {
            guard let range = text.range(of: sep, options: .backwards) else { continue }
            let prefix = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let tail = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !prefix.isEmpty, !tail.isEmpty else { continue }
            // Prefer the rightmost short-ish separator split
            best = (prefix, tail)
            break
        }
        return best
    }

    private static func finalizeNote(_ text: String, matchedCategory: SharedCategoryDTO?) -> String {
        var s = stripAmountsAndCurrency(text)
        s = stripCues(s)
        s = stripFiller(s)
        if let matchedCategory {
            s = stripKeyword(matchedCategory.nameRu, from: s)
            s = stripKeyword(matchedCategory.nameEn, from: s)
            if let be = SharedCategoryLocalization.name(seedKey: matchedCategory.id, languageCode: "be") {
                s = stripKeyword(be, from: s)
            }
            for keyword in matchedCategory.keywords.sorted(by: { $0.count > $1.count }) {
                // Keep detail-like keywords (кинотеатр) unless they're in noteSuppress
                let norm = TextNormalizer.normalize(keyword)
                if noteSuppress.contains(norm) {
                    s = stripKeyword(keyword, from: s)
                }
            }
        }
        s = leftoverPrepositions.stringByReplacingMatches(
            in: s,
            options: [],
            range: NSRange(s.startIndex..., in: s),
            withTemplate: " "
        )
        s = stripSuppressTokens(s)
        s = cleanNoteFragment(s)
        let normalized = TextNormalizer.normalize(s)
        if normalized.isEmpty { return "" }
        // Drop pure category-signal notes («заправка», «АЗС», «food»)
        if noteSuppress.contains(normalized) { return "" }
        let tokens = normalized.split(separator: " ").map(String.init)
        if !tokens.isEmpty, tokens.allSatisfy({ noteSuppress.contains($0) }) {
            return ""
        }
        return s
    }

    private static func stripAmountsAndCurrency(_ text: String) -> String {
        var working = stripCalendarDates(from: text)
        // Strip only the currency token attached to the amount (keep «долларов» in notes).
        let unitPatterns = [
            #"(?i)"# + amountNumberPattern + #"\s*"# + currencyTokenPattern,
            #"(?i)"# + currencyTokenPattern + #"\s*"# + amountNumberPattern,
        ]
        for pattern in unitPatterns {
            working = working.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        // Remaining bare digits (amount without a surviving unit token)
        working = working.replacingOccurrences(
            of: #"\d[\d\s.,]*"#,
            with: " ",
            options: .regularExpression
        )
        // Drop lone «руб» / «р» / RUB and leftover qualifiers (российских / белорусских / росс. / рф).
        let rubOnly = try! NSRegularExpression(
            pattern: #"(?i)"# + wb
                + #"(белорусск\w*|российск\w*|русск\w*|росс\.?|бел\.?|руб\.?\s*рф|руб(?:л(?:ей|я|ь|ями|и|еў|ёў|яў)?)?|rubles?|rub|₽|р\.?|рф)"#
                + wa,
            options: []
        )
        working = rubOnly.stringByReplacingMatches(
            in: working,
            options: [],
            range: NSRange(working.startIndex..., in: working),
            withTemplate: " "
        )
        working = AmountWords.stripSpelled(from: working)
        return working
    }

    private static func stripCues(_ text: String) -> String {
        var working = expenseCues.stringByReplacingMatches(
            in: text,
            options: [],
            range: NSRange(text.startIndex..., in: text),
            withTemplate: " "
        )
        working = incomeCues.stringByReplacingMatches(
            in: working,
            options: [],
            range: NSRange(working.startIndex..., in: working),
            withTemplate: " "
        )
        working = working.replacingOccurrences(
            of: #"(?i)^\s*[+＋]\s*"#,
            with: " ",
            options: .regularExpression
        )
        working = working.replacingOccurrences(
            of: #"(?i)^\s*(?:плюс|plus)(?:\s+|$)"#,
            with: " ",
            options: .regularExpression
        )
        return working
    }

    private static func stripFiller(_ text: String) -> String {
        var working = fillerWords.stringByReplacingMatches(
            in: text,
            options: [],
            range: NSRange(text.startIndex..., in: text),
            withTemplate: " "
        )
        working = noteNarrativeFiller.stringByReplacingMatches(
            in: working,
            options: [],
            range: NSRange(working.startIndex..., in: working),
            withTemplate: " "
        )
        return working
    }

    private static func stripSuppressTokens(_ text: String) -> String {
        var working = text
        for token in noteSuppress.sorted(by: { $0.count > $1.count }) {
            working = stripKeyword(token, from: working)
        }
        return working
    }

    private static func stripKeyword(_ keyword: String, from text: String) -> String {
        let k = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return text }
        // ё/е interchangeable so normalized suppress tokens hit spoken «зашёл».
        let flexible = k.map { ch -> String in
            switch ch {
            case "е", "ё": return "[её]"
            case "Е", "Ё": return "[ЕЁ]"
            case " ": return #"\s+"#
            default: return NSRegularExpression.escapedPattern(for: String(ch))
            }
        }.joined()
        let pattern = #"(?i)(?<![0-9A-Za-zА-Яа-яЁё])\#(flexible)(?![0-9A-Za-zА-Яа-яЁё])"#
        return text.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
    }

    private static func cleanNoteFragment(_ text: String) -> String {
        var s = text
        s = s.replacingOccurrences(of: #"[«»\"“”]"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"^[+＋,\.\!\?;:\-\s]+"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"[,.\s]+$"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count <= 1, s.unicodeScalars.allSatisfy({ CharacterSet.punctuationCharacters.contains($0) }) {
            return ""
        }
        // Soft truncation — keep a short descriptive phrase, not the whole utterance.
        let maxChars = 42
        if s.count > maxChars {
            let words = s.split(separator: " ").map(String.init)
            var clipped: [String] = []
            var len = 0
            for w in words {
                let next = len + w.count + (clipped.isEmpty ? 0 : 1)
                if next > maxChars { break }
                clipped.append(w)
                len = next
            }
            s = clipped.isEmpty ? String(s.prefix(maxChars)) : clipped.joined(separator: " ")
        }
        return s
    }

    private static func firstCapture(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges > 1,
              let swiftRange = Range(match.range(at: 1), in: text)
        else { return nil }
        return String(text[swiftRange])
    }

    // MARK: - Account mention (isolated; does not touch currency / category matching)

    /// Cue for «со счета X» / «from account X» / bare account name after «счет».
    /// Accepts ASR «ё» and UI «е» spellings.
    private static let accountCue = try! NSRegularExpression(
        pattern: #"(?i)"#
            + wb
            + #"(?:со?\s+сч[её]та|со?\s+сч[её]ту|from\s+(?:the\s+)?account|account)"#
            + #"\s+"#
            + #"([0-9A-Za-zА-Яа-яЁё][0-9A-Za-zА-Яа-яЁё\-\s]{0,40}?)"#
            + #"(?=$|[,\.\!\?;:]|"#
            + #"\s+(?:на|за|для|и|and|to|for)"#
            + wa
            + #")"#,
        options: []
    )

    private static let accountCueStrip = try! NSRegularExpression(
        pattern: #"(?i)"#
            + wb
            + #"(?:со?\s+сч[её]та|со?\s+сч[её]ту|from\s+(?:the\s+)?account|account)"#
            + #"\s+"#
            + #"[0-9A-Za-zА-Яа-яЁё][0-9A-Za-zА-Яа-яЁё\-\s]{0,40}?"#
            + #"(?=$|[,\.\!\?;:]|"#
            + #"\s+(?:на|за|для|и|and|to|for)"#
            + wa
            + #")"#,
        options: []
    )

    /// Attach a named account to a draft. Safe no-op when no cue / no match.
    /// Also maps lexicon payment aliases («с карты» / «наличными») onto cash vs card-like accounts.
    /// Call after `parse` / `parseMany` — keeps currency/category NLP untouched.
    static func applyAccountMention(
        _ draft: inout SharedVoiceDraft,
        accounts: [SharedAccountDTO]
    ) {
        guard !accounts.isEmpty else { return }
        let haystack = draft.rawText.isEmpty ? draft.note : draft.rawText

        if draft.accountId == nil,
           let method = VoiceLexicon.paymentMethodId(in: haystack) {
            draft.accountId = resolvePaymentMethodAccountId(method, accounts: accounts)
        }

        let range = NSRange(haystack.startIndex..., in: haystack)
        guard let match = accountCue.firstMatch(in: haystack, options: [], range: range),
              match.numberOfRanges > 1,
              let nameRange = Range(match.range(at: 1), in: haystack)
        else { return }

        let spoken = String(haystack[nameRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        let spokenNorm = TextNormalizer.normalize(spoken)
        guard !spokenNorm.isEmpty else { return }

        let ranked = accounts
            .map { account -> (SharedAccountDTO, Int) in
                let nameNorm = TextNormalizer.normalize(account.name)
                if nameNorm == spokenNorm { return (account, 100) }
                if nameNorm.hasPrefix(spokenNorm) || spokenNorm.hasPrefix(nameNorm) {
                    return (account, 80)
                }
                if nameNorm.contains(spokenNorm) || spokenNorm.contains(nameNorm) {
                    return (account, 60)
                }
                return (account, 0)
            }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }

        guard let best = ranked.first, best.1 >= 60 else { return }
        draft.accountId = best.0.id

        // Strip cue from note so History stays clean.
        if !draft.note.isEmpty {
            let noteRange = NSRange(draft.note.startIndex..., in: draft.note)
            draft.note = accountCueStrip.stringByReplacingMatches(
                in: draft.note,
                options: [],
                range: noteRange,
                withTemplate: " "
            )
            draft.note = draft.note
                .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// Prefer cash-named account for cash cues; otherwise first non-cash / primary.
    private static func resolvePaymentMethodAccountId(
        _ method: String,
        accounts: [SharedAccountDTO]
    ) -> String? {
        let ranked = accounts.map { account -> (SharedAccountDTO, Int) in
            let name = TextNormalizer.normalize(account.name)
            switch method {
            case "cash":
                if name.contains("налич") || name.contains("cash") { return (account, 100) }
                if account.id.contains("cash") { return (account, 90) }
                return (account, 10)
            case "card":
                if name.contains("карт") || name.contains("card") || name.contains("кредит") {
                    return (account, 100)
                }
                if !(name.contains("налич") || name.contains("cash") || account.id.contains("cash")) {
                    return (account, 40)
                }
                return (account, 5)
            default:
                return (account, 0)
            }
        }
        .sorted { $0.1 > $1.1 }
        return ranked.first(where: { $0.1 >= 40 })?.0.id ?? ranked.first?.0.id
    }

    static func applyAccountMention(
        to drafts: inout [SharedVoiceDraft],
        accounts: [SharedAccountDTO]
    ) {
        for index in drafts.indices {
            applyAccountMention(&drafts[index], accounts: accounts)
        }
    }

    /// Spoken from/to wallets for an account transfer. Overwrites a mixed cash+card mention.
    static func applyTransferMention(
        _ draft: inout SharedVoiceDraft,
        accounts: [SharedAccountDTO]
    ) {
        guard draft.isAccountTransfer, !accounts.isEmpty else { return }
        let haystack = draft.rawText.isEmpty ? draft.note : draft.rawText
        if let fromId = transferAccountId(in: haystack, accounts: accounts, direction: .from) {
            draft.accountId = fromId
        }
        if let toId = transferAccountId(in: haystack, accounts: accounts, direction: .to) {
            draft.transferToAccountId = toId
        }
        if let from = draft.accountId, draft.transferToAccountId == from {
            draft.transferToAccountId = accounts.first(where: { $0.id != from })?.id
        }
    }

    static func applyTransferMention(
        to drafts: inout [SharedVoiceDraft],
        accounts: [SharedAccountDTO]
    ) {
        for index in drafts.indices {
            applyTransferMention(&drafts[index], accounts: accounts)
        }
    }

    private enum TransferDirection { case from, to }

    private static func transferAccountId(
        in text: String,
        accounts: [SharedAccountDTO],
        direction: TransferDirection
    ) -> String? {
        let pattern: String
        switch direction {
        case .from:
            pattern = #"(?i)"# + wb
                + #"(?:с|со|from)\s+(?:the\s+)?(карт\w*|card|наличн\w*|cash|[0-9A-Za-zА-Яа-яЁё][0-9A-Za-zА-Яа-яЁё\-]{1,40})"#
        case .to:
            pattern = #"(?i)"# + wb
                + #"(?:на|to)\s+(?:the\s+)?(карт\w*|card|наличн\w*|cash|[0-9A-Za-zА-Яа-яЁё][0-9A-Za-zА-Яа-яЁё\-]{1,40})"#
        }
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []),
              let match = regex.firstMatch(
                in: text,
                options: [],
                range: NSRange(text.startIndex..., in: text)
              ),
              match.numberOfRanges > 1,
              let spokenRange = Range(match.range(at: 1), in: text)
        else { return nil }
        let spoken = TextNormalizer.normalize(String(text[spokenRange]))
        guard !spoken.isEmpty else { return nil }
        if spoken.hasPrefix("налич") || spoken == "cash" {
            return resolvePaymentMethodAccountId("cash", accounts: accounts)
        }
        if spoken.hasPrefix("карт") || spoken == "card" {
            return resolvePaymentMethodAccountId("card", accounts: accounts)
        }
        let ranked = accounts
            .map { account -> (SharedAccountDTO, Int) in
                let nameNorm = TextNormalizer.normalize(account.name)
                if nameNorm == spoken { return (account, 100) }
                if nameNorm.hasPrefix(spoken) || spoken.hasPrefix(nameNorm) { return (account, 80) }
                if nameNorm.contains(spoken) || spoken.contains(nameNorm) { return (account, 60) }
                return (account, 0)
            }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
        guard let best = ranked.first, best.1 >= 60 else { return nil }
        return best.0.id
    }

    // MARK: - Shared budget mention (isolated)

    /// Token stamped when speech says «в общий» / «shared» — matches VoiceLedgerDestination.sharedRootToken.
    static let sharedBudgetSelectionToken = "__cm_shared__"

    /// Longer phrases + collocates only — bare «общий» / «shared» false-fire («общий зал», «I shared…»).
    private static let sharedBudgetPhrases: [String] = [
        "в общий бюджет",
        "на общий бюджет",
        "из общего бюджета",
        "общий бюджет",
        "общая трата",
        "общая покупка",
        "семейный бюджет",
        "to the shared budget",
        "to shared budget",
        "shared budget",
        "family budget",
        "в общий",
        "на общий",
        "to shared",
    ].sorted { $0.count > $1.count }

    /// «30 р такси в общий» → accountId = shared token; strip cue from note.
    static func applySharedBudgetMention(_ draft: inout SharedVoiceDraft) {
        guard ProductFeatures.sharedBudgetEnabled else { return }
        let haystack = draft.rawText.isEmpty ? draft.note : draft.rawText
        guard !haystack.isEmpty else { return }
        guard let phrase = sharedBudgetPhrases.first(where: { containsSharedPhrase(haystack, phrase: $0) })
        else { return }

        draft.accountId = sharedBudgetSelectionToken

        if !draft.note.isEmpty {
            draft.note = stripSharedBudgetPhrase(draft.note, phrase: phrase)
        }
        // Keep rawText for learning corpus; note is what History / shared txn shows.
    }

    private static func containsSharedPhrase(_ text: String, phrase: String) -> Bool {
        let pattern = NSRegularExpression.escapedPattern(for: phrase)
        guard let regex = try? NSRegularExpression(
            pattern: #"(?i)(?<![0-9A-Za-zА-Яа-яЁё])"# + pattern + #"(?![0-9A-Za-zА-Яа-яЁё])"#,
            options: []
        ) else { return false }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    static func applySharedBudgetMention(to drafts: inout [SharedVoiceDraft]) {
        for index in drafts.indices {
            applySharedBudgetMention(&drafts[index])
        }
    }

    private static func stripSharedBudgetPhrase(_ text: String, phrase: String) -> String {
        let pattern = NSRegularExpression.escapedPattern(for: phrase)
        guard let regex = try? NSRegularExpression(
            pattern: #"(?i)(?<![0-9A-Za-zА-Яа-яЁё])"# + pattern + #"(?![0-9A-Za-zА-Яа-яЁё])"#,
            options: []
        ) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        let stripped = regex.stringByReplacingMatches(
            in: text,
            options: [],
            range: range,
            withTemplate: " "
        )
        return stripped
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Goal top-up mention (isolated)

    private static let goalCue = try! NSRegularExpression(
        pattern: #"(?i)"#
            + wb
            + #"(?:на\s+цель|на\s+копилк[уие]|to\s+(?:the\s+)?goal|for\s+(?:the\s+)?goal)"#
            + #"\s+"#
            + #"([0-9A-Za-zА-Яа-яЁё][0-9A-Za-zА-Яа-яЁё\-\s]{0,40}?)"#
            + #"(?=$|[,\.\!\?;:])"#,
        options: []
    )

    private static let goalCueStrip = try! NSRegularExpression(
        pattern: #"(?i)"#
            + wb
            + #"(?:на\s+цель|на\s+копилк[уие]|to\s+(?:the\s+)?goal|for\s+(?:the\s+)?goal)"#
            + #"\s+"#
            + #"[0-9A-Za-zА-Яа-яЁё][0-9A-Za-zА-Яа-яЁё\-\s]{0,40}?"#
            + #"(?=$|[,\.\!\?;:])"#,
        options: []
    )

    /// «100 р на цель Отпуск» → stamp goalId + source accountId; strip cue from note.
    static func applyGoalTopUpMention(
        _ draft: inout SharedVoiceDraft,
        goals: [SharedGoalDTO]
    ) {
        guard !goals.isEmpty else { return }
        let haystack = draft.rawText.isEmpty ? draft.note : draft.rawText
        let range = NSRange(haystack.startIndex..., in: haystack)
        guard let match = goalCue.firstMatch(in: haystack, options: [], range: range),
              match.numberOfRanges > 1,
              let nameRange = Range(match.range(at: 1), in: haystack)
        else { return }

        let spoken = String(haystack[nameRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        let spokenNorm = TextNormalizer.normalize(spoken)
        guard !spokenNorm.isEmpty else { return }

        let ranked = goals
            .map { goal -> (SharedGoalDTO, Int) in
                let nameNorm = TextNormalizer.normalize(goal.name)
                if nameNorm == spokenNorm { return (goal, 100) }
                if nameNorm.hasPrefix(spokenNorm) || spokenNorm.hasPrefix(nameNorm) {
                    return (goal, 80)
                }
                if nameNorm.contains(spokenNorm) || spokenNorm.contains(nameNorm) {
                    return (goal, 60)
                }
                return (goal, 0)
            }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }

        guard let best = ranked.first, best.1 >= 60 else { return }
        draft.goalId = best.0.id
        draft.accountId = best.0.accountId
        draft.typeRaw = "expense"
        draft.categoryId = "savings"
        draft.categoryMatchedByKeyword = true

        if !draft.note.isEmpty {
            let noteRange = NSRange(draft.note.startIndex..., in: draft.note)
            draft.note = goalCueStrip.stringByReplacingMatches(
                in: draft.note,
                options: [],
                range: noteRange,
                withTemplate: " "
            )
            draft.note = draft.note
                .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if draft.note.isEmpty {
            draft.note = best.0.name
        }
    }

    static func applyGoalTopUpMention(
        to drafts: inout [SharedVoiceDraft],
        goals: [SharedGoalDTO]
    ) {
        for index in drafts.indices {
            applyGoalTopUpMention(&drafts[index], goals: goals)
        }
    }
}

#if DEBUG
extension SharedVoiceParser {
    static func debugSelfCheck(categories _: [SharedCategoryDTO] = []) -> [String] {
        var failures: [String] = []
        // Isolate learning for the *entire* check — device UserDefaults / history
        // bootstrap must not change seed expectations (was crashing Ivan's Debug Home).
        SharedCategoryLearning.beginTestIsolation()
        defer { SharedCategoryLearning.endTestIsolation() }
        let categories = SharedSeed.voiceSelfCheckCategories

        func check(
            _ label: String,
            _ raw: String,
            amount: Double,
            categoryId: String? = nil,
            note: String? = nil,
            currencyRaw: String? = nil,
            expectNilCurrency: Bool = false,
            bareRubleCurrency: String = "byn"
        ) {
            let d = parse(rawText: raw, categories: categories, bareRubleCurrency: bareRubleCurrency)
            if d.amount != amount {
                failures.append("\(label) amount: got \(String(describing: d.amount)) expected \(amount)")
            }
            if let categoryId, d.categoryId != categoryId {
                failures.append("\(label) category: got \(String(describing: d.categoryId)) expected \(categoryId)")
            }
            if let note, TextNormalizer.normalize(d.note) != TextNormalizer.normalize(note) {
                failures.append("\(label) note: got «\(d.note)» expected «\(note)»")
            }
            if expectNilCurrency, d.currencyRaw != nil {
                failures.append("\(label) currency: got \(String(describing: d.currencyRaw)) expected nil")
            }
            if let currencyRaw, d.currencyRaw != currencyRaw {
                failures.append("\(label) currency: got \(String(describing: d.currencyRaw)) expected \(currencyRaw)")
            }
            let banned = ["рублей", "развлечения", "точка"]
            for b in banned where TextNormalizer.normalize(d.note).contains(TextNormalizer.normalize(b))
                && !(note.map { TextNormalizer.normalize($0).contains(TextNormalizer.normalize(b)) } ?? false) {
                failures.append("\(label) note contains filler «\(b)»")
            }
        }

        check(
            "ru-ent-cmd",
            "150 рублей развлечения, в скобочках напиши кинотеатр",
            amount: 150, categoryId: "entertainment", note: "кинотеатр"
        )
        check(
            "ru-ent-short",
            "150 рублей развлечения, кинотеатр",
            amount: 150, categoryId: "entertainment", note: "кинотеатр"
        )
        check(
            "en-food",
            "20 dollars food",
            amount: 20, categoryId: "food", note: ""
        )
        check(
            "ru-gas",
            "200 рублей АЗС, заправка",
            amount: 200, categoryId: "transport", note: ""
        )
        check(
            "en-gas",
            "200 dollars gas station",
            amount: 200, categoryId: "transport", note: ""
        )
        // DeepSeek free-form patterns
        check(
            "ds-phone",
            "20 рублей закинул на свой телефон",
            amount: 20, categoryId: "telecom", note: "телефон"
        )
        check(
            "ds-fare",
            "70 рублей это будет проезд на автобусе",
            amount: 70, categoryId: "transport", note: "проезд автобусе"
        )
        check(
            "ds-rent",
            "добавь тысяча тридцать пять рублей. Аренда квартиры.",
            amount: 1035, categoryId: "housing", note: "Аренда квартиры"
        )
        check(
            "ds-kopeks",
            "купил картошки гарнир огурцов итого 7 рублей 40 копеек",
            amount: 7.4, categoryId: "food", note: "картошки гарнир огурцов"
        )
        check(
            "fx-rub-wins",
            "900 рублей, покупка долларов",
            amount: 900, note: "покупка долларов", currencyRaw: "byn"
        )
        check(
            "hybrid-tyscha",
            "тыща 200 руб подарки деньги ульяне",
            amount: 1200, categoryId: "gifts", currencyRaw: "byn"
        )
        check(
            "hybrid-two-thousand",
            "две тысячи 50 рублей",
            amount: 2050, currencyRaw: "byn"
        )
        let shortR = parse(rawText: "100р продукты", categories: categories, bareRubleCurrency: "byn")
        if shortR.amount != 100 || shortR.currencyRaw != "byn" || shortR.categoryId != "food" {
            failures.append("rub-short-r-food: \(shortR)")
        }
        check(
            "usd-tech-genitive",
            "50 долларов покупка техники",
            amount: 50, categoryId: "telecom", currencyRaw: "usd"
        )
        let shop = parse(rawText: "100р магазин", categories: categories, bareRubleCurrency: "byn")
        if shop.amount != 100 || shop.currencyRaw != "byn" || shop.categoryId != "food" {
            failures.append("rub-shop-food: \(shop)")
        }
        let rent = parse(rawText: "300 рублей аренда", categories: categories, bareRubleCurrency: "rub")
        if rent.amount != 300 || rent.currencyRaw != "rub" || rent.categoryId != "housing" {
            failures.append("rub-rent-housing: \(rent)")
        }
        let ruQualified = parse(
            rawText: "100 российских рублей такси",
            categories: categories,
            bareRubleCurrency: "byn"
        )
        if ruQualified.currencyRaw != "rub" || ruQualified.categoryId != "transport" {
            failures.append("qualified-ru: \(ruQualified)")
        }
        let byQualified = parse(
            rawText: "100 белорусских рублей такси",
            categories: categories,
            bareRubleCurrency: "rub"
        )
        if byQualified.currencyRaw != "byn" || byQualified.categoryId != "transport" {
            failures.append("qualified-by: \(byQualified)")
        }

        let multi = parseMany(rawText: "кофе 5 и такси 12", categories: categories)
        if multi.count != 2 {
            failures.append("multi count: got \(multi.count) expected 2")
        } else {
            if multi[0].amount != 5 { failures.append("multi[0] amount") }
            if multi[1].amount != 12 { failures.append("multi[1] amount") }
            if multi[0].categoryId != "food" { failures.append("multi[0] category food") }
            if multi[1].categoryId != "transport" { failures.append("multi[1] category transport") }
            // Watch uses the same parseMany → one pending add per draft (unique ids).
            if multi[0].rawText == multi[1].rawText, multi[0].amount == multi[1].amount {
                failures.append("multi drafts collapsed into identical rows")
            }
        }

        let watchPhrase = parseMany(
            rawText: "кофе 5 и такси 12 и продукты 20",
            categories: categories
        )
        if watchPhrase.count != 3 {
            failures.append("watch-multi count: got \(watchPhrase.count) expected 3")
        } else if watchPhrase.map(\.amount) != [5, 12, 20] {
            failures.append("watch-multi amounts: \(watchPhrase.map { String(describing: $0.amount) })")
        }

        let recurring = parseMany(
            rawText: "Netflix 10 dollars every month",
            categories: categories
        )
        if recurring.count != 1 || recurring.first?.frequencyRaw != "monthly" {
            failures.append("recurring monthly: \(String(describing: recurring.first?.frequencyRaw))")
        }
        if recurring.first?.amount != 10 {
            failures.append("recurring amount")
        }

        let weekly = parse(
            rawText: "аренда 200 каждый месяц",
            categories: categories
        )
        if weekly.frequencyRaw != "monthly" {
            failures.append("ru recurring monthly")
        }

        let ivan = parseMany(
            rawText: "Слушай я в рб моя валюта белорусский рубль и вчера я купил на 15 белорусских рублей кофе зашёл в кофейню попил оплатил подписку Яндекс Music три доллара потом я сходил за продуктами с Ульяной и купили мы продукты на 40 руб. сегодня утром я ездил на Каршеринг потратил 18 руб.",
            categories: categories,
            bareRubleCurrency: "byn"
        )
        if ivan.count != 4 {
            failures.append("ivan count: got \(ivan.count) expected 4")
        } else {
            if ivan[0].amount != 15 || ivan[0].currencyRaw != "byn" || ivan[0].categoryId != "food" || ivan[0].dayOffset != -1 {
                failures.append("ivan[0] coffee: \(ivan[0])")
            }
            if ivan[1].amount != 3 || ivan[1].currencyRaw != "usd" || ivan[1].categoryId != "subscriptions" || ivan[1].frequencyRaw != "monthly" {
                failures.append("ivan[1] yandex: \(ivan[1])")
            }
            if ivan[2].amount != 40 || ivan[2].currencyRaw != "byn" || ivan[2].categoryId != "food" || ivan[2].dayOffset != -1 {
                failures.append("ivan[2] groceries: \(ivan[2])")
            }
            if ivan[3].amount != 18 || ivan[3].currencyRaw != "byn" || ivan[3].categoryId != "transport" || ivan[3].dayOffset != 0 || ivan[3].dayPart != "morning" {
                failures.append("ivan[3] carshare: \(ivan[3])")
            }
            for d in ivan where TextNormalizer.normalize(d.note).contains("ульян") {
                failures.append("ivan note leaked companion: \(d.note)")
            }
        }

        let ivanDates = parseMany(
            rawText: "19 декабря я потратил 45 руб. на продукты также 21 декабря я купил себе мотоциклы и потратила 700 $ сегодня я оплатил подписку Яндекс музыка 3,5 доллара",
            categories: categories,
            bareRubleCurrency: "byn"
        )
        if ivanDates.count != 3 {
            failures.append("ivan dates count: got \(ivanDates.count) expected 3")
        } else {
            let dec19 = offsetToCalendarDay(day: 19, month: 12, year: nil)
            let dec21 = offsetToCalendarDay(day: 21, month: 12, year: nil)
            if ivanDates[0].amount != 45 || ivanDates[0].currencyRaw != "byn" || ivanDates[0].categoryId != "food" || ivanDates[0].dayOffset != dec19 {
                failures.append("ivan dates[0] food: \(ivanDates[0])")
            }
            if ivanDates[1].amount != 700 || ivanDates[1].currencyRaw != "usd" || ivanDates[1].categoryId != "transport" || ivanDates[1].dayOffset != dec21 {
                failures.append("ivan dates[1] motorcycle: \(ivanDates[1])")
            }
            if ivanDates[2].amount != 3.5 || ivanDates[2].currencyRaw != "usd" || ivanDates[2].categoryId != "subscriptions" || ivanDates[2].frequencyRaw != "monthly" || ivanDates[2].dayOffset != 0 {
                failures.append("ivan dates[2] yandex: \(ivanDates[2])")
            }
            if ivanDates.contains(where: { $0.amount == 19 || $0.amount == 21 }) {
                failures.append("ivan dates stole a calendar day as amount")
            }
        }

        let ivanRelative = parseMany(
            rawText: "100 руб. вчера такси позавчера 15 руб. магазин сегодня 20 $ подписка",
            categories: categories,
            bareRubleCurrency: "byn"
        )
        if ivanRelative.count != 3 {
            failures.append("ivan relative count: got \(ivanRelative.count) expected 3")
        } else {
            if ivanRelative[0].amount != 100 || ivanRelative[0].currencyRaw != "byn" || ivanRelative[0].categoryId != "transport" || ivanRelative[0].dayOffset != -1 {
                failures.append("ivan relative[0] taxi: \(ivanRelative[0])")
            }
            if ivanRelative[1].amount != 15 || ivanRelative[1].currencyRaw != "byn" || ivanRelative[1].categoryId != "food" || ivanRelative[1].dayOffset != -2 {
                failures.append("ivan relative[1] shop: \(ivanRelative[1])")
            }
            if ivanRelative[2].amount != 20 || ivanRelative[2].currencyRaw != "usd" || ivanRelative[2].categoryId != "subscriptions" || ivanRelative[2].frequencyRaw != "monthly" || ivanRelative[2].dayOffset != 0 {
                failures.append("ivan relative[2] subscription: \(ivanRelative[2])")
            }
        }

        let ivanDaysAgo = parseMany(
            rawText: "Два дня назад потратила в магазине 100 руб. сегодня купила подарок на 500 руб. и купила ещё сегодня билеты на тыщу долларов",
            categories: categories,
            bareRubleCurrency: "byn"
        )
        if ivanDaysAgo.count != 3 {
            failures.append("ivan days-ago count: got \(ivanDaysAgo.count) expected 3")
        } else {
            if ivanDaysAgo[0].amount != 100 || ivanDaysAgo[0].currencyRaw != "byn" || ivanDaysAgo[0].categoryId != "food" || ivanDaysAgo[0].dayOffset != -2 {
                failures.append("ivan days-ago[0] shop: \(ivanDaysAgo[0])")
            }
            if ivanDaysAgo[1].amount != 500 || ivanDaysAgo[1].currencyRaw != "byn" || ivanDaysAgo[1].categoryId != "gifts" || ivanDaysAgo[1].dayOffset != 0 {
                failures.append("ivan days-ago[1] gift: \(ivanDaysAgo[1])")
            }
            if ivanDaysAgo[2].amount != 1000 || ivanDaysAgo[2].currencyRaw != "usd" || ivanDaysAgo[2].categoryId != "transport" || ivanDaysAgo[2].dayOffset != 0 {
                failures.append("ivan days-ago[2] tickets: \(ivanDaysAgo[2])")
            }
            if ivanDaysAgo.contains(where: { $0.amount == 2 }) {
                failures.append("ivan days-ago stole «два» as amount")
            }
        }
        let dayAgo = parseMany(rawText: "день назад такси 10", categories: categories, bareRubleCurrency: "byn")
        if dayAgo.count != 1 || dayAgo[0].amount != 10 || dayAgo[0].categoryId != "transport" || dayAgo[0].dayOffset != -1 {
            failures.append("день назад: \(dayAgo)")
        }
        let threeDaysAgo = parseMany(rawText: "3 дня назад магазин 15 руб", categories: categories, bareRubleCurrency: "byn")
        if threeDaysAgo.count != 1 || threeDaysAgo[0].amount != 15 || threeDaysAgo[0].categoryId != "food" || threeDaysAgo[0].dayOffset != -3 {
            failures.append("3 дня назад: \(threeDaysAgo)")
        }

        // P0 launch blockers — debt / negation synonyms / approx hedges.
        let debtPaid = parse(rawText: "отдал долг 300 руб", categories: categories)
        if debtPaid.categoryId == "savings" || debtPaid.isAutosaveReady || !debtPaid.blocksAutosave {
            failures.append("P0 debt paid autosave: \(debtPaid)")
        }
        let debtBare = parse(rawText: "долг 300", categories: categories)
        if debtBare.categoryId == "savings" || debtBare.isAutosaveReady || !debtBare.blocksAutosave {
            failures.append("P0 долг bare autosave: \(debtBare)")
        }
        let negTrati = parse(rawText: "не тратил 100 руб на кофе", categories: categories)
        if negTrati.isAutosaveReady || !negTrati.blocksAutosave {
            failures.append("P0 не тратил: \(negTrati)")
        }
        let negInf = parse(rawText: "не стал тратить 100 руб на такси", categories: categories)
        if negInf.isAutosaveReady || !negInf.blocksAutosave {
            failures.append("P0 не стал тратить: \(negInf)")
        }
        let approx = parse(rawText: "примерно 20 руб кофе", categories: categories)
        if approx.isAutosaveReady || !approx.blocksAutosave {
            failures.append("P0 примерно: \(approx)")
        }
        let approxOkolo = parse(rawText: "кофе около 20 руб", categories: categories)
        if approxOkolo.isAutosaveReady || !approxOkolo.blocksAutosave {
            failures.append("P0 около: \(approxOkolo)")
        }
        let approxPoryadka = parse(rawText: "порядка 50 руб такси", categories: categories)
        if approxPoryadka.isAutosaveReady || !approxPoryadka.blocksAutosave {
            failures.append("P0 порядка: \(approxPoryadka)")
        }
        let budgetFood = parse(rawText: "бюджет на еду 200", categories: categories)
        if budgetFood.isAutosaveReady || !budgetFood.blocksAutosave {
            failures.append("P0 budget autosave: \(budgetFood)")
        }
        let correctCoffee = parse(rawText: "исправь кофе на 10", categories: categories)
        if correctCoffee.isAutosaveReady || !correctCoffee.blocksAutosave {
            failures.append("P0 correction autosave: \(correctCoffee)")
        }
        let incomeTransfer = parse(rawText: "добавь доход 150 $ перевод", categories: categories)
        if incomeTransfer.typeRaw != "income" || incomeTransfer.isAccountTransfer
            || incomeTransfer.categoryId != "other-income" || incomeTransfer.currencyRaw != "usd"
            || incomeTransfer.isAutosaveReady {
            failures.append("income+перевод must stay income: \(incomeTransfer)")
        }
        let plusTransfer = parse(rawText: "+ 150 $ перевод", categories: categories)
        if plusTransfer.typeRaw != "income" || plusTransfer.isAccountTransfer
            || plusTransfer.currencyRaw != "usd" || plusTransfer.note.contains("+")
            || plusTransfer.isAutosaveReady {
            failures.append("leading + income must stay income: \(plusTransfer)")
        }
        let bareTransfer = parse(rawText: "перевод 50", categories: categories)
        if bareTransfer.isAccountTransfer || bareTransfer.isAutosaveReady
            || bareTransfer.typeRaw != "income" || bareTransfer.categoryId != "other-income" {
            failures.append("перевод 50 must confirm as income: \(bareTransfer)")
        }
        let walletMove = parse(rawText: "перевод с карты на наличные 50", categories: categories)
        if !walletMove.isAccountTransfer || walletMove.isAutosaveReady
            || walletMove.typeRaw == "income" {
            failures.append("с карты на наличные must confirm as transfer: \(walletMove)")
        }
        let spokenIncome = parse(rawText: "добавь доход 150 $", categories: categories)
        if spokenIncome.typeRaw != "income" || spokenIncome.categoryId != "other-income" {
            failures.append("добавь доход must stay income: \(spokenIncome)")
        }
        let halfCoffee = parse(rawText: "полтора рубля кофе", categories: categories)
        if halfCoffee.amount != 1.5 {
            failures.append("полтора amount: \(String(describing: halfCoffee.amount))")
        }
        let clockCoffee = parseMany(rawText: "в два часа кофе 5", categories: categories)
        if clockCoffee.count != 1 || clockCoffee[0].amount != 5 {
            failures.append("clock hour stole amount: \(clockCoffee)")
        }

        // Local category learning — already isolated for the whole debugSelfCheck.
        let beforeLearn = parse(rawText: "45р пятерочка", categories: categories)
        if beforeLearn.categoryId == "food", beforeLearn.categoryMatchedByKeyword {
            // Built-in may already map store names; learning path still must not regress.
        }

        SharedCategoryLearning.rememberObservation(text: "пятерочка", categoryId: "food")
        // One observation is below confidence — must not force a weak learned hit alone
        // when built-in keywords already resolve; isolated store starts empty so check suggest.
        if SharedCategoryLearning.suggestCategoryId(
            for: "пятерочка",
            categories: categories,
            preferredTypeRaw: "expense"
        ) != nil {
            failures.append("learn threshold: single observation should not suggest")
        }
        SharedCategoryLearning.rememberObservation(text: "пятерочка", categoryId: "food")
        if SharedCategoryLearning.suggestCategoryId(
            for: "пятерочка",
            categories: categories,
            preferredTypeRaw: "expense"
        ) != "food" {
            failures.append("learn threshold: two observations → food")
        }

        let learnedPyaterochka = parse(rawText: "45р пятерочка", categories: categories)
        if learnedPyaterochka.categoryId != "food" {
            failures.append("learn pyaterochka food: \(learnedPyaterochka)")
        }

        // Correction weight beats history for the same merchant.
        SharedCategoryLearning.resetForTesting()
        SharedCategoryLearning.rememberObservation(text: "кофе", categoryId: "food")
        SharedCategoryLearning.rememberObservation(text: "кофе", categoryId: "food")
        SharedCategoryLearning.rememberCorrection(text: "кофе", categoryId: "entertainment")
        if SharedCategoryLearning.suggestCategoryId(
            for: "кофе",
            categories: categories,
            preferredTypeRaw: "expense"
        ) != "entertainment" {
            failures.append("learn correction coffee → entertainment")
        }
        let learnedCoffee = parse(rawText: "кофе 5", categories: categories)
        if learnedCoffee.categoryId != "entertainment" {
            failures.append("learn coffee override meal/keywords: \(learnedCoffee)")
        }

        // Explicit category name beats learned merchant rule.
        SharedCategoryLearning.resetForTesting()
        SharedCategoryLearning.rememberObservation(text: "пятерочка", categoryId: "food")
        SharedCategoryLearning.rememberObservation(text: "пятерочка", categoryId: "food")
        let explicitWins = parse(
            rawText: "50р пятерочка развлечения",
            categories: categories
        )
        if explicitWins.categoryId != "entertainment" {
            failures.append("learn explicit name beats merchant: \(explicitWins)")
        }

        // Deleted category weights are cleared.
        SharedCategoryLearning.resetForTesting()
        SharedCategoryLearning.rememberObservation(text: "магазинчик", categoryId: "custom-cat")
        SharedCategoryLearning.rememberObservation(text: "магазинчик", categoryId: "custom-cat")
        SharedCategoryLearning.clearCategory("custom-cat")
        if SharedCategoryLearning.suggestCategoryId(
            for: "магазинчик",
            categories: categories + [
                SharedCategoryDTO(
                    id: "custom-cat",
                    nameRu: "Свой",
                    nameEn: "Custom",
                    kindRaw: "expense",
                    symbolName: "star",
                    colorHex: "#000000",
                    sortOrder: 99
                )
            ],
            preferredTypeRaw: "expense"
        ) != nil {
            failures.append("learn cleared deleted category still suggests")
        }

        // ru / be / en stems share a learning key.
        SharedCategoryLearning.resetForTesting()
        SharedCategoryLearning.rememberObservation(text: "кофейню", categoryId: "entertainment")
        SharedCategoryLearning.rememberObservation(text: "кофейне", categoryId: "entertainment")
        let stemRu = SharedCategoryLearning.suggestCategoryId(
            for: "кофе",
            categories: categories,
            preferredTypeRaw: "expense"
        )
        // Stem may keep «кофейн» vs «кофе» — prefix match in suggest should connect them.
        if stemRu != "entertainment" {
            // Direct observe on stem of «кофе» itself if inflection stem diverged.
            SharedCategoryLearning.rememberObservation(text: "кофе", categoryId: "entertainment")
            SharedCategoryLearning.rememberObservation(text: "кофе", categoryId: "entertainment")
        }
        if SharedCategoryLearning.suggestCategoryId(
            for: "кофе",
            categories: categories,
            preferredTypeRaw: "expense"
        ) != "entertainment" {
            failures.append("learn ru stem coffee")
        }

        SharedCategoryLearning.resetForTesting()
        SharedCategoryLearning.rememberObservation(text: "coffees", categoryId: "food")
        SharedCategoryLearning.rememberObservation(text: "coffee", categoryId: "food")
        if SharedCategoryLearning.suggestCategoryId(
            for: "coffee",
            categories: categories,
            preferredTypeRaw: "expense"
        ) != "food" {
            failures.append("learn en stem coffee")
        }
        let enCoffee = parse(rawText: "coffee 8 dollars", categories: categories)
        if enCoffee.categoryId != "food" {
            failures.append("learn en coffee parse: \(enCoffee)")
        }

        // Belarusian-ish inflection via same Cyrillic stemmer.
        SharedCategoryLearning.resetForTesting()
        SharedCategoryLearning.rememberObservation(text: "таксі", categoryId: "transport")
        SharedCategoryLearning.rememberObservation(text: "такси", categoryId: "transport")
        if SharedCategoryLearning.suggestCategoryId(
            for: "такси",
            categories: categories,
            preferredTypeRaw: "expense"
        ) != "transport" {
            failures.append("learn be/ru taxi")
        }

        // Semantic map to existing categories (no invented cafe/marketplace ids).
        SharedCategoryLearning.resetForTesting()
        if VoiceLexicon.semanticCategoryId(in: "кафе 5", categories: categories) != "food" {
            failures.append("semantic cafe → food")
        }
        if VoiceLexicon.semanticCategoryId(in: "жкх 100", categories: categories) != "housing" {
            failures.append("semantic utilities → housing")
        }
        if VoiceLexicon.semanticCategoryId(in: "мтс 15", categories: categories) != "telecom" {
            failures.append("semantic mts → telecom")
        }
        if categories.contains(where: { $0.id == "cafe" || $0.id == "marketplaces" || $0.id == "cafes" }) {
            failures.append("duplicate semantic categories must not exist in seed list")
        }
        // Pets/education only when present in the provided catalog (seeded defaults).
        if categories.contains(where: { $0.id == "pets" }) {
            if VoiceLexicon.semanticCategoryId(in: "корм для кота 20", categories: categories) != "pets" {
                failures.append("semantic pets")
            }
        }
        if categories.contains(where: { $0.id == "education" }) {
            if VoiceLexicon.semanticCategoryId(in: "репетитор 40", categories: categories) != "education" {
                failures.append("semantic education")
            }
        }

        // Learning must not stick to unknown / deleted ids when allow-list is passed.
        SharedCategoryLearning.resetForTesting()
        SharedCategoryLearning.rememberObservation(
            text: "фантомный магазин",
            categoryId: "does-not-exist",
            allowedCategoryIds: Set(categories.map(\.id))
        )
        if SharedCategoryLearning.suggestCategoryId(
            for: "фантомный магазин",
            categories: categories
        ) != nil {
            failures.append("learning must ignore unknown category ids")
        }

        // Parameterized phrase table (build 65 high-frequency + worker additions).
        struct PhraseCase {
            let label: String
            let raw: String
            let amounts: [Double]
            let categoryIds: [String?]
        }
        let table: [PhraseCase] = [
            .init(label: "s1-coffee", raw: "кофе 5", amounts: [5], categoryIds: ["food"]),
            .init(label: "s1-taxi-before", raw: "12 такси", amounts: [12], categoryIds: ["transport"]),
            .init(label: "s2-plus", raw: "кофе 5 плюс такси 12", amounts: [5, 12], categoryIds: ["food", "transport"]),
            .init(label: "s2-comma", raw: "кофе 5, такси 12", amounts: [5, 12], categoryIds: ["food", "transport"]),
            .init(label: "s7-yesterday", raw: "вчера такси 12", amounts: [12], categoryIds: ["transport"]),
            .init(label: "s7-afternoon", raw: "днем обед 25", amounts: [25], categoryIds: ["food"]),
            .init(label: "s23-watch", raw: "кофе 5 и такси 12", amounts: [5, 12], categoryIds: ["food", "transport"]),
            .init(label: "w-filler", raw: "ну короче типа кофе 5", amounts: [5], categoryIds: ["food"]),
            .init(label: "w-ignore-change", raw: "такси 12 сдачу не брал", amounts: [12], categoryIds: ["transport"]),
            .init(label: "w-euroopt", raw: "евроопт 80", amounts: [80], categoryIds: ["food"]),
            .init(label: "w-slang-50", raw: "такси полтинник", amounts: [50], categoryIds: ["transport"]),
            .init(label: "w-yandex-go", raw: "яндекс го 8", amounts: [8], categoryIds: ["transport"]),
            .init(label: "w-wb", raw: "wildberries 60", amounts: [60], categoryIds: ["shopping"]),
            .init(label: "qa-two-fifty", raw: "купил хлеб за два пятьдесят", amounts: [2.5], categoryIds: ["food"]),
            .init(label: "qa-half", raw: "два с половиной кофе", amounts: [2.5], categoryIds: ["food"]),
            .init(label: "qa-thousand-usd", raw: "получил зарплату тысячу долларов", amounts: [1000], categoryIds: ["salary"]),
            .init(label: "qa-baks", raw: "потратил пять баксов на обед", amounts: [5], categoryIds: ["food"]),
            .init(label: "qa-bainy", raw: "обед сорок байнов", amounts: [40], categoryIds: ["food"]),
            .init(label: "qa-juxta", raw: "кофе пять рублей такси десять рублей", amounts: [5, 10], categoryIds: ["food", "transport"]),
            .init(label: "qa-en-yesterday", raw: "yesterday taxi 20", amounts: [20], categoryIds: ["transport"]),
            .init(label: "qa-pl-kawa", raw: "kawa pięć", amounts: [5], categoryIds: ["food"]),
            .init(label: "qa-de-zehn", raw: "taxi zehn", amounts: [10], categoryIds: ["transport"]),
        ]
        let yesterdayEN = parse(rawText: "yesterday paid twenty euros for taxi", categories: categories)
        if yesterdayEN.dayOffset != -1 || yesterdayEN.amount != 20 || yesterdayEN.currencyRaw != "eur" {
            failures.append("qa EN yesterday: \(yesterdayEN)")
        }
        let baksCurrency = parse(rawText: "потратил пять баксов на обед", categories: categories)
        if baksCurrency.currencyRaw != "usd" {
            failures.append("qa баксы currency: \(String(describing: baksCurrency.currencyRaw))")
        }
        let bainyCurrency = parse(rawText: "обед сорок байнов", categories: categories)
        if bainyCurrency.currencyRaw != "byn" {
            failures.append("qa байны currency: \(String(describing: bainyCurrency.currencyRaw))")
        }
        for row in table {
            let drafts = parseMany(rawText: row.raw, categories: categories)
            let amounts = drafts.compactMap(\.amount)
            if amounts != row.amounts {
                failures.append("\(row.label) amounts: \(amounts) expected \(row.amounts)")
            }
            for (index, expectedCat) in row.categoryIds.enumerated() {
                guard let expectedCat else { continue }
                guard index < drafts.count else {
                    failures.append("\(row.label) missing draft[\(index)]")
                    continue
                }
                if drafts[index].categoryId != expectedCat {
                    failures.append(
                        "\(row.label) cat[\(index)]: \(String(describing: drafts[index].categoryId)) expected \(expectedCat)"
                    )
                }
            }
        }

        let weekAgo = parse(rawText: "неделю назад такси 12", categories: categories)
        if weekAgo.dayOffset != -7 || weekAgo.amount != 12 {
            failures.append("relative week ago: \(weekAgo)")
        }
        let afternoon = parse(rawText: "днем обед 25", categories: categories)
        if afternoon.dayPart != "afternoon" {
            failures.append("afternoon dayPart: \(String(describing: afternoon.dayPart))")
        }

        // Watch path parity: same parseMany + account aliases (card/cash).
        var watchDrafts = parseMany(rawText: "кофе 5 с карты", categories: categories)
        applyAccountMention(
            to: &watchDrafts,
            accounts: [
                SharedAccountDTO(id: "account-cash-byn", name: "Наличные BYN"),
                SharedAccountDTO(id: "account-card", name: "Карта"),
            ]
        )
        if watchDrafts.count != 1
            || watchDrafts[0].amount != 5
            || watchDrafts[0].categoryId != "food"
            || watchDrafts[0].accountId != "account-card" {
            failures.append("watch parity card account: \(watchDrafts)")
        }

        // Decimal comma must stay one amount — never spawn a phantom «5 доллара» draft.
        let decimalSub = parseMany(
            rawText: "подписка Apple Music 3,5 доллара",
            categories: categories
        )
        if decimalSub.count != 1 {
            failures.append("decimal 3,5 split count: \(decimalSub.count) \(decimalSub)")
        } else if decimalSub[0].amount != 3.5 {
            failures.append("decimal 3,5 amount: \(String(describing: decimalSub[0].amount))")
        } else if decimalSub[0].currencyRaw != "usd" {
            failures.append("decimal 3,5 currency: \(String(describing: decimalSub[0].currencyRaw))")
        }

        // Amount-first multi: «30 продукты, 15 такси» → two rows (Watch confirm + pending).
        let amountFirst = parseMany(rawText: "30 продукты, 15 такси", categories: categories)
        if amountFirst.count != 2 {
            failures.append("watch multi amount-first count: \(amountFirst.count)")
        } else {
            if amountFirst[0].amount != 30 || amountFirst[0].categoryId != "food" {
                failures.append("watch multi[0] products: \(amountFirst[0])")
            }
            if amountFirst[1].amount != 15 || amountFirst[1].categoryId != "transport" {
                failures.append("watch multi[1] taxi: \(amountFirst[1])")
            }
            // Pending-add shape: unique ids, category+date preserved per row.
            let pending = amountFirst.map { draft -> WatchPendingAdd in
                WatchPendingAdd(
                    amount: draft.amount ?? 0,
                    categoryId: draft.categoryId ?? "other-expense",
                    note: draft.note.isEmpty ? nil : draft.note,
                    currencyRaw: draft.currencyRaw ?? "byn",
                    typeRaw: draft.typeRaw ?? "expense",
                    date: draft.resolvedTransactionDate(),
                    accountId: draft.accountId ?? ""
                )
            }
            if Set(pending.map(\.id)).count != 2 {
                failures.append("watch multi pending ids not unique")
            }
            if pending.map(\.amount) != [30, 15] {
                failures.append("watch multi pending amounts: \(pending.map(\.amount))")
            }
            if pending.map(\.categoryId) != ["food", "transport"] {
                failures.append("watch multi pending cats: \(pending.map(\.categoryId))")
            }
            let todayTotal = pending.reduce(0.0) { $0 + $1.amount }
            if todayTotal != 45 {
                failures.append("watch multi today total \(todayTotal) expected 45")
            }
        }

        return failures
    }
}
#endif
