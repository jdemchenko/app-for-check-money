import Foundation

/// Belarusian speech bridge for voice input.
///
/// Apple limitation (honest): `SFSpeechRecognizer.supportedLocales()` follows keyboard
/// Dictation languages. Belarusian (`be` / `be-BY`) is a QuickType keyboard language but
/// is **not** a Dictation / Speech locale (Apple feature matrix lists Russian (Russia),
/// not Belarusian). `SpeechAnalyzer` / `SpeechTranscriber` use the same locale assets —
/// there is no on-device `be-BY` recognizer to invent. Practical path: listen with `ru-RU`,
/// bias via `contextualStrings`, then fold Belarusian lexicon into the shared RU parser.
enum BelarusianVoiceSupport {
    /// Apple Speech has no Belarusian recognizer locale on our iOS 18+ target.
    static let appleRecognizerLocaleSupported = false

    /// Hints for `SFSpeechAudioBufferRecognitionRequest.contextualStrings` on the ru lane.
    /// Biases the Russian on-device model toward common BY money phrases.
    static let contextualStrings: [String] = [
        // Numbers
        "пяць", "дзве", "тры", "трыста", "дваццаць", "тысяча", "тысячы", "тышча",
        "паўтара", "паўтары",
        "адзін", "дзесяць", "сто", "дзвесце", "чатыры", "шэсць", "сем", "восем", "дзевяць",
        "сорак", "пяцьдзесят", "шэсцьдзесят", "семдзесят", "восемдзесят", "дзевяноста",
        // Currency + short money phrases (helps against Latin garbage like «Pero Lo»)
        "рубель", "рублі", "рублёў", "рублеў", "капейкі", "капеек", "капейка", "бел рублі",
        "пяць рублёў", "дзесяць рублёў", "дваццаць рублёў", "трыста рублёў",
        // Verbs / money talk
        "купіў", "купіла", "патраціў", "патраціла", "аплата", "аплаціў",
        "атрымаў", "атрымала", "зарплата", "зарплату", "заробак",
        // Categories / everyday
        "хлеб", "малако", "праезд", "ежа", "прадукты", "кава", "каву",
        "таксі", "аўтобус", "квартплата",
    ]

    /// Whole-token / short-phrase map: Belarusian (and ru-ASR akanye forms) → Russian stems
    /// the shared parser already understands. Applied inside `TextNormalizer.normalize`.
    private static let phraseFolds: [(String, String)] = [
        // Multi-word first
        ("дзве тысячы", "две тысячи"),
        ("дзве тысяча", "две тысячи"),
        ("тры тысячы", "три тысячи"),
        ("бел рублі", "белорусских рублей"),
        ("бел рублёў", "белорусских рублей"),
        ("беларускіх рублёў", "белорусских рублей"),
        ("беларускіх рублёу", "белорусских рублей"),
    ]

