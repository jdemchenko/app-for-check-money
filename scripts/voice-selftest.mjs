#!/usr/bin/env node
/**
 * Logic self-test gate mirroring Swift VoiceParser + CategoryMatcher + SeedData keywords.
 * Runs on Linux without Xcode. Keep in sync when changing Services/*.swift.
 */

/** Mirrors `BelarusianVoiceSupport.foldSpeech` + `TextNormalizer.normalize`. */
const BE_PHRASE_FOLDS = [
  ["дзве тысячы", "две тысячи"],
  ["дзве тысяча", "две тысячи"],
  ["тры тысячы", "три тысячи"],
  ["бел рублі", "белорусских рублей"],
  ["бел рублёў", "белорусских рублей"],
  ["беларускіх рублёў", "белорусских рублей"],
  ["беларускіх рублёу", "белорусских рублей"],
];
const BE_TOKEN_FOLDS = {
  нуль: "ноль",
  адзін: "один",
  адна: "одна",
  дзве: "две",
  тры: "три",
  чатыры: "четыре",
  пяць: "пять",
  шэсць: "шесть",
  сем: "семь",
  восем: "восемь",
  дзевяць: "девять",
  дзесяць: "десять",
  адзінаццаць: "одиннадцать",
  дванаццаць: "двенадцать",
  трынаццаць: "тринадцать",
  чатырнаццаць: "четырнадцать",
  пятнаццаць: "пятнадцать",
  шаснаццаць: "шестнадцать",
  семнаццаць: "семнадцать",
  васемнаццаць: "восемнадцать",
  дзевятнаццаць: "девятнадцать",
  дваццаць: "двадцать",
  трыццаць: "тридцать",
  сорак: "сорок",
  пяцьдзесят: "пятьдесят",
  шэсцьдзесят: "шестьдесят",
  семдзесят: "семьдесят",
  восемдзесят: "восемьдесят",
  дзевяноста: "девяносто",
  дзвесце: "двести",
  трыста: "триста",
  чатырыста: "четыреста",
  пяцьсот: "пятьсот",
  шэсцьсот: "шестьсот",
  семсот: "семьсот",
  восемсот: "восемьсот",
  дзевяцьсот: "девятьсот",
  паўтара: "полтора",
  паўтары: "полторы",
  паўтараста: "полтораста",
  тысяча: "тысяча",
  тысячы: "тысячи",
  тысяч: "тысяч",
  тысячу: "тысячу",
  тышча: "тыща",
  тышчы: "тыщи",
  долар: "доллар",
  долара: "доллара",
  долары: "доллары",
  долараў: "долларов",
  долароу: "долларов",
  доларов: "долларов",
  баксаў: "баксов",
  байноў: "байнов",
  рубель: "рубль",
  рублі: "рублей",
  рубля: "рубля",
  рублёў: "рублей",
  рублеў: "рублей",
  рублеу: "рублей",
  рублёу: "рублей",
  рублев: "рублей",
  капейка: "копейка",
  капейкі: "копейки",
  капеек: "копеек",
  капейку: "копейку",
  купіў: "купил",
  купіла: "купила",
  купілі: "купили",
  куплю: "купил",
  патраціў: "потратил",
  патраціла: "потратила",
  патрацілі: "потратили",
  аплаціў: "оплатил",
  аплаціла: "оплатила",
  аплата: "оплата",
  атрымаў: "получил",
  атрымала: "получила",
  атрымалі: "получили",
  зарабіў: "заработал",
  зарабіла: "заработала",
  заробак: "зарплата",
  зарплату: "зарплату",
  зарплата: "зарплата",
  хлеб: "хлеб",
  хлеба: "хлеба",
  малако: "молоко",
  малака: "молока",
  молоко: "молоко",
  праезд: "проезд",
  ежа: "еда",
  ежы: "еды",
  прадукты: "продукты",
  прадуктаў: "продуктов",
  кава: "кофе",
  каву: "кофе",
  кавы: "кофе",
  таксі: "такси",
  аўтобус: "автобус",
  аўтобусе: "автобусе",
  квартплата: "квартплата",
  і: "и",
};

function foldBelarusianSpeech(text) {
  let s = String(text).toLowerCase();
  for (const [from, to] of BE_PHRASE_FOLDS) s = s.split(from).join(to);
  return s.replace(/[\p{L}\p{N}]+/gu, (token) => BE_TOKEN_FOLDS[token] ?? token);
}

