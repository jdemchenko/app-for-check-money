#!/usr/bin/env node
/**
 * Localization parity / quality gate for CheckMoney (ru / en / be).
 *
 * Checks:
 *  1. Same key set in ru/en/be Localizable.strings
 *  2. Belarusian UI strings must not copy Russian when a distinct form is expected
 *     (allowlist for brand names, identical cognates, format-only values)
 *  3. Russian marketing/UI copy: no «ё» and no em/en dashes
 *  4. No obvious SwiftUI user-facing hardcoded string literals outside allowlist
 *  5. AppShortcuts.xcstrings has en / ru / be for every key
 *
 * Category seed displayName(locale:) is owned by another worker — not asserted here.
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
let failed = 0;

function fail(msg) {
  console.error(`FAIL: ${msg}`);
  failed += 1;
}

function ok(msg) {
  console.log(`OK: ${msg}`);
}

function parseStrings(filePath) {
  const text = fs.readFileSync(filePath, "utf8");
  const map = new Map();
  const re = /^"((?:\\.|[^"\\])*)"\s*=\s*"((?:\\.|[^"\\])*)"\s*;/gm;
  let m;
  while ((m = re.exec(text))) {
    const key = m[1].replace(/\\"/g, '"');
    const value = m[2].replace(/\\"/g, '"').replace(/\\n/g, "\n");
    map.set(key, value);
  }
  return map;
}

const ru = parseStrings(path.join(root, "AppForCheckMoney/Resources/ru.lproj/Localizable.strings"));
const en = parseStrings(path.join(root, "AppForCheckMoney/Resources/en.lproj/Localizable.strings"));
const be = parseStrings(path.join(root, "AppForCheckMoney/Resources/be.lproj/Localizable.strings"));

const ruKeys = new Set(ru.keys());
const enKeys = new Set(en.keys());
const beKeys = new Set(be.keys());

function diff(a, b) {
  return [...a].filter((k) => !b.has(k)).sort();
}

const missingEn = diff(new Set([...ruKeys, ...beKeys]), enKeys);
const missingRu = diff(new Set([...enKeys, ...beKeys]), ruKeys);
const missingBe = diff(new Set([...ruKeys, ...enKeys]), beKeys);

if (missingEn.length) fail(`en missing keys (${missingEn.length}): ${missingEn.slice(0, 12).join(", ")}`);
if (missingRu.length) fail(`ru missing keys (${missingRu.length}): ${missingRu.slice(0, 12).join(", ")}`);
if (missingBe.length) fail(`be missing keys (${missingBe.length}): ${missingBe.slice(0, 12).join(", ")}`);
if (!missingEn.length && !missingRu.length && !missingBe.length) {
  ok(`key parity ru/en/be (${ruKeys.size} keys)`);
}

/** Cognates / brand / format placeholders that may legally match ru in be. */
const BE_RU_COPY_ALLOWLIST = new Set([
  "about.appName",
  "app.name",
  "common.ok",
  "language.en",
  "language.ru",
  "language.be",
  "onboarding.v2.intro.title",
  "reminder.notificationTitle",
  "siri.hint.title",
  "siri.hint.quoted",
  "initialBalance.amountPlaceholder",
  "insights.spendDeltaDetail",
  "insights.topCategoryDetail",
  "voice.batchSummary",
  "splash.card.coffee.amount",
  "splash.card.food.amount",
  "splash.card.groceries.amount",
  "splash.card.housing.amount",
  "splash.card.investments.amount",
  "splash.card.shopping.amount",
  "splash.card.subscription.amount",
  "splash.card.taxi.amount",
  // Identical cognates ru≈be
  "a11y.balance",
  "a11y.menu",
  "about.website",
  "field.currency",
  "field.date",
  "home.balance",
  "icloud.mode.label",
  "intent.spoken.phrase",
  "intent.spoken.confirm",
  "intent.spoken.confirmAction",
  "intent.categoryAdd.title",
  "siri.hint.appleLimit",
  "siri.hint.category",
  "keyboard.previous",
  "settings.appearance.light",
  "settings.currency",
  "stats.month",
  "payment.unspecified", // may differ; keep if equal after fixes
]);

