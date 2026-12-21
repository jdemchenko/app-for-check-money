#!/usr/bin/env node
/**
 * CM-168: shared budget child data must live in the CKShare hierarchy
 * (parent → CMSharedBudget root) and survive pull decode (NSNumber Doubles).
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

const service = read("AppForCheckMoney/Services/SharedBudgetService.swift");
const models = read("AppForCheckMoney/Services/SharedBudgetModels.swift");
const cloud = read("AppForCheckMoney/Services/SharedBudgetCloudKit.swift");
const spaces = read("AppForCheckMoney/Views/SpacesView.swift");
const home = read("AppForCheckMoney/Views/HomeView.swift");
const ledger = read("AppForCheckMoney/Views/LedgerHubView.swift");
const docs = read("docs/shared-budget-cloudkit.md");
const pbx = read("AppForCheckMoney.xcodeproj/project.pbxproj");

if (!models.includes('static let account = "CMSharedAccount"')) {
  fail("CMSharedAccount record type missing");
} else ok("CMSharedAccount model");

if (!models.includes("struct SharedBudgetAccount")) fail("SharedBudgetAccount struct");
else ok("SharedBudgetAccount struct");

if (!models.includes("var accounts: [SharedBudgetAccount]")) {
  fail("SharedBudgetState.accounts missing");
} else ok("state.accounts");

if (!models.includes("isConfiguredForHome")) fail("isConfiguredForHome missing");
else ok("isConfiguredForHome");

if (!models.includes("canMutateLedger")) fail("canMutateLedger missing");
else ok("canMutateLedger");

if (!models.includes("enum SharedBudgetCKValue")) fail("SharedBudgetCKValue missing");
else ok("SharedBudgetCKValue");

for (const needle of [
  "func createAccount(",
  "attachToShareRoot(",
  "decodeTransaction(from:",
  "decodeAccount(from:",
  "SharedBudgetCKValue.double",
  "orphansNeedingParent",
]) {
  if (!service.includes(needle)) fail(`service missing ${needle}`);
}
ok("SharedBudgetService data API + parent repair");

if (!cloud.includes("savePolicy = .allKeys")) {
  fail("CloudKit save must use .allKeys so parent is persisted");
} else ok("CKModifyRecordsOperation.savePolicy = .allKeys");

if (!cloud.includes("enum ParticipantZoneLookup") || !cloud.includes("case indeterminate")) {
  fail("participant zone lookup must distinguish network blips");
} else ok("participant zone lookup found/missing/indeterminate");

if (!service.includes("lookupParticipantZone") || !service.includes("case .indeterminate:")) {
  fail("service must not disconnect participant on indeterminate zone lookup");
} else ok("participant indeterminate keeps share");

if (!service.includes("func deleteGoal(")) fail("deleteGoal API missing");
else ok("deleteGoal API");

if (!service.includes("share.error.alreadyOwner")) {
  fail("accept must block clobbering an existing owner budget");
} else ok("accept already-owner guard");

if (!service.includes("record.setParent(") && !service.includes("setParent(rootID)")) {
  fail("setParent must attach children to budget root");
} else ok("setParent on child records");

if (!docs.includes("parent") || !docs.includes("CMSharedAccount")) {
  fail("docs must describe parent hierarchy + CMSharedAccount");
} else ok("docs hierarchy + account");

if (!spaces.includes("sharedAccountsSection") || !spaces.includes("createSharedAccount")) {
  fail("SpacesView must expose shared accounts");
} else ok("SpacesView accounts UI");

if (!spaces.includes("share.tx.category") || !spaces.includes("selectedCategoryId")) {
  fail("SpacesView manual txn must pick a category");
} else ok("SpacesView category picker");

if (!spaces.includes("MoneyFormat.signed") || !spaces.includes("deleteTransaction")) {
  fail("SpacesView txn row must show signed amount and allow delete");
} else ok("SpacesView signed txn + delete");

const voiceEntry = read("AppForCheckMoney/Views/Components/SharedBudgetVoiceEntryView.swift");
if (voiceEntry.includes("VoiceLedgerDestination.prefersShared = true")) {
  fail("Spaces mic must not flip Settings prefersShared");
} else ok("Spaces mic does not flip prefersShared");

if (!home.includes("isConfiguredForHome") || !home.includes("home.sharedBudget")) {
  fail("Home must show active shared budget only");
} else ok("Home active-only shared budget row");

if (!ledger.includes("isConfiguredForHome") || !ledger.includes("showSharedBudget")) {
  fail("LedgerHub (Финансы) must show active shared budget only");
} else ok("Финансы active-only shared budget row");

const keys = [
  "share.account.section",
  "share.account.create",
  "share.account.picker",
  "share.account.none",
];
for (const loc of ["ru", "en", "be"]) {
  const text = read(`AppForCheckMoney/Resources/${loc}.lproj/Localizable.strings`);
  for (const key of keys) {
    if (!text.includes(`"${key}"`)) fail(`${loc} missing ${key}`);
  }
}
ok("share.account l10n ru/en/be");

const versions = [...pbx.matchAll(/CURRENT_PROJECT_VERSION = (\d+);/g)].map((m) => m[1]);
if (!(versions.length >= 8 && versions.every((v) => v === "217"))) {
  fail(`build must be 217 on all targets (got ${[...new Set(versions)].join(",")})`);
} else ok("build 217");

for (const loc of ["ru", "en", "be"]) {
  const text = read(`AppForCheckMoney/Resources/${loc}.lproj/Localizable.strings`);
  for (const key of [
    "share.field.category",
    "share.account.unassigned",
    "share.account.unassignedFormat",
    "share.goal.deleteConfirm",
    "share.error.alreadyOwner",
    "goals.addShared",
  ]) {
    if (!text.includes(`"${key}"`)) fail(`${loc} missing ${key}`);
  }
  const missingZoneHits = text.split("\n").filter((l) => l.includes('"share.error.missingZone"')).length;
  if (missingZoneHits !== 1) fail(`${loc} share.error.missingZone should appear once (got ${missingZoneHits})`);
}
ok("share polish l10n ru/en/be");

if (!models.includes("symbolName") || !models.includes("static let symbolName")) {
  fail("SharedBudgetAccount.symbolName / SharedBudgetField.symbolName missing");
} else ok("shared account symbolName");

if (!service.includes("func updateAccount(") || !service.includes("func deleteAccount(")) {
  fail("update/delete account API missing");
} else ok("update/delete account API");

if (!spaces.includes("showAddAccount") || !spaces.includes("editingAccount")) {
  fail("SpacesView account sheet/edit missing");
} else ok("SpacesView account sheets");

const goalsView = read("AppForCheckMoney/Views/GoalsView.swift");
if (!goalsView.includes("goals.sharedBadge") || !goalsView.includes("sharedGoals")) {
  fail("GoalsView must list shared goals with badge");
} else ok("GoalsView shared goals");

const accountsView = read("AppForCheckMoney/Views/AccountsView.swift");
if (!accountsView.includes("showCreate") || !accountsView.includes('systemName: "plus"')) {
  fail("AccountsView must use + sheet create");
} else ok("AccountsView + sheet");

// Logic mirrors
function accountBalance(opening, transactions, accountId) {
  const delta = transactions.reduce((sum, tx) => {
    if (tx.accountId !== accountId) return sum;
    return sum + (tx.typeRaw === "income" ? tx.amount : -tx.amount);
  }, 0);
  return Math.round((opening + delta) * 100) / 100;
}

function budgetBalance(openings, transactions) {
  const open = openings.reduce((s, v) => s + v, 0);
  const delta = transactions.reduce(
    (sum, tx) => sum + (tx.typeRaw === "income" ? tx.amount : -tx.amount),
    0
  );
  return Math.round((open + delta) * 100) / 100;
}

function ckDouble(raw) {
  if (typeof raw === "number") return raw;
  if (raw && typeof raw === "object" && typeof raw.doubleValue === "number") {
    return raw.doubleValue;
  }
  return null;
}

if (accountBalance(50, [{ accountId: "x", typeRaw: "expense", amount: 20 }], "x") !== 30) {
  fail("account balance math");
} else ok("account balance math");

if (budgetBalance([100], [{ typeRaw: "expense", amount: 20 }]) !== 80) {
  fail("budget balance must include openings");
} else ok("budget balance includes openings");

if (ckDouble({ doubleValue: 99.5 }) !== 99.5) fail("NSNumber-like decode");
else ok("NSNumber-like decode");

if (failed) {
  console.error(`shared-budget-data-selftest: ${failed} failure(s)`);
  process.exit(1);
}
console.log("shared-budget-data-selftest: all checks passed");
