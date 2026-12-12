#!/usr/bin/env node
/**
 * App Shortcut phrase rules (Apple AppShortcutsProvider docs) + Settings Siri hint consistency.
 * Siri can't be driven in the simulator, so this guards what the build-time metadata
 * processor would otherwise silently drop.
 * Run: node scripts/siri-phrases-selftest.mjs
 */
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const read = (p) => readFileSync(join(root, p), "utf8");

let failures = 0;
function check(cond, msg) {
  if (!cond) {
    failures += 1;
    console.error(`FAIL ${msg}`);
  }
}

const swift = read("AppForCheckMoney/Services/AddExpenseIntent.swift");
const catalog = JSON.parse(read("AppForCheckMoney/Resources/AppShortcuts.xcstrings"));
const infoPlist = read("AppForCheckMoney/Resources/Info.plist");

const provider = swift.slice(swift.indexOf("struct CheckMoneyShortcuts: AppShortcutsProvider"));
const shortcutBlocks = [...provider.matchAll(/AppShortcut\(\s*intent:\s*(\w+)\(\),\s*phrases:\s*\[([\s\S]*?)\]/g)];
check(shortcutBlocks.length > 0, "no AppShortcut blocks found");
check(shortcutBlocks.length <= 10, `at most 10 App Shortcuts, got ${shortcutBlocks.length}`);

const SWIFT_APP = "\\(.applicationName)";
const CAT_APP = "${applicationName}";
const LOCALES = ["en", "ru", "be"];
const normalize = (s) => s.toLowerCase().replace(/\s+/g, " ").trim();

const owners = Object.fromEntries(LOCALES.map((l) => [l, new Map()]));
const catalogValues = Object.fromEntries(LOCALES.map((l) => [l, new Set()]));
const catalogTemplates = Object.fromEntries(LOCALES.map((l) => [l, []]));

/** Allowed Swift interpolations: applicationName or $param (AppEntity/AppEnum). */
function allowedSwiftInterpolations(phrase) {
  // File text keeps a backslash before keypaths: \(\.$category) / \(.applicationName)
  const tokens = [...phrase.matchAll(/\\\(([^)]+)\)/g)].map((m) =>
    m[1].replace(/^\\/, "").trim()
  );
  return tokens.every((t) => t === ".applicationName" || t.startsWith(".$"));
}

function catalogKeyFromSwift(phrase) {
  return phrase
    .replaceAll(SWIFT_APP, CAT_APP)
    .replace(/\\\(\\.?\$([A-Za-z0-9_]+)\)/g, "${$1}");
}

for (const [, intent, body] of shortcutBlocks) {
  const phrases = [...body.matchAll(/"((?:[^"\\]|\\.)*)"/g)].map((m) => m[1]);
  check(phrases.length > 0, `${intent}: no phrases`);
  check(phrases.length <= 10, `${intent}: at most 10 development phrases, got ${phrases.length}`);
  for (const phrase of phrases) {
    check(phrase.includes(SWIFT_APP), `${intent}: "${phrase}" lacks \\(.applicationName)`);
    check(allowedSwiftInterpolations(phrase), `${intent}: "${phrase}" has a non-entity interpolation`);

    const key = catalogKeyFromSwift(phrase);
    const entry = catalog.strings[key];
    check(entry, `${intent}: catalog key missing for "${key}"`);
    if (!entry) continue;
    for (const locale of LOCALES) {
      const loc = entry.localizations?.[locale];
      const values = loc?.stringSet?.values ?? (loc?.stringUnit ? [loc.stringUnit.value] : []);
      check(values.length > 0, `${locale}: no phrases for "${key}"`);
      for (const value of values) {
        const appCount = value.split(CAT_APP).length - 1;
        check(appCount === 1, `${locale}: "${value}" must contain ${CAT_APP} exactly once`);
        // Only ${applicationName} and ${entityParam} placeholders.
        const extras = [...value.matchAll(/\$\{([^}]+)\}/g)].map((m) => m[1]);
        check(
          extras.every((e) => e === "applicationName" || /^[A-Za-z][A-Za-z0-9_]*$/.test(e)),
          `${locale}: "${value}" has invalid parameters`
        );
        const norm = normalize(value);
        const owner = owners[locale].get(norm);
        check(!owner, `${locale}: "${value}" repeated (${owner} and ${intent})`);
        owners[locale].set(norm, intent);
        catalogValues[locale].add(norm);
        catalogTemplates[locale].push(value);
      }
    }
  }
}

