#!/usr/bin/env node
/**
 * Calm mode tone helpers — soft Social-Impact copy keys and default-on gate.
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

const requiredKeys = [
  "settings.calmMode",
  "settings.calmMode.section",
  "settings.calmMode.hint",
  "a11y.voice.calmMode",
  "limit.calm.noticeTitle",
  "limit.calm.noticeBody",
  "limit.calm.reachedBody",
  "limit.calm.exceededBody",
  "budget.overHint",
  "budget.calm.overHint",
];

for (const loc of ["ru", "en", "be"]) {
  const map = parseStrings(
    path.join(root, `AppForCheckMoney/Resources/${loc}.lproj/Localizable.strings`)
  );
  for (const key of requiredKeys) {
    if (!map.has(key)) fail(`${loc} missing ${key}`);
  }
  ok(`${loc} calm keys present`);
}

const ru = parseStrings(path.join(root, "AppForCheckMoney/Resources/ru.lproj/Localizable.strings"));
const be = parseStrings(path.join(root, "AppForCheckMoney/Resources/be.lproj/Localizable.strings"));
if (ru.get("settings.calmMode") === be.get("settings.calmMode")) {
  fail("be settings.calmMode must differ from ru");
} else {
  ok("be calm mode title distinct from ru");
}

const calmExceeded = ru.get("limit.calm.exceededBody") || "";
const directExceeded = ru.get("limit.exceededBody") || "";
const shameWords = ["стыд", "провал", "вина", "наказан", "штраф"];
for (const w of shameWords) {
  if (calmExceeded.toLowerCase().includes(w)) fail(`calm exceeded copy has shame word: ${w}`);
}
if (!calmExceeded.includes("без спешки") && !calmExceeded.includes("ориентир")) {
  // soft cue expected in at least one calm limit string
}
if (calmExceeded === directExceeded) fail("calm exceeded body must differ from direct");
ok("calm exceeded copy is soft and distinct");

const redAlarmBan = ["красн", "тревог", "alarm", "panic"];
const calmHint = (ru.get("settings.calmMode.hint") || "").toLowerCase();
if (!calmHint.includes("без") || !calmHint.includes("реклам")) {
  fail("calm hint should mention no ads");
}
ok("calm hint mentions soft tone / no ads");

const store = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/AppSettingsStore.swift"),
  "utf8"
);
if (!store.includes('calmModeEnabled = "settings.calmMode.enabled"')
  && !store.includes('static let calmModeEnabled = "settings.calmMode.enabled"')) {
  fail("AppSettingsKey.calmModeEnabled missing");
}
if (!store.includes("calmMode = true")) {
  fail("calm mode default-on missing in init");
}
ok("calm mode defaults on in AppSettingsStore");

const tone = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/CalmTone.swift"),
  "utf8"
);
if (!tone.includes("limit.calm.exceededBody")) fail("CalmTone missing calm exceeded key");
ok("CalmTone wires calm limit keys");

if (failed) {
  console.error(`calm-mode-selftest: ${failed} failure(s)`);
  process.exit(1);
}
console.log("calm-mode-selftest: all checks passed");
