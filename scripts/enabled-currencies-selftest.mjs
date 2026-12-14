#!/usr/bin/env node
/**
 * Extra currency visibility: default chip row BYN/RUB/USD/EUR, settings screen, ledger migration hooks.
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
let failed = 0;

function check(name, ok, detail = "") {
  if (!ok) failed += 1;
  console.log(`${ok ? "PASS" : "FAIL"}  ${name}${detail ? ` ${detail}` : ""}`);
}

const appCurrency = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/AppCurrency.swift"),
  "utf8",
);
const enabled = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/EnabledCurrencies.swift"),
  "utf8",
);
const chip = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/CurrencyChipPicker.swift"),
  "utf8",
);
const settings = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/SettingsView.swift"),
  "utf8",
);
const pbx = fs.readFileSync(
  path.join(root, "AppForCheckMoney.xcodeproj/project.pbxproj"),
  "utf8",
);

check(
  "AppCurrency has extended codes",
  /\bcase pln\b/.test(appCurrency) &&
    /\bcase uah\b/.test(appCurrency) &&
    /\bcase kzt\b/.test(appCurrency),
);
check(
  "picker defaults BYN RUB USD EUR",
  /pickerDefaults:\s*\[AppCurrency\]\s*=\s*\[\.byn,\s*\.rub,\s*\.usd,\s*\.eur\]/.test(enabled),
);
check(
  "chip picker uses enabled list not allCases default",
  chip.includes("enabledCurrencies.pickerCurrencies") && !/AppCurrency\.allCases/.test(chip),
);
check(
  "settings extra currencies screen",
  settings.includes("ExtraCurrenciesSettingsView") &&
    settings.includes("settings.extraCurrencies"),
);
check(
  "CurrencyChipPicker no allCases",
  !/var currencies: \[AppCurrency\] = AppCurrency\.allCases/.test(chip),
);

const locs = ["ru", "en", "be"];
const keys = [
  "settings.extraCurrencies",
  "settings.extraCurrencies.added",
  "settings.extraCurrencies.add",
  "currency.pln",
  "currency.try",
];
for (const loc of locs) {
  const text = fs.readFileSync(
    path.join(root, `AppForCheckMoney/Resources/${loc}.lproj/Localizable.strings`),
    "utf8",
  );
  for (const key of keys) {
    check(`${loc} has ${key}`, text.includes(`"${key}"`));
  }
}

const versions = [...pbx.matchAll(/CURRENT_PROJECT_VERSION = (\d+);/g)].map((m) => m[1]);
check(
  "build 205",
  versions.length >= 8 && versions.every((v) => v === "205"),
  `got ${[...new Set(versions)].join(",")}`,
);

console.log("---");
if (failed) process.exit(1);
console.log("enabled-currencies-selftest PASSED");
process.exit(0);