check(
  /struct ExpenseCategoryEntity:\s*AppEntity/.test(swift),
  "ExpenseCategoryEntity AppEntity missing"
);
check(
  /struct AddCategorizedExpenseIntent:\s*AppIntent/.test(swift),
  "AddCategorizedExpenseIntent missing"
);
check(
  /\$\w+\.requestConfirmation\(/.test(swift),
  "Siri confirmation dialog missing on spoken/categorized intents"
);

const listOf = (s) => [...s.matchAll(/"([^"]+)"/g)].map((m) => m[1]);
const hintList = (name) => listOf(swift.match(new RegExp(`static let ${name} = \\[([\\s\\S]*?)\\]`))?.[1] ?? "");
const ruHint = [
  ...hintList("russianPhrases"),
  ...hintList("russianOpenFormPhrases"),
  ...hintList("russianCategoryPhrases"),
];
const enHint = [
  ...hintList("englishPhrases"),
  ...hintList("englishOpenFormPhrases"),
  ...hintList("englishCategoryPhrases"),
];
check(hintList("russianOpenFormPhrases").length > 0, "open-form hint phrases not found");
check(hintList("russianPhrases").includes("Добавь в Чек Мани"), "ru short Add-in hint missing");
check(hintList("englishPhrases").includes("Add in Check Money"), "en short Add-in hint missing");
check(ruHint.length > 0 && enHint.length > 0, "SiriPhraseHint phrase lists not found");

const aliases = [...infoPlist.matchAll(/<key>INAlternativeAppName<\/key>\s*<string>([^<]+)<\/string>/g)].map((m) => m[1]);
check(aliases.length <= 3, `INAlternativeAppNames max 3, got ${aliases.length}`);
const spokenEn = infoPlist.match(/<key>CFBundleSpokenName<\/key>\s*<string>([^<]+)<\/string>/)?.[1];

/** Match a concrete hint against catalog templates (supports ${category}). */
function hintMatches(phrase, locale, names) {
  const name = names.find((n) => phrase.includes(n));
  if (!name) return false;
  const withApp = phrase.replace(name, CAT_APP);
  const normConcrete = normalize(withApp);
  if (catalogValues[locale].has(normConcrete)) return true;
  for (const template of catalogTemplates[locale]) {
    if (!template.includes("${category}")) continue;
    let pattern = "";
    let i = 0;
    while (i < template.length) {
      if (template.startsWith("${applicationName}", i)) {
        pattern += CAT_APP.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
        i += "${applicationName}".length;
      } else if (template.startsWith("${category}", i)) {
        pattern += ".+?";
        i += "${category}".length;
      } else {
        const ch = template[i];
        pattern += /[.*+?^${}()|[\]\\]/.test(ch) ? `\\${ch}` : ch;
        i += 1;
      }
    }
    if (new RegExp(`^${pattern}$`, "i").test(withApp)) return true;
  }
  return false;
}

for (const p of ruHint) {
  check(hintMatches(p, "ru", aliases), `ru hint "${p}" is not a registered phrase with an INAlternativeAppName`);
}
for (const p of enHint) {
  check(hintMatches(p, "en", [spokenEn ?? "Check Money"]), `en hint "${p}" is not a registered phrase`);
}

for (const lang of ["en", "ru", "be"]) {
  const strings = read(`AppForCheckMoney/Resources/${lang}.lproj/Localizable.strings`);
  const body = strings.match(/^"siri\.hint\.body" = "(.*)";$/m)?.[1] ?? "";
  check((body.match(/%@/g) ?? []).length === 1, `${lang}: siri.hint.body needs exactly one %@`);
  const quoted = strings.match(/^"siri\.hint\.quoted" = "(.*)";$/m)?.[1] ?? "";
  check((quoted.match(/%@/g) ?? []).length === 1, `${lang}: siri.hint.quoted needs exactly one %@`);
  for (const key of [
    "intent.spoken.ask",
    "intent.spoken.confirm",
    "intent.spoken.confirmAction",
    "intent.spoken.phrase",
    "intent.openAdd.title",
    "intent.categoryAdd.title",
    "siri.check.openSettings",
    "siri.hint.appleLimit",
    "siri.hint.category",
  ]) {
    check(new RegExp(`^"${key.replaceAll(".", "\\.")}" = `, "m").test(strings), `${lang}: ${key} missing`);
  }
  for (const key of ["siri.hint.openForm", "siri.hint.category", "siri.check.language"]) {
    const v = strings.match(new RegExp(`^"${key.replaceAll(".", "\\.")}" = "(.*)";$`, "m"))?.[1] ?? "";
    check((v.match(/%@/g) ?? []).length === 1, `${lang}: ${key} needs exactly one %@`);
  }
}

// Build 104 crashed on opening Settings: no Siri entitlement for INPreferences, and
// SiriTipView was handed an intent with an unset required @Parameter.
check(!/INPreferences\.\w+\(/.test(swift), "INPreferences needs the Siri entitlement; don't call it");
for (const view of ["SettingsView", "OnboardingView", "HomeView"]) {
  const src = read(`AppForCheckMoney/Views/${view}.swift`);
  check(!/SiriTipView\s*\(/.test(src), `${view}: SiriTipView crashed Settings in build 104`);
}

const total = LOCALES.map((l) => `${l}=${catalogValues[l].size}`).join(" ");
if (failures > 0) {
  console.error(`siri-phrases-selftest: ${failures} failure(s)`);
  process.exit(1);
}
console.log(`siri-phrases-selftest: ok (${shortcutBlocks.length} shortcuts, phrases ${total})`);