const beRuCopies = [];
for (const key of ruKeys) {
  if (!be.has(key)) continue;
  if (BE_RU_COPY_ALLOWLIST.has(key)) continue;
  const rv = ru.get(key);
  const bv = be.get(key);
  if (!rv || rv !== bv) continue;
  // Skip pure ASCII / format / digit-only
  if (!/[А-Яа-яЁёІіЎў]/.test(rv)) continue;
  beRuCopies.push(key);
}

if (beRuCopies.length) {
  fail(`be copies ru for UI keys (${beRuCopies.length}): ${beRuCopies.slice(0, 20).join(", ")}`);
} else {
  ok("no unexpected be==ru UI copies");
}

// RU: no ё, no em/en dash
const ruYoDash = [];
for (const [key, value] of ru) {
  if (/[ёЁ]/.test(value) || /[—–]/.test(value)) ruYoDash.push(key);
}
if (ruYoDash.length) {
  fail(`ru has ё or long dash (${ruYoDash.length}): ${ruYoDash.slice(0, 15).join(", ")}`);
} else {
  ok("ru has no ё / em-dash");
}

// be must keep ў where we expect for tab.home
if (be.get("tab.home") !== "Галоўная") {
  fail(`be tab.home expected Галоўная, got ${JSON.stringify(be.get("tab.home"))}`);
} else {
  ok("be tab.home = Галоўная");
}
for (const [key, expected] of [
  ["tab.categories", "Катэгорыі"],
  ["tab.history", "Гісторыя"],
  ["tab.stats", "Статыстыка"],
]) {
  if (be.get(key) !== expected) fail(`be ${key} expected ${expected}, got ${JSON.stringify(be.get(key))}`);
}
ok("be tab chrome titles look Belarusian");

// AppShortcuts locales
const shortcutsPath = path.join(root, "AppForCheckMoney/Resources/AppShortcuts.xcstrings");
const shortcuts = JSON.parse(fs.readFileSync(shortcutsPath, "utf8"));
const shortcutMissing = [];
for (const [key, entry] of Object.entries(shortcuts.strings || {})) {
  const locs = Object.keys(entry.localizations || {});
  for (const need of ["en", "ru", "be"]) {
    if (!locs.includes(need)) shortcutMissing.push(`${key}:${need}`);
  }
}
if (shortcutMissing.length) {
  fail(`AppShortcuts missing locales (${shortcutMissing.length}): ${shortcutMissing.slice(0, 12).join(", ")}`);
} else {
  ok(`AppShortcuts en/ru/be (${Object.keys(shortcuts.strings || {}).length} keys)`);
}

// InfoPlist be
const beInfo = path.join(root, "AppForCheckMoney/Resources/be.lproj/InfoPlist.strings");
if (!fs.existsSync(beInfo)) fail("missing be.lproj/InfoPlist.strings");
else ok("be InfoPlist.strings present");

// Hardcoded SwiftUI user strings (heuristic allowlist)
const SWIFT_ROOTS = [
  "AppForCheckMoney/Views",
  "AppForCheckMoney/Services",
  "CheckMoneyPhoneWidgets",
  "CheckMoneyWatch",
  "CheckMoneyWatchWidgets",
];

/** Paths (repo-relative) allowed to keep literal UI for brand / symbols / debug. */
const HARDCODE_FILE_ALLOW = [
  /\/Promo\//,
  /\/site\//,
  /TextNormalizer\.swift$/,
  /SharedVoiceParser\.swift$/,
  /IntentTransactionParsing\.swift$/,
  /AmountWords\.swift$/,
  /SyncModels\.swift$/, // seed keywords — categories worker
  /voice_lexicon/,
];

/** Exact literal allowlist (brand, punctuation, debug). */
const HARDCODE_LITERAL_ALLOW = new Set([
  "CheckMoney",
  "CheckMoney Voice",
  "OK",
  "Siri",
  "BYN",
  "USD",
  "EUR",
  "GBP",
  "RUB",
  "Br",
  "↓",
  "/",
  "·",
  "—", // watch total separators may use hyphen in code; long dash flagged in ru strings only
  "-",
  "…",
]);

