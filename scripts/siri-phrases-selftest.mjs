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
const LOCALES = ["en", "ru"];
const normalize = (s) => s.toLowerCase().replace(/\s+/g, " ").trim();

const owners = Object.fromEntries(LOCALES.map((l) => [l, new Map()]));
const catalogValues = Object.fromEntries(LOCALES.map((l) => [l, new Set()]));

for (const [, intent, body] of shortcutBlocks) {
  const phrases = [...body.matchAll(/"((?:[^"\\]|\\.)*)"/g)].map((m) => m[1]);
  check(phrases.length > 0, `${intent}: no phrases`);
  for (const phrase of phrases) {
    check(phrase.includes(SWIFT_APP), `${intent}: "${phrase}" lacks \\(.applicationName)`);
    const others = phrase.replaceAll(SWIFT_APP, "");
    check(!others.includes("\\("), `${intent}: "${phrase}" interpolates a non-entity value`);

    const key = phrase.replaceAll(SWIFT_APP, CAT_APP);
    const entry = catalog.strings[key];
    check(entry, `${intent}: catalog key missing for "${key}"`);
    if (!entry) continue;
    for (const locale of LOCALES) {
      const loc = entry.localizations?.[locale];
      const values = loc?.stringSet?.values ?? (loc?.stringUnit ? [loc.stringUnit.value] : []);
      check(values.length > 0, `${locale}: no phrases for "${key}"`);
      for (const value of values) {
        check(
          value.split(CAT_APP).length === 2,
          `${locale}: "${value}" must contain ${CAT_APP} exactly once`
        );
        check(!value.replace(CAT_APP, "").includes("${"), `${locale}: "${value}" has extra parameters`);
        const norm = normalize(value);
        const owner = owners[locale].get(norm);
        check(!owner, `${locale}: "${value}" repeated (${owner} and ${intent})`);
        owners[locale].set(norm, intent);
        catalogValues[locale].add(norm);
      }
    }
  }
}

const listOf = (s) => [...s.matchAll(/"([^"]+)"/g)].map((m) => m[1]);
const hintList = (name) => listOf(swift.match(new RegExp(`static let ${name} = \\[([^\\]]*)\\]`))?.[1] ?? "");
const ruHint = [...hintList("russianPhrases"), ...hintList("russianOpenFormPhrases")];
const enHint = [...hintList("englishPhrases"), ...hintList("englishOpenFormPhrases")];
check(hintList("russianOpenFormPhrases").length > 0, "open-form hint phrases not found");
check(ruHint.length > 0 && enHint.length > 0, "SiriPhraseHint phrase lists not found");

const aliases = [...infoPlist.matchAll(/<key>INAlternativeAppName<\/key>\s*<string>([^<]+)<\/string>/g)].map((m) => m[1]);
check(aliases.length <= 3, `INAlternativeAppNames max 3, got ${aliases.length}`);
const spokenEn = infoPlist.match(/<key>CFBundleSpokenName<\/key>\s*<string>([^<]+)<\/string>/)?.[1];

function hintMatches(phrase, locale, names) {
  const name = names.find((n) => phrase.includes(n));
  if (!name) return false;
  return catalogValues[locale].has(normalize(phrase.replace(name, CAT_APP)));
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
  for (const key of ["intent.spoken.ask", "intent.openAdd.title", "siri.check.openSettings"]) {
    check(new RegExp(`^"${key.replaceAll(".", "\\.")}" = `, "m").test(strings), `${lang}: ${key} missing`);
  }
  for (const key of ["siri.hint.openForm", "siri.check.language"]) {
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