function normalize(text) {
  let s = foldBelarusianSpeech(text).replace(/ё/g, "е");
  s = s.replace(/і/g, "и").replace(/ў/g, "у").replace(/ґ/g, "г");
  // Ukrainian / typographic apostrophes («пʼять» → «пять»).
  s = s.replace(/[''`´ʼʹʻʼ’]/g, "");
  // Protect decimal commas/dots (`3,5` / `7.40`) before punctuation → space.
  s = s.replace(/(\d)[.,](\d{1,2})(?!\d)/g, "$1XDECX$2");
  s = [...s].map((ch) => (/[\p{L}\p{N}\s]/u.test(ch) ? ch : " ")).join("");
  s = s.replace(/(\d)xdecx(\d)/gi, "$1.$2");
  return s.replace(/\s+/g, " ").trim();
}

/** Unicode-safe token edges (JS \\b breaks on Cyrillic). Includes Belarusian і/ў. */
const WB = "(?<![0-9A-Za-zА-Яа-яЁёІіЎў])";
const WA = "(?![0-9A-Za-zА-Яа-яЁёІіЎў])";
/** JS `\w` is ASCII-only — use this after Cyrillic stems (бел…, европ…). */
const WL = "[0-9A-Za-zА-Яа-яЁёІіЎў_]*";

const ONES = {
  ноль: 0, один: 1, одна: 1, два: 2, две: 2, три: 3, четыре: 4,
  пять: 5, шесть: 6, семь: 7, восемь: 8, девять: 9,
  десять: 10, одиннадцать: 11, двенадцать: 12, тринадцать: 13,
  четырнадцать: 14, пятнадцать: 15, шестнадцать: 16, семнадцать: 17,
  восемнадцать: 18, девятнадцать: 19,
  zero: 0, one: 1, two: 2, three: 3, four: 4, five: 5,
  six: 6, seven: 7, eight: 8, nine: 9, ten: 10,
  eleven: 11, twelve: 12, thirteen: 13, fourteen: 14, fifteen: 15,
  sixteen: 16, seventeen: 17, eighteen: 18, nineteen: 19,
  pięć: 5, piec: 5,
  fünf: 5, funf: 5,
};
const TENS = {
  двадцать: 20, тридцать: 30, сорок: 40, пятьдесят: 50,
  шестьдесят: 60, семьдесят: 70, восемьдесят: 80, девяносто: 90,
  twenty: 20, thirty: 30, forty: 40, fifty: 50,
  sixty: 60, seventy: 70, eighty: 80, ninety: 90,
  dziesięć: 10, dziesiec: 10,
  zehn: 10,
};
const HUNDREDS = {
  сто: 100, двести: 200, триста: 300, четыреста: 400,
  пятьсот: 500, шестьсот: 600, семьсот: 700, восемьсот: 800,
  девятьсот: 900, hundred: 100,
};
const THOUSAND_WORDS = new Set([
  "тысяча", "тысячи", "тысяч", "тысячу", "тыща", "тыщи", "тыщу", "тыс",
  "thousand", "thousands",
]);
const HALF_WORDS = new Set([
  "половиной", "половина", "половины", "половину", "половин", "half",
]);
const MILLION_WORDS = new Set(["миллион", "миллиона", "миллионов", "million", "millions"]);
const ONE_AND_HALF = new Set(["полтора", "полторы", "полутора"]);
const FRACTIONAL_FIFTY = new Set(["пятьдесят", "fifty"]);
const SLANG_AMOUNTS = [
  [2, ["двушка", "двойка"]],
  [5, ["пятак", "пятерка", "fiver"]],
  [10, ["десятка", "tenner"]],
  [25, ["четвертак"]],
  [50, ["полтинник", "паўціннік"]],
  [100, ["сотка", "сотня"]],
  [1000, ["тыща", "косарь", "штука", "тышча", "grand"]],
];

const SPELLED_TOKENS = new Set([
  ...Object.keys(ONES),
  ...Object.keys(TENS),
  ...Object.keys(HUNDREDS),
  ...THOUSAND_WORDS,
  ...HALF_WORDS,
  ...MILLION_WORDS,
  ...ONE_AND_HALF,
  "полтораста",
  "итого", "total",
  "с", "со", "and", "a",
]);

/** Mirrors SharedBareRubleCurrency — bare «руб»/«р» map to this (byn|rub). */
let bareRubleSetting = "byn";

const CURRENCY_TOKEN = "(белорусск(?:их|ий|ого|ом|ими|ая|ую|ой)?(?:\\s+руб(?:л(?:ей|я|ь|ями|и|еў|ёў|яў)?)?)?|бел\\.?(?:\\s*руб(?:л(?:ей|я|ь|и)?)?)?|российск(?:их|ий|ого|ом|ими|ая|ую|ой)?(?:\\s+руб(?:л(?:ей|я|ь|ями|и|еў|ёў)?)?)?|русск(?:их|ий|ого|ом|ими|ая|ую|ой)?(?:\\s+руб(?:л(?:ей|я|ь|ями|и|еў|ёў)?)?)?|росс\\.?|руб\\.?\\s*рф|руб(?:л(?:ей|я|ь|ями|и|еў|ёў|яў)?)?|rubles?|rub|₽|р\\.?|byn|br|байн(?:ов|ы)?|dollars?|bucks?|бакс(?:ов|ы|а)?|usd|eur|gbp|доллар(?:ов|а|ы)?|долар(?:аў|ау|ов|а|ы)?|евро|фунт(?:ов|а|ы|ами|е|ом)?(?:\\s+стерлинг\\w*)?|pounds?|\\$|€|£)";
const AMOUNT_CURRENCY_UNIT = "(?:₽|\\$|€|£|белорусск(?:их|ий|ого|ом|ими|ая|ую|ой)?(?:\\s+руб(?:л(?:ей|я|ь|ями|и|еў|ёў|яў)?)?)?|бел\\.?(?:\\s*руб(?:л(?:ей|я|ь|и)?)?)?|российск(?:их|ий|ого|ом|ими|ая|ую|ой)?(?:\\s+руб(?:л(?:ей|я|ь|ями|и|еў|ёў)?)?)?|русск(?:их|ий|ого|ом|ими|ая|ую|ой)?(?:\\s+руб(?:л(?:ей|я|ь|ями|и|еў|ёў)?)?)?|росс\\.?|руб\\.?\\s*рф|руб(?:л(?:ей|я|ь|ями|и|еў|ёў|яў)?)?|rubles?|rub|р\\.?|byn|br|байн(?:ов|ы)?|dollars?|bucks?|бакс(?:ов|ы|а)?|usd|eur|gbp|доллар(?:ов|а|ы)?|долар(?:аў|ау|ов|а|ы)?|евро|фунт(?:ов|а|ы|ами|е|ом)?|pounds?)";
const AMOUNT_NUMBER = "(\\d+(?:\\s+\\d{3})*(?:[.,]\\d{1,2})?)";
const COMMODITY_CURRENCY = new RegExp(
  `${WB}(?:покупк[ауие]|купил[аи]?|bought|buying|purchase[sd]?|buy)\\s+${CURRENCY_TOKEN}${WA}`,
  "i"
);

const CATEGORIES = [
  {
    id: "housing",
    nameRu: "Жильё",
    nameEn: "Housing",
    kind: "expense",
    keywords: [
      "жильё", "жилье", "housing", "аренда", "rent", "квартира",
      "apartment", "коммуналка", "utilities", "свет", "electricity",
      "вода", "water", "ипотека", "mortgage", "жкх", "газ",
      "интернет дома", "квартплата",
    ],
  },
  {
    id: "food",
    nameRu: "Еда",
    nameEn: "Food",
    kind: "expense",
    keywords: [
      "еда", "еды", "еду", "едой", "food",
      "кофе", "coffee", "кофейн", "кофейня", "кофейню", "каффе",
      "кава", "каву", "kawa", "kawę", "kawe", "kaffee",
      "обед", "lunch", "ужин", "dinner",
      "завтрак", "breakfast", "ресторан", "restaurant", "кафе", "cafe",
      "продукт", "продукты", "продуктов", "grocery", "groceries", "пицца", "pizza",
      "хлеб", "хлеба", "хлебу", "bread",
      "бургер", "burger", "снек", "snack", "столовая", "супермаркет",
      "supermarket", "макдональдс", "mcdonalds", "картошк", "огурц",
      "гарнир", "доставка еды", "доставку еды",
      "delivery", "food delivery", "food order", "заказ еды",
      "магазин", "покупк", "покупки",
      "поесть", "поел", "поела", "пообедал", "пообедала", "поужинал", "поужинала",
      "пятерочка",
      "хлеб", "хлеба", "bread", "молоко", "молока", "milk", "малако",
    ],
  },
  {
    id: "transport",
    nameRu: "Транспорт",
    nameEn: "Transport",
    kind: "expense",
    keywords: [
      "транспорт", "transport", "такси", "taxi", "метро", "metro", "subway",
      "автобус", "bus", "бензин", "gas", "fuel", "топливо", "заправка",
      "заправил", "заправила", "заправ", "машину", "машина",
      "азс", "azs", "gas station", "petrol", "diesel", "дизель",
      "uber", "яндекс такси", "яндекс го", "yandex go", "yandex taxi",
      "парковка", "parking", "поезд", "train",
      "трамвай", "tram", "самокат", "scooter", "каршеринг", "carshare", "carsharing",
      "проезд", "fare",
      "билет", "билеты", "билета", "ticket", "tickets",
      "мотоцикл", "мотоциклы", "мотоцикла", "motorcycle", "motorbike",
    ],
  },
  {
    id: "health",
    nameRu: "Здоровье",
    nameEn: "Health",
    kind: "expense",
    keywords: [
      "здоровье", "health", "аптека", "pharmacy", "врач", "doctor",
      "медицина", "medicine", "спорт", "gym", "фитнес", "fitness",
      "таблетки", "больница", "hospital", "стоматолог", "dentist",
    ],
  },
  {
    id: "shopping",
    nameRu: "Одежда",
    nameEn: "Clothing",
    kind: "expense",
    keywords: [
      "одежда", "clothing", "clothes", "обувь", "shoes", "куртка",
      "джинсы", "магазин одежды", "wildberries", "wb", "ozon",
      "вещи", "покупки одежды", "шопинг",
    ],
  },
  {
    id: "entertainment",
    nameRu: "Развлечения",
    nameEn: "Entertainment",
    kind: "expense",
    keywords: [
      "развлечения", "entertainment", "кино", "кинотеатр", "cinema",
      "movie", "movies", "театр", "theater", "theatre", "игры", "games",
      "концерт", "concert", "клуб", "club", "бар", "bar", "bowling", "хобби",
    ],
  },
  {
    id: "subscriptions",
    nameRu: "Подписки",
    nameEn: "Subscriptions",
    kind: "expense",
    keywords: [
      "подписк", "подписка", "подписку", "подписки", "subscription", "subscriptions",
      "программа", "программу", "программе",
      "netflix", "spotify",
      "яндекс music", "yandex music", "яндекс музык", "яндекс plus", "яндекс плюс",
      "yandex plus", "apple music",
      "эпл мьюзик", "эппл мьюзик", "эпл music",
      "youtube premium", "youtube music", "ютюб премиум", "ютуб премиум",
    ],
  },
  {
    id: "telecom",
    nameRu: "Связь и техника",
    nameEn: "Tech & Comms",
    kind: "expense",
    keywords: [
      "связь", "телефон", "phone", "мобильн", "mobile", "тариф",
      "интернет", "wifi", "роутер", "техник", "техника", "электроник",
      "гаджет", "gadget",
      "закинул на телефон", "пополнил телефон", "sim", "сим",
      "apple", "samsung", "ноутбук", "laptop", "наушники",
    ],
  },
  {
    id: "beauty",
    nameRu: "Красота",
    nameEn: "Beauty",
    kind: "expense",
    keywords: [
      "красота", "beauty", "косметика", "cosmetics", "макияж", "makeup",
      "помада", "lipstick", "крем", "cream", "шампунь", "shampoo",
      "маникюр", "manicure", "педикюр", "pedicure", "салон", "salon",
      "парикмахер", "hairdresser", "стрижка", "haircut", "парфюм",
      "perfume", "духи", "ногти", "nails", "spa",
    ],
  },
  {
    id: "gifts",
    nameRu: "Подарки",
    nameEn: "Gifts",
    kind: "both",
    keywords: ["подарок", "gift", "подарки", "gifts", "день рождения", "birthday"],
  },
  {
    id: "savings",
    nameRu: "Накопления",
    nameEn: "Savings",
    kind: "expense",
    keywords: [
      "накопления", "savings", "отложил", "отложить", "копилк",
      "вклад", "deposit", "кредит", "credit", "ипотечный платёж",
    ],
  },
  {
    id: "other-expense",
    nameRu: "Другое",
    nameEn: "Other",
    kind: "expense",
    keywords: [
      "другое", "other", "разное", "misc",
      "игрушк", "toys", "toy", "цвет", "flowers", "flower",
    ],
  },
  {
    id: "salary",
    nameRu: "Зарплата",
    nameEn: "Salary",
    kind: "income",
    keywords: [
      "зарплата", "зарплату", "зарплаты", "зарплатой", "salary", "зп",
      "оклад", "wage", "paycheck", "аванс", "payroll",
    ],
  },
  {
    id: "freelance",
    nameRu: "Фриланс",
    nameEn: "Freelance",
    kind: "income",
    keywords: [
      "фриланс", "freelance", "проект", "project", "клиент", "client",
      "заказчик", "contract",
    ],
  },
  {
    id: "other-income",
    nameRu: "Прочий доход",
    nameEn: "Other income",
    kind: "income",
    keywords: ["доход", "income", "возврат", "refund"],
  },
];

const NOTE_SUPPRESS = new Set(
  [
    "еда", "food", "продукт", "продукты", "grocery", "groceries", "хлеб", "хлеба", "bread", "кофе",
    "coffee", "обед", "lunch", "ужин", "dinner", "завтрак", "breakfast",
    "пицца", "pizza", "бургер", "burger", "снек", "snack", "ресторан",
    "restaurant", "кафе", "cafe", "столовая", "супермаркет", "supermarket",
    "хлеб", "хлеба", "молоко", "молока",
    "транспорт", "transport", "азс", "azs", "заправка", "бензин", "топливо",
    "gas", "fuel", "petrol", "diesel", "дизель", "gas station", "petrol station",
    "такси", "taxi", "метро", "metro", "subway", "автобус", "bus", "парковка",
    "parking", "station", "uber", "яндекс", "yandex", "поезд", "train",
    "жильё", "жилье", "housing",
    "здоровье", "health",
    "одежда", "clothing", "clothes",
    "развлечения", "entertainment",
    "связь", "техника", "техник", "электроник",
    "накопления", "savings",
    "другое", "other", "разное", "misc",
    "косметика", "cosmetics", "красота", "beauty",
    "категория", "category",
    "зарплата", "зарплату", "зарплаты", "salary", "зп", "оклад", "wage",
    "paycheck", "аванс",
    "фриланс", "freelance",
    "подарок", "подарки", "gift", "gifts",
    "доход", "income", "возврат", "refund",
    "рублей", "рубль", "рубля", "ruble", "rubles", "rub", "byn", "br",
    "копеек", "копейки", "копейка",
    "магазин", "покупк", "покупки",
    "на", "за", "для", "и", "я", "получил", "получила", "потратил", "потратила",
    "закинул", "закинула", "пополнил", "купил", "купила", "заказал", "заказала",
    "добавь", "кажется", "оплата",
    "сегодня", "вчера", "позавчера", "утром", "вечером",
    "yesterday", "today",
    "вчерашнего", "вчерашний", "дня", "день",
    "баксов", "баксы", "бакс", "байнов", "байны", "байн",
    "половиной", "половина", "half",
    "каффе", "kawa", "kaffee", "kawę", "kawe",
    "это", "будет", "свой", "свою",
    "got", "received", "spent", "paid", "bought", "ordered",
    "зашёл", "зашла", "зашел", "зашли", "мы", "попил", "попила",
    "ездил", "ездила", "в",
    "доставка", "доставку", "доставк", "еды", "еду", "едой", "delivery",
    "ещё", "еще", "так", "привет", "слушай", "короче", "типа", "ну",
    "сходил", "сходила", "ходил", "ходила", "поесть", "поел", "поела",
    "заправила", "заправил", "заправка", "машину", "машина",
    "понедельник", "вторник", "среда", "среду", "четверг", "пятница", "пятницу",
    "суббота", "субботу", "воскресенье", "пн", "вт", "ср", "чт", "пт", "сб", "вс",
    "салон", "подписку", "подписка", "программу", "программа",
  ].map(normalize)
);

const NOTE_COMMANDS = [
  new RegExp(`в\\s+скобочк(?:ах|и)\\s+напиши\\s*[,:\\-]?\\s*(.+)$`, "i"),
  new RegExp(`в\\s+скобках\\s+напиши\\s*[,:\\-]?\\s*(.+)$`, "i"),
  new RegExp(`в\\s+скобочк(?:ах|и)\\s*[,:\\-]?\\s*(.+)$`, "i"),
  new RegExp(`в\\s+скобках\\s*[,:\\-]?\\s*(.+)$`, "i"),
  new RegExp(`(?:заметка|комментарий|note|comment)\\s*[,:\\-]?\\s*(.+)$`, "i"),
  new RegExp(`напиши\\s*[,:\\-]?\\s*(.+)$`, "i"),
];

const INCOME_CUES = new RegExp(
  `${WB}(got|received|earned|salary|income|получил|получила|зарплат[аыуеой]|доход|заработал|заработала|вернул[аи]?|вернули|мне\\s+вернули|refunded|returned|кэшбек|кешбек|cashback|кэшбэк)${WA}`,
  "i"
);
const NEGATION_CUE = new RegExp(
  `${WB}(?:не\\s+(?:потратил[аи]?|тратил[аи]?|тратить|купил[аи]?|стал[аи]?(?:\\s+тратить)?|стала(?:\\s+тратить)?|оплатил[аи]?|заказал[аи]?|пополнил[аи]?)|did(?:\\s+not|n't)\\s+(?:buy|spend|pay|order)|didn't\\s+(?:buy|spend|pay))${WA}`,
  "i"
);
const REFUND_CONFIRM_CUE = new RegExp(
  `${WB}(?:вернул[аи]?|вернули|мне\\s+вернули|refunded|returned|кэшбек|кешбек|cashback|кэшбэк)${WA}`,
  "i"
);
/** Debt speech — never silent-autosave as savings. */
const DEBT_CUE = new RegExp(
  `${WB}(?:отдал[аи]?\\s+долг\\w*|долг\\w*|debt|paid\\s+(?:back\\s+)?(?:a\\s+)?debt|repaid)${WA}`,
  "i"
);
const BUDGET_CUE = new RegExp(
  `${WB}(?:бюджет\\w*|бюджэт\\w*|лимит\\w*|budget|monthly\\s+limit|daily\\s+limit)${WA}`,
  "i"
);
const CORRECTION_CUE = new RegExp(
  `${WB}(?:исправь|исправить|поправь|поправить|отмени\\s+последн\\w*|удали\\s+последн\\w*|change\\s+last|correct\\s+last|undo(?:\\s+last)?|fix\\s+last)${WA}`,
  "i"
);
/** Approximate amount hedges — never autosave as exact. */
const APPROX_CUE = new RegExp(
  `(?:~|${WB}(?:примерно|около|порядка|about|around|approximately|roughly)${WA})`,
  "i"
);
const EXPENSE_CUES = new RegExp(
  `${WB}(spent|spend|paid|pay|bought|buy|потратил|потратила|потрачено|оплатил|оплатила|купил|купила|заказал|заказала|расход|закинул|закинула|пополнил|пополнила|добавь|добавьте|добавить|итого|оплата)${WA}`,
  "i"
);
/** ASCII `\w` misses Cyrillic endings — use an explicit letter class. */
const LETTER = "[а-яёА-ЯЁa-zA-Z]";
const FOOD_DELIVERY_CUE = new RegExp(
  `${WB}(?:доставк${LETTER}*\\s+ед${LETTER}*|ед${LETTER}*\\s+доставк${LETTER}*|заказ${LETTER}*\\s+(?:доставк${LETTER}*\\s+)?ед${LETTER}*|order(?:ed)?\\s+food|food\\s+order|food\\s+delivery|delivery\\s+food)${WA}`,
  "i"
);
/** «поесть» / «сходил поесть» → Еда (never housing). */
const FOOD_MEAL_CUE = new RegExp(
  `${WB}(?:поесть|поел[аи]?|поем|поедим|поужина${LETTER}*|пообеда${LETTER}*|обеда${LETTER}*|ужина${LETTER}*|завтрака${LETTER}*|сходил[аи]?\\s+поесть|ходили\\s+поесть|went\\s+(?:to\\s+)?(?:eat|lunch|dinner)|had\\s+(?:lunch|dinner|breakfast))${WA}`,
  "i"
);
/** «заправила машину» / АЗС → Транспорт (never housing). */
const FUEL_CUE = new RegExp(
  `${WB}(?:заправ${LETTER}*|бензин${LETTER}*|топлив${LETTER}*|дизел${LETTER}*|азс|gas\\s*station|petrol|diesel|fuel(?:ed|ling)?)${WA}`,
  "i"
);
/** «салон» → Красота (never Еда / housing). */
const BEAUTY_SALON_CUE = new RegExp(
  `${WB}(?:салон${LETTER}*|salon|маникюр${LETTER}*|педикюр${LETTER}*|парикмахер${LETTER}*|стрижк${LETTER}*|beauty\\s*salon)${WA}`,
  "i"
);
const NOTE_NARRATIVE_FILLER = new RegExp(
  `${WB}(?:мы\\s+)?(?:зашли|зашёл|зашел|зашла|зайти)\\s+в${WA}` +
    `|${WB}(?:мы\\s+)?(?:зашли|зашёл|зашел|зашла)${WA}` +
    `|${WB}(?:потратил${LETTER}*|потрачено|ездил${LETTER}*|попил${LETTER}*|купил${LETTER}*|оплатил${LETTER}*|сходил${LETTER}*|ходил${LETTER}*)${WA}` +
    `|${WB}(?:ещё|еще|так|привет|слушай|короче|типа|ну)${WA}`,
  "gi"
);

/** Short keywords (≤4) must start a token — «газ» never hits «магазин». */
function keywordIndex(normalized, keyword) {
  if (!keyword) return -1;
  if (keyword.length <= 4) {
    const escaped = keyword.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    const m = normalized.match(new RegExp(`${WB}${escaped}`, "i"));
    return m ? m.index : -1;
  }
  return normalized.indexOf(keyword);
}

function containsKeyword(normalized, keyword) {
  return keywordIndex(normalized, keyword) >= 0;
}

function autoAssign(text, preferredType = null) {
  const normalized = normalize(text);
  if (!normalized) return null;
  let best = null;
  for (const category of CATEGORIES) {
    if (preferredType && category.kind !== "both" && category.kind !== preferredType) continue;
    let score = 0;
    let rightmost = -1;
    for (const keyword of category.keywords) {
      const k = normalize(keyword);
      if (!k) continue;
      const idx = keywordIndex(normalized, k);
      if (idx >= 0) {
        score += Math.max(1.5, k.length / 2.5);
        rightmost = Math.max(rightmost, idx);
        continue;
      }
      const tokens = k.split(" ").filter((t) => t.length >= 2);
      if (tokens.length >= 2 && tokens.every((t) => containsKeyword(normalized, t))) {
        score += tokens.length;
        for (const t of tokens) rightmost = Math.max(rightmost, keywordIndex(normalized, t));
      }
    }
    for (const name of [category.nameRu, category.nameEn]) {
      const n = normalize(name);
      const idx = n ? keywordIndex(normalized, n) : -1;
      if (idx >= 0) {
        score += Math.max(2, n.length / 2);
        rightmost = Math.max(rightmost, idx);
      }
    }
    if (
      score > 0 &&
      (!best || score > best.score || (score === best.score && rightmost > best.rightmost))
    ) {
      best = { category, score, rightmost };
    }
  }
  return best?.category ?? null;
}

function parseSpelled(text) {
  const tokens = text.replace(/-/g, " ").split(/\s+/).filter(Boolean);
  let best = null;
  let i = 0;
  while (i < tokens.length) {
    let value = 0;
    let chunk = 0;
    let frac = 0;
    let consumed = 0;
    let j = i;
    let sawNumber = false;
    let sawThousand = false;
    let lastWasSmallOnes = false;
    while (j < tokens.length) {
      const t = tokens[j];
      if (HALF_WORDS.has(t) && sawNumber) {
        frac = 0.5;
        lastWasSmallOnes = false;
        consumed += 1;
        j += 1;
        continue;
      }
      if ((t === "с" || t === "со") && j + 1 < tokens.length && HALF_WORDS.has(tokens[j + 1]) && sawNumber) {
        frac = 0.5;
        lastWasSmallOnes = false;
        consumed += 2;
        j += 2;
        continue;
      }
      if (t === "and" && j + 1 < tokens.length && sawNumber) {
        const n1 = tokens[j + 1];
        if (HALF_WORDS.has(n1)) {
          frac = 0.5;
          lastWasSmallOnes = false;
          consumed += 2;
          j += 2;
          continue;
        }
        if (n1 === "a" && j + 2 < tokens.length && HALF_WORDS.has(tokens[j + 2])) {
          frac = 0.5;
          lastWasSmallOnes = false;
          consumed += 3;
          j += 3;
          continue;
        }
      }
      if (ONE_AND_HALF.has(t)) {
        let scaled = 1.5;
        let extra = 1;
        if (j + 1 < tokens.length && THOUSAND_WORDS.has(tokens[j + 1])) {
          scaled = 1500;
          extra = 2;
          sawThousand = true;
        } else if (j + 1 < tokens.length && MILLION_WORDS.has(tokens[j + 1])) {
          scaled = 1_500_000;
          extra = 2;
        }
        value += scaled;
        sawNumber = true;
        lastWasSmallOnes = false;
        consumed += extra;
        j += extra;
        continue;
      }
      if (t === "полтораста") {
        chunk += 150;
        sawNumber = true;
        lastWasSmallOnes = false;
        consumed += 1;
        j += 1;
        continue;
      }
      if (MILLION_WORDS.has(t)) {
        const base = value + chunk === 0 ? 1 : value + chunk;
        value = base * 1_000_000;
        chunk = 0;
        sawNumber = true;
        lastWasSmallOnes = false;
        consumed += 1;
        j += 1;
        continue;
      }
      if (THOUSAND_WORDS.has(t)) {
        const base = chunk === 0 ? 1 : chunk;
        value += base * 1000;
        chunk = 0;
        sawNumber = true;
        sawThousand = true;
        lastWasSmallOnes = false;
        consumed += 1;
        j += 1;
        continue;
      }
      // Hybrid: «тыща 200» / «две тысячи 50»
      if (/^\d+$/.test(t) && sawNumber) {
        chunk += Number.parseInt(t, 10);
        lastWasSmallOnes = false;
        consumed += 1;
        j += 1;
        continue;
      }
      if (t === "hundred") {
        if (chunk > 0 && chunk < 100) chunk *= 100;
        else if (HUNDREDS[t] != null) chunk += HUNDREDS[t];
        sawNumber = true;
        lastWasSmallOnes = false;
        consumed += 1;
        j += 1;
        continue;
      }
      if (HUNDREDS[t] != null) {
        chunk += HUNDREDS[t];
        sawNumber = true;
        lastWasSmallOnes = false;
        consumed += 1;
        j += 1;
        continue;
      }
      if (TENS[t] != null) {
        if (FRACTIONAL_FIFTY.has(t) && lastWasSmallOnes && chunk > 0 && chunk < 10) {
          frac = 0.5;
          lastWasSmallOnes = false;
          consumed += 1;
          j += 1;
          continue;
        }
        chunk += TENS[t];
        sawNumber = true;
        lastWasSmallOnes = false;
        consumed += 1;
        j += 1;
        continue;
      }
      if (ONES[t] != null) {
        chunk += ONES[t];
        sawNumber = true;
        lastWasSmallOnes = ONES[t] > 0 && ONES[t] < 10;
        consumed += 1;
        j += 1;
        continue;
      }
      if ((t === "и" || t === "and") && sawNumber) {
        consumed += 1;
        j += 1;
        continue;
      }
      break;
    }
    if (sawNumber) {
      value += chunk + frac;
      if (value > 0) {
        const rounded = Math.round(value * 100) / 100;
        if (sawThousand || best == null || rounded > best) {
          best = Math.max(best ?? 0, rounded);
        }
      }
      i += Math.max(consumed, 1);
    } else {
      i += 1;
    }
  }
  return best;
}

function parseRublesAndKopeks(text) {
  // Bare kopecks first — never split «50 копеек» into 5+0.
  const bare = text.match(/(?<![0-9.,])(\d{1,2})\s*(?:копе(?:ек|йки|йка)|коп\.?|cents?|капеек)/i);
  if (bare) {
    const idx = bare.index ?? 0;
    const prefix = text.slice(0, idx);
    if (!/(?:руб(?:л(?:ей|я|ь|и)?)?|rubles?|byn|br)/i.test(prefix)) {
      const kop = Number.parseFloat(bare[1]) || 0;
      if (kop > 0) return Math.round((kop / 100) * 100) / 100;
    }
  }
  const patterns = [
    /(\d+)\s*(?:руб(?:л(?:ей|я|ь|и)?)?|rubles?|byn|br)\s+(\d{1,2})\s*(?:копе(?:ек|йки|йка)|коп\.?|cents?|капеек)/i,
    /итого\s+(\d+)[.,](\d{1,2})/i,
  ];
  for (const re of patterns) {
    const m = text.match(re);
    if (!m) continue;
    const whole = Number.parseFloat(m[1]) || 0;
    const frac = m[2] ? Number.parseFloat(m[2]) / 100 : 0;
    const value = whole + frac;
    if (value > 0) return Math.round(value * 100) / 100;
  }
  // Spelled «семь рублей сорок копеек» / «пятьдесят копеек»
  const tokens = text.replace(/-/g, " ").split(/\s+/).filter(Boolean);
  const kopIdx = tokens.findIndex((t) =>
    ["копеек", "копейки", "копейка", "коп", "cents", "cent", "капеек"].includes(t)
  );
  if (kopIdx > 0) {
    const rubleWords = new Set(["рубль", "рубля", "рублей", "руб", "ruble", "rubles", "byn", "br"]);
    const onesMap = ONES;
    const tensMap = TENS;
    const hundredsMap = HUNDREDS;
    function spelledSlice(slice) {
      let value = 0;
      let chunk = 0;
      let saw = false;
      for (const t of slice) {
        if (THOUSAND_WORDS.has(t)) {
          value += (chunk === 0 ? 1 : chunk) * 1000;
          chunk = 0;
          saw = true;
          continue;
        }
        if (hundredsMap[t] != null) {
          chunk += hundredsMap[t];
          saw = true;
          continue;
        }
        if (tensMap[t] != null) {
          chunk += tensMap[t];
          saw = true;
          continue;
        }
        if (onesMap[t] != null) {
          chunk += onesMap[t];
          saw = true;
          continue;
        }
        if ((t === "и" || t === "and") && saw) continue;
        return null;
      }
      if (!saw) return null;
      return value + chunk;
    }
    let rubIdx = -1;
    for (let i = kopIdx - 1; i >= 0; i--) {
      if (rubleWords.has(tokens[i])) {
        rubIdx = i;
        break;
      }
    }
    if (rubIdx > 0) {
      const whole = spelledSlice(tokens.slice(0, rubIdx));
      const frac = spelledSlice(tokens.slice(rubIdx + 1, kopIdx));
      if (whole != null && frac != null && (whole > 0 || frac > 0)) {
        return Math.round((whole + frac / 100) * 100) / 100;
      }
    }
    const fracOnly = spelledSlice(tokens.slice(0, kopIdx));
    if (fracOnly != null && fracOnly > 0 && fracOnly < 100) {
      return Math.round((fracOnly / 100) * 100) / 100;
    }
  }
  return null;
}

function stripClockTimes(text) {
  let working = String(text);
  const patterns = [
    /(?:в|во|at)\s+\d{1,2}\s*[:.]\s*\d{2}(?:\s*(?:утра|вечера|дня|ночи|am|pm))?/gi,
    /(?:в|во|at)\s+\d{1,2}\s+\d{2}(?:\s*(?:утра|вечера|дня|ночи|am|pm))?/gi,
    /(?:в|во|at)\s+\d{1,2}\s*(?:утра|вечера|дня|ночи|am|pm)/gi,
    /at\s+\d{1,2}\s*(?:am|pm)/gi,
    /\d{1,2}\s*(?:am|pm)/gi,
    /(?:в|во)\s+(?:\d{1,2}|один|одна|два|две|три|четыре|пять|шесть|семь|восемь|девять|десять|одиннадцать|двенадцать)\s+час(?:а|ов)?/gi,
    /(?:в|во)\s+\d{1,2}\s*(?:утра|вечера)/gi,
  ];
  for (const re of patterns) working = working.replace(re, " ");
  return working.replace(/\s+/g, " ").trim();
}

function slangAmount(text) {
  const tokens = new Set(normalize(text).split(/\s+/).filter(Boolean));
  let best = null;
  for (const [value, aliases] of SLANG_AMOUNTS) {
    for (const alias of aliases) {
      if (tokens.has(normalize(alias))) {
        if (best == null || value > best) best = value;
      }
    }
  }
  return best;
}

function parseAmount(text) {
  const dated = stripCalendarDates(stripRelativeDayPhrases(text));
  const normalized = stripClockTimes(normalize(dated));
  const withKopeks = parseRublesAndKopeks(normalized);
  if (withKopeks != null) return withKopeks;

  const spelled = parseSpelled(normalized);
  if (spelled != null) return spelled;

  const slang = slangAmount(dated);
  if (slang != null) return slang;

  let cleaned = stripClockTimes(dated).replace(/(\d)\s+(\d{3})\b/g, "$1$2").replace(/,/g, ".");
  const patterns = [
    /(\d+(?:\.\d{1,2})?)\s*(?:₽|\$|€|£|руб(?:л(?:ей|я|ь|и)?)?|rubles?|rub|р\.?|byn|br|байн(?:ов|ы)?|dollars?|bucks?|usd|eur|gbp|доллар(?:ов|а|ы)?|фунт(?:ов|а|ы)?|pounds?)/i,
    /(?:₽|\$|€|£|руб(?:л(?:ей|я|ь|и)?)?|rubles?|rub|р\.?|byn|br|байн(?:ов|ы)?|dollars?|bucks?|usd|eur|gbp|доллар(?:ов|а|ы)?|фунт(?:ов|а|ы)?|pounds?)\s*(\d+(?:\.\d{1,2})?)/i,
    /(\d+(?:\.\d{1,2})?)/,
  ];
  for (const re of patterns) {
    const m = cleaned.match(re);
    if (m) {
      const value = Number.parseFloat(m[1]);
      if (value > 0) return Math.round(value * 100) / 100;
    }
  }
  return null;
}

function hasIncomePlusMarker(text) {
  const trimmed = String(text).trim();
  if (trimmed.startsWith("+") || trimmed.startsWith("＋")) return true;
  return /^\s*(?:плюс|plus)(?:\s|$|[0-9$€£₽])/i.test(trimmed);
}

function inferType(text) {
  if (hasIncomePlusMarker(text)) return "income";
  if (INCOME_CUES.test(text)) return "income";
  if (EXPENSE_CUES.test(text)) return "expense";
  return null;
}

function isBetweenAccountsSpeech(text) {
  const fromTo =
    /(?<![0-9A-Za-zА-Яа-яЁёІіЎў])(?:с|со|from)\s+\S.{0,40}?\s+(?:на|to)\s+\S/i.test(text) ||
    /(?<![0-9A-Za-zА-Яа-яЁёІіЎў])(?:на|to)\s+\S.{0,40}?\s+(?:с|со|from)\s+\S/i.test(text) ||
    /(?<![0-9A-Za-zА-Яа-яЁёІіЎў])(?:между\s+счет\w*|between\s+accounts?)(?![0-9A-Za-zА-Яа-яЁёІіЎў])/i.test(
      text
    );
  if (fromTo) return true;
  const hay = normalize(text);
  const card = hay.includes("карт") || hay.includes("card");
  const cash = hay.includes("налич") || hay.includes("cash");
  return card && cash;
}

function cleanNoteFragment(text) {
  let s = text.replace(/[«»""]/g, "");
  s = s.replace(/^[+＋,.!;?:\-\s]+/, "").replace(/[,.\s]+$/, "");
  s = s.replace(/\s{2,}/g, " ").trim();
  // Soft truncation — keep a short descriptive phrase, not the whole utterance.
  const maxChars = 42;
  if (s.length > maxChars) {
    const words = s.split(/\s+/).filter(Boolean);
    const clipped = [];
    let len = 0;
    for (const w of words) {
      const next = len + w.length + (clipped.length ? 1 : 0);
      if (next > maxChars) break;
      clipped.push(w);
      len = next;
    }
    s = clipped.length ? clipped.join(" ") : s.slice(0, maxChars);
  }
  return s;
}

function stripSpelled(text) {
  let working = text;
  for (const token of [...SPELLED_TOKENS].sort((a, b) => b.length - a.length)) {
    const escaped = token.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    working = working.replace(new RegExp(`${WB}${escaped}${WA}`, "gi"), " ");
  }
  return working;
}

function stripAmountsAndCurrency(text) {
  let working = stripCalendarDates(text);
  // Strip only amount-unit pairs; keep commodity «долларов» in notes.
  working = working.replace(new RegExp(`${AMOUNT_NUMBER}\\s*${CURRENCY_TOKEN}`, "gi"), " ");
  working = working.replace(new RegExp(`${CURRENCY_TOKEN}\\s*${AMOUNT_NUMBER}`, "gi"), " ");
  working = working.replace(/\d[\d\s.,]*/g, " ");
  working = working.replace(
    new RegExp(
      `${WB}(белорусск\\w*|российск\\w*|русск\\w*|росс\\.?|бел\\.?|руб\\.?\\s*рф|руб(?:л(?:ей|я|ь|ями|и|еў|ёў|яў)?)?|rubles?|rub|₽|р\\.?|рф)${WA}`,
      "gi"
    ),
    " "
  );
  working = stripSpelled(working);
  return working;
}

function stripKeyword(keyword, text) {
  const k = keyword.trim();
  if (!k) return text;
  // ё/е interchangeable so normalized suppress tokens hit spoken «зашёл».
  const flexible = [...k]
    .map((ch) => {
      if (ch === "е" || ch === "ё") return "[её]";
      if (ch === "Е" || ch === "Ё") return "[ЕЁ]";
      if (/\s/.test(ch)) return "\\s+";
      return ch.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    })
    .join("");
  const re = new RegExp(`${WB}${flexible}${WA}`, "gi");
  return text.replace(re, " ");
}

function stripFiller(text) {
  NOTE_NARRATIVE_FILLER.lastIndex = 0;
  return text.replace(NOTE_NARRATIVE_FILLER, " ");
}

function finalizeNote(text, matched) {
  let s = stripAmountsAndCurrency(text);
  s = s.replace(INCOME_CUES, " ").replace(EXPENSE_CUES, " ");
  s = s.replace(/^\s*[+＋]\s*/, " ").replace(/^\s*(?:плюс|plus)(?:\s+|$)/i, " ");
  s = stripFiller(s);
  if (matched) {
    s = stripKeyword(matched.nameRu, s);
    s = stripKeyword(matched.nameEn, s);
    for (const keyword of [...matched.keywords].sort((a, b) => b.length - a.length)) {
      if (NOTE_SUPPRESS.has(normalize(keyword))) s = stripKeyword(keyword, s);
    }
  }
  s = s.replace(new RegExp(`${WB}(на|за|для|про|из|от|по|и|a|an|the|for|on|at|to|of)${WA}`, "gi"), " ");
  for (const token of [...NOTE_SUPPRESS].sort((a, b) => b.length - a.length)) {
    s = stripKeyword(token, s);
  }
  s = stripFiller(s);
  s = cleanNoteFragment(s);
  const normalized = normalize(s);
  if (!normalized) return "";
  if (NOTE_SUPPRESS.has(normalized)) return "";
  const tokens = normalized.split(" ");
  if (tokens.length && tokens.every((t) => NOTE_SUPPRESS.has(t))) return "";
  return s;
}

function noteFromCommand(text) {
  for (const re of NOTE_COMMANDS) {
    const m = text.match(re);
    if (m?.[1] && cleanNoteFragment(m[1])) return cleanNoteFragment(m[1]);
  }
  return null;
}

function splitTrailingDetail(text) {
  for (const sep of [",", " — ", " – ", " - "]) {
    const idx = text.lastIndexOf(sep);
    if (idx === -1) continue;
    const prefix = text.slice(0, idx).trim();
    const tail = text.slice(idx + sep.length).trim();
    if (prefix && tail) return { prefix, tail };
  }
  return null;
}

function extractNote(rawText, matched) {
  const commanded = noteFromCommand(rawText);
  if (commanded) return finalizeNote(commanded, matched);

  const split = splitTrailingDetail(rawText);
  if (split && matched) {
    const preferred = matched.kind === "income" ? "income" : "expense";
    const prefixMatch = autoAssign(split.prefix, preferred);
    if (prefixMatch?.id === matched.id) {
      return finalizeNote(split.tail, matched);
    }
  }

  let working = rawText;
  for (const re of NOTE_COMMANDS) working = working.replace(re, " ");
  working = stripAmountsAndCurrency(working);
  working = working.replace(INCOME_CUES, " ").replace(EXPENSE_CUES, " ");
  working = working.replace(/^\s*[+＋]\s*/, " ").replace(/^\s*(?:плюс|plus)(?:\s+|$)/i, " ");
  working = stripFiller(working);
  if (matched) {
    working = stripKeyword(matched.nameRu, working);
    working = stripKeyword(matched.nameEn, working);
  }
  for (const token of [...NOTE_SUPPRESS].sort((a, b) => b.length - a.length)) {
    working = stripKeyword(token, working);
  }
  working = stripFiller(working);
  return finalizeNote(working, matched);
}

function resolveCurrencyToken(raw, bare = bareRubleSetting) {
  const bareCode = bare === "rub" ? "rub" : "byn";
  // ₽ is always market RUB (before normalize strips the symbol).
  if (String(raw).includes("₽")) return "rub";
  // Map symbols before normalize — normalize() strips €/$/£/₽.
  let t = String(raw)
    .replace(/\$/g, " usd ")
    .replace(/€/g, " eur ")
    .replace(/£/g, " gbp ");
  t = normalize(t);
  const parts = new Set(t.split(/\s+/).filter(Boolean));
  if (t.includes("dollar") || t.startsWith("buck") || t.startsWith("бакс") || t === "usd" || t.startsWith("доллар") || t.startsWith("долар") || parts.has("usd")) return "usd";
  if (t.includes("euro") || t === "eur" || t.startsWith("евро") || parts.has("eur")) return "eur";
  if (
    t.includes("pound") ||
    t === "gbp" ||
    t.startsWith("фунт") ||
    t.includes("стерлинг") ||
    parts.has("gbp")
  ) {
    return "gbp";
  }
  // Explicit BYN before bare «руб» / «русск» (белорусск contains «русск»).
  if (t === "byn" || t === "br" || t.startsWith("байн") || t.includes("бел") || t.includes("белорус")) return "byn";
  // Explicit RUB: ISO code, российск… / русск… / росс. / руб рф.
  if (
    t === "rub" ||
    t.includes("российск") ||
    t.includes("росс") ||
    t.includes("рф") ||
    t.includes("русск") ||
    parts.has("rub")
  ) {
    return "rub";
  }
  // Bare «руб» / «р» / ruble(s) → Settings choice.
  if (t === "р" || t.startsWith("руб") || t.includes("руб") || t.includes("ruble")) {
    return bareCode;
  }
  return null;
}

function looksLikeCurrencyToken(s) {
  const t = String(s).trim();
  if (!t) return false;
  return !/^\d/.test(t);
}

/** Amount-attached currency wins over trailing commodity words. Returns {currency, unitFound}. */
function inferCurrencyDetailed(text, bare = bareRubleSetting) {
  const patterns = [
    new RegExp(`${AMOUNT_NUMBER}\\s*${CURRENCY_TOKEN}`, "gi"),
    new RegExp(`${CURRENCY_TOKEN}\\s*${AMOUNT_NUMBER}`, "gi"),
  ];
  let best = null;
  for (const re of patterns) {
    for (const m of text.matchAll(re)) {
      const g1 = m[1] ?? "";
      const g2 = m[2] ?? "";
      const token = looksLikeCurrencyToken(g1) ? g1 : g2;
      if (!best || m.index < best.index) best = { index: m.index, token };
    }
  }
  // Spelled amount + unit: «пять рублей» / «пяць рублёў» (no digits) — mirror Swift.
  if (!best && parseAmount(text) != null && !/\d/.test(text)) {
    const re = new RegExp(`${WB}${CURRENCY_TOKEN}${WA}`, "i");
    const m = text.match(re);
    if (m?.[0]) best = { index: m.index ?? 0, token: m[0] };
  }
  if (best) {
    return { currency: resolveCurrencyToken(best.token, bare), unitFound: true };
  }

  let working = text.replace(COMMODITY_CURRENCY, " ");
  if (new RegExp(`${WB}(dollars?|bucks?|бакс(?:ов|ы|а)?|usd|доллар(?:ов|а|ы)?|долар(?:аў|ау|ов|а|ы)?|\\$)${WA}`, "i").test(working)) {
    return { currency: "usd", unitFound: true };
  }
  if (new RegExp(`${WB}(euros?|eur|евро|€)${WA}`, "i").test(working)) {
    return { currency: "eur", unitFound: true };
  }
  if (new RegExp(`${WB}(pounds?|gbp|фунт(?:ов|а|ы|ами|е|ом)?(?:\\s+стерлинг\\w*)?|£)${WA}`, "i").test(working)) {
    return { currency: "gbp", unitFound: true };
  }
  if (new RegExp(`${WB}(byn|br|байн(?:ов|ы)?|белорусск\\w*|бел(?:\\.?\\s*)?руб(?:л(?:ей|я|ь)?)?)${WA}`, "i").test(working)) {
    return { currency: "byn", unitFound: true };
  }
  return { currency: null, unitFound: false };
}

function inferCurrency(text) {
  return inferCurrencyDetailed(text).currency;
}

const MONTHLY_RE =
  new RegExp(`${WB}(every\\s+month|each\\s+month|monthly|per\\s+month|раз\\s+в\\s+месяц|каждый\\s+месяц|каждую\\s+месяц|ежемесячно|раз\\s+в\\s+мес)${WA}`, "i");
const WEEKLY_RE =
  new RegExp(`${WB}(every\\s+week|each\\s+week|weekly|per\\s+week|раз\\s+в\\s+недел[юи]|каждую\\s+неделю|каждый\\s+недел[юи]|еженедельно)${WA}`, "i");
const SPELLED_AMOUNT_LOOKAHEAD = "(?:один|одна|два|две|три|четыре|пять|шесть|семь|восемь|девять|десять|одиннадцать|двенадцать|тринадцать|четырнадцать|пятнадцать|шестнадцать|семнадцать|восемнадцать|девятнадцать|двадцать|тридцать|сорок|пятьдесят|сто|двести|тысяча|тысячи|тысяч|тысячу|тыща|тыщу|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|twenty|thirty|hundred|thousand|pięć|piec|fünf|funf|dziesięć|dziesiec|zehn)";
// Clause comma needs whitespace after `,` so `3,5` stays one decimal;
// `кофе 5, такси 12` / `30 продукты, 15 такси` still split.
const MULTI_SPLIT = new RegExp(
  `(?:,\\s+|\\s+и\\s+|\\s+плюс\\s+|\\s+plus\\s+|\\s+and\\s+|\\s+также\\s+|\\s+а\\s+ещ[её]\\s+|\\s+ещ[её]\\s+)(?=(?:[^0-9]{0,40})?(?:\\d|${SPELLED_AMOUNT_LOOKAHEAD}|чаевы|tip|tips))`,
  "gi"
);
const AMOUNT_SPAN = new RegExp(
  `\\d+(?:[.,]\\d{1,2})?\\s*${AMOUNT_CURRENCY_UNIT}|${AMOUNT_CURRENCY_UNIT}\\s*\\d+(?:[.,]\\d{1,2})?`,
  "gi"
);
const CALENDAR_MONTHS = {
  января: 1, январь: 1, january: 1, jan: 1, студзеня: 1, студзень: 1,
  февраля: 2, февраль: 2, february: 2, feb: 2, лютага: 2, люты: 2,
  марта: 3, март: 3, march: 3, mar: 3, сакавіка: 3, сакавік: 3,
  апреля: 4, апрель: 4, april: 4, apr: 4, красавіка: 4, красавік: 4,
  мая: 5, май: 5, may: 5, траўня: 5, травень: 5,
  июня: 6, июнь: 6, june: 6, jun: 6, чэрвеня: 6, чэрвень: 6,
  июля: 7, июль: 7, july: 7, jul: 7, ліпеня: 7, ліпень: 7,
  августа: 8, август: 8, august: 8, aug: 8, жніўня: 8, жнівень: 8,
  сентября: 9, сентябрь: 9, september: 9, sep: 9, sept: 9, верасня: 9, верасень: 9,
  октября: 10, октябрь: 10, october: 10, oct: 10, кастрычніка: 10, кастрычнік: 10,
  ноября: 11, ноябрь: 11, november: 11, nov: 11, лістапада: 11, лістапад: 11,
  декабря: 12, декабрь: 12, december: 12, dec: 12, снежня: 12, снежань: 12,
};
const CALENDAR_MONTH_ALT = Object.keys(CALENDAR_MONTHS)
  .sort((a, b) => b.length - a.length)
  .join("|");
const CALENDAR_EN_MONTH_ALT = [
  "january", "february", "march", "april", "may", "june", "july", "august",
  "september", "october", "november", "december",
  "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec",
].sort((a, b) => b.length - a.length).join("|");
const CALENDAR_DAY_MONTH = new RegExp(
  `${WB}(\\d{1,2})(?:\\s*-?\\s*(?:го|ого|е|ье|th|st|nd|rd))?\\s+(${CALENDAR_MONTH_ALT})${WA}(?:\\s+(\\d{4}))?`,
  "gi"
);
const CALENDAR_MONTH_DAY = new RegExp(
  `${WB}(${CALENDAR_EN_MONTH_ALT})\\s+(\\d{1,2})(?:st|nd|rd|th)?${WA}(?:\\s*,?\\s*(\\d{4}))?`,
  "gi"
);

function stripCalendarDates(text) {
  CALENDAR_DAY_MONTH.lastIndex = 0;
  CALENDAR_MONTH_DAY.lastIndex = 0;
  return String(text)
    .replace(CALENDAR_DAY_MONTH, " ")
    .replace(CALENDAR_MONTH_DAY, " ")
    .replace(/\s+/g, " ")
    .trim();
}

const DAYS_AGO_SPELLED = {
  один: 1, одна: 1, два: 2, две: 2, три: 3, четыре: 4, пять: 5,
  шесть: 6, семь: 7, восемь: 8, девять: 9, десять: 10,
  одиннадцать: 11, двенадцать: 12, тринадцать: 13, четырнадцать: 14,
  пятнадцать: 15, шестнадцать: 16, семнадцать: 17, восемнадцать: 18,
  девятнадцать: 19, двадцать: 20,
};
const DAYS_AGO_COUNT_ALT = ["\\d{1,2}", ...Object.keys(DAYS_AGO_SPELLED).sort((a, b) => b.length - a.length)].join("|");
const DAYS_AGO_PATTERN = `(?:день\\s+назад|(?:${DAYS_AGO_COUNT_ALT})\\s+(?:день|дня|дней)\\s+назад)`;
const DAYS_AGO_RE = new RegExp(`${WB}${DAYS_AGO_PATTERN}${WA}`, "giu");
const RELATIVE_DAY_ALIASES = [
  { offset: -3, aliases: ["три дня назад", "three days ago", "тры дні таму"] },
  { offset: -7, aliases: ["неделю назад", "на прошлой неделе", "a week ago", "last week", "тыдзень таму"] },
  { offset: -30, aliases: ["месяц назад", "a month ago", "месяц таму"] },
];

function daysAgoCount(match) {
  const normalized = normalize(match);
  if (normalized.startsWith("день назад")) return 1;
  const first = normalized.split(" ")[0];
  const digits = Number.parseInt(first, 10);
  if (Number.isInteger(digits) && digits >= 1 && digits <= 31 && String(digits) === first) return digits;
  return DAYS_AGO_SPELLED[first] ?? null;
}

function relativeDayOffset(text) {
  const normalized = normalize(text);
  let best = null;
  for (const row of RELATIVE_DAY_ALIASES) {
    for (const alias of row.aliases) {
      const a = normalize(alias);
      const idx = a ? normalized.indexOf(a) : -1;
      if (idx < 0) continue;
      if (!best || idx < best.location || (idx === best.location && a.length > best.len)) {
        best = { offset: row.offset, len: a.length, location: idx };
      }
    }
  }
  DAYS_AGO_RE.lastIndex = 0;
  const match = DAYS_AGO_RE.exec(String(text));
  if (match) {
    const count = daysAgoCount(match[0]);
    if (count != null && (!best || match.index < best.location)) {
      best = { offset: -count, len: match[0].length, location: match.index };
    }
  }
  return best?.offset ?? null;
}

function stripRelativeDayPhrases(text) {
  let working = String(text);
  const phrases = RELATIVE_DAY_ALIASES.flatMap((row) => row.aliases).sort((a, b) => b.length - a.length);
  for (const phrase of phrases) {
    const escaped = phrase.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    working = working.replace(new RegExp(`${WB}${escaped}${WA}`, "giu"), " ");
  }
  DAYS_AGO_RE.lastIndex = 0;
  working = working.replace(DAYS_AGO_RE, " ");
  return working.replace(/\s+/g, " ").trim();
}

function offsetToCalendarDay(day, month, year = null, now = new Date()) {
  if (!(day >= 1 && day <= 31 && month >= 1 && month <= 12)) return null;
  let y = year ?? now.getFullYear();
  let target = new Date(y, month - 1, day);
  if (target.getDate() !== day || target.getMonth() !== month - 1) return null;
  const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  if (year == null && target > today) {
    y -= 1;
    target = new Date(y, month - 1, day);
    if (target.getDate() !== day) return null;
  }
  const start = new Date(target.getFullYear(), target.getMonth(), target.getDate());
  return Math.round((start - today) / 86400000);
}

function calendarDayOffset(text, now = new Date()) {
  const hits = [];
  CALENDAR_DAY_MONTH.lastIndex = 0;
  CALENDAR_MONTH_DAY.lastIndex = 0;
  for (const m of String(text).matchAll(CALENDAR_DAY_MONTH)) {
    const day = Number(m[1]);
    const month = CALENDAR_MONTHS[m[2].toLowerCase()];
    if (!month) continue;
    hits.push({ index: m.index ?? 0, day, month, year: m[3] ? Number(m[3]) : null });
  }
  for (const m of String(text).matchAll(CALENDAR_MONTH_DAY)) {
    const month = CALENDAR_MONTHS[m[1].toLowerCase()];
    const day = Number(m[2]);
    if (!month) continue;
    hits.push({ index: m.index ?? 0, day, month, year: m[3] ? Number(m[3]) : null });
  }
  hits.sort((a, b) => a.index - b.index);
  if (!hits.length) return null;
  return offsetToCalendarDay(hits[0].day, hits[0].month, hits[0].year, now);
}

const NARRATIVE_SPLIT = new RegExp(
  `(?:\\s+потом\\s+|\\s+затем\\s+|\\s+также\\s+|\\s+а\\s+ещ[её]\\s+|\\s+ещ[её]\\s+|\\s+после\\s+(?:этого|того)\\s+|(?<=\\S)\\s+(?=оплатил[аи]?${WA})|(?<=\\S)\\s+(?=заказал[аи]?${WA})|(?<=\\S)\\s+(?=утром${WA})|(?<=\\S)\\s+(?=вечером${WA})|(?<=\\S)\\s+(?=сегодня${WA})|(?<=\\S)\\s+(?=вчера${WA})|(?<=\\S)\\s+(?=позавчера${WA})|(?<=\\S)\\s+(?=${DAYS_AGO_PATTERN}${WA})|(?<=\\S)\\s+(?=во?\\s+(?:понедельник|вторник|сред[ауеы]|четверг|пятниц[уыае]|суббот[уыае]|воскресень[еяю]|пн|вт|ср|чт|пт|сб|вс)${WA})|(?<=\\S)\\s+(?=(?:понедельник|вторник|сред[ауеы]|четверг|пятниц[уыае]|суббот[уыае]|воскресень[еяю])${WA})|(?<=\\S)\\s+(?=\\d{1,2}(?:\\s*-?\\s*(?:го|ого|е))?\\s+(?:${CALENDAR_MONTH_ALT})${WA})|(?<=\\S)\\s+(?=(?:${CALENDAR_EN_MONTH_ALT})\\s+\\d{1,2}${WA}))`,
  "giu"
);
const SESSION_EUR = new RegExp(
  `${WB}(?:моя\\s+валюта\\s+евро|валюта\\s+евро|в\\s+европ${WL}|в\\s+еврозоне|europe|eurozone)${WA}`,
  "i"
);
const SESSION_USD = new RegExp(
  `${WB}(?:моя\\s+валюта\\s+(?:доллар${WL}|usd)|валюта\\s+(?:доллар${WL}|usd)|в\\s+сша)${WA}`,
  "i"
);
const SESSION_BYN = new RegExp(
  `${WB}(?:моя\\s+валюта\\s+(?:бел${WL}|byn|br|руб${WL})|валюта\\s+(?:бел${WL}|byn|br)|в\\s+рб|белорусск${WL}|бел\\.?\\s*руб|\\bbyn\\b|\\bbr\\b)${WA}`,
  "i"
);
// Never strip payment cues («с карты») or fractions («с половиной») — only companions («с Ульяной»).
const COMPANION_STRIP = new RegExp(
  `${WB}(?:вместе\\s+)?с\\s+(?!(?:карты|картой|карта|кредитки|кредитка|наличных|наличные|наличкой|дебетовой|дебетовая|основного|card|cash|половиной|половины|половина|половину|половин|half)${WA})[А-ЯЁа-яё][а-яёА-Яа-яЁёA-Za-z]{1,40}${WA}`,
  "giu"
);
const SUBSCRIPTION_CUE = new RegExp(
  `${WB}(?:подписк${LETTER}*(?:\\s+(?:на\\s+)?(?:программ${LETTER}*|сервис${LETTER}*|приложен${LETTER}*))?|subscription|netflix|spotify|яндекс\\s*(?:music|plus|плюс|музык${LETTER}*)|yandex\\s*(?:music|plus)|apple\\s*music|эпл\\s*мьюзик|эппл\\s*мьюзик|эпл\\s*music|youtube\\s*premium|youtube\\s*music)${WA}`,
  "i"
);
const SUBSCRIPTION_BRANDS = [
  {
    id: "apple_music",
    re: new RegExp(`${WB}(?:apple\\s*music|эпл\\s*мьюзик|эппл\\s*мьюзик|эпл\\s*music)${WA}`, "i"),
    name: "Apple Music",
  },
  {
    id: "youtube_premium",
    re: new RegExp(
      `${WB}(?:youtube\\s*premium|youtube\\s*music|ютюб\\s*премиум|ютуб\\s*премиум)${WA}`,
      "i"
    ),
    name: "YouTube Premium",
  },
  {
    id: "yandex_music",
    re: new RegExp(`${WB}(?:яндекс\\s*music|yandex\\s*music|яндекс\\s*музык${LETTER}*)${WA}`, "i"),
    name: "Yandex Music",
  },
  {
    id: "yandex_plus",
    re: new RegExp(`${WB}(?:яндекс\\s*(?:plus|плюс)|yandex\\s*plus)${WA}`, "i"),
    name: "Yandex Plus",
  },
  { id: "netflix", re: new RegExp(`${WB}netflix${WA}`, "i"), name: "Netflix" },
  { id: "spotify", re: new RegExp(`${WB}spotify${WA}`, "i"), name: "Spotify" },
];
const BARE_APPLE = new RegExp(`${WB}apple${WA}`, "i");
const PODPISKA_TOKEN = new RegExp(`${WB}подписк${LETTER}*${WA}`, "i");

function detectFrequency(text) {
  MONTHLY_RE.lastIndex = 0;
  WEEKLY_RE.lastIndex = 0;
  if (MONTHLY_RE.test(text)) return "monthly";
  if (WEEKLY_RE.test(text)) return "weekly";
  return null;
}

function detectSubscriptionBrand(text) {
  for (const brand of SUBSCRIPTION_BRANDS) {
    brand.re.lastIndex = 0;
    if (brand.re.test(text)) return brand;
  }
  BARE_APPLE.lastIndex = 0;
  PODPISKA_TOKEN.lastIndex = 0;
  if (BARE_APPLE.test(text) && PODPISKA_TOKEN.test(text)) {
    return { id: "apple_music", name: "Apple Music" };
  }
  return null;
}

function detectSubscription(text) {
  SUBSCRIPTION_CUE.lastIndex = 0;
  if (SUBSCRIPTION_CUE.test(text)) return "monthly";
  if (detectSubscriptionBrand(text)) return "monthly";
  return null;
}

function detectSessionCurrency(text) {
  SESSION_EUR.lastIndex = 0;
  SESSION_USD.lastIndex = 0;
  SESSION_BYN.lastIndex = 0;
  if (SESSION_EUR.test(text)) return "eur";
  if (SESSION_USD.test(text)) return "usd";
  if (SESSION_BYN.test(text)) return "byn";
  return null;
}

function stripCompanions(text) {
  return text.replace(COMPANION_STRIP, " ").replace(/\s{2,}/g, " ").trim();
}

function detectDateAnchor(text) {
  let part = null;
  if (new RegExp(`${WB}(?:утром|с\\s+утра|morning)${WA}`, "i").test(text)) part = "morning";
  else if (new RegExp(`${WB}(?:вечером|evening|tonight)${WA}`, "i").test(text)) part = "evening";

  const yesterdayGen = new RegExp(
    `${WB}(?:вечером\\s+вчерашнего(?:\\s+дня)?|утром\\s+вчерашнего(?:\\s+дня)?|вчерашн(?:его|ий|яя|ее|им)\\s+(?:дня|день|вечер\\w*|утр\\w*))${WA}`,
    "i"
  );
  if (yesterdayGen.test(text)) {
    if (!part) {
      if (/вечер/i.test(text)) part = "evening";
      else if (/утр/i.test(text)) part = "morning";
    }
    return { offset: -1, part, dayExplicit: true };
  }
  if (new RegExp(`${WB}(?:позавчера|day\\s+before\\s+yesterday)${WA}`, "i").test(text)) {
    return { offset: -2, part, dayExplicit: true };
  }
  const relative = relativeDayOffset(text);
  if (relative != null) {
    return { offset: relative, part, dayExplicit: true };
  }
  if (new RegExp(`${WB}(?:вчера|yesterday)${WA}`, "i").test(text)) {
    return { offset: -1, part, dayExplicit: true };
  }
  const calendarOffset = calendarDayOffset(text);
  if (calendarOffset != null) {
    return { offset: calendarOffset, part, dayExplicit: true };
  }
  if (new RegExp(`${WB}(?:сегодня|today)${WA}`, "i").test(text)) {
    return { offset: 0, part, dayExplicit: true };
  }
  // Weekdays пн–вс / full names — most recent occurrence (incl. today).
  const weekdayCues = [
    [2, `(?:понедельн${LETTER}*|пн)`],
    [3, `(?:вторник${LETTER}*|вт)`],
    [4, `(?:сред[аеуы]|ср)`],
    [5, `(?:четверг${LETTER}*|чт)`],
    [6, `(?:пятниц${LETTER}*|пт)`],
    [7, `(?:суббот${LETTER}*|сб)`],
    [1, `(?:воскресень${LETTER}*|вс)`],
  ];
  for (const [weekday, pat] of weekdayCues) {
    if (new RegExp(`${WB}${pat}${WA}`, "i").test(text)) {
      return { offset: offsetToWeekday(weekday), part, dayExplicit: true };
    }
  }
  // Bare «утром» / «вечером» — day-part only; keep prior day when set.
  if (part) return { offset: 0, part, dayExplicit: false };
  return null;
}

/** Gregorian weekday 1=Sun…7=Sat → days since most recent occurrence (0=today). */
function offsetToWeekday(targetWeekday, from = new Date()) {
  const greg = from.getDay() + 1;
  let delta = greg - targetWeekday;
  if (delta < 0) delta += 7;
  return -delta;
}

function stripRecurringCues(text) {
  return text
    .replace(MONTHLY_RE, " ")
    .replace(WEEKLY_RE, " ")
    .replace(/\s{2,}/g, " ")
    .trim();
}

function splitByAmountSpans(text) {
  AMOUNT_SPAN.lastIndex = 0;
  const matches = [...text.matchAll(AMOUNT_SPAN)];
  if (matches.length < 2) return null;
  const parts = [];
  for (let i = 0; i < matches.length; i++) {
    const start = i === 0 ? 0 : matches[i].index;
    const end = i + 1 < matches.length ? matches[i + 1].index : text.length;
    const piece = text.slice(start, end).trim();
    if (piece) parts.push(piece);
  }
  const withAmount = parts.filter((p) => parseAmount(p) != null);
  return withAmount.length >= 2 ? parts.filter((p) => parseAmount(p) != null) : null;
}

function splitMultiExpense(text) {
  // Prefer comma/«и» first so «30 евро, подписка 3 доллара» keeps brand with the 3.
  const parts = [];
  let last = 0;
  MULTI_SPLIT.lastIndex = 0;
  let m;
  while ((m = MULTI_SPLIT.exec(text)) !== null) {
    const piece = text.slice(last, m.index).trim();
    if (piece) parts.push(piece);
    last = m.index + m[0].length;
  }
  const tail = text.slice(last).trim();
  if (tail) parts.push(tail);
  let withAmount = parts.filter((p) => parseAmount(p) != null);
  if (withAmount.length >= 2) {
    // Further split each clause on bare amount+unit runs («15 € … 30 $»).
    const expanded = [];
    for (const part of withAmount.length >= 2 ? parts : [text]) {
      if (parseAmount(part) == null && withAmount.length >= 2) continue;
      const spanned = splitByAmountSpans(part);
      if (spanned) expanded.push(...spanned);
      else if (parseAmount(part) != null) expanded.push(part);
    }
    const ok = expanded.filter((p) => parseAmount(p) != null);
    if (ok.length >= 2) return ok;
    return withAmount;
  }

  const spanned = splitByAmountSpans(text);
  if (spanned) return spanned;
  const juxta = splitJuxtaposedCategoryAmounts(text);
  if (juxta) return juxta;
  return [text];
}

const JUXTA_CATEGORY_ANCHORS = [
  "кофе", "coffee", "каффе", "kawa", "kaffee", "kawę", "кава", "каву",
  "обед", "lunch", "ужин", "dinner", "завтрак", "breakfast", "хлеб", "bread",
  "такси", "taxi", "метро", "metro", "автобус", "bus", "продукты", "products",
  "аренда", "rent", "салон", "salon", "аптека", "pharmacy",
];

function splitJuxtaposedCategoryAmounts(text) {
  const lowered = normalize(text);
  if (!lowered) return null;
  const hits = [];
  const anchors = [...JUXTA_CATEGORY_ANCHORS].sort((a, b) => b.length - a.length);
  for (const anchor of anchors) {
    const esc = normalize(anchor).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    if (!esc) continue;
    const re = new RegExp(`${WB}${esc}${WA}`, "gi");
    let m;
    while ((m = re.exec(lowered)) !== null) {
      const after = lowered.slice(m.index + m[0].length);
      if (!new RegExp(`^\\s+(?:\\d+|${SPELLED_AMOUNT_LOOKAHEAD})`, "i").test(after)) continue;
      hits.push(m.index);
    }
  }
  hits.sort((a, b) => a - b);
  const unique = [];
  for (const start of hits) {
    if (unique.length && start - unique[unique.length - 1] < 2) continue;
    unique.push(start);
  }
  if (unique.length < 2) return null;
  const parts = [];
  for (let i = 0; i < unique.length; i++) {
    const start = unique[i];
    const end = i + 1 < unique.length ? unique[i + 1] : lowered.length;
    const piece = lowered.slice(start, end).trim();
    if (piece) parts.push(piece);
  }
  const withAmount = parts.filter((p) => parseAmount(p) != null);
  return withAmount.length >= 2 ? withAmount : null;
}

function splitNarrative(text) {
  const parts = [];
  let last = 0;
  NARRATIVE_SPLIT.lastIndex = 0;
  let m;
  let found = false;
  while ((m = NARRATIVE_SPLIT.exec(text)) !== null) {
    found = true;
    const piece = text.slice(last, m.index).trim();
    if (piece) parts.push(piece);
    last = m.index + m[0].length;
  }
  if (!found) return splitMultiExpense(text);
  const tail = text.slice(last).trim();
  if (tail) parts.push(tail);
  // Flatten: each narrative clause may still hold comma/«и» multi-amounts
  // (e.g. «продукты 30 евро, подписка 3 доллара … были вчера»).
  // Keep date-only clauses («утром», «вчера я») so materialize can advance anchors.
  const expanded = [];
  for (const part of parts) {
    const multi = splitMultiExpense(part);
    if (multi.length >= 2) expanded.push(...multi);
    else expanded.push(part);
  }
  const stitched = stitchDateBoundSegments(expanded);
  const withAmount = stitched.filter((p) => parseAmount(p) != null);
  return withAmount.length >= 2 ? stitched : [text];
}

function dateClauseBelongsToPreviousAmount(parts, index) {
  for (let j = index + 1; j < parts.length; j++) {
    const next = parts[j];
    if (detectDateAnchor(next)?.dayExplicit) return true;
    if (parseAmount(next) != null) return false;
  }
  return true;
}

function stitchDateBoundSegments(parts) {
  const out = [];
  for (let i = 0; i < parts.length; i++) {
    const part = parts[i];
    const hasAmount = parseAmount(part) != null;
    const hasDate = Boolean(detectDateAnchor(part)?.dayExplicit);
    const prev = out[out.length - 1];
    if (
      !hasAmount &&
      hasDate &&
      prev != null &&
      parseAmount(prev) != null &&
      !detectDateAnchor(prev)?.dayExplicit &&
      dateClauseBelongsToPreviousAmount(parts, i)
    ) {
      out[out.length - 1] = `${prev} ${part}`.trim();
      continue;
    }
    out.push(part);
  }
  return out;
}

function countAmountMentions(text) {
  let working = stripCalendarDates(stripRelativeDayPhrases(stripClockTimes(text)));
  const collapse = [
    [/\d+\s*(?:руб(?:л(?:ей|я|ь|и)?)?|rubles?|byn|br)\s+\d{1,2}\s*(?:копе(?:ек|йки|йка)|коп\.?|cents?)/gi, " AMT "],
    [/(?:один|одна|два|две|три|четыре|пять|шесть|семь|восемь|девять|десять|одиннадцать|двенадцать|тринадцать|четырнадцать|пятнадцать|шестнадцать|семнадцать|восемнадцать|девятнадцать|двадцать|тридцать|сорок|пятьдесят|шестьдесят|семьдесят|восемьдесят|девяносто|сто)(?:\s+(?:один|одна|два|две|три|четыре|пять|шесть|семь|восемь|девять))?\s+(?:руб(?:л(?:ей|я|ь|и)?)?|rubles?|byn|br)\s+(?:один|одна|два|две|три|четыре|пять|шесть|семь|восемь|девять|десять|одиннадцать|двенадцать|тринадцать|четырнадцать|пятнадцать|шестнадцать|семнадцать|восемнадцать|девятнадцать|двадцать|тридцать|сорок|пятьдесят|шестьдесят|семьдесят|восемьдесят|девяносто|\d{1,2})\s*(?:копе(?:ек|йки|йка)|коп\.?|cents?|капеек)/gi, " AMT "],
    [/\d{1,2}\s*(?:копе(?:ек|йки|йка)|коп\.?|cents?|капеек)/gi, " AMT "],
    [/\d+[.,]\d{1,2}/g, " AMT "],
    [/итого\s+\d+(?:[.,]\d{1,2})?/gi, " AMT "],
  ];
  for (const [re, repl] of collapse) working = working.replace(re, repl);
  const spelledWord =
    "(?:один|одна|два|две|три|четыре|пять|шесть|семь|восемь|девять|десять|одиннадцать|двенадцать|тринадцать|четырнадцать|пятнадцать|шестнадцать|семнадцать|восемнадцать|девятнадцать|двадцать|тридцать|сорок|пятьдесят|шестьдесят|семьдесят|восемьдесят|девяносто|сто|двести|триста|четыреста|пятьсот|шестьсот|семьсот|восемьсот|девятьсот|тысяча|тысячи|тысяч|тысячу|тыща|тыщу|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|twenty|thirty|forty|fifty|hundred|thousand|pięć|piec|fünf|funf|dziesięć|dziesiec|zehn)";
  const spelledPhrase = new RegExp(
    `${WB}${spelledWord}(?:\\s+(?:и|and)\\s+${spelledWord}|\\s+${spelledWord})*(?:\\s+(?:руб(?:л(?:ей|я|ь|и)?)?|rubles?|byn|br|копе(?:ек|йки|йка)|dollars?|доллар(?:ов|а|ы)?))?${WA}`,
    "gi"
  );
  working = working.replace(spelledPhrase, " AMT ");
  const amtCount = working.split("AMT").length - 1;
  const digitCount = (working.match(/\d+(?:[.,]\d{1,2})?/g) || []).length;
  return Math.max(amtCount + digitCount, 0);
}

function isFoodDelivery(text) {
  FOOD_DELIVERY_CUE.lastIndex = 0;
  return FOOD_DELIVERY_CUE.test(text);
}

function isFoodMeal(text) {
  FOOD_MEAL_CUE.lastIndex = 0;
  return FOOD_MEAL_CUE.test(text);
}

function isFuelExpense(text) {
  FUEL_CUE.lastIndex = 0;
  return FUEL_CUE.test(text);
}

function isBeautySalon(text) {
  BEAUTY_SALON_CUE.lastIndex = 0;
  return BEAUTY_SALON_CUE.test(text);
}

const TICKET_CUE = new RegExp(`${WB}(?:билет${LETTER}*|tickets?)${WA}`, "i");
const TICKET_ENTERTAINMENT_CUE = new RegExp(
  `${WB}(?:кино${LETTER}*|кинотеатр${LETTER}*|концерт${LETTER}*|театр${LETTER}*|cinema|movie|concert|theat(?:er|re))${WA}`,
  "i"
);

function isTicketExpense(text) {
  TICKET_CUE.lastIndex = 0;
  return TICKET_CUE.test(text);
}

function isTicketEntertainment(text) {
  TICKET_ENTERTAINMENT_CUE.lastIndex = 0;
  return TICKET_ENTERTAINMENT_CUE.test(text);
}

function parse(rawText, sessionCurrency = null, dayOffset = null, dayPart = null, bare = bareRubleSetting) {
  rawText = foldBelarusianSpeech(rawText);
  const session = sessionCurrency ?? detectSessionCurrency(rawText);
  const anchor = detectDateAnchor(rawText);
  const offset = dayOffset ?? anchor?.offset ?? null;
  const part = dayPart ?? anchor?.part ?? null;
  const brand = detectSubscriptionBrand(rawText);
  const subscription = detectSubscription(rawText) ?? (brand ? "monthly" : null);
  const frequency = detectFrequency(rawText) ?? subscription;
  const working = stripCalendarDates(
    stripRelativeDayPhrases(frequency ? stripRecurringCues(rawText) : rawText)
  );
  const amount = parseAmount(working);
  let type = inferType(working);
  const delivery = isFoodDelivery(working) || isFoodDelivery(rawText);
  const meal = isFoodMeal(working) || isFoodMeal(rawText);
  const fuel = isFuelExpense(working) || isFuelExpense(rawText);
  const salon = isBeautySalon(working) || isBeautySalon(rawText);
  const tickets = isTicketExpense(working) || isTicketExpense(rawText);
  const ticketEntertainment = tickets && (isTicketEntertainment(working) || isTicketEntertainment(rawText));
  const hasSubCue = Boolean(subscription || brand);
  if (delivery || meal || subscription) type = "expense";
  // Drop «покупка долларов» commodity spans so «покупк» does not steal Еда.
  const categoryText = working.replace(COMMODITY_CURRENCY, " ");
  let matched = autoAssign(categoryText, type);
  if (!matched) matched = autoAssign(categoryText, null);
  if (!type && matched) type = matched.kind === "income" ? "income" : "expense";
  if (delivery || meal || subscription) type = "expense";
  if (!type) type = "expense";
  matched = autoAssign(categoryText, type) ?? autoAssign(categoryText, null);
  // Strong cues beat weak / housing misses (salon before meal so «салон» ≠ Еда).
  if (salon) {
    matched = CATEGORIES.find((c) => c.id === "beauty") ?? matched;
  } else if (delivery || meal) {
    matched = CATEGORIES.find((c) => c.id === "food") ?? matched;
  } else if (fuel) {
    matched = CATEGORIES.find((c) => c.id === "transport") ?? matched;
  } else if (ticketEntertainment) {
    matched = CATEGORIES.find((c) => c.id === "entertainment") ?? matched;
  } else if (tickets) {
    matched = CATEGORIES.find((c) => c.id === "transport") ?? matched;
  } else if (
    matched?.id === "housing" &&
    (delivery || meal || /доставк|еды|еду|заказ|поесть|поел/i.test(working))
  ) {
    matched = CATEGORIES.find((c) => c.id === "food") ?? matched;
  }
  // Any подписк* cue (incl. «подписку на программу» / $ / €) → Подписки, never housing.
  if (hasSubCue) {
    matched =
      CATEGORIES.find((c) => c.id === "subscriptions") ??
      (brand ? CATEGORIES.find((c) => c.id === "entertainment") : null) ??
      matched;
  }
  const categoryMatchedByKeyword = Boolean(matched);
  // Never fall back to housing (sort 0). Unmatched → nil (confirm must pick).
  let categoryId;
  if (delivery || meal) {
    categoryId = matched?.id ?? CATEGORIES.find((c) => c.id === "food")?.id;
  } else if (fuel) {
    categoryId = matched?.id ?? CATEGORIES.find((c) => c.id === "transport")?.id;
  } else if (ticketEntertainment) {
    categoryId = matched?.id ?? CATEGORIES.find((c) => c.id === "entertainment")?.id;
  } else if (tickets) {
    categoryId = matched?.id ?? CATEGORIES.find((c) => c.id === "transport")?.id;
  } else if (salon) {
    categoryId = matched?.id ?? CATEGORIES.find((c) => c.id === "beauty")?.id;
  } else if (hasSubCue) {
    categoryId = matched?.id ?? CATEGORIES.find((c) => c.id === "subscriptions")?.id;
  } else {
    categoryId = matched?.id ?? null;
  }
  let note = extractNote(working, matched);
  if (brand) note = brand.name;
  const inferred = inferCurrencyDetailed(working, bare);
  let currency = inferred.currency;
  if (currency == null && session != null && !inferred.unitFound) {
    currency = session;
  }
  const negated = NEGATION_CUE.test(rawText) || NEGATION_CUE.test(working);
  NEGATION_CUE.lastIndex = 0;
  const refundConfirm = REFUND_CONFIRM_CUE.test(rawText) || REFUND_CONFIRM_CUE.test(working);
  REFUND_CONFIRM_CUE.lastIndex = 0;
  const debtSpeech = DEBT_CUE.test(rawText) || DEBT_CUE.test(working);
  DEBT_CUE.lastIndex = 0;
  const approxAmount = APPROX_CUE.test(rawText) || APPROX_CUE.test(working);
  APPROX_CUE.lastIndex = 0;
  let resolvedCategoryId = categoryId;
  let resolvedMatched = categoryMatchedByKeyword;
  if (debtSpeech) {
    resolvedCategoryId = CATEGORIES.find((c) => c.id === "other-expense")?.id ?? categoryId;
    resolvedMatched = false;
  }
  const transferSpeech = /(?<![0-9A-Za-zА-Яа-яЁёІіЎў])(?:перевод\w*|transfer(?:s|red)?)(?![0-9A-Za-zА-Яа-яЁёІіЎў])/i.test(
    rawText
  ) || /(?<![0-9A-Za-zА-Яа-яЁёІіЎў])(?:перевод\w*|transfer(?:s|red)?)(?![0-9A-Za-zА-Яа-яЁёІіЎў])/i.test(working);
  const betweenAccounts = isBetweenAccountsSpeech(rawText) || isBetweenAccountsSpeech(working);
  BUDGET_CUE.lastIndex = 0;
  const budgetSpeech = BUDGET_CUE.test(rawText) || BUDGET_CUE.test(working);
  BUDGET_CUE.lastIndex = 0;
  CORRECTION_CUE.lastIndex = 0;
  const correctionSpeech = CORRECTION_CUE.test(rawText) || CORRECTION_CUE.test(working);
  CORRECTION_CUE.lastIndex = 0;
  let resolvedType = type;
  let isAccountTransfer = false;
  if (resolvedType === "income" && (transferSpeech || betweenAccounts)) {
    const matchedKind = CATEGORIES.find((c) => c.id === resolvedCategoryId)?.kind;
    if (!resolvedCategoryId || matchedKind !== "income") {
      resolvedCategoryId = CATEGORIES.find((c) => c.id === "other-income")?.id ?? resolvedCategoryId;
      resolvedMatched = Boolean(resolvedCategoryId);
    }
  } else if (resolvedCategoryId === "savings" && (transferSpeech || betweenAccounts)) {
    // Keep savings confirm.
  } else if (betweenAccounts) {
    isAccountTransfer = true;
    resolvedCategoryId = null;
    resolvedMatched = false;
  } else if (transferSpeech) {
    resolvedType = "income";
    resolvedCategoryId = CATEGORIES.find((c) => c.id === "other-income")?.id ?? resolvedCategoryId;
    resolvedMatched = Boolean(resolvedCategoryId);
  }
  if (resolvedType === "income" && !resolvedCategoryId) {
    resolvedCategoryId = CATEGORIES.find((c) => c.id === "other-income")?.id ?? null;
    resolvedMatched = Boolean(resolvedCategoryId);
  }
  if (budgetSpeech || correctionSpeech) {
    resolvedMatched = false;
  }
  const blocksAutosave = Boolean(
    negated || refundConfirm || debtSpeech || approxAmount || transferSpeech
      || betweenAccounts || budgetSpeech || correctionSpeech || isAccountTransfer
  );
  return {
    amount,
    type: resolvedType,
    categoryId: resolvedCategoryId,
    note,
    categoryMatchedByKeyword: resolvedMatched,
    currency,
    frequency,
    dayOffset: offset,
    dayPart: part,
    subscriptionBrand: brand?.id ?? null,
    isAccountTransfer,
    blocksAutosave,
    isAutosaveReady: Boolean(
      !blocksAutosave && !isAccountTransfer && !frequency && amount && amount > 0 && resolvedMatched && resolvedCategoryId
    ),
  };
}

function materializeSegments(segments, fullText, sessionCurrency) {
  let activeOffset = null;
  let activePart = null;
  const preamble = detectDateAnchor(fullText);
  if (preamble?.dayExplicit) {
    activeOffset = preamble.offset;
    activePart = preamble.part;
  }
  const drafts = [];
  for (const segment of segments) {
    const anchor = detectDateAnchor(segment);
    if (anchor) {
      if (anchor.dayExplicit && anchor.offset != null) {
        activeOffset = anchor.offset;
      } else if (activeOffset == null && anchor.offset != null) {
        activeOffset = anchor.offset;
      }
      if (anchor.part) activePart = anchor.part;
    }
    const draft = parse(segment, sessionCurrency, activeOffset, activePart);
    if (!(draft.amount && draft.amount > 0)) continue;
    if (!draft.frequency) {
      const sub = detectSubscription(segment);
      if (sub) draft.frequency = sub;
    }
    if (!draft.subscriptionBrand) {
      const brand = detectSubscriptionBrand(segment);
      if (brand) {
        draft.subscriptionBrand = brand.id;
        draft.frequency = draft.frequency ?? "monthly";
        draft.note = brand.name;
        draft.categoryId = "subscriptions";
        draft.categoryMatchedByKeyword = true;
      }
    }
    drafts.push(draft);
  }
  return drafts;
}

function parseMany(rawText) {
  const trimmed = foldBelarusianSpeech(String(rawText)).trim();
  if (!trimmed) return [];
  const sessionCurrency = detectSessionCurrency(trimmed);
  const cleaned = stripCompanions(trimmed);
  const amountCount = countAmountMentions(cleaned);

  if (amountCount <= 1) {
    const frequency = detectFrequency(cleaned) ?? detectSubscription(cleaned);
    if (frequency) {
      const draft = parse(cleaned, sessionCurrency);
      draft.frequency = frequency;
      return [draft];
    }
  }

  const narrative = splitNarrative(cleaned);
  if (narrative.length >= 2) {
    const drafts = materializeSegments(narrative, cleaned, sessionCurrency);
    if (drafts.length >= 2) return drafts;
  }

  const simple = splitMultiExpense(cleaned);
  if (simple.length >= 2) {
    const drafts = materializeSegments(simple, cleaned, sessionCurrency);
    if (drafts.length >= 2) return drafts;
  }

  const single = parse(cleaned, sessionCurrency);
  if (amountCount >= 2) {
    single.blocksAutosave = true;
    single.isAutosaveReady = false;
  }
  return [single];
}

function applyManualOverride(draft, newCategoryId) {
  return { ...draft, categoryId: newCategoryId, categoryMatchedByKeyword: false, manualOverride: true };
}

const cases = [
  {
    name: "1a RU entertainment + note command",
    input: "150 рублей развлечения, в скобочках напиши кинотеатр",
    expect: { amount: 150, categoryId: "entertainment", note: "кинотеатр", autosave: true },
  },
  {
    name: "1b RU entertainment + comma detail",
    input: "150 рублей развлечения, кинотеатр",
    expect: { amount: 150, categoryId: "entertainment", note: "кинотеатр", autosave: true },
  },
  {
    name: "2 EN food",
    input: "20 dollars food",
    expect: { amount: 20, categoryId: "food", note: "", autosave: true, currency: "usd" },
  },
  {
    name: "3 RU АЗС / заправка → transport",
    input: "200 рублей АЗС, заправка",
    expect: { amount: 200, categoryId: "transport", note: "", autosave: true },
  },
  {
    name: "4 EN gas station → transport",
    input: "200 dollars gas station",
    expect: { amount: 200, categoryId: "transport", note: "", autosave: true },
  },
  {
    name: "5 quick-entry autosave readiness",
    input: "450 на кофе",
    expect: { amount: 450, categoryId: "food", note: "", autosave: true },
  },
  {
    name: "6 manual override persists",
    input: "100 food",
    expect: { amount: 100, categoryId: "food", note: "", autosave: true },
    overrideTo: "entertainment",
  },
  {
    name: "edge empty speech",
    input: "",
    expect: { amount: null, autosave: false, note: "" },
  },
  {
    name: "edge missing amount",
    input: "кофе и такси",
    expect: { amount: null, autosave: false, categoryAnyOf: ["food", "transport"] },
  },
  {
    name: "edge income salary",
    input: "получил зарплату 80000",
    expect: { amount: 80000, categoryId: "salary", note: "", autosave: true, type: "income" },
  },
  {
    name: "7 RU beauty / косметика (руб → bare setting BYN)",
    input: "17 руб косметика",
    expect: { amount: 17, categoryId: "beauty", note: "", autosave: true, currency: "byn" },
  },
  // DeepSeek free-form patterns
  {
    name: "ds phone top-up → telecom + note",
    input: "20 рублей закинул на свой телефон",
    expect: { amount: 20, categoryId: "telecom", note: "телефон", autosave: true, currency: "byn" },
  },
  {
    name: "ds bus fare → transport + проезд note",
    input: "70 рублей это будет проезд на автобусе",
    // «автобусе» kept (declined form ≠ suppress token «автобус»)
    expect: { amount: 70, categoryId: "transport", note: "проезд автобусе", autosave: true },
  },
  {
    name: "ds rent spelled amount → housing + description",
    input: "добавь тысяча тридцать пять рублей. Аренда квартиры.",
    expect: { amount: 1035, categoryId: "housing", note: "Аренда квартиры", autosave: true },
  },
  {
    name: "ds groceries + kopecks",
    input: "купил картошки гарнир огурцов итого 7 рублей 40 копеек",
    expect: { amount: 7.4, categoryId: "food", note: "картошки гарнир огурцов", autosave: true },
  },
  // Amount-attached currency wins over commodity «долларов»
  {
    name: "fx руб amount wins over покупка долларов",
    input: "900 рублей, покупка долларов",
    expect: { amount: 900, currency: "byn", note: "покупка долларов", autosave: false },
  },
  {
    name: "fx руб + купил доллары",
    input: "500 рублей купил доллары",
    expect: { amount: 500, currency: "byn" },
  },
  {
    name: "fx dollars still stamps when unit on amount",
    input: "20 dollars food",
    expect: { amount: 20, currency: "usd", categoryId: "food" },
  },
  // Hybrid speech thousands + digits
  {
    name: "hybrid тыща 200 → 1200",
    input: "тыща 200 руб подарки деньги ульяне",
    expect: { amount: 1200, categoryId: "gifts", currency: "byn", noteIncludes: "ульяне" },
  },
  {
    name: "hybrid тысяча 200",
    input: "тысяча 200 рублей",
    expect: { amount: 1200, currency: "byn" },
  },
  {
    name: "hybrid две тысячи 50",
    input: "две тысячи 50 рублей",
    expect: { amount: 2050, currency: "byn" },
  },
  {
    name: "ivan 100р продукты → food + bare BYN",
    input: "100р продукты",
    expect: { amount: 100, categoryId: "food", currency: "byn", note: "", autosave: true },
  },
  {
    name: "siri reply 7 руб продукты",
    input: "7 руб продукты",
    expect: { amount: 7, categoryId: "food", currency: "byn", note: "", autosave: true },
  },
  {
    name: "siri reply пять рублей хлеб",
    input: "пять рублей хлеб",
    // Spelled amount + «рублей»: unit is recognized for stripping; stamp may be entry-default (null here).
    expect: { amount: 5, categoryId: "food", note: "", autosave: true },
  },
  {
    name: "siri reply 7,50 такси",
    input: "7,50 такси",
    expect: { amount: 7.5, categoryId: "transport", note: "", autosave: true },
  },
  {
    name: "ivan 50 долларов покупка техники → telecom",
    input: "50 долларов покупка техники",
    expect: { amount: 50, categoryId: "telecom", currency: "usd", autosave: true },
  },
  {
    name: "ivan 100р магазин → food not housing",
    input: "100р магазин",
    expect: { amount: 100, categoryId: "food", currency: "byn", autosave: true },
  },
  {
    name: "ivan 300 рублей аренда → housing + bare BYN",
    input: "300 рублей аренда",
    expect: { amount: 300, categoryId: "housing", currency: "byn", autosave: true },
  },
  {
    name: "bare setting BYN: 100р продукты",
    input: "100р продукты",
    bareRuble: "byn",
    expect: { amount: 100, categoryId: "food", currency: "byn", note: "", autosave: true },
  },
  {
    name: "bare setting BYN: 100 руб такси",
    input: "100 руб такси",
    bareRuble: "byn",
    expect: { amount: 100, categoryId: "transport", currency: "byn", autosave: true },
  },
  {
    name: "bare setting BYN: 100 российских рублей такси → RUB",
    input: "100 российских рублей такси",
    bareRuble: "byn",
    expect: { amount: 100, categoryId: "transport", currency: "rub", autosave: true },
  },
  {
    name: "bare setting RUB: 100 белорусских рублей такси → BYN",
    input: "100 белорусских рублей такси",
    bareRuble: "rub",
    expect: { amount: 100, categoryId: "transport", currency: "byn", autosave: true },
  },
  {
    name: "bare setting RUB: ставка 50 р.",
    input: "ставка 50 р.",
    bareRuble: "rub",
    expect: { amount: 50, currency: "rub", noteIncludes: "ставка" },
  },
  {
    name: "bare setting BYN: ставка 50 р.",
    input: "ставка 50 р.",
    bareRuble: "byn",
    expect: { amount: 50, currency: "byn", noteIncludes: "ставка" },
  },
  {
    name: "recurring Netflix every month",
    input: "Netflix 10 dollars every month",
    expect: {
      amount: 10,
      currency: "usd",
      categoryId: "subscriptions",
      frequency: "monthly",
      autosave: false,
    },
  },
  {
    name: "recurring RU каждый месяц",
    input: "аренда 200 каждый месяц",
    expect: { amount: 200, categoryId: "housing", frequency: "monthly", autosave: false },
  },
  // Ivan screenshot tip — meal / fuel / salon / sub / filler notes
  {
    name: "ivan поесть → food never housing",
    input: "сходил поесть на 25 руб",
    expect: { amount: 25, categoryId: "food", type: "expense" },
  },
  {
    name: "ivan поесть bare → food",
    input: "поесть 40 рублей",
    expect: { amount: 40, categoryId: "food", type: "expense" },
  },
  {
    name: "ivan заправила машину → transport",
    input: "заправила машину на 50 руб",
    expect: { amount: 50, categoryId: "transport", type: "expense" },
  },
  {
    name: "ivan салон → beauty never food",
    input: "в салоне 1200 руб",
    expect: { amount: 1200, categoryId: "beauty", type: "expense" },
  },
  {
    name: "ivan подписку на программу $ → subscriptions",
    input: "оплатил подписку на программу 5 долларов",
    expect: {
      amount: 5,
      currency: "usd",
      categoryId: "subscriptions",
      frequency: "monthly",
      autosave: false,
    },
  },
  {
    name: "ivan подписка € → subscriptions never housing",
    input: "подписка 9 евро",
    expect: {
      amount: 9,
      currency: "eur",
      categoryId: "subscriptions",
      frequency: "monthly",
      autosave: false,
    },
  },
  {
    name: "be купіў хлеб за пяць рублёў",
    input: "купіў хлеб за пяць рублёў",
    expect: {
      amount: 5,
      categoryId: "food",
      currency: "byn",
      type: "expense",
      autosave: true,
    },
  },
  {
    name: "be патраціў трыста рублёў на праезд",
    input: "патраціў трыста рублёў на праезд",
    expect: {
      amount: 300,
      categoryId: "transport",
      currency: "byn",
      type: "expense",
      autosave: true,
    },
  },
  {
    name: "be атрымаў зарплату дзве тысячы",
    input: "атрымаў зарплату дзве тысячы",
    expect: {
      amount: 2000,
      categoryId: "salary",
      type: "income",
      autosave: true,
    },
  },
  {
    name: "be малако тры рублі (akanye + currency)",
    input: "малако тры рублі",
    expect: {
      amount: 3,
      categoryId: "food",
      currency: "byn",
      type: "expense",
      autosave: true,
    },
  },
  {
    name: "be аплата кавы дваццаць рублёў",
    input: "аплата кавы дваццаць рублёў",
    expect: {
      amount: 20,
      categoryId: "food",
      currency: "byn",
      type: "expense",
      autosave: true,
    },
  },
  {
    name: "be пяць рублёў bare → 5 BYN",
    input: "пяць рублёў",
    expect: {
      amount: 5,
      currency: "byn",
      type: "expense",
      autosave: false,
    },
  },
  {
    name: "be дзесяць рублёў bare → 10 BYN",
    input: "дзесяць рублёў",
    expect: {
      amount: 10,
      currency: "byn",
      type: "expense",
      autosave: false,
    },
  },
  {
    name: "be дваццаць рублёў bare → 20 BYN",
    input: "дваццаць рублёў",
    expect: {
      amount: 20,
      currency: "byn",
      type: "expense",
      autosave: false,
    },
  },
  {
    name: "be прадукты дзесяць рублёў",
    input: "прадукты дзесяць рублёў",
    expect: {
      amount: 10,
      categoryId: "food",
      currency: "byn",
      type: "expense",
      autosave: true,
    },
  },
  {
    name: "be кава пяць рублёў",
    input: "кава пяць рублёў",
    expect: {
      amount: 5,
      categoryId: "food",
      currency: "byn",
      type: "expense",
      autosave: true,
    },
  },
  {
    name: "be пяцьдзесят капеек → 0.50",
    input: "пяцьдзесят капеек",
    expect: {
      amount: 0.5,
      type: "expense",
    },
  },
  {
    name: "P0 bare 50 копеек хлеб → 0.50 food",
    input: "50 копеек хлеб",
    expect: { amount: 0.5, categoryId: "food", autosave: true },
  },
  {
    name: "P0 1 рубль 5 копеек → 1.05",
    input: "1 рубль 5 копеек хлеб",
    expect: { amount: 1.05, categoryId: "food" },
  },
  {
    name: "P0 семь рублей сорок копеек → 7.40",
    input: "семь рублей сорок копеек такси",
    expect: { amount: 7.4, categoryId: "transport", autosave: true },
  },
  {
    name: "P0 двадцать пять рублей такси one mention autosave",
    input: "двадцать пять рублей такси",
    expect: { amount: 25, categoryId: "transport", autosave: true },
  },
  {
    name: "P0 перевод 50 confirms as income, not a wallet move",
    input: "перевод 50",
    expect: {
      amount: 50,
      type: "income",
      categoryId: "other-income",
      note: "перевод",
      isAccountTransfer: false,
      autosave: false,
    },
  },
  {
    name: "be ASR drop breve рублёу still BYN",
    input: "пяць рублёу",
    expect: {
      amount: 5,
      currency: "byn",
      type: "expense",
      autosave: false,
    },
  },
  // --- QA voice-parse-matrix (sim build 189) — bare «рублей» stays BYN ---
  {
    name: "qa потратил пять рублей на кофе → BYN",
    input: "потратил пять рублей на кофе",
    expect: { amount: 5, currency: "byn", type: "expense", categoryId: "food" },
  },
  {
    name: "qa купил хлеб за два пятьдесят → 2.50",
    input: "купил хлеб за два пятьдесят",
    useParseMany: true,
    expect: { amount: 2.5, type: "expense", categoryId: "food" },
  },
  {
    name: "qa получил зарплату тысячу долларов",
    input: "получил зарплату тысячу долларов",
    expect: { amount: 1000, currency: "usd", type: "income", categoryId: "salary" },
  },
  {
    name: "qa вчера заплатил двадцать евро за такси",
    input: "вчера заплатил двадцать евро за такси",
    expect: { amount: 20, currency: "eur", type: "expense", categoryId: "transport", dayOffset: -1 },
  },
  {
    name: "qa обед сорок байнов",
    input: "обед сорок байнов",
    expect: { amount: 40, currency: "byn", categoryId: "food" },
  },
  {
    name: "qa перевел сто рублей на накопления → BYN",
    input: "перевел сто рублей на накопления",
    expect: { amount: 100, currency: "byn", categoryId: "savings" },
  },
  {
    name: "qa 5 кофе",
    input: "5 кофе",
    expect: { amount: 5, categoryId: "food" },
  },
  {
    name: "qa кофе пять",
    input: "кофе пять",
    expect: { amount: 5, categoryId: "food" },
  },
  {
    name: "qa 5,50 кофе",
    input: "5,50 кофе",
    expect: { amount: 5.5, categoryId: "food" },
  },
  {
    name: "qa 5.5 р",
    input: "5.5 р",
    expect: { amount: 5.5, currency: "byn" },
  },
  {
    name: "qa 1 000 такси",
    input: "1 000 такси",
    expect: { amount: 1000, categoryId: "transport" },
  },
  {
    name: "qa +500 зарплата",
    input: "+500 зарплата",
    expect: { amount: 500, type: "income", categoryId: "salary" },
  },
  {
    name: "qa -20 обед",
    input: "-20 обед",
    expect: { amount: 20, type: "expense", categoryId: "food" },
  },
  {
    name: "qa два с половиной кофе",
    input: "два с половиной кофе",
    useParseMany: true,
    expect: { amount: 2.5, categoryId: "food" },
  },
  {
    name: "qa пять пятьдесят такси",
    input: "пять пятьдесят такси",
    expect: { amount: 5.5, categoryId: "transport" },
  },
  {
    name: "qa сегодня кофе 5",
    input: "сегодня кофе 5",
    expect: { amount: 5, categoryId: "food", dayOffset: 0 },
  },
  {
    name: "qa вчера кофе 5",
    input: "вчера кофе 5",
    expect: { amount: 5, categoryId: "food", dayOffset: -1 },
  },
  {
    name: "qa позавчера такси 10",
    input: "позавчера такси 10",
    expect: { amount: 10, categoryId: "transport", dayOffset: -2 },
  },
  {
    name: "qa в понедельник кофе 8",
    input: "в понедельник кофе 8",
    expect: { amount: 8, categoryId: "food", hasDay: true },
  },
  {
    name: "qa кофе 5 бел руб",
    input: "кофе 5 бел руб",
    expect: { amount: 5, currency: "byn", categoryId: "food" },
  },
  {
    name: "qa кофе 5 byn",
    input: "кофе 5 byn",
    expect: { amount: 5, currency: "byn", categoryId: "food" },
  },
  {
    name: "qa кофе 5 белорусских рублей",
    input: "кофе 5 белорусских рублей",
    expect: { amount: 5, currency: "byn", categoryId: "food" },
  },
  {
    name: "qa потратил пять баксов на обед",
    input: "потратил пять баксов на обед",
    expect: { amount: 5, currency: "usd", categoryId: "food" },
  },
  {
    name: "qa кофе emoji 5",
    input: "кофе ☕ 5",
    expect: { amount: 5, categoryId: "food" },
  },
  {
    name: "qa 0 кофе amount fail",
    input: "0 кофе",
    expect: { amount: null, categoryId: "food" },
  },
  {
    name: "qa empty utterance",
    input: "   ",
    useParseMany: true,
    expect: { empty: true },
  },
  {
    name: "qa кофе 5 рубл",
    input: "кофе 5 рубл",
    expect: { amount: 5, currency: "byn", categoryId: "food" },
  },
  {
    name: "qa каффе 5 ASR typo → food",
    input: "каффе 5",
    expect: { amount: 5, categoryId: "food" },
  },
  {
    name: "qa spent five dollars on coffee",
    input: "spent five dollars on coffee",
    expect: { amount: 5, currency: "usd", categoryId: "food" },
  },
  {
    name: "qa bought bread for two fifty",
    input: "bought bread for two fifty",
    useParseMany: true,
    expect: { amount: 2.5, categoryId: "food" },
  },
  {
    name: "qa got salary one thousand dollars",
    input: "got salary one thousand dollars",
    expect: { amount: 1000, currency: "usd", type: "income", categoryId: "salary" },
  },
  {
    name: "qa yesterday paid twenty euros for taxi",
    input: "yesterday paid twenty euros for taxi",
    expect: { amount: 20, currency: "eur", categoryId: "transport", dayOffset: -1 },
  },
  {
    name: "qa lunch forty byn",
    input: "lunch forty byn",
    expect: { amount: 40, currency: "byn", categoryId: "food" },
  },
  {
    name: "qa transferred one hundred rubles to savings",
    input: "transferred one hundred rubles to savings",
    expect: { amount: 100, currency: "byn", categoryId: "savings", autosave: false },
  },
  {
    name: "qa be патраціў пяць рублёў на каву",
    input: "патраціў пяць рублёў на каву",
    expect: { amount: 5, currency: "byn", categoryId: "food" },
  },
  {
    name: "qa be кава пяць",
    input: "кава пяць",
    expect: { amount: 5, categoryId: "food" },
  },
  {
    name: "qa be таксі дзесяць",
    input: "таксі дзесяць",
    expect: { amount: 10, categoryId: "transport" },
  },
  {
    name: "qa be атрымаў зарплату тысячу долараў",
    input: "атрымаў зарплату тысячу долараў",
    expect: { amount: 1000, currency: "usd", type: "income", categoryId: "salary" },
  },
  {
    name: "qa uk витратиь пʼять гривень на каву",
    input: "витратив пʼять гривень на каву",
    expect: { amount: 5, categoryId: "food" },
  },
  {
    name: "qa uk кава пʼять",
    input: "кава пʼять",
    expect: { amount: 5, categoryId: "food" },
  },
  {
    name: "qa uk таксі десять",
    input: "таксі десять",
    expect: { amount: 10, categoryId: "transport" },
  },
  {
    name: "qa pl wydałem pięć złotych na kawę",
    input: "wydałem pięć złotych na kawę",
    expect: { amount: 5, categoryId: "food" },
  },
  {
    name: "qa pl kawa pięć",
    input: "kawa pięć",
    expect: { amount: 5, categoryId: "food" },
  },
  {
    name: "qa pl taxi dziesięć",
    input: "taxi dziesięć",
    expect: { amount: 10, categoryId: "transport" },
  },
  {
    name: "qa de fünf euro für kaffee",
    input: "fünf euro für kaffee",
    expect: { amount: 5, currency: "eur", categoryId: "food" },
  },
  {
    name: "qa de taxi zehn",
    input: "taxi zehn",
    expect: { amount: 10, categoryId: "transport" },
  },
  {
    name: "CM-65 полтора рубля кофе → 1.50",
    input: "полтора рубля кофе",
    expect: { amount: 1.5, categoryId: "food", currency: "byn" },
  },
  {
    name: "CM-65 полторы тысячи зарплата → 1500",
    input: "полторы тысячи зарплата",
    expect: { amount: 1500, type: "income", categoryId: "salary" },
  },
  {
    name: "CM-65 one million dollars salary → 1000000",
    input: "one million dollars salary",
    expect: { amount: 1_000_000, currency: "usd", type: "income", categoryId: "salary" },
  },
  {
    name: "CM-65 бюджет на еду 200 never autosave",
    input: "бюджет на еду 200",
    expect: { amount: 200, categoryId: "food", autosave: false },
  },
  {
    name: "CM-65 исправь кофе на 10 never autosave",
    input: "исправь кофе на 10",
    expect: { amount: 10, categoryId: "food", autosave: false },
  },
  {
    name: "CM-65 clock в два часа keeps coffee 5",
    input: "в два часа кофе 5",
    useParseMany: true,
    expect: { amount: 5, categoryId: "food", autosave: true },
  },
  {
    name: "CM-65 clock 14:30 keeps coffee 5",
    input: "кофе 5 в 14:30",
    useParseMany: true,
    expect: { amount: 5, categoryId: "food", autosave: true },
  },
  {
    name: "CM-65 parseMany семь рублей сорок копеек autosave",
    input: "семь рублей сорок копеек такси",
    useParseMany: true,
    expect: { amount: 7.4, categoryId: "transport", autosave: true },
  },
  {
    name: "CM-65 slang такси полтинник",
    input: "такси полтинник",
    expect: { amount: 50, categoryId: "transport" },
  },
  {
    name: "CM-65 be паўтара рубля кава",
    input: "паўтара рубля кава",
    expect: { amount: 1.5, categoryId: "food" },
  },
  {
    name: "CM-190 добавь доход 150 $ перевод stays income",
    input: "добавь доход 150 $ перевод",
    expect: {
      amount: 150,
      type: "income",
      categoryId: "other-income",
      currency: "usd",
      note: "перевод",
      isAccountTransfer: false,
      autosave: false,
    },
  },
  {
    name: "CM-190 + 150 $ перевод stays income",
    input: "+ 150 $ перевод",
    expect: {
      amount: 150,
      type: "income",
      categoryId: "other-income",
      currency: "usd",
      note: "перевод",
      isAccountTransfer: false,
      autosave: false,
    },
  },
  {
    name: "CM-190 добавь доход 150 $ income",
    input: "добавь доход 150 $",
    expect: { amount: 150, type: "income", categoryId: "other-income", currency: "usd", autosave: true },
  },
  {
    name: "CM-190 доход 150 перевод stays income",
    input: "доход 150 перевод",
    expect: { amount: 150, type: "income", categoryId: "other-income", note: "перевод", autosave: false },
  },
  {
    name: "CM-190 получил перевод 150 $ stays income",
    input: "получил перевод 150 $",
    expect: { amount: 150, type: "income", currency: "usd", autosave: false },
  },
  {
    name: "CM-190 плюс 150 перевод stays income",
    input: "плюс 150 перевод",
    expect: { amount: 150, type: "income", categoryId: "other-income", autosave: false },
  },
  {
    name: "CM-190 + 150 is income not expense",
    input: "+ 150",
    expect: { amount: 150, type: "income", categoryId: "other-income" },
  },
  {
    name: "CM-190 перевод 150 долларов is incoming income",
    input: "перевод 150 долларов",
    expect: {
      amount: 150,
      type: "income",
      categoryId: "other-income",
      currency: "usd",
      note: "перевод",
      isAccountTransfer: false,
      autosave: false,
    },
  },
  {
    name: "CM-190 перевод с карты на наличные 50 is transfer",
    input: "перевод с карты на наличные 50",
    expect: { amount: 50, isAccountTransfer: true, autosave: false },
  },
  {
    name: "CM-190 transfer from card to cash is account transfer",
    input: "transfer 20 dollars from card to cash",
    expect: { amount: 20, currency: "usd", isAccountTransfer: true, autosave: false },
  },
  {
    name: "CM-190 transfer 20 dollars is incoming income",
    input: "transfer 20 dollars",
    expect: {
      amount: 20,
      type: "income",
      categoryId: "other-income",
      currency: "usd",
      isAccountTransfer: false,
      autosave: false,
    },
  },
  {
    name: "CM-190 перевод от мамы 200 stays income",
    input: "перевод от мамы 200",
    expect: {
      amount: 200,
      type: "income",
      categoryId: "other-income",
      isAccountTransfer: false,
      autosave: false,
    },
  },
  {
    name: "CM-190 добавь доход with from-to still income",
    input: "добавь доход 150 перевод с карты на наличные",
    expect: {
      amount: 150,
      type: "income",
      categoryId: "other-income",
      isAccountTransfer: false,
      autosave: false,
    },
  },
  {
    name: "CM-190 bare 150 $ stays BYN-default expense confirm",
    input: "150 $",
    expect: { amount: 150, type: "expense", currency: "usd", autosave: false },
  },
];

let failed = 0;
const results = [];

for (const c of cases) {
  const prevBare = bareRubleSetting;
  if (c.bareRuble) bareRubleSetting = c.bareRuble;
  let draft;
  if (c.useParseMany || c.expect?.empty) {
    const drafts = parseMany(c.input);
    if (c.expect?.empty) {
      bareRubleSetting = prevBare;
      const ok = drafts.length === 0;
      if (!ok) failed += 1;
      results.push({ name: c.name, ok, draft: drafts, bugs: ok ? [] : [`expected empty, got ${drafts.length}`] });
      console.log(`${ok ? "PASS" : "FAIL"}  ${c.name}`);
      continue;
    }
    draft = drafts[0] ?? parse(c.input);
  } else {
    draft = parse(c.input);
  }
  bareRubleSetting = prevBare;
  const bugs = [];

  if (Object.prototype.hasOwnProperty.call(c.expect, "amount")) {
    if (draft.amount !== c.expect.amount) bugs.push(`amount: got ${draft.amount} expected ${c.expect.amount}`);
  }
  if (c.expect.categoryId && draft.categoryId !== c.expect.categoryId) {
    bugs.push(`category: got ${draft.categoryId} expected ${c.expect.categoryId}`);
  }
  if (c.expect.categoryAnyOf && !c.expect.categoryAnyOf.includes(draft.categoryId)) {
    bugs.push(`category: got ${draft.categoryId} expected one of ${c.expect.categoryAnyOf}`);
  }
  if (c.expect.type && draft.type !== c.expect.type) {
    bugs.push(`type: got ${draft.type} expected ${c.expect.type}`);
  }
  if (c.expect.note !== undefined && normalize(draft.note) !== normalize(c.expect.note)) {
    bugs.push(`note: got «${draft.note}» expected «${c.expect.note}»`);
  }
  if (c.expect.noteIncludes && !normalize(draft.note).includes(normalize(c.expect.noteIncludes))) {
    bugs.push(`noteIncludes: «${draft.note}» missing «${c.expect.noteIncludes}»`);
  }
  for (const filler of ["рублей", "развлечения", "точка"]) {
    if (
      normalize(draft.note).includes(normalize(filler)) &&
      !normalize(c.expect.note ?? "").includes(normalize(filler))
    ) {
      bugs.push(`note contains filler «${filler}»`);
    }
  }
  if (c.expect.autosave !== undefined && draft.isAutosaveReady !== c.expect.autosave) {
    bugs.push(`autosave: got ${draft.isAutosaveReady} expected ${c.expect.autosave}`);
  }
  if (c.expect.isAccountTransfer !== undefined && Boolean(draft.isAccountTransfer) !== c.expect.isAccountTransfer) {
    bugs.push(`isAccountTransfer: got ${draft.isAccountTransfer} expected ${c.expect.isAccountTransfer}`);
  }
  if (Object.prototype.hasOwnProperty.call(c.expect, "currency") && draft.currency !== c.expect.currency) {
    bugs.push(`currency: got ${draft.currency} expected ${c.expect.currency}`);
  }
  if (Object.prototype.hasOwnProperty.call(c.expect, "frequency") && draft.frequency !== c.expect.frequency) {
    bugs.push(`frequency: got ${draft.frequency} expected ${c.expect.frequency}`);
  }
  if (Object.prototype.hasOwnProperty.call(c.expect, "dayOffset") && draft.dayOffset !== c.expect.dayOffset) {
    bugs.push(`dayOffset: got ${draft.dayOffset} expected ${c.expect.dayOffset}`);
  }
  if (c.expect.hasDay && (draft.dayOffset == null || Number.isNaN(draft.dayOffset))) {
    bugs.push(`hasDay: dayOffset missing (got ${draft.dayOffset})`);
  }

  if (c.overrideTo) {
    draft = applyManualOverride(draft, c.overrideTo);
    if (draft.categoryId !== c.overrideTo || !draft.manualOverride) {
      bugs.push(`override: category not persisted as ${c.overrideTo}`);
    }
  }

  const ok = bugs.length === 0;
  if (!ok) failed += 1;
  results.push({ name: c.name, ok, draft, bugs });
  console.log(`${ok ? "PASS" : "FAIL"}  ${c.name}`);
  if (!ok) {
    console.log(`      input: ${JSON.stringify(c.input)}`);
    console.log(`      draft: ${JSON.stringify(draft)}`);
    for (const b of bugs) console.log(`      - ${b}`);
  }
}

const multiCases = [
  {
    name: "multi coffee+taxi",
    input: "кофе 5 и такси 12",
    expect: [
      { amount: 5, categoryId: "food" },
      { amount: 12, categoryId: "transport" },
    ],
  },
  {
    name: "multi coffee+taxi comma (not decimal)",
    input: "кофе 5, такси 12",
    expect: [
      { amount: 5, categoryId: "food" },
      { amount: 12, categoryId: "transport" },
    ],
  },
  {
    name: "qa multi кофе пять и такси десять",
    input: "кофе пять и такси десять",
    expect: [
      { amount: 5, categoryId: "food" },
      { amount: 10, categoryId: "transport" },
    ],
  },
  {
    name: "qa multi кофе 5 и такси 10",
    input: "кофе 5 и такси 10",
    expect: [
      { amount: 5, categoryId: "food" },
      { amount: 10, categoryId: "transport" },
    ],
  },
  {
    name: "qa multi coffee five and taxi ten",
    input: "coffee five and taxi ten",
    expect: [
      { amount: 5, categoryId: "food" },
      { amount: 10, categoryId: "transport" },
    ],
  },
  {
    name: "qa multi juxta кофе пять рублей такси десять рублей",
    input: "кофе пять рублей такси десять рублей без знаков",
    expect: [
      { amount: 5, categoryId: "food", currency: "byn" },
      { amount: 10, categoryId: "transport", currency: "byn" },
    ],
  },
  {
    name: "ivan narrative BYN/USD/dates/subscription",
    input:
      "Слушай я в рб моя валюта белорусский рубль и вчера я купил на 15 белорусских рублей кофе зашёл в кофейню попил оплатил подписку Яндекс Music три доллара потом я сходил за продуктами с Ульяной и купили мы продукты на 40 руб. сегодня утром я ездил на Каршеринг потратил 18 руб.",
    expect: [
      { amount: 15, currency: "byn", categoryId: "food", dayOffset: -1 },
      {
        amount: 3,
        currency: "usd",
        categoryId: "subscriptions",
        dayOffset: -1,
        frequency: "monthly",
        subscriptionBrand: "yandex_music",
      },
      { amount: 40, currency: "byn", categoryId: "food", dayOffset: -1 },
      {
        amount: 18,
        currency: "byn",
        categoryId: "transport",
        dayOffset: 0,
        dayPart: "morning",
      },
    ],
    forbidNoteIncludes: ["ульяной", "ульяна"],
  },
  {
    name: "ivan variant потом/затем + сегодня вечером",
    input:
      "вчера кофе 10 руб потом продукты 25 руб затем сегодня вечером каршеринг 12 руб",
    expect: [
      { amount: 10, categoryId: "food", dayOffset: -1 },
      { amount: 25, categoryId: "food", dayOffset: -1 },
      {
        amount: 12,
        categoryId: "transport",
        dayOffset: 0,
        dayPart: "evening",
      },
    ],
  },
  {
    name: "subscription alone → recurring monthly",
    input: "оплатил подписку Яндекс Music три доллара",
    expect: [
      {
        amount: 3,
        currency: "usd",
        categoryId: "subscriptions",
        frequency: "monthly",
        subscriptionBrand: "yandex_music",
      },
    ],
  },
  {
    name: "P0 decimal comma Apple Music 3,5 — no phantom $5",
    input:
      "Вчера я потратил 17 руб. на такси сегодня вечером я оплатил подписку из Apple Music 3,5 доллара",
    expect: [
      { amount: 17, categoryId: "transport", dayOffset: -1 },
      {
        amount: 3.5,
        currency: "usd",
        categoryId: "subscriptions",
        dayOffset: 0,
        dayPart: "evening",
        frequency: "monthly",
        subscriptionBrand: "apple_music",
      },
    ],
  },
  {
    name: "P0 decimal comma Yandex Music 3,5 — no phantom $5",
    input:
      "Вчера я потратил 17 руб. на такси сегодня утром я купил продукты на 13 руб. и оплатил подписку Яндекс музыки 3,5 доллара",
    expect: [
      { amount: 17, categoryId: "transport", dayOffset: -1 },
      { amount: 13, categoryId: "food", dayOffset: 0, dayPart: "morning" },
      {
        amount: 3.5,
        currency: "usd",
        categoryId: "subscriptions",
        dayOffset: 0,
        dayPart: "morning",
        frequency: "monthly",
        subscriptionBrand: "yandex_music",
      },
    ],
  },
  {
    name: "P0 decimal 7,5 руб stays one draft",
    input: "7,5 руб продукты",
    expect: [{ amount: 7.5, categoryId: "food" }],
  },
  {
    name: "P0 decimal 3,5 доллара apple music one draft",
    input: "подписка 3,5 доллара apple music",
    expect: [
      {
        amount: 3.5,
        currency: "usd",
        categoryId: "subscriptions",
        frequency: "monthly",
        subscriptionBrand: "apple_music",
      },
    ],
  },
  {
    name: "regression clause comma still splits multi",
    input: "продукты 30 евро, подписка 3 доллара",
    expect: [
      { amount: 30, currency: "eur", categoryId: "food" },
      {
        amount: 3,
        currency: "usd",
        categoryId: "subscriptions",
        frequency: "monthly",
      },
    ],
  },
  {
    name: "ivan europe EUR session + explicit USD",
    input:
      "нахожусь в европе и моя валюта евро: продукты 30 евро, подписка 3 доллара эпл мьюзик были вчера и сегодня 30 евро на такси",
    expect: [
      { amount: 30, currency: "eur", categoryId: "food", dayOffset: -1 },
      {
        amount: 3,
        currency: "usd",
        categoryId: "subscriptions",
        dayOffset: -1,
        frequency: "monthly",
        subscriptionBrand: "apple_music",
      },
      { amount: 30, currency: "eur", categoryId: "transport", dayOffset: 0 },
    ],
  },
  {
    name: "ivan unicode €/$/£ multi",
    input: "Добавь 15 € за продукты 30 $ за игрушки и 15 £ за цветы",
    expect: [
      { amount: 15, currency: "eur", categoryId: "food", type: "expense" },
      { amount: 30, currency: "usd", categoryId: "other-expense", type: "expense" },
      { amount: 15, currency: "gbp", categoryId: "other-expense", type: "expense" },
    ],
    forbidNoteIncludes: ["£", "фунт", "gbp", "housing"],
  },
  {
    name: "ivan delivery food ≠ freelance + семь долларов",
    input:
      "в рб моя валюта белорусский рубль вчера я оплатил подписку Apple Music семь долларов сегодня утром заказал доставку еды на 15 руб",
    expect: [
      {
        amount: 7,
        currency: "usd",
        categoryId: "subscriptions",
        type: "expense",
        frequency: "monthly",
        dayOffset: -1,
        subscriptionBrand: "apple_music",
      },
      {
        amount: 15,
        currency: "byn",
        categoryId: "food",
        type: "expense",
        dayOffset: 0,
        dayPart: "morning",
      },
    ],
    forbidNoteIncludes: ["вчера", "утром", "я"],
  },
  {
    name: "ivan вечером вчерашнего дня + carshare + delivery",
    input:
      "в рб моя валюта белорусский рубль Вчера я купил на 30 руб продукты утром потом оплатил подписку семь долларов Apple Music и вечером вчерашнего дня зашёл в кофейню потратил 17 руб. сегодня ездил на Каршеринг потратил 30 руб и заказал доставку еды на 15 руб",
    expect: [
      {
        amount: 30,
        currency: "byn",
        categoryId: "food",
        dayOffset: -1,
        dayPart: "morning",
      },
      {
        amount: 7,
        currency: "usd",
        categoryId: "subscriptions",
        frequency: "monthly",
        dayOffset: -1,
        subscriptionBrand: "apple_music",
      },
      {
        amount: 17,
        currency: "byn",
        categoryId: "food",
        dayOffset: -1,
        dayPart: "evening",
        // Short venue note only — no «мы зашли» / «потратил» filler.
        note: "кофейню",
      },
      {
        amount: 30,
        currency: "byn",
        categoryId: "transport",
        dayOffset: 0,
      },
      {
        amount: 15,
        currency: "byn",
        categoryId: "food",
        dayOffset: 0,
        type: "expense",
        note: "",
      },
    ],
    forbidNoteIncludes: [
      "housing",
      "вчерашнего",
      "дня",
      "зашёл",
      "зашел",
      "зашли",
      "потратил",
      "мы",
      "ездил",
      "Ульяной",
      "ульяной",
    ],
  },
  {
    name: "ivan weekday пт/сб amounts ≠ all сегодня",
    input: "в пятницу кофе 10 руб в субботу такси 20 руб",
    expect: [
      { amount: 10, categoryId: "food", dayOffset: offsetToWeekday(6) },
      { amount: 20, categoryId: "transport", dayOffset: offsetToWeekday(7) },
    ],
  },
  {
    name: "ivan weekday abbr пн–чт",
    input: "в пн продукты 15 руб во вт бензин 30 руб в ср такси 8 руб в чт кофе 5 руб",
    expect: [
      { amount: 15, categoryId: "food", dayOffset: offsetToWeekday(2) },
      { amount: 30, categoryId: "transport", dayOffset: offsetToWeekday(3) },
      { amount: 8, categoryId: "transport", dayOffset: offsetToWeekday(4) },
      { amount: 5, categoryId: "food", dayOffset: offsetToWeekday(5) },
    ],
  },
  {
    name: "ivan meal+fuel+salon+sub narrative",
    input:
      "привет ещё так сходил поесть на 25 руб потом заправила машину на 50 руб затем в салоне 1200 руб и оплатил подписку на программу 5 долларов",
    expect: [
      { amount: 25, categoryId: "food", type: "expense" },
      { amount: 50, categoryId: "transport", type: "expense" },
      { amount: 1200, categoryId: "beauty", type: "expense" },
      {
        amount: 5,
        currency: "usd",
        categoryId: "subscriptions",
        frequency: "monthly",
      },
    ],
    forbidNoteIncludes: ["привет", "ещё", "еще", "так", "сходил", "заправила", "housing"],
  },
  {
    name: "ivan 19/21 декабря dates ≠ amounts; motorcycle transport",
    input:
      "19 декабря я потратил 45 руб. на продукты также 21 декабря я купил себе мотоциклы и потратила 700 $ сегодня я оплатил подписку Яндекс музыка 3,5 доллара",
    expect: [
      {
        amount: 45,
        currency: "byn",
        categoryId: "food",
        dayOffset: offsetToCalendarDay(19, 12),
        type: "expense",
      },
      {
        amount: 700,
        currency: "usd",
        categoryId: "transport",
        dayOffset: offsetToCalendarDay(21, 12),
        type: "expense",
      },
      {
        amount: 3.5,
        currency: "usd",
        categoryId: "subscriptions",
        frequency: "monthly",
        dayOffset: 0,
        type: "expense",
      },
    ],
    forbidNoteIncludes: ["декабря", "19", "21"],
  },
  {
    name: "19 декабря кофе 5 — day is not the amount",
    input: "19 декабря кофе 5",
    expect: [
      { amount: 5, categoryId: "food", dayOffset: offsetToCalendarDay(19, 12) },
    ],
  },
  {
    name: "5 января такси 12 — January day is not the amount",
    input: "5 января такси 12",
    expect: [
      { amount: 12, categoryId: "transport", dayOffset: offsetToCalendarDay(5, 1) },
    ],
  },
  {
    name: "1 марта продукты 20 руб — March day is not the amount",
    input: "1 марта продукты 20 руб",
    expect: [
      { amount: 20, currency: "byn", categoryId: "food", dayOffset: offsetToCalendarDay(1, 3) },
    ],
  },
  {
    name: "December 19 coffee 8 — EN month day is not the amount",
    input: "December 19 coffee 8",
    expect: [
      { amount: 8, categoryId: "food", dayOffset: offsetToCalendarDay(19, 12) },
    ],
  },
  {
    name: "ivan 100 руб вчера такси — amount before date keeps taxi yesterday",
    input: "100 руб. вчера такси позавчера 15 руб. магазин сегодня 20 $ подписка",
    expect: [
      {
        amount: 100,
        currency: "byn",
        categoryId: "transport",
        dayOffset: -1,
        type: "expense",
      },
      {
        amount: 15,
        currency: "byn",
        categoryId: "food",
        dayOffset: -2,
        type: "expense",
      },
      {
        amount: 20,
        currency: "usd",
        categoryId: "subscriptions",
        frequency: "monthly",
        dayOffset: 0,
        type: "expense",
      },
    ],
  },
  {
    name: "ivan два дня назад shop + today gift + тыщу tickets",
    input:
      "Два дня назад потратила в магазине 100 руб. сегодня купила подарок на 500 руб. и купила ещё сегодня билеты на тыщу долларов",
    expect: [
      {
        amount: 100,
        currency: "byn",
        categoryId: "food",
        dayOffset: -2,
        type: "expense",
      },
      {
        amount: 500,
        currency: "byn",
        categoryId: "gifts",
        dayOffset: 0,
        type: "expense",
      },
      {
        amount: 1000,
        currency: "usd",
        categoryId: "transport",
        dayOffset: 0,
        type: "expense",
      },
    ],
    forbidNoteIncludes: ["назад", "два"],
  },
  {
    name: "день назад такси 10 — day count is not the amount",
    input: "день назад такси 10",
    expect: [
      { amount: 10, categoryId: "transport", dayOffset: -1, type: "expense" },
    ],
  },
  {
    name: "3 дня назад магазин 15 — digit day count is not the amount",
    input: "3 дня назад магазин 15 руб",
    expect: [
      {
        amount: 15,
        currency: "byn",
        categoryId: "food",
        dayOffset: -3,
        type: "expense",
      },
    ],
  },
  {
    name: "три дня назад такси 12 — spelled day count is not the amount",
    input: "три дня назад такси 12",
    expect: [
      { amount: 12, categoryId: "transport", dayOffset: -3, type: "expense" },
    ],
  },
];

// Delivery cue + filler unit checks (Cyrillic endings; note strip).
{
  const bugs = [];
  if (!isFoodDelivery("заказал доставку еды на 15 руб")) {
    bugs.push("isFoodDelivery Cyrillic доставку");
  }
  if (!isFoodDelivery("доставка еды")) bugs.push("isFoodDelivery доставка еды");
  if (!isFoodDelivery("food order")) bugs.push("isFoodDelivery food order");
  if (isFoodDelivery("доставка мебели 100 руб")) {
    bugs.push("bare доставка мебели must NOT force food");
  }
  if (isFoodDelivery("доставка цветов")) {
    bugs.push("bare доставка цветов must NOT force food");
  }
  if (!isFoodMeal("сходил поесть")) bugs.push("isFoodMeal сходил поесть");
  if (!isFuelExpense("заправила машину")) bugs.push("isFuelExpense заправила");
  if (!isBeautySalon("салон")) bugs.push("isBeautySalon салон");
  const cafe = parse("вечером вчерашнего дня зашёл в кофейню потратил 17 руб");
  if (cafe.categoryId !== "food") bugs.push(`cafe cat ${cafe.categoryId}`);
  if (normalize(cafe.note) !== normalize("кофейню")) {
    bugs.push(`cafe note «${cafe.note}» expected «кофейню»`);
  }
  for (const bad of ["зашёл", "зашел", "потратил", "мы зашли"]) {
    if (normalize(cafe.note).includes(normalize(bad))) {
      bugs.push(`cafe note still has «${bad}»`);
    }
  }
  const del = parse("заказал доставку еды на 15 руб");
  if (del.categoryId !== "food") bugs.push(`delivery cat ${del.categoryId} ≠ food`);
  if (normalize(del.note) !== "") bugs.push(`delivery note «${del.note}» not short`);
  // Weekday anchors — пт ≠ today unless today is Friday.
  const fri = detectDateAnchor("в пятницу кофе 10");
  if (fri?.offset !== offsetToWeekday(6)) {
    bugs.push(`пятницу offset ${fri?.offset} expected ${offsetToWeekday(6)}`);
  }
  if (parseAmount("21 декабря") != null) {
    bugs.push(`21 декабря must not be an amount (got ${parseAmount("21 декабря")})`);
  }
  if (parseAmount("19 декабря") != null) {
    bugs.push(`19 декабря must not be an amount (got ${parseAmount("19 декабря")})`);
  }
  if (parseAmount("два дня назад") != null) {
    bugs.push(`два дня назад must not be an amount (got ${parseAmount("два дня назад")})`);
  }
  if (parseAmount("3 дня назад") != null) {
    bugs.push(`3 дня назад must not be an amount (got ${parseAmount("3 дня назад")})`);
  }
  if (parseAmount("тыщу долларов") !== 1000) {
    bugs.push(`тыщу долларов must be 1000 (got ${parseAmount("тыщу долларов")})`);
  }
  if (relativeDayOffset("два дня назад магазин 100") !== -2) {
    bugs.push(`два дня назад offset ${relativeDayOffset("два дня назад магазин 100")}`);
  }
  if (relativeDayOffset("день назад такси 10") !== -1) {
    bugs.push(`день назад offset ${relativeDayOffset("день назад такси 10")}`);
  }
  if (parseAmount("5 января") != null) {
    bugs.push(`5 января must not be an amount (got ${parseAmount("5 января")})`);
  }
  const sat = detectDateAnchor("в субботу такси 20");
  if (sat?.offset !== offsetToWeekday(7)) {
    bugs.push(`субботу offset ${sat?.offset} expected ${offsetToWeekday(7)}`);
  }
  // Blind-fallback trap: without delivery force, empty keywords → nil (not housing).
  const bareAmount = parse("123 неизвестнаяфраза");
  if (bareAmount.categoryId === "housing") {
    bugs.push("unmatched must not fall back to housing");
  }
  if (bareAmount.categoryMatchedByKeyword) {
    bugs.push("unmatched must not set categoryMatchedByKeyword");
  }
  const ok = bugs.length === 0;
  if (!ok) failed += 1;
  results.push({ name: "delivery/filler unit checks", ok, bugs });
  console.log(`${ok ? "PASS" : "FAIL"}  delivery/filler unit checks`);
  if (!ok) for (const b of bugs) console.log(`      - ${b}`);
}

// Session cue unit checks (per-utterance; no cross-utterance leak).
{
  const bugs = [];
  if (detectSessionCurrency("моя валюта белорусский рубль") !== "byn") {
    bugs.push("BYN cue");
  }
  if (detectSessionCurrency("нахожусь в европе и моя валюта евро") !== "eur") {
    bugs.push("EUR cue");
  }
  if (detectSessionCurrency("моя валюта евро") !== "eur") {
    bugs.push("валюта евро");
  }
  // Bare «моя валюта» must NOT stamp BYN.
  if (detectSessionCurrency("моя валюта") !== null) {
    bugs.push("bare моя валюта must be null");
  }
  // Sequence: prior BYN utterance must not affect next EUR parse (per-utterance extract).
  // Bare amount under BYN session stamps byn; spoken «руб» stamps rub.
  const bynDrafts = parseMany(
    "в рб моя валюта белорусский рубль кофе 10"
  );
  const eurDrafts = parseMany(
    "нахожусь в европе и моя валюта евро продукты 30 евро"
  );
  if (bynDrafts[0]?.currency !== "byn") bugs.push(`seq BYN got ${bynDrafts[0]?.currency}`);
  if (eurDrafts[0]?.currency !== "eur") {
    bugs.push(`seq EUR got ${eurDrafts[0]?.currency}`);
  }
  // Spoken «руб» under EUR session follows bare setting (never EUR).
  const rubUnderEur = parseMany("валюта евро кофе 10 руб");
  if (rubUnderEur[0]?.currency !== "byn") {
    bugs.push(`руб under EUR session got ${rubUnderEur[0]?.currency} expected byn`);
  }
  // Spoken «руб» under BYN session follows bare setting (default byn).
  const rubUnderByn = parseMany("в рб моя валюта белорусский рубль кофе 10 руб");
  if (rubUnderByn[0]?.currency !== "byn") {
    bugs.push(`руб under BYN session got ${rubUnderByn[0]?.currency}`);
  }
  // Белорусских рублей stays BYN.
  const belRub = parseMany("кофе 15 белорусских рублей");
  if (belRub[0]?.currency !== "byn") {
    bugs.push(`белорусских рублей got ${belRub[0]?.currency}`);
  }
  const ok = bugs.length === 0;
  if (!ok) failed += 1;
  results.push({ name: "session currency cues + no leak", ok, bugs });
  console.log(`${ok ? "PASS" : "FAIL"}  session currency cues + no leak`);
  if (!ok) for (const b of bugs) console.log(`      - ${b}`);
}

// Council N1–N8 adversarial gate (negation, spelled multi, delivery, apple, также, refund).
{
  const bugs = [];
  const neg = parse("не потратил 100 рублей на кофе");
  if (neg.isAutosaveReady) bugs.push("N1 negation must not autosave");
  if (neg.blocksAutosave !== true) bugs.push("N1 blocksAutosave");

  const spelled = parseMany("кофе пятнадцать рублей и такси двенадцать рублей");
  if (spelled.length < 2) {
    bugs.push(`N2 spelled multi count ${spelled.length}`);
  } else {
    if (spelled[0].amount !== 15) bugs.push(`N2[0] amount ${spelled[0].amount}`);
    if (spelled[1].amount !== 12) bugs.push(`N2[1] amount ${spelled[1].amount}`);
  }

  const furniture = parse("доставка мебели 100 руб");
  if (furniture.categoryId === "food" && furniture.isAutosaveReady) {
    bugs.push("N3 bare delivery furniture must not food-autosave");
  }
  if (isFoodDelivery("доставка мебели 100 руб")) {
    bugs.push("N3 foodDeliveryCue bare доставка");
  }

  const appleHard = parse("купил apple телефон за 1000 долларов");
  if (appleHard.subscriptionBrand === "apple_music") {
    bugs.push("N5 bare apple ≠ Music");
  }
  if (appleHard.frequency === "monthly") {
    bugs.push("N5 bare apple must not be recurring");
  }

  const appleSub = parse("подписка apple 5 долларов");
  if (appleSub.subscriptionBrand !== "apple_music") {
    bugs.push(`N5 подписка apple brand ${appleSub.subscriptionBrand}`);
  }

  const takzhe = parseMany("кофе 10 руб также такси 12 руб");
  if (takzhe.length < 2) {
    bugs.push(`N7 также split count ${takzhe.length}`);
  } else if (takzhe[0].isAutosaveReady && takzhe.length === 1) {
    bugs.push("N7 также collapse autosave");
  }

  const eshche = parseMany("кофе 10 руб ещё такси 12 руб");
  if (eshche.length < 2) {
    bugs.push(`N7 ещё split count ${eshche.length}`);
  }

  const refund = parse("мне вернули 50 руб за кофе");
  if (refund.type !== "income") bugs.push(`N8 refund type ${refund.type}`);
  if (refund.isAutosaveReady) bugs.push("N8 refund must not autosave");

  const cashback = parse("кэшбек 30 руб кофе");
  if (cashback.type !== "income") bugs.push(`N8 cashback type ${cashback.type}`);
  if (cashback.isAutosaveReady) bugs.push("N8 cashback must not autosave");

  const fused = parseMany(
    "вчера три доллара подписка apple music и сегодня пятнадцать рублей кофе"
  );
  if (fused.length < 2) {
    bugs.push(`N6 sub+spend count ${fused.length}`);
  }

  const ok = bugs.length === 0;
  if (!ok) failed += 1;
  results.push({ name: "council N1–N8 adversarial", ok, bugs });
  console.log(`${ok ? "PASS" : "FAIL"}  council N1–N8 adversarial`);
  if (!ok) for (const b of bugs) console.log(`      - ${b}`);
}

// P0 launch: debt ≠ savings, negation synonyms, approx hedges.
{
  const bugs = [];

  const debtPaid = parse("отдал долг 300 руб");
  if (debtPaid.categoryId === "savings") bugs.push("debt paid → savings");
  if (debtPaid.isAutosaveReady) bugs.push("debt paid must not autosave");
  if (debtPaid.blocksAutosave !== true) bugs.push("debt paid blocksAutosave");
  if (debtPaid.amount !== 300) bugs.push(`debt paid amount ${debtPaid.amount}`);

  const debtBare = parse("долг 300");
  if (debtBare.categoryId === "savings") bugs.push("долг bare → savings");
  if (debtBare.isAutosaveReady) bugs.push("долг bare must not autosave");
  if (debtBare.blocksAutosave !== true) bugs.push("долг bare blocksAutosave");

  const negTrati = parse("не тратил 100 руб на кофе");
  if (negTrati.isAutosaveReady) bugs.push("не тратил must not autosave");
  if (negTrati.blocksAutosave !== true) bugs.push("не тратил blocksAutosave");

  const negTratiInf = parse("не стал тратить 100 руб на такси");
  if (negTratiInf.isAutosaveReady) bugs.push("не стал тратить must not autosave");
  if (negTratiInf.blocksAutosave !== true) bugs.push("не стал тратить blocksAutosave");

  const approx1 = parse("примерно 20 руб кофе");
  if (approx1.isAutosaveReady) bugs.push("примерно must not autosave");
  if (approx1.blocksAutosave !== true) bugs.push("примерно blocksAutosave");
  if (approx1.amount !== 20) bugs.push(`примерно amount ${approx1.amount}`);

  const approx2 = parse("кофе около 20 руб");
  if (approx2.isAutosaveReady) bugs.push("около must not autosave");
  if (approx2.blocksAutosave !== true) bugs.push("около blocksAutosave");

  const approx3 = parse("порядка 50 руб такси");
  if (approx3.isAutosaveReady) bugs.push("порядка must not autosave");
  if (approx3.blocksAutosave !== true) bugs.push("порядка blocksAutosave");

  const ok = bugs.length === 0;
  if (!ok) failed += 1;
  results.push({ name: "P0 debt/negation/approx autosave blockers", ok, bugs });
  console.log(`${ok ? "PASS" : "FAIL"}  P0 debt/negation/approx autosave blockers`);
  if (!ok) for (const b of bugs) console.log(`      - ${b}`);
}

let multiChecked = 0;
for (const c of multiCases) {
  multiChecked += 1;
  const drafts = parseMany(c.input);
  const bugs = [];
  if (drafts.length !== c.expect.length) {
    bugs.push(`count ${drafts.length} expected ${c.expect.length}`);
  }
  const n = Math.min(drafts.length, c.expect.length);
  for (let i = 0; i < n; i++) {
    const d = drafts[i];
    const e = c.expect[i];
    if (e.amount !== undefined && d.amount !== e.amount) {
      bugs.push(`[${i}] amount got ${d.amount} expected ${e.amount}`);
    }
    if (e.categoryId && d.categoryId !== e.categoryId) {
      bugs.push(`[${i}] category got ${d.categoryId} expected ${e.categoryId}`);
    }
    if (Object.prototype.hasOwnProperty.call(e, "currency") && d.currency !== e.currency) {
      bugs.push(`[${i}] currency got ${d.currency} expected ${e.currency}`);
    }
    if (Object.prototype.hasOwnProperty.call(e, "dayOffset") && d.dayOffset !== e.dayOffset) {
      bugs.push(`[${i}] dayOffset got ${d.dayOffset} expected ${e.dayOffset}`);
    }
    if (Object.prototype.hasOwnProperty.call(e, "dayPart") && d.dayPart !== e.dayPart) {
      bugs.push(`[${i}] dayPart got ${d.dayPart} expected ${e.dayPart}`);
    }
    if (Object.prototype.hasOwnProperty.call(e, "frequency") && d.frequency !== e.frequency) {
      bugs.push(`[${i}] frequency got ${d.frequency} expected ${e.frequency}`);
    }
    if (Object.prototype.hasOwnProperty.call(e, "type") && d.type !== e.type) {
      bugs.push(`[${i}] type got ${d.type} expected ${e.type}`);
    }
    if (
      Object.prototype.hasOwnProperty.call(e, "subscriptionBrand") &&
      d.subscriptionBrand !== e.subscriptionBrand
    ) {
      bugs.push(
        `[${i}] brand got ${d.subscriptionBrand} expected ${e.subscriptionBrand}`
      );
    }
    if (Object.prototype.hasOwnProperty.call(e, "note") && normalize(d.note) !== normalize(e.note)) {
      bugs.push(`[${i}] note got «${d.note}» expected «${e.note}»`);
    }
  }
  if (c.forbidNoteIncludes) {
    for (const d of drafts) {
      const noteNorm = normalize(d.note);
      const noteTokens = new Set(noteNorm.split(/\s+/).filter(Boolean));
      for (const bad of c.forbidNoteIncludes) {
        const b = normalize(bad);
        if (!b) continue;
        const hit = b.length <= 2 ? noteTokens.has(b) : noteNorm.includes(b);
        if (hit) bugs.push(`note leaked «${bad}»: «${d.note}»`);
      }
    }
  }
  const ok = bugs.length === 0;
  if (!ok) failed += 1;
  results.push({ name: c.name, ok, draft: drafts, bugs });
  console.log(`${ok ? "PASS" : "FAIL"}  ${c.name}`);
  if (!ok) {
    console.log(`      drafts: ${JSON.stringify(drafts)}`);
    for (const b of bugs) console.log(`      - ${b}`);
  }
}

// Isolated account-mention post-pass (mirrors SharedVoiceParser.applyAccountMention).
// Does not touch currency / category matching used by the other voice branch.
function paymentMethodId(text) {
  const normalized = normalize(text);
  const pairs = [
    ["с основного счета", "card"],
    ["с дебетовой", "card"],
    ["дебетовая", "card"],
    ["с кредитки", "card"],
    ["кредитка", "card"],
    ["с карты", "card"],
    ["картой", "card"],
    ["карта", "card"],
    ["by card", "card"],
    ["credit card", "card"],
    ["debit card", "card"],
    ["с наличных", "cash"],
    ["наличными", "cash"],
    ["наличные", "cash"],
    ["наличкой", "cash"],
    ["наличка", "cash"],
    ["in cash", "cash"],
    ["cash", "cash"],
    ["card", "card"],
  ].sort((a, b) => b[0].length - a[0].length);
  for (const [alias, id] of pairs) {
    if (
      normalized === alias ||
      normalized.includes(` ${alias} `) ||
      normalized.startsWith(alias + " ") ||
      normalized.endsWith(" " + alias) ||
      (normalized.includes(alias) && alias.length >= 5)
    ) {
      return id;
    }
  }
  return null;
}

function resolvePaymentMethodAccountId(method, accounts) {
  const ranked = accounts.map((account) => {
    const name = normalize(account.name);
    if (method === "cash") {
      if (name.includes("налич") || name.includes("cash")) return [account, 100];
      if (account.id.includes("cash")) return [account, 90];
      return [account, 10];
    }
    if (method === "card") {
      if (name.includes("карт") || name.includes("card") || name.includes("кредит")) {
        return [account, 100];
      }
      if (!(name.includes("налич") || name.includes("cash") || account.id.includes("cash"))) {
        return [account, 40];
      }
      return [account, 5];
    }
    return [account, 0];
  }).sort((a, b) => b[1] - a[1]);
  return (ranked.find((r) => r[1] >= 40) || ranked[0])?.[0]?.id ?? null;
}

function applyAccountMention(draft, accounts) {
  const haystack = draft.rawText || draft.note || "";
  let next = { ...draft };
  if (!next.accountId) {
    const method = paymentMethodId(haystack);
    if (method) {
      next.accountId = resolvePaymentMethodAccountId(method, accounts);
    }
  }
  const cue = new RegExp(
    "(?<![0-9A-Za-zА-Яа-яЁё])(?:со?\\s+сч[её]та|со?\\s+сч[её]ту|from\\s+(?:the\\s+)?account|account)\\s+" +
      "([0-9A-Za-zА-Яа-яЁё][0-9A-Za-zА-Яа-яЁё\\-\\s]{0,40}?)" +
      "(?=$|[,.!;:]|\\s+(?:на|за|для|и|and|to|for)(?![0-9A-Za-zА-Яа-яЁё]))",
    "iu"
  );
  const m = haystack.match(cue);
  if (!m) return next;
  const spoken = normalize(m[1] || "");
  if (!spoken) return next;
  let best = null;
  let bestScore = 0;
  for (const account of accounts) {
    const nameNorm = normalize(account.name);
    let score = 0;
    if (nameNorm === spoken) score = 100;
    else if (nameNorm.startsWith(spoken) || spoken.startsWith(nameNorm)) score = 80;
    else if (nameNorm.includes(spoken) || spoken.includes(nameNorm)) score = 60;
    if (score > bestScore) {
      bestScore = score;
      best = account;
    }
  }
  if (!best || bestScore < 60) return next;
  return { ...next, accountId: best.id };
}

{
  const accounts = [
    { id: "account-cash-byn", name: "Наличные BYN" },
    { id: "account-rent", name: "Квартира" },
  ];
  const hit = applyAccountMention(
    { rawText: "300$ со счета Квартира на аренду", note: "аренду", amount: 300 },
    accounts
  );
  const miss = applyAccountMention(
    { rawText: "кофе 10 руб", note: "кофе", amount: 10 },
    accounts
  );
  const okHit = hit.accountId === "account-rent";
  const okMiss = hit.accountId !== miss.accountId && miss.accountId == null;
  const ok = okHit && okMiss;
  if (!ok) failed += 1;
  results.push({ name: "account mention со счета", ok, draft: hit, bugs: ok ? [] : ["account mention"] });
  console.log(`${ok ? "PASS" : "FAIL"}  account mention со счета`);
  if (!ok) {
    console.log(`      hit=${JSON.stringify(hit)} miss=${JSON.stringify(miss)}`);
  }
}

{
  // Watch parity: «с карты» must survive companionStrip and map onto a card account.
  const wallets = [
    { id: "account-cash-byn", name: "Наличные BYN" },
    { id: "account-card", name: "Карта" },
  ];
  const cleaned = stripCompanions("кофе 5 с карты");
  const keptCue = /с\s+карты/i.test(cleaned);
  const drafts = parseMany("кофе 5 с карты");
  const withAccount = applyAccountMention(
    { ...drafts[0], rawText: cleaned },
    wallets
  );
  const ok =
    keptCue &&
    drafts.length === 1 &&
    drafts[0].amount === 5 &&
    drafts[0].categoryId === "food" &&
    withAccount.accountId === "account-card";
  if (!ok) failed += 1;
  results.push({
    name: "watch parity card account",
    ok,
    draft: withAccount,
    bugs: ok ? [] : [`cleaned=${cleaned} accountId=${withAccount.accountId}`],
  });
  console.log(`${ok ? "PASS" : "FAIL"}  watch parity card account`);
  if (!ok) {
    console.log(`      cleaned=${JSON.stringify(cleaned)} draft=${JSON.stringify(withAccount)}`);
  }
}

function applyGoalTopUpMention(draft, goals) {
  const haystack = draft.rawText || draft.note || "";
  const cue = new RegExp(
    "(?<![0-9A-Za-zА-Яа-яЁё])(?:на\\s+цель|на\\s+копилк[уие]|to\\s+(?:the\\s+)?goal|for\\s+(?:the\\s+)?goal)\\s+" +
      "([0-9A-Za-zА-Яа-яЁё][0-9A-Za-zА-Яа-яЁё\\-\\s]{0,40}?)" +
      "(?=$|[,.!;:])",
    "iu"
  );
  const m = haystack.match(cue);
  if (!m) return draft;
  const spoken = normalize(m[1] || "");
  if (!spoken) return draft;
  let best = null;
  let bestScore = 0;
  for (const goal of goals) {
    const nameNorm = normalize(goal.name);
    let score = 0;
    if (nameNorm === spoken) score = 100;
    else if (nameNorm.startsWith(spoken) || spoken.startsWith(nameNorm)) score = 80;
    else if (nameNorm.includes(spoken) || spoken.includes(nameNorm)) score = 60;
    if (score > bestScore) {
      bestScore = score;
      best = goal;
    }
  }
  if (!best || bestScore < 60) return draft;
  return {
    ...draft,
    goalId: best.id,
    accountId: best.accountId,
    type: "expense",
    categoryId: "savings",
  };
}

{
  const goals = [{ id: "goal-1", name: "Отпуск", accountId: "account-cash-byn" }];
  const hit = applyGoalTopUpMention(
    { rawText: "100р на цель Отпуск", note: "Отпуск", amount: 100 },
    goals
  );
  const ok = hit.goalId === "goal-1" && hit.accountId === "account-cash-byn";
  if (!ok) failed += 1;
  results.push({ name: "goal top-up на цель", ok, draft: hit, bugs: ok ? [] : ["goal mention"] });
  console.log(`${ok ? "PASS" : "FAIL"}  goal top-up на цель`);
}

console.log("\n---");
console.log(
  `Total: ${results.length}, passed: ${results.length - failed}, failed: ${failed} (incl. ${multiChecked} multi)`
);
if (failed > 0) {
  process.exit(1);
}
console.log("Self-test gate PASSED (logic).");
console.log("BLOCKER: No Xcode/Simulator on this Linux VM — device UI scenarios not executed.");
process.exit(0);