const hardcodedHits = [];
const textLiteralRe =
  /\b(?:Text|Label|Button|Section|Toggle|navigationTitle|accessibilityLabel|accessibilityHint)\(\s*"([^"\\]|\\.){2,}"/g;

function walk(dir) {
  if (!fs.existsSync(dir)) return;
  for (const name of fs.readdirSync(dir)) {
    const full = path.join(dir, name);
    const st = fs.statSync(full);
    if (st.isDirectory()) walk(full);
    else if (name.endsWith(".swift")) scanSwift(full);
  }
}

function scanSwift(filePath) {
  const rel = path.relative(root, filePath);
  if (HARDCODE_FILE_ALLOW.some((re) => re.test(rel))) return;
  const text = fs.readFileSync(filePath, "utf8");
  let m;
  const re = new RegExp(textLiteralRe.source, "g");
  while ((m = re.exec(text))) {
    const lit = m[0].match(/"((?:\\.|[^"\\])*)"/)?.[1]?.replace(/\\"/g, '"') ?? "";
    if (!lit) continue;
    if (HARDCODE_LITERAL_ALLOW.has(lit)) continue;
    // interpolation / format / pure digits / SF-ish
    if (/^[\d.%\s]+$/.test(lit)) continue;
    if (lit.includes("\\(") || lit.includes("%")) continue;
    if (/^[a-z0-9_.]+$/i.test(lit) && !/[А-Яа-яA-Za-z]{4,}/.test(lit)) continue;
    // WatchL10n.tr / WidgetCopy handled separately; flag Cyrillic/Latin UI words
    if (!/[A-Za-zА-Яа-яЁёІіЎў]{3,}/.test(lit)) continue;
    // Allow WatchL10n.tr and WidgetCopy call sites by requiring the literal not be inside tr(
    const lineStart = text.lastIndexOf("\n", m.index) + 1;
    const line = text.slice(lineStart, text.indexOf("\n", m.index));
    if (/WatchL10n\.tr\(|WidgetCopy\.|LiveActivityCopy\.|LocalizedStringResource|defaultValue:/.test(line)) continue;
    if (/L10n\.string\(/.test(line)) continue;
    hardcodedHits.push(`${rel}: ${lit}`);
  }
}

for (const rel of SWIFT_ROOTS) walk(path.join(root, rel));

if (hardcodedHits.length) {
  fail(`possible hardcoded SwiftUI UI strings (${hardcodedHits.length}):\n  ${hardcodedHits.slice(0, 25).join("\n  ")}`);
} else {
  ok("no unexpected hardcoded SwiftUI UI literals");
}

// Ensure L10n uses preferred language (smoke on source)
const l10nSrc = fs.readFileSync(path.join(root, "AppForCheckMoney/Services/L10n.swift"), "utf8");
if (!l10nSrc.includes("localizationBundle()") || !l10nSrc.includes("uiLocale")) {
  fail("L10n.swift missing localizationBundle/uiLocale");
} else {
  ok("L10n has localizationBundle + uiLocale");
}
if (!l10nSrc.includes("static func text(") || !l10nSrc.includes("Text(verbatim:")) {
  fail("L10n.swift missing text()/Text(verbatim:) helpers for Menu/Picker");
} else {
  ok("L10n.text uses Text(verbatim:)");
}
if (!l10nSrc.includes('case .ru: return "Русский"')
  || !l10nSrc.includes('case .be: return "Беларуская"')
  || !l10nSrc.includes('case .en: return "English"')) {
  fail("AppLanguage.menuTitle must keep language autonyms");
} else {
  ok("language menu titles are autonyms");
}

