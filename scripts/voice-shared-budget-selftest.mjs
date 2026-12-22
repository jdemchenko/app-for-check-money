#!/usr/bin/env node
/**
 * CM-174/CM-177: voice → shared budget (Settings default + confirm picker + Spaces mic).
 * Home must NOT show a permanent Personal/Shared segment.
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

if (home.includes("voiceDestinationToggle") || home.includes("home.voice.destination")) {
  fail("Home must not show Personal/Shared segment");
} else ok("Home has no Personal/Shared segment");
if (!home.includes("saveSharedVoice(") || !home.includes("VoiceLedgerDestination.isSharedSelection")) {
  fail("Home save routes to shared");
} else ok("Home shared save path");
if (!home.includes("voice.moveToShared") || !home.includes("moveLastVoiceSaveToShared")) {
  fail("Home toast must offer move to shared");
} else ok("Home toast move-to-shared");
if (!home.includes("voice.moveToPersonal") || !home.includes("moveLastSharedVoiceSaveToPersonal")) {
  fail("Home toast must offer move to personal");
} else ok("Home toast move-to-personal");
if (
  !home.includes("sharedActive: sharedBudgetMutable")
  && !home.includes("sharedActive: sharedBudgetActive")
) {
  fail("confirm sheets pass sharedActive");
} else ok("confirm sheets pass sharedActive");

if (!home.includes("isConfiguredForHome") || !home.includes("sharedBudgetMutable")) {
  fail("Home voice must gate on isConfiguredForHome / active (audit S4)");
} else ok("Home voice uses active-only shared gate");

if (!batch.includes("VoiceAccountPicker") || !batch.includes("sharedActive")) {
  fail("batch confirm includes shared picker");
} else ok("batch confirm shared picker");
if (!picker.includes("voice.ledger.destination")) {
  fail("confirm picker exposes Personal/Shared one-tap");
} else ok("confirm Personal/Shared one-tap");

if (!settings.includes("settings.voice.destination") || !settings.includes("voice.ledger.destination")) {
  fail("Settings must expose voice destination default");
} else ok("Settings voice destination row");

const sharedParser = read("Shared/SharedVoiceParser.swift");
if (!sharedParser.includes("applySharedBudgetMention") || !sharedParser.includes("sharedBudgetSelectionToken")) {
  fail("parser missing shared-budget mention pass");
} else ok("shared-budget mention parser");
if (!sharedParser.includes("в общий бюджет") || !sharedParser.includes("to shared")) {
  fail("parser missing RU/EN shared markers");
} else ok("shared markers RU/EN");

// Mirror applySharedBudgetMention strip + token stamp
function applySharedBudgetMention(draft) {
  const phrases = [
    "в общий бюджет",
    "на общий бюджет",
    "to the shared budget",
    "to shared budget",
    "в общий",
    "на общий",
    "общая",
    "общий",
    "to shared",
    "shared",
  ].sort((a, b) => b.length - a.length);
  const hay = draft.rawText || draft.note || "";
  const hit = phrases.find((p) => {
    const re = new RegExp(
      `(?<![0-9A-Za-zА-Яа-яЁё])${p.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}(?![0-9A-Za-zА-Яа-яЁё])`,
      "iu"
    );
    return re.test(hay);
  });
  if (!hit) return draft;
  let note = draft.note || "";
  const strip = new RegExp(
    `(?<![0-9A-Za-zА-Яа-яЁё])${hit.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}(?![0-9A-Za-zА-Яа-яЁё])`,
    "iu"
  );
  note = note.replace(strip, " ").replace(/\s{2,}/g, " ").trim();
  return { ...draft, accountId: SHARED_ROOT, note };
}

const marked = applySharedBudgetMention({
  rawText: "30 рублей такси в общий",
  note: "30 рублей такси в общий",
});
if (marked.accountId !== SHARED_ROOT) fail("RU shared marker stamps token");
else ok("RU shared marker stamps token");
if (/\bобщий\b/i.test(marked.note)) fail("RU shared marker must strip from note");
else ok("RU shared marker strips note");

const markedEn = applySharedBudgetMention({
  rawText: "taxi 12 to shared",
  note: "taxi 12 to shared",
});
if (markedEn.accountId !== SHARED_ROOT) fail("EN shared marker stamps token");
else ok("EN shared marker stamps token");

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
if (!(versions.length >= 8 && versions.every((v) => v === "220"))) {
  fail(`build must be 220 on all targets (got ${[...new Set(versions)].join(",")})`);
} else ok("build 220");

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

