#!/usr/bin/env node
/**
 * Spoken-language plan gate. Mirrors `SpeechLanguagePicker` + `SpeechRecognitionLanguage`
 * in AppForCheckMoney/Services/. Keep in sync when changing those Swift files.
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

// MARK: - Mirror of SpeechRecognitionLanguage + SpeechLanguagePicker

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

function resolveSpeechPreference(preference, appLanguageCode) {
  switch (preference) {
    case "ru":
      return "russian";
    case "be":
      return "belarusian";
    case "en":
      return "english";
    case "auto":
    default: {
      const lang = languageCode(appLanguageCode || "ru");
      if (lang === "be") return "belarusian";
      if (lang === "en") return "english";
      return "russian";
    }
  }
}

function plannedLocales(
  phoneLanguages,
  regionCode,
  supported,
  appLanguageCode = null,
  speechPreference = "auto"
) {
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

  const resolved = resolveSpeechPreference(speechPreference, appLanguageCode);
  const phoneEnglishTag = phoneLanguages.find((t) => languageCode(t) === "en");

  if (resolved === "russian") {
    const locales = isSupported("ru-RU") ? ["ru-RU"] : [];
    return { locales, preferred: locales.length ? "ru-RU" : null, belarusianContext: false };
  }
  if (resolved === "belarusian") {
    const locales = isSupported("ru-RU") ? ["ru-RU"] : [];
    return { locales, preferred: locales.length ? "ru-RU" : null, belarusianContext: true };
  }
  const en = englishLocale(phoneEnglishTag);
  const locales = isSupported(en) ? [en] : [];
  return { locales, preferred: locales.length ? en : null, belarusianContext: false };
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
  readFileSync(join(root, "AppForCheckMoney/Services/SpeechRecognitionLanguage.swift"), "utf8"),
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
  'preferred: locales.isEmpty ? nil : "ru-RU"',
  "speechPreference: SpeechRecognitionLanguage",
  "case .russian, .belarusian:",
  "case .english:",
  "sameLocale",
  "wantsBelarusianContext",
  "request.requiresOnDeviceRecognition = true",
  "BelarusianVoiceSupport.contextualStrings",
  "appleRecognizerLocaleSupported = false",
  "BelarusianVoiceSupport.foldSpeech",
  "пяць рублёў",
  'static let defaultsKey = "voice.speechLanguage"',
  "func resolved(appLanguageCode:",
  "static func select(",
];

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

// Auto follows app language — never parallel English for Russian UI.
check("auto+ru app: ru only even on English phone", plannedLocales(["en-US"], "US", appleLocales, "ru", "auto"), {
  locales: ["ru-RU"],
  preferred: "ru-RU",
  belarusianContext: false,
});
check("auto+en app: en only", plannedLocales(["ru-BY"], "BY", appleLocales, "en", "auto"), {
  locales: ["en-US"],
  preferred: "en-US",
  belarusianContext: false,
});
check("auto+be app: ru only with BE context", plannedLocales(["en-US"], "US", appleLocales, "be", "auto"), {
  locales: ["ru-RU"],
  preferred: "ru-RU",
  belarusianContext: true,
});
check("explicit russian: ru only", plannedLocales(["en-US"], "US", appleLocales, "en", "ru"), {
  locales: ["ru-RU"],
  preferred: "ru-RU",
  belarusianContext: false,
});
check("explicit belarusian: ru only + context", plannedLocales(["en-US"], "US", appleLocales, "en", "be"), {
  locales: ["ru-RU"],
  preferred: "ru-RU",
  belarusianContext: true,
});
check("explicit english: en-GB from phone region", plannedLocales(["en-GB"], "GB", appleLocales, "ru", "en"), {
  locales: ["en-GB"],
  preferred: "en-GB",
  belarusianContext: false,
});
check("explicit english: en-US when no regional model", plannedLocales(["en-BY"], "BY", appleLocales, "ru", "en"), {
  locales: ["en-US"],
  preferred: "en-US",
  belarusianContext: false,
});
check("russian preference: no English locale", plannedLocales(["en-US"], "US", appleLocales, "ru", "ru").locales.includes("en-US"), false);
check("auto+ru: Ivan English-gibberish guard", plannedLocales(["en-US"], "US", appleLocales, "ru", "auto").locales, ["ru-RU"]);
check("be with only en supported → empty (no en fallback)", plannedLocales(["be-BY"], "BY", new Set(["en-US"]), "be", "auto"), {
  locales: [],
  preferred: null,
  belarusianContext: true,
});
check("ru preference with only en supported → empty", plannedLocales(["en-US"], "US", new Set(["en-US"]), "ru", "ru"), {
  locales: [],
  preferred: null,
  belarusianContext: false,
});
check("never invent be-BY", plannedLocales(["be-BY"], "BY", appleLocales, "be", "be").locales.includes("be-BY"), false);
check("sameLocale hyphen vs underscore", sameLocale("ru-RU", "ru_RU"), true);
check("resolve auto+ru", resolveSpeechPreference("auto", "ru"), "russian");
check("resolve auto+en", resolveSpeechPreference("auto", "en"), "english");
check("resolve auto+be", resolveSpeechPreference("auto", "be"), "belarusian");

// Single-lane pick cases (hard preference = one recognizer).
const ruPhone = (text, confidence = 0) => ({ localeId: "ru-RU", text, confidence, isPreferred: true });
const enOnly = (text, confidence = 0) => ({ localeId: "en-US", text, confidence, isPreferred: true });

const pickCases = [
  { name: "ru-only lane «добавь за продукты»", lanes: [ruPhone("добавь за продукты 17", 0.8)], want: "добавь за продукты 17" },
  { name: "ru-only rejects needing English", lanes: [ruPhone("5 руб продукты", 0.9)], want: "5 руб продукты" },
  { name: "en-only coffee", lanes: [enOnly("Coffee 5 dollars", 0.8)], want: "Coffee 5 dollars" },
  { name: "be via ru «пяць рублёў»", lanes: [ruPhone("пяць рублёў", 0.5)], want: "пяць рублёў" },
  { name: "empty lane", lanes: [ruPhone(" ")], want: null },
  // Legacy parallel-lane scoring still works if both somehow appear.
  {
    name: "Ivan English gibberish loses to ru parse",
    lanes: [
      { localeId: "en-US", text: "The boy the product is not to take a pic", confidence: 0.9, isPreferred: false },
      { localeId: "ru-RU", text: "добавь за продукты", confidence: 0.4, isPreferred: true },
    ],
    want: "добавь за продукты",
  },
  { name: "Ivan Pero Lo vs пяць рублёў", lanes: [ruPhone("пяць рублёў", 0.35), { localeId: "en-US", text: "Pero Lo", confidence: 0.85, isPreferred: false }], want: "пяць рублёў" },
];
for (const c of pickCases) {
  check(`pick: ${c.name}`, pick(c.lanes)?.text ?? null, c.want);
}

const parseCases = [
  { text: "5 руб продукты", amount: 5, categoryId: "food", currency: "byn" },
  { text: "добавь за продукты", amount: null, categoryId: "food", currency: null },
  { text: "пяць рублёў", amount: 5, categoryId: null, currency: "byn" },
  { text: "Pero Lo", amount: null, categoryId: null, currency: null },
  { text: "The boy the product is not to take a pic", amount: null, categoryId: null, currency: null },
];
for (const c of parseCases) {
  const d = parser.parse(c.text);
  check(`parse: ${c.text}`, { amount: d.amount, categoryId: d.categoryId, currency: d.currency }, {
    amount: c.amount,
    categoryId: c.categoryId,
    currency: c.currency,
  });
}

// UI / localization / pbx presence
const home = readFileSync(join(root, "AppForCheckMoney/Views/HomeView.swift"), "utf8");
const settings = readFileSync(join(root, "AppForCheckMoney/Views/SettingsView.swift"), "utf8");
const onboarding = readFileSync(join(root, "AppForCheckMoney/Views/OnboardingView.swift"), "utf8");
const pbx = readFileSync(join(root, "AppForCheckMoney.xcodeproj/project.pbxproj"), "utf8");
const ru = readFileSync(join(root, "AppForCheckMoney/Resources/ru.lproj/Localizable.strings"), "utf8");
const en = readFileSync(join(root, "AppForCheckMoney/Resources/en.lproj/Localizable.strings"), "utf8");
const be = readFileSync(join(root, "AppForCheckMoney/Resources/be.lproj/Localizable.strings"), "utf8");

check(
  "Home binds speech-language confirmed via AppStorage",
  home.includes('@AppStorage(SpeechRecognitionLanguage.confirmedKey)') &&
    home.includes("speechLanguageConfirmed") &&
    home.includes("!speechLanguageConfirmed"),
  true
);
check(
  "Home dismisses prompt with animation + prewarm",
  home.includes("withAnimation(reduceMotion ? nil : AppTheme.springSnappy)") &&
    home.includes("speechLanguageConfirmed = true") &&
    home.includes("speech.prewarmAudioPath()"),
  true
);
check(
  "Home prompt body resists truncation",
  home.includes('L10n.string("onboarding.speechLang.body")') &&
    home.includes(".fixedSize(horizontal: false, vertical: true)") &&
    home.includes(".lineLimit(nil)"),
  true
);
check("Settings has speech language picker", settings.includes("voice.speechLang.title"), true);
check(
  "Settings speech language uses AppStorage",
  settings.includes("@AppStorage(SpeechRecognitionLanguage.defaultsKey)") &&
    settings.includes("@AppStorage(SpeechRecognitionLanguage.confirmedKey)") &&
    settings.includes("speechLanguageRaw = option.rawValue"),
  true
);
check("Onboarding has speech language page", onboarding.includes("speechLanguagePage"), true);
check("pbx includes SpeechRecognitionLanguage", pbx.includes("SpeechRecognitionLanguage.swift in Sources"), true);
check("build number is 203", /CURRENT_PROJECT_VERSION = 203;/.test(pbx), true);
check("select still sets confirmedKey", swift.includes("UserDefaults.standard.set(true, forKey: confirmedKey)"), true);
check("shouldPromptOnHome remains !hasConfirmedChoice", swift.includes("!hasConfirmedChoice"), true);
for (const key of [
  "voice.speechLang.title",
  "voice.speechLang.auto",
  "voice.speechLang.ru",
  "voice.speechLang.be",
  "voice.speechLang.en",
  "onboarding.speechLang.title",
]) {
  check(`ru has ${key}`, ru.includes(`"${key}"`), true);
  check(`en has ${key}`, en.includes(`"${key}"`), true);
  check(`be has ${key}`, be.includes(`"${key}"`), true);
}
check("ru onboarding question", ru.includes("На каком языке вы обычно говорите?"), true);
check("ru copy has no yo in speechLang title", !/"voice\.speechLang\.title" = "[^"]*ё/.test(ru), true);

console.log(`Voice language: ${passed} passed, ${failed} failed`);
process.exit(failed > 0 ? 1 : 0);
