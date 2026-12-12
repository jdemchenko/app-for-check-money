#!/usr/bin/env node
/**
 * Accessibility regression gates for Inclusivity ADA work.
 * Checks Voice Control label keys, custom-action wiring markers, and CI AX5 shots.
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
    map.set(m[1].replace(/\\"/g, '"'), m[2].replace(/\\"/g, '"'));
  }
  return map;
}

const voiceKeys = [
  "a11y.voice.mic",
  "a11y.voice.balance",
  "a11y.voice.goal",
  "a11y.voice.account",
  "a11y.voice.category",
  "a11y.voice.transaction",
  "a11y.voice.sharedTxn",
  "a11y.feature.keyboard",
  "a11y.feature.switchControl",
];

for (const loc of ["ru", "en", "be"]) {
  const map = parseStrings(
    path.join(root, `AppForCheckMoney/Resources/${loc}.lproj/Localizable.strings`)
  );
  for (const key of voiceKeys) {
    if (!map.has(key)) fail(`${loc} missing ${key}`);
  }
  ok(`${loc} voice-control / a11y feature keys`);
}

const markers = [
  ["AppForCheckMoney/Views/GoalsView.swift", "accessibilityAction(named: L10n.string(\"goals.topUp\")"],
  ["AppForCheckMoney/Views/AccountsView.swift", "accessibilityAction(named: L10n.string(\"accounts.archive\")"],
  ["AppForCheckMoney/Views/HistoryView.swift", "a11y.voice.transaction"],
  ["AppForCheckMoney/Views/CategoriesView.swift", "a11y.voice.category"],
  ["AppForCheckMoney/Views/Components/HoldToTalkMicControl.swift", "a11y.voice.mic"],
  ["AppForCheckMoney/Views/HomeView.swift", "accessibilitySortPriority(100)"],
  ["AppForCheckMoney/Views/RootTabView.swift", "case \"categories\""],
  ["AppForCheckMoney/Views/LedgerHubView.swift", "screenshotLedgerPath"],
];

for (const [file, needle] of markers) {
  const text = fs.readFileSync(path.join(root, file), "utf8");
  if (!text.includes(needle)) fail(`${file} missing marker: ${needle}`);
}
ok("VoiceOver custom actions / Voice Control markers present");

const ci = fs.readFileSync(path.join(root, ".github/workflows/ios-build.yml"), "utf8");
for (const needle of [
  "accessibility-extra-extra-extra-large",
  "home-light-ax5",
  "goals-light-ax5",
  "accounts-light-ax5",
  "spaces-light-ax5",
  "categories-light-ax5",
  "ReduceMotionEnabled",
  "ReduceTransparencyStatus",
  "screenshotLedgerPath",
  "screenshotSettingsPath spaces",
]) {
  if (!ci.includes(needle)) fail(`CI workflow missing ${needle}`);
}
ok("CI includes AX5 + Reduce Motion/Transparency + Spaces/Goals/Accounts shots");

if (failed) {
  console.error(`a11y-audit-selftest: ${failed} failure(s)`);
  process.exit(1);
}
console.log("a11y-audit-selftest: all checks passed");