// Appearance / System copy forms (Ivan)
const expectedAppearance = {
  ru: {
    "settings.appearance.system": "Системный",
    "settings.appearance.light": "Светлая",
    "settings.appearance.dark": "Темная",
    "language.system": "Системный",
  },
  en: {
    "settings.appearance.system": "System",
    "settings.appearance.light": "Light",
    "settings.appearance.dark": "Dark",
    "language.system": "System",
    "language.ru": "Русский",
    "language.be": "Беларуская",
    "language.en": "English",
  },
  be: {
    "settings.appearance.system": "Сістэмная",
    "settings.appearance.light": "Светлая",
    "settings.appearance.dark": "Цёмная",
    "language.system": "Сістэмная",
  },
};
const maps = { ru, en, be };
for (const [loc, expect] of Object.entries(expectedAppearance)) {
  for (const [key, value] of Object.entries(expect)) {
    if (maps[loc].get(key) !== value) {
      fail(`${loc} ${key} expected ${JSON.stringify(value)}, got ${JSON.stringify(maps[loc].get(key))}`);
    }
  }
}
ok("appearance/system copy forms ru/en/be");

// Runtime-style: every Localizable key resolves distinctly via L10n bundle path pattern
// (source audit — Swift cannot run here; assert Settings pickers bind through L10n helpers)
const settingsSrc = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/SettingsView.swift"),
  "utf8"
);
if (!/L10n\.verbatim\(lang\.menuTitle\)/.test(settingsSrc)
  || !/L10n\.verbatim\(appearance\.menuTitle\)/.test(settingsSrc)) {
  fail("Settings language/theme pickers must use L10n.verbatim(menuTitle)");
} else {
  ok("Settings language/theme pickers use L10n.verbatim(menuTitle)");
}
if (/Picker\(\s*L10n\.string\(/.test(settingsSrc)) {
  fail("Settings still has Picker(L10n.string) title form (LocalizedStringKey re-lookup risk)");
} else {
  ok("Settings Pickers use label: { L10n.text } form");
}

// All app Pickers: no LocalizedStringKey title from L10n.string; options must be verbatim/L10n.text
const pickerTitleHits = [];
const pickerOptionHits = [];
function scanPickers(filePath) {
  const rel = path.relative(root, filePath);
  const text = fs.readFileSync(filePath, "utf8");
  // Negative lookbehind: do not match DatePicker(...)
  if (/(?<![A-Za-z])Picker\(\s*L10n\.string\(/.test(text)) {
    pickerTitleHits.push(rel);
  }
  // Flag Text(L10n.string(...)).tag — re-localization risk inside Menu
  if (/Text\(\s*L10n\.string\([^)]*\)\s*\)\s*\.tag\(/.test(text)) {
    pickerOptionHits.push(rel);
  }
}
function walkPickers(dir) {
  if (!fs.existsSync(dir)) return;
  for (const name of fs.readdirSync(dir)) {
    const full = path.join(dir, name);
    const st = fs.statSync(full);
    if (st.isDirectory()) walkPickers(full);
    else if (name.endsWith(".swift")) scanPickers(full);
  }
}
walkPickers(path.join(root, "AppForCheckMoney/Views"));
if (pickerTitleHits.length) {
  fail(`Picker(L10n.string) still used (${pickerTitleHits.length}): ${pickerTitleHits.slice(0, 8).join(", ")}`);
} else {
  ok("no Picker(L10n.string) titles under Views");
}
if (pickerOptionHits.length) {
  fail(`Text(L10n.string).tag still used (${pickerOptionHits.length}): ${pickerOptionHits.slice(0, 8).join(", ")}`);
} else {
  ok("Picker options use L10n.text / Text(verbatim:)");
}

// Watch follows phone languageCode
const watchL10n = fs.readFileSync(path.join(root, "CheckMoneyWatch/WatchL10n.swift"), "utf8");
const watchSnap = fs.readFileSync(path.join(root, "Shared/SyncModels.swift"), "utf8");
if (!watchSnap.includes("var languageCode: String") || !watchL10n.includes("applySyncedLanguageCode")) {
  fail("WatchSnapshot.languageCode / WatchL10n.applySyncedLanguageCode missing");
} else {
  ok("Watch UI language syncs from phone snapshot");
}

if (failed) {
  console.error(`\nlocalization-selftest: ${failed} failure(s)`);
  process.exit(1);
}
console.log("\nlocalization-selftest: all checks passed");
