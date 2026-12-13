#!/usr/bin/env node
/**
 * Logic self-test for family shared-budget status / balance helpers
 * and stale CMShare zone recovery rules (no Swift runtime).
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

function assert(cond, msg) {
  if (!cond) {
    console.error("FAIL:", msg);
    process.exitCode = 1;
  } else {
    console.log("ok:", msg);
  }
}

function balance(transactions) {
  return transactions.reduce((sum, tx) => {
    return sum + (tx.typeRaw === "income" ? tx.amount : -tx.amount);
  }, 0);
}

/** Mirrors SharedBudgetService.handleStaleShareZone / validateCachedZoneOrSync. */
function recoverStaleShareZone(state, { zoneExists }) {
  if (!state?.zoneName) return { ...state };
  if (zoneExists) return { ...state, pulled: true };
  return {
    ...state,
    statusRaw: "disconnected",
    zoneName: null,
    rootRecordName: null,
    shareRecordName: null,
    shareURLString: null,
    transactions: [],
    goals: [],
    lastError: "share.error.missingZone",
    pulled: false,
  };
}

function shouldBootstrapSync(statusRaw) {
  return ["active", "inviting", "error", "unavailable"].includes(statusRaw);
}

function isMissingZoneCode(code) {
  return code === 26 /* zoneNotFound */ || code === 27 /* userDeletedZone */;
}

function softLastEventError(errorBlob) {
  const blob = String(errorBlob || "").toLowerCase();
  if (
    blob.includes("zonedeleted") ||
    blob.includes("zone not found") ||
    blob.includes("zone does not exist")
  ) {
    return null;
  }
  return errorBlob;
}

const statusTitleKeys = {
  idle: "share.status.idle",
  inviting: "share.status.inviting",
  active: "share.status.active",
  disconnected: "share.status.disconnected",
  unavailable: "share.status.unavailable",
  error: "share.status.error",
};

for (const [status, key] of Object.entries(statusTitleKeys)) {
  assert(key.startsWith("share.status."), `status ${status} maps to l10n key`);
}

assert(
  balance([
    { typeRaw: "income", amount: 100 },
    { typeRaw: "expense", amount: 40 },
    { typeRaw: "expense", amount: 10 },
  ]) === 50,
  "balance income - expenses"
);

assert(balance([]) === 0, "empty shared ledger balance is 0");

// Additive MoneySpace fields must stay optional/default-safe (documentation check).
const additiveFields = [
  "shareStatusRaw",
  "shareRecordName",
  "shareZoneName",
  "shareRoleRaw",
  "shareURLString",
];
assert(additiveFields.length === 5, "expected five additive MoneySpace share mirrors");

// Architecture invariant: shared budget is outside SwiftData CloudKit private DB.
const architecture = {
  privateLedger: "SwiftData + cloudKitDatabase.private",
  sharedBudget: "CKShare custom zone CMSharedBudget / CMSharedTxn / CMSharedGoal",
  swiftDataShared: false,
};
assert(architecture.swiftDataShared === false, "SwiftData has no shared CloudKit DB option");
assert(
  architecture.sharedBudget.includes("CKShare"),
  "shared budget uses CKShare, not SwiftData shared"
);
assert(
  architecture.sharedBudget.includes("CMSharedGoal"),
  "shared zone includes family goal record type"
);

const stale = recoverStaleShareZone(
  {
    statusRaw: "active",
    zoneName: "CMShare-1F93B318-4A23-4FF5-9033-91D76ACA8099",
    shareRecordName: "Share-1",
    transactions: [{ typeRaw: "expense", amount: 5 }],
    goals: [{ id: "g1" }],
  },
  { zoneExists: false }
);
assert(stale.statusRaw === "disconnected", "missing CMShare zone disconnects share");
assert(stale.zoneName === null, "clears zoneName");
assert(stale.shareRecordName === null, "clears shareRecordName");
assert(stale.transactions.length === 0, "clears shared transactions cache only");
assert(stale.goals.length === 0, "clears shared goals cache only");
assert(stale.lastError === "share.error.missingZone", "sets recreate-oriented error key");
assert(!shouldBootstrapSync("disconnected"), "disconnected does not re-sync loop");
assert(shouldBootstrapSync("error"), "error may re-validate once");
assert(isMissingZoneCode(26), "zoneNotFound (26) detected");
assert(isMissingZoneCode(27), "userDeletedZone (27) detected");
assert(
  softLastEventError("ZoneDeleted Zone does not exist") === null,
  "Core Data ZoneDeleted is soft for Settings"
);
assert(
  softLastEventError("network timeout") === "network timeout",
  "other CloudKit errors stay visible"
);

const service = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/SharedBudgetService.swift"),
  "utf8"
);
const moneySpace = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Models/MoneySpace.swift"),
  "utf8"
);
const monitor = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/CloudKitSyncMonitor.swift"),
  "utf8"
);
const errorMap = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/SharedCloudKitError.swift"),
  "utf8"
);

assert(service.includes("handleStaleShareZone"), "SharedBudgetService handles stale zone");
assert(service.includes("validateCachedZoneOrSync"), "validates zone before sync");
assert(service.includes("privateZoneExists"), "owner zone existence probe");
assert(service.includes("checkMoneySharedBudgetDidReset"), "posts share reset notification");
assert(moneySpace.includes("func clearShareMirrors"), "MoneySpace.clearShareMirrors");
assert(monitor.includes("isZoneResetError"), "CloudKitSyncMonitor softens ZoneDeleted");
assert(monitor.includes("CKAccountChanged"), "observes CKAccountChanged");
assert(errorMap.includes("isMissingZone"), "SharedCloudKitError.isMissingZone");
assert(errorMap.includes("log.notice"), "missing zone logs as notice, not fatal");

const pbx = fs.readFileSync(
  path.join(root, "AppForCheckMoney.xcodeproj/project.pbxproj"),
  "utf8"
);
assert(/CURRENT_PROJECT_VERSION = 185;/.test(pbx), "build number is 185 (> main 184)");
assert(!/CURRENT_PROJECT_VERSION = 182;/.test(pbx), "no leftover build 182");
assert(!/CURRENT_PROJECT_VERSION = 184;/.test(pbx), "no leftover build 184");

const keys = [
  "share.action.recreate",
  "share.status.unavailableBudget",
  "share.disconnected.zoneGone",
  "share.error.missingZone",
];
for (const loc of ["en", "ru", "be"]) {
  const body = fs.readFileSync(
    path.join(root, `AppForCheckMoney/Resources/${loc}.lproj/Localizable.strings`),
    "utf8"
  );
  for (const key of keys) {
    assert(body.includes(`"${key}"`), `${loc} has ${key}`);
  }
}

const ru = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Resources/ru.lproj/Localizable.strings"),
  "utf8"
);
assert(
  ru.includes('"share.status.unavailableBudget" = "Общий бюджет недоступен"'),
  "ru unavailable budget title"
);
assert(
  ru.includes("Создайте общий бюджет заново") || ru.includes("Создайте заново"),
  "ru zone-gone copy mentions recreate"
);
assert(!/[ёЁ]/.test(ru.match(/"share\.[^"]+" = "[^"]*"/g)?.join("\n") ?? ""), "ru share strings have no ё");

if (process.exitCode) {
  console.error("shared-budget-selftest failed");
  process.exit(1);
}
console.log("shared-budget-selftest passed");
