#!/usr/bin/env node
/**
 * Spoken-language auto-detect gate. Mirrors `SpeechLanguagePicker` in
 * AppForCheckMoney/Services/SpeechRecognizer.swift and reuses the parser mirror
 * from voice-selftest.mjs. Keep in sync when changing either Swift file.
 */
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, "..");

const parserSource = readFileSync(join(here, "voice-selftest.mjs"), "utf8").replace(/^#!.*\n/, "");
const casesMarker = "\nconst cases = [";
if (!parserSource.includes(casesMarker)) {
  console.error("voice-selftest.mjs layout changed: cannot find parser mirror boundary");
  process.exit(1);
}
const parser = new Function(
  `${parserSource.slice(0, parserSource.indexOf(casesMarker))}\nreturn { parse };`
)();

// MARK: - Mirror of SpeechLanguagePicker

const PREFERRED_MARGIN = 0.6;
const BELARUSIAN_HINT_BONUS = 0.35;

function languageCode(tag) {
  return String(tag).toLowerCase().split(/[-_]/)[0];
}

function looksBelarusian(text) {
  const lower = String(text).toLowerCase();
  if (lower.includes("ў") || lower.includes("і")) return true;
  if (lower.includes("дж") || lower.includes("дз")) return true;
  for (const key of ["пяць", "трыста", "рублёў", "купіў", "патраціў", "атрымаў", "малако", "праезд"]) {
    if (lower.includes(key)) return true;
  }
  return false;
}

function sameLocale(a, b) {
  if (a == null || b == null) return false;
  return String(a).replace(/_/g, "-").toLowerCase() === String(b).replace(/_/g, "-").toLowerCase();
}

function plannedLocales(phoneLanguages, regionCode, supported, appLanguageCode = null) {
  const isSupported = (id) =>
    supported.size === 0 || supported.has(id) || supported.has(id.replace(/-/g, "_"));
  const englishLocale = (tag) => {
    const regions = [];
    if (tag) {
      const parts = tag.split(/[-_]/).slice(1);
      const region = [...parts].reverse().find((p) => p.length === 2 && p === p.toUpperCase());
      if (region) regions.push(region);
    }
    if (regionCode) regions.push(regionCode.toUpperCase());
    for (const region of regions) {
      if (isSupported(`en-${region}`)) return `en-${region}`;
    }
    return "en-US";
  };

  let belarusianContext = false;
  if (appLanguageCode && languageCode(appLanguageCode) === "be") belarusianContext = true;
  for (const tag of phoneLanguages) {
    if (languageCode(tag) === "be") {
      belarusianContext = true;
      break;
    }
  }

  let preferred = null;
  if (appLanguageCode && languageCode(appLanguageCode) === "be") {
    preferred = "ru-RU";
  } else if (belarusianContext) {
    preferred = "ru-RU";
  } else {
    for (const tag of phoneLanguages) {
      const lang = languageCode(tag);
      if (lang === "ru") {
        preferred = "ru-RU";
        break;
      }
      if (lang === "en") {
        preferred = englishLocale(tag);
        break;
      }
    }
  }

  let locales = [];
  if (belarusianContext) {
    // No English parallel lane: it turns «пяць рублёў» into «Pero Lo».
    if (isSupported("ru-RU")) locales = ["ru-RU"];
    preferred = locales.length ? "ru-RU" : null;
  } else {
    for (const id of [preferred, "ru-RU", englishLocale(null)].filter(Boolean)) {
      if (!isSupported(id)) continue;
      if (!locales.some((l) => languageCode(l) === languageCode(id))) locales.push(id);
    }
    preferred = preferred && locales.some((l) => sameLocale(l, preferred)) ? preferred : null;
  }
  return {
    locales,
    preferred,
    belarusianContext,
  };
}

function cyrillicShare(text) {
  let letters = 0;
  let cyrillic = 0;
  for (const ch of text) {
    if (!/\p{L}/u.test(ch)) continue;
    letters += 1;
    const code = ch.codePointAt(0);
    if (code >= 0x0400 && code <= 0x04ff) cyrillic += 1;
  }
  return letters === 0 ? 0 : cyrillic / letters;
}

function parseSignal(text) {
  const d = parser.parse(text);
  return {
    hasAmount: (d.amount ?? 0) > 0,
    categoryMatched: Boolean(d.categoryMatchedByKeyword),
    hasCurrency: d.currency != null,
  };
}

function score(candidate, signal) {
  let s = 0;
  if (signal.hasAmount) s += 4;
  if (signal.categoryMatched) s += 3;
  if (signal.hasCurrency) s += 1;
  s += 0.5 * Math.min(Math.max(candidate.confidence ?? 0, 0), 1);
  if (languageCode(candidate.localeId) === "en") s -= cyrillicShare(candidate.text);
  if (languageCode(candidate.localeId) === "ru" && looksBelarusian(candidate.text)) {
    s += BELARUSIAN_HINT_BONUS;
  }
  return s;
}

function pick(candidates, parse = parseSignal) {
  const scored = candidates
    .filter((c) => c.text.trim() !== "")
    .map((c) => ({ candidate: c, score: score(c, parse(c.text)) }));
  if (scored.length === 0) return null;
  let best = scored[0];
  for (const entry of scored.slice(1)) {
    if (entry.score > best.score) best = entry;
  }
  const preferred = scored.find((e) => e.candidate.isPreferred);
  if (preferred && preferred.score >= best.score - PREFERRED_MARGIN) return preferred.candidate;
  return best.candidate;
}

// MARK: - Swift drift guard

const swift = [
  readFileSync(join(root, "AppForCheckMoney/Services/SpeechRecognizer.swift"), "utf8"),
  readFileSync(join(root, "Shared/BelarusianVoiceSupport.swift"), "utf8"),
  readFileSync(join(root, "Shared/TextNormalizer.swift"), "utf8"),
].join("\n");
const swiftNeedles = [
  "static let preferredMargin = 0.6",
  "static let belarusianHintBonus = 0.35",
  "if signal.hasAmount { score += 4 }",
  "if signal.categoryMatched { score += 3 }",
  "if signal.hasCurrency { score += 1 }",
  "score += 0.5 * min(max(candidate.confidence, 0), 1)",
  "score -= cyrillicShare(candidate.text)",
  "score += belarusianHintBonus",
  'preferred = "ru-RU"',
  'for id in [preferred, "ru-RU", englishLocale(tag: nil)]',
  "if belarusianContext",
  "sameLocale",
  "wantsBelarusianContext",
  "request.requiresOnDeviceRecognition = true",
  "request.contextualStrings = beHints",
  "BelarusianVoiceSupport.contextualStrings",
  "appleRecognizerLocaleSupported = false",
  "BelarusianVoiceSupport.foldSpeech",
  "пяць рублёў",
];

// MARK: - Cases

let passed = 0;
let failed = 0;
function check(name, actual, expected) {
  const a = JSON.stringify(actual);
  const e = JSON.stringify(expected);
  if (a === e) {
    passed += 1;
  } else {
    failed += 1;
    console.error(`FAIL ${name}\n  expected ${e}\n  actual   ${a}`);
  }
}

for (const needle of swiftNeedles) {
  check(`swift mirror: ${needle}`, swift.includes(needle), true);
}

const appleLocales = new Set(["ru-RU", "en-US", "en-GB", "en-AU", "en-CA", "en-IN", "uk-UA", "de-DE"]);

check("plan: English iPhone", plannedLocales(["en-US"], "US", appleLocales), {
  locales: ["en-US", "ru-RU"],
  preferred: "en-US",
  belarusianContext: false,
});
check("plan: English UK iPhone", plannedLocales(["en-GB"], "GB", appleLocales), {
  locales: ["en-GB", "ru-RU"],
  preferred: "en-GB",
  belarusianContext: false,
});
check("plan: English in Belarus (no en-BY model)", plannedLocales(["en-BY"], "BY", appleLocales), {
  locales: ["en-US", "ru-RU"],
  preferred: "en-US",
  belarusianContext: false,
});
check("plan: Russian iPhone", plannedLocales(["ru-BY"], "BY", appleLocales), {
  locales: ["ru-RU", "en-US"],
  preferred: "ru-RU",
  belarusianContext: false,
});
check("plan: Belarusian iPhone goes through ru-RU only", plannedLocales(["be-BY"], "BY", appleLocales), {
  locales: ["ru-RU"],
  preferred: "ru-RU",
  belarusianContext: true,
});
check("plan: app UI Belarusian prefers ru only (no en)", plannedLocales(["en-US"], "US", appleLocales, "be"), {
  locales: ["ru-RU"],
  preferred: "ru-RU",
  belarusianContext: true,
});
check("plan: be UI never falls to en-US", plannedLocales(["en-US"], "US", appleLocales, "be").preferred, "ru-RU");
check("plan: be UI locales exclude English", plannedLocales(["en-US"], "US", appleLocales, "be").locales.includes("en-US"), false);
check("plan: German first, English second", plannedLocales(["de-DE", "en-US"], "DE", appleLocales), {
  locales: ["en-US", "ru-RU"],
  preferred: "en-US",
  belarusianContext: false,
});
check("plan: no ru/be/en on phone", plannedLocales(["de-DE"], "DE", appleLocales), {
  locales: ["ru-RU", "en-US"],
  preferred: null,
  belarusianContext: false,
});
check("plan: ru recognizer missing", plannedLocales(["en-US"], "US", new Set(["en-US"])), {
  locales: ["en-US"],
  preferred: "en-US",
  belarusianContext: false,
});
check("plan: be with only en supported → empty (no en fallback)", plannedLocales(["be-BY"], "BY", new Set(["en-US"]), "be"), {
  locales: [],
  preferred: null,
  belarusianContext: true,
});
check("plan: underscore locale ids", plannedLocales(["en-GB"], "GB", new Set(["en_GB", "ru_RU"])), {
  locales: ["en-GB", "ru-RU"],
  preferred: "en-GB",
  belarusianContext: false,
});
check("sameLocale hyphen vs underscore", sameLocale("ru-RU", "ru_RU"), true);
// Guard: Apple Dictation / SFSpeechRecognizer list has no be-BY - never invent one.
check("plan: never invent be-BY recognizer", plannedLocales(["be-BY"], "BY", appleLocales).locales.includes("be-BY"), false);

const en = (text, confidence = 0) => ({ localeId: "en-US", text, confidence, isPreferred: true });
const ruPhone = (text, confidence = 0) => ({ localeId: "ru-RU", text, confidence, isPreferred: true });
const ru = (text, confidence = 0) => ({ localeId: "ru-RU", text, confidence, isPreferred: false });
const enOther = (text, confidence = 0) => ({ localeId: "en-US", text, confidence, isPreferred: false });

const pickCases = [
  // Ivan: English iPhone, Russian speech.
  { name: "en phone, «5 руб продукты»", lanes: [en("Pat rub product", 0.4), ru("5 руб продукты", 0.9)], want: "5 руб продукты" },
  { name: "en phone, ru speech heard as English words", lanes: [en("5 rub products", 0.5), ru("5 руб продукты", 0.8)], want: "5 руб продукты" },
  { name: "en phone, «кофе 5» both parse, phone language wins", lanes: [en("Coffee 5", 0.6), ru("кофе 5", 0.9)], want: "Coffee 5" },
  { name: "en phone, «кофе 5» English garbage", lanes: [en("Kofe 5", 0.7), ru("кофе 5", 0.8)], want: "кофе 5" },
  { name: "en phone, «кофе 5 руб» currency only in ru", lanes: [en("Coffee 5", 0.9), ru("кофе 5 руб", 0.5)], want: "кофе 5 руб" },
  { name: "en phone, «coffee 5 dollars»", lanes: [en("Coffee 5 dollars", 0.6), ru("кофе 5 долларов", 0.95)], want: "Coffee 5 dollars" },
  { name: "en phone, «coffee 5 bucks»", lanes: [en("Coffee 5 bucks", 0.8), ru("копи 5 бакс", 0.4)], want: "Coffee 5 bucks" },
  { name: "en phone, «кофе 5 byn»", lanes: [en("Coffee 5 BYN"), ru("кофе 5 byn")], want: "Coffee 5 BYN" },
  { name: "en lane with Cyrillic loses to ru", lanes: [en("кофе 5"), ru("кофе 5")], want: "кофе 5" },
  { name: "en phone, only ru lane has amount", lanes: [en("Taxi"), ru("такси 12")], want: "такси 12" },
  { name: "en phone, nothing parses, phone language", lanes: [en("hello there", 0.2), ru("хеллоу зе", 0.9)], want: "hello there" },
  { name: "en phone, empty en lane", lanes: [en(""), ru("кофе 5")], want: "кофе 5" },
  { name: "all empty", lanes: [en(" "), ru("")], want: null },
  // Russian / Belarusian iPhone.
  { name: "ru phone, «кофе пять»", lanes: [ruPhone("кофе пять", 0.7), enOther("Coffee five", 0.9)], want: "кофе пять" },
  { name: "ru phone, English speech", lanes: [ruPhone("кофе файв долларс", 0.3), enOther("Coffee 5 dollars", 0.9)], want: "Coffee 5 dollars" },
  { name: "ru phone, «такси 10 byn»", lanes: [ruPhone("такси 10 byn"), enOther("Taxi 10 BYN")], want: "такси 10 byn" },
  { name: "be speech via ru-RU, «5 рублеў кофе»", lanes: [ruPhone("5 рублеў кофе"), enOther("Pyat rublev")], want: "5 рублеў кофе" },
  { name: "be-hint boosts ru over empty en", lanes: [ruPhone("купіў хлеб за пяць рублёў", 0.4), enOther("kupiu bread", 0.9)], want: "купіў хлеб за пяць рублёў" },
  // Ivan: English lane alone would show «Pero Lo» for «пяць рублёў» - ru preferred must win.
  { name: "Ivan Pero Lo vs пяць рублёў", lanes: [ruPhone("пяць рублёў", 0.35), enOther("Pero Lo", 0.85)], want: "пяць рублёў" },
  { name: "Ivan Pero Lo alone never preferred when ru empty", lanes: [ruPhone("", 0), enOther("Pero Lo", 0.9)], want: "Pero Lo" },
  { name: "be-only lane пяць рублёў", lanes: [ruPhone("пяць рублёў", 0.5)], want: "пяць рублёў" },
  // Phone language outside ru/be/en: best parse wins, lane order breaks ties.
  { name: "de phone, ru speech", lanes: [ru("продукты 20"), enOther("Product 20")], want: "продукты 20" },
  { name: "de phone, tie keeps first lane", lanes: [ru("кофе 5"), enOther("Coffee 5")], want: "кофе 5" },
];
for (const c of pickCases) {
  check(`pick: ${c.name}`, pick(c.lanes)?.text ?? null, c.want);
}

// Mixed phrases the winning transcript must parse.
const parseCases = [
  { text: "5 руб продукты", amount: 5, categoryId: "food", currency: "byn" },
  { text: "5 rub products", amount: 5, categoryId: null, currency: "rub" },
  { text: "Coffee 5", amount: 5, categoryId: "food", currency: null },
  { text: "кофе 5", amount: 5, categoryId: "food", currency: null },
  { text: "Coffee 5 dollars", amount: 5, categoryId: "food", currency: "usd" },
  { text: "coffee 5 bucks", amount: 5, categoryId: "food", currency: "usd" },
  { text: "taxi 12 bucks", amount: 12, categoryId: "transport", currency: "usd" },
  { text: "кофе 5 byn", amount: 5, categoryId: "food", currency: "byn" },
  { text: "coffee 5 руб", amount: 5, categoryId: "food", currency: "byn" },
  { text: "5 рублеў кофе", amount: 5, categoryId: "food", currency: "byn" },
  { text: "5 рублёў продукты", amount: 5, categoryId: "food", currency: "byn" },
  { text: "купіў хлеб за пяць рублёў", amount: 5, categoryId: "food", currency: "byn" },
  { text: "патраціў трыста рублёў на праезд", amount: 300, categoryId: "transport", currency: "byn" },
  { text: "атрымаў зарплату дзве тысячы", amount: 2000, categoryId: "salary", currency: null },
  { text: "пяць рублёў", amount: 5, categoryId: null, currency: "byn" },
  { text: "дзесяць рублёў", amount: 10, categoryId: null, currency: "byn" },
  { text: "дваццаць рублёў", amount: 20, categoryId: null, currency: "byn" },
  { text: "прадукты дзесяць рублёў", amount: 10, categoryId: "food", currency: "byn" },
  { text: "кава пяць рублёў", amount: 5, categoryId: "food", currency: "byn" },
  { text: "пяцьдзесят капеек", amount: 50, categoryId: null, currency: null },
  { text: "Pero Lo", amount: null, categoryId: null, currency: null },
];
for (const c of parseCases) {
  const d = parser.parse(c.text);
  check(`parse: ${c.text}`, { amount: d.amount, categoryId: d.categoryId, currency: d.currency }, {
    amount: c.amount,
    categoryId: c.categoryId,
    currency: c.currency,
  });
}

console.log(`Voice language: ${passed} passed, ${failed} failed`);
process.exit(failed > 0 ? 1 : 0);
