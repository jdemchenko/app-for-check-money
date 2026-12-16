#!/usr/bin/env node
/**
 * Release 1.x hides Shared Budget behind ProductFeatures.sharedBudgetEnabled.
 * The implementation stays in the tree. Personal ledger paths must remain.
 * Run: node scripts/shared-budget-gate-selftest.mjs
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

const features = read("Shared/ProductFeatures.swift");
const enabled = /static let sharedBudgetEnabled = true/.test(features);
const disabled = /static let sharedBudgetEnabled = false/.test(features);
if (enabled === disabled) fail("sharedBudgetEnabled must be exactly true or false");
else ok(enabled ? "sharedBudgetEnabled = true" : "sharedBudgetEnabled = false");

const info = read("AppForCheckMoney/Resources/Info.plist");
const sharingOn = /<key>CKSharingSupported<\/key>\s*<true\/>/.test(info);
const sharingOff = /<key>CKSharingSupported<\/key>\s*<false\/>/.test(info);
if (enabled && !sharingOn) fail("CKSharingSupported must be true when the flag is on");
else if (!enabled && !sharingOff) fail("CKSharingSupported must be false when the flag is off");
else ok("CKSharingSupported matches the flag");

const kept = [
  "AppForCheckMoney/Views/SpacesView.swift",
  "AppForCheckMoney/Services/SharedBudgetService.swift",
  "AppForCheckMoney/Services/SharedBudgetCloudKit.swift",
  "AppForCheckMoney/Services/SharedBudgetModels.swift",
  "AppForCheckMoney/Views/Components/CloudSharingController.swift",
  "AppForCheckMoney/Views/Components/SharedBudgetVoiceEntryView.swift",
  "AppForCheckMoney/Views/HomeView.swift",
  "AppForCheckMoney/Views/GoalsView.swift",
  "AppForCheckMoney/Views/LedgerHubView.swift",
  "AppForCheckMoney/Views/RootTabView.swift",
];
for (const rel of kept) {
  if (!fs.existsSync(path.join(root, rel))) fail(`missing ${rel}`);
}
ok("shared budget sources kept");

const service = read("AppForCheckMoney/Services/SharedBudgetService.swift");
for (const needle of [
  "func acceptShare",
  "func createBudget",
  "func prepareInviteSheet",
  "func leaveOrStopSharing",
  "guard ProductFeatures.sharedBudgetEnabled else { return }",
]) {
  if (!service.includes(needle)) fail(`SharedBudgetService missing ${needle}`);
}
if (!service.includes("guard ProductFeatures.sharedBudgetEnabled else { return nil }")) {
  fail("addTransaction must no-op when the flag is off");
}
ok("service entry points stay, gated");

const settings = read("AppForCheckMoney/Views/SettingsView.swift");
if (!settings.includes("if ProductFeatures.sharedBudgetEnabled {\n                sharedBudgetSection")) {
  fail("Settings shared section must sit behind the flag");
} else ok("Settings shared section gated");
if (!settings.includes("settings.share.open")) fail("Settings share row code removed");
else ok("Settings share row code kept");
if (!settings.includes("leaveOrStopSharing")) fail("wipe must still leave a CKShare");
else ok("wipe still leaves CKShare");

const home = read("AppForCheckMoney/Views/HomeView.swift");
if (!home.includes("ProductFeatures.sharedBudgetEnabled && sharedBudget.state?.isConfiguredForHome")) {
  fail("Home shared row/voice must require the flag");
} else ok("Home shared surfaces gated");
if (!home.includes("voice.moveToShared") || !home.includes("voice.moveToPersonal")) {
  fail("move toasts removed from source");
} else ok("move toasts kept behind the gate");
if (!home.includes("home.sharedBudget")) fail("home.sharedBudget identifier removed");

const ledger = read("AppForCheckMoney/Views/LedgerHubView.swift");
if (!ledger.includes("ProductFeatures.sharedBudgetEnabled, let share = sharedBudget.state")) {
  fail("Ledger hub shared row must require the flag");
} else ok("Ledger hub shared row gated");

const goals = read("AppForCheckMoney/Views/GoalsView.swift");
if (!goals.includes("ProductFeatures.sharedBudgetEnabled && shareService.state?.canMutateLedger")) {
  fail("Goals shared badge/create must require the flag");
} else ok("Goals shared badge gated");
if (!goals.includes("goals.sharedBadge")) fail("shared badge string removed");

const edit = read("AppForCheckMoney/Views/EditTransactionView.swift");
if (!edit.includes("ProductFeatures.sharedBudgetEnabled && sharedBudget.state?.canMutateLedger")) {
  fail("Edit destination must require the flag");
} else ok("Edit shared destination gated");

const picker = read("AppForCheckMoney/Views/Components/VoiceAccountPicker.swift");
if (!picker.includes("ProductFeatures.sharedBudgetEnabled && sharedActive")) {
  fail("Voice destination picker must require the flag");
} else ok("Voice destination picker gated");

const parser = read("Shared/SharedVoiceParser.swift");
if (!parser.includes("guard ProductFeatures.sharedBudgetEnabled else { return }")) {
  fail("voice parser must not stamp shared when the flag is off");
} else ok("voice shared mention gated");
if (!parser.includes("sharedBudgetSelectionToken")) fail("shared token removed from parser");

const spaces = read("AppForCheckMoney/Views/SpacesView.swift");
if (!spaces.includes("if ProductFeatures.sharedBudgetEnabled")) {
  fail("Spaces screen must require the flag");
} else ok("Spaces screen gated");

const voiceEntry = read("AppForCheckMoney/Views/Components/SharedBudgetVoiceEntryView.swift");
if (!voiceEntry.includes("if ProductFeatures.sharedBudgetEnabled")) {
  fail("Spaces mic must require the flag");
} else ok("Spaces mic gated");

const scene = read("AppForCheckMoney/SceneDelegate.swift");
const appDelegate = read("AppForCheckMoney/AppDelegate.swift");
if (!scene.includes("ProductFeatures.sharedBudgetEnabled") || !scene.includes("acceptShare")) {
  fail("SceneDelegate accept must stay and respect the flag");
} else ok("SceneDelegate accept gated");
if (!appDelegate.includes("ProductFeatures.sharedBudgetEnabled") || !appDelegate.includes("acceptShare")) {
  fail("AppDelegate accept must stay and respect the flag");
} else ok("AppDelegate accept gated");

const tabs = read("AppForCheckMoney/Views/RootTabView.swift");
for (const tab of ["AppTab.home", "AppTab.stats", "AppTab.history", "AppTab.categories"]) {
  if (!tabs.includes(tab)) fail(`personal tab missing: ${tab}`);
}
if (tabs.includes("SpacesView")) fail("Spaces must not be a root tab");
ok("personal tabs unchanged");

const pbx = read("AppForCheckMoney.xcodeproj/project.pbxproj");
if (!pbx.includes("ProductFeatures.swift in Sources")) fail("ProductFeatures.swift not in the Xcode project");
else ok("ProductFeatures.swift in the project");

if (failed) {
  console.error(`\n${failed} failed`);
  process.exit(1);
}
console.log("\nshared-budget gate selftest passed");