    private static let tokenFolds: [String: String] = [
        // Numbers — ones / teens
        "нуль": "ноль",
        "адзін": "один", "адна": "одна",
        "дзве": "две",
        "тры": "три",
        "чатыры": "четыре",
        "пяць": "пять",
        "шэсць": "шесть",
        "сем": "семь",
        "восем": "восемь",
        "дзевяць": "девять",
        "дзесяць": "десять",
        "адзінаццаць": "одиннадцать",
        "дванаццаць": "двенадцать",
        "трынаццаць": "тринадцать",
        "чатырнаццаць": "четырнадцать",
        "пятнаццаць": "пятнадцать",
        "шаснаццаць": "шестнадцать",
        "семнаццаць": "семнадцать",
        "васемнаццаць": "восемнадцать",
        "дзевятнаццаць": "девятнадцать",
        // Tens / hundreds / thousands
        "дваццаць": "двадцать",
        "трыццаць": "тридцать",
        "сорак": "сорок",
        "пяцьдзесят": "пятьдесят",
        "шэсцьдзесят": "шестьдесят",
        "семдзесят": "семьдесят",
        "восемдзесят": "восемьдесят",
        "дзевяноста": "девяносто",
        "дзвесце": "двести",
        "трыста": "триста",
        "чатырыста": "четыреста",
        "пяцьсот": "пятьсот",
        "шэсцьсот": "шестьсот",
        "семсот": "семьсот",
        "восемсот": "восемьсот",
        "дзевяцьсот": "девятьсот",
        "паўтара": "полтора",
        "паўтары": "полторы",
        "паўтараста": "полтораста",
        "тысяча": "тысяча",
        "тысячы": "тысячи",
        "тысяч": "тысяч",
        "тысячу": "тысячу",
        "тышча": "тыща",
        "тышчы": "тыщи",
        // Currency
        "рубель": "рубль",
        "рублі": "рублей",
        "рубля": "рубля",
        "рублёў": "рублей",
        "рублеў": "рублей",
        "рублеу": "рублей",
        "рублёу": "рублей",
        "рублев": "рублей",
        "капейка": "копейка",
        "капейкі": "копейки",
        "капеек": "копеек",
        "капейку": "копейку",
        "долар": "доллар",
        "долара": "доллара",
        "долары": "доллары",
        "долараў": "долларов",
        "долароу": "долларов",
        "доларов": "долларов",
        "баксаў": "баксов",
        "байноў": "байнов",
        // Verbs / income-expense cues
        "купіў": "купил",
        "купіла": "купила",
        "купілі": "купили",
        "куплю": "купил",
        "патраціў": "потратил",
        "патраціла": "потратила",
        "патрацілі": "потратили",
        "аплаціў": "оплатил",
        "аплаціла": "оплатила",
        "аплата": "оплата",
        "атрымаў": "получил",
        "атрымала": "получила",
        "атрымалі": "получили",
        "зарабіў": "заработал",
        "зарабіла": "заработала",
        "заробак": "зарплата",
        "зарплату": "зарплату",
        "зарплата": "зарплата",
        // Everyday / categories (incl. akanye forms ru-ASR may emit)
        "хлеб": "хлеб",
        "хлеба": "хлеба",
        "малако": "молоко",
        "малака": "молока",
        "молоко": "молоко",
        "праезд": "проезд",
        "ежа": "еда",
        "ежы": "еды",
        "прадукты": "продукты",
        "прадуктаў": "продуктов",
        "кава": "кофе",
        "каву": "кофе",
        "кавы": "кофе",
        "таксі": "такси",
        "аўтобус": "автобус",
        "аўтобусе": "автобусе",
        "квартплата": "квартплата",
        "і": "и",
    ]

    /// Fold Belarusian tokens before the shared RU/EN parser runs.
    static func foldSpeech(_ text: String) -> String {
        var s = text.lowercased()
        for (from, to) in phraseFolds {
            s = s.replacingOccurrences(of: from, with: to)
        }
        // Tokenize on non-letters/digits so «рублёў,» still folds.
        let scalars = Array(s.unicodeScalars)
        var out = ""
        var i = 0
        while i < scalars.count {
            let sc = scalars[i]
            if CharacterSet.letters.contains(sc) || CharacterSet.decimalDigits.contains(sc) {
                var j = i + 1
                while j < scalars.count {
                    let n = scalars[j]
                    if CharacterSet.letters.contains(n) || CharacterSet.decimalDigits.contains(n) {
                        j += 1
                    } else {
                        break
                    }
                }
                let token = String(String.UnicodeScalarView(scalars[i..<j]))
                out += tokenFolds[token] ?? token
                i = j
            } else {
                out += String(sc)
                i += 1
            }
        }
        return out
    }

    /// True when the transcript still shows Belarusian orthography / lexicon (be-hint for scoring).
    static func looksBelarusian(_ text: String) -> Bool {
        let lower = text.lowercased()
        if lower.contains("ў") || lower.contains("і") { return true }
        if lower.contains("дж") || lower.contains("дз") { return true }
        for key in tokenFolds.keys where key.count >= 4 {
            if lower.contains(key) { return true }
        }
        return false
    }
}
