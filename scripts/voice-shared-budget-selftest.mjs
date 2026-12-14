#!/usr/bin/env node
/**
 * CM-174: voice expense → shared budget (Home toggle + confirm «Общий» + Spaces mic).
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

function read(rel) {
  return fs.readFileSync(path.join(root, rel), "utf8");
}

const dest = read("AppForCheckMoney/Services/VoiceLedgerDestination.swift");
const picker = read("AppForCheckMoney/Views/Components/VoiceAccountPicker.swift");
const voiceSheet = read("AppForCheckMoney/Views/Components/SharedBudgetVoiceEntryView.swift");
const home = read("AppForCheckMoney/Views/HomeView.swift");
const batch = read("AppForCheckMoney/Views/Components/VoiceBatchConfirmView.swift");
const spaces = read("AppForCheckMoney/Views/SpacesView.swift");
const settings = read("AppForCheckMoney/Views/SettingsView.swift");
const pbx = read("AppForCheckMoney.xcodeproj/project.pbxproj");
const service = read("AppForCheckMoney/Services/SharedBudgetService.swift");

// --- Destination helpers (mirror Swift) ---
const SHARED_ROOT = "__cm_shared__";
function isSharedSelection(id) {
  return id === SHARED_ROOT || id.startsWith(`${SHARED_ROOT}:`);
}
function sharedAccountId(from) {
  if (!from.startsWith(`${SHARED_ROOT}:`)) return null;
  const id = from.slice(SHARED_ROOT.length + 1);
  return id || null;
}
function sharedAccountToken(id) {
  return `${SHARED_ROOT}:${id}`;
}

if (!isSharedSelection(SHARED_ROOT)) fail("root token is shared");
else ok("root token");
if (!isSharedSelection(sharedAccountToken("abc"))) fail("account token is shared");
else ok("account token");
if (isSharedSelection("account-cash-byn")) fail("personal id must not be shared");
else ok("personal id not shared");
if (sharedAccountId(sharedAccountToken("wallet-1")) !== "wallet-1") fail("parse shared account id");
else ok("parse shared account id");
if (sharedAccountId(SHARED_ROOT) !== null) fail("root has no account id");
else ok("root has no account id");

if (!dest.includes('sharedRootToken = "__cm_shared__"')) fail("Swift root token");
else ok("Swift root token");
if (!dest.includes("prefersSharedKey")) fail("prefersShared persistence");
else ok("prefersShared persistence");
if (!dest.includes("func seedSelectionId(")) fail("seedSelectionId");
else ok("seedSelectionId");

if (!picker.includes("VoiceAccountPicker") || !picker.includes("sharedActive")) {
  fail("VoiceAccountPicker missing shared options");
} else ok("VoiceAccountPicker");

if (!voiceSheet.includes("SharedBudgetVoiceEntryView") || !voiceSheet.includes("sharedOnly: true")) {
  fail("Spaces voice sheet must force shared");
} else ok("Spaces voice sheet shared-only");

if (!home.includes("voiceDestinationToggle") || !home.includes("home.voice.destination")) {
  fail("Home Personal/Shared toggle");
} else ok("Home Personal/Shared toggle");
if (!home.includes("saveSharedVoice(") || !home.includes("VoiceLedgerDestination.isSharedSelection")) {
  fail("Home save routes to shared");
} else ok("Home shared save path");
if (!home.includes("sharedActive: sharedBudgetActive")) fail("confirm sheets pass sharedActive");
else ok("confirm sheets pass sharedActive");

if (!batch.includes("VoiceAccountPicker") || !batch.includes("sharedActive")) {
  fail("batch confirm includes shared picker");
} else ok("batch confirm shared picker");

if (!spaces.includes("showVoiceEntry") || !spaces.includes("share.voice.open")) {
  fail("SpacesView mic entry");
} else ok("SpacesView mic entry");
if (!spaces.includes("SharedBudgetVoiceEntryView")) fail("Spaces presents voice sheet");
else ok("Spaces presents voice sheet");

if (settings.includes("share.settings.footer")) {
  fail("Settings must not show fat shared-budget footer");
} else ok("Settings footer removed");
if (!settings.includes("settings.share.open")) fail("Settings keeps one share row");
else ok("Settings compact share row");

if (!service.includes("func addTransaction(")) fail("SharedBudgetService.addTransaction");
else ok("addTransaction API");

for (const needle of [
  "VoiceLedgerDestination.swift in Sources",
  "VoiceAccountPicker.swift in Sources",
  "SharedBudgetVoiceEntryView.swift in Sources",
]) {
  if (!pbx.includes(needle)) fail(`pbx missing ${needle}`);
}
ok("new sources in pbx");

const versions = [...pbx.matchAll(/CURRENT_PROJECT_VERSION = (\d+);/g)].map((m) => m[1]);
if (!(versions.length >= 8 && versions.every((v) => v === "208"))) {
  fail(`build must be 208 on all targets (got ${[...new Set(versions)].join(",")})`);
} else ok("build 208");

const keys = ["voice.ledger.personal", "voice.ledger.shared", "share.voice.saved"];
for (const loc of ["ru", "en", "be"]) {
  const text = read(`AppForCheckMoney/Resources/${loc}.lproj/Localizable.strings`);
  for (const key of keys) {
    if (!text.includes(`"${key}"`)) fail(`${loc} missing ${key}`);
  }
}
ok("voice shared l10n ru/en/be");

if (failed) {
  console.error(`voice-shared-budget-selftest failed (${failed})`);
  process.exit(1);
}
console.log("voice-shared-budget-selftest passed");

