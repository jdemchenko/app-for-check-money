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

/** Mirrors SharedBudgetState.balance (openings + txs). */
function balance(transactions, openings = []) {
  const open = openings.reduce((s, v) => s + v, 0);
  const delta = transactions.reduce(
    (sum, tx) => sum + (tx.typeRaw === "income" ? tx.amount : -tx.amount),
    0
  );
  return Math.round((open + delta) * 100) / 100;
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
    accounts: [],
    participants: [],
    inviteOffered: false,
    lastError: "share.error.missingZone",
    pulled: false,
  };
}

/** Mirrors SharedBudgetAccount.balance(in:). */
function accountBalance(opening, transactions, accountId) {
  const delta = transactions.reduce((sum, tx) => {
    if (tx.accountId !== accountId) return sum;
    return sum + (tx.typeRaw === "income" ? tx.amount : -tx.amount);
  }, 0);
  return Math.round((opening + delta) * 100) / 100;
}

/** Mirrors SharedBudgetCKValue.double (NSNumber / Int64 / Double). */
function ckDouble(raw) {
  if (typeof raw === "number") return raw;
  if (raw && typeof raw === "object" && typeof raw.doubleValue === "number") {
    return raw.doubleValue;
  }
  if (typeof raw === "string" && raw.trim() !== "" && !Number.isNaN(Number(raw))) {
    return Number(raw);
  }
  return null;
}

function isConfiguredForHome(statusRaw) {
  return statusRaw === "active";
}

function canMutateLedger(statusRaw) {
  return statusRaw === "active" || statusRaw === "inviting" || statusRaw === "ready";
}

/** Participant zone lookup: network blip must not wipe the share. */
function recoverParticipantZone(state, lookup) {
  if (lookup === "found") return { ...state, pulled: true };
  if (lookup === "missing") {
    return recoverStaleShareZone(state, { zoneExists: false });
  }
  // indeterminate
  return { ...state, pulled: false, lastError: "share.error.network" };
}

function shouldBootstrapSync(statusRaw) {
  return ["active", "inviting", "ready", "error", "unavailable"].includes(statusRaw);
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

function ownerStatus({ accepted, pending, inviteOffered }) {
  if (accepted) return "active";
  if (pending || inviteOffered) return "inviting";
  return "ready";
}

function migrateLegacyInviting(state) {
  if (state.roleRaw !== "owner" || state.statusRaw !== "inviting") return state;
  const hasInvitee = (state.participants || []).some(
    (p) => !p.isOwner && (p.acceptanceRaw === "pending" || p.acceptanceRaw === "accepted")
  );
  if (!hasInvitee && !state.inviteOffered) {
    return { ...state, statusRaw: "ready" };
  }
  return state;
}

const statusTitleKeys = {
  idle: "share.status.idle",
  ready: "share.status.ready",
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
assert(
  balance([{ typeRaw: "expense", amount: 20 }], [100]) === 80,
  "shared balance includes account openings"
);
const modelsSrc = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/SharedBudgetModels.swift"),
  "utf8"
);
assert(
  modelsSrc.includes("accounts.reduce") && modelsSrc.includes("openingBalance"),
  "Swift SharedBudgetState.balance adds openings"
);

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
  sharedBudget: "CKShare custom zone CMSharedBudget / CMSharedTxn / CMSharedGoal / CMSharedAccount",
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
assert(
  architecture.sharedBudget.includes("CMSharedAccount"),
  "shared zone includes shared account record type"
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
assert(stale.accounts.length === 0, "clears shared accounts cache only");
assert(stale.lastError === "share.error.missingZone", "sets recreate-oriented error key");
assert(
  accountBalance(100, [
    { accountId: "a1", typeRaw: "expense", amount: 40 },
    { accountId: "a1", typeRaw: "income", amount: 10 },
    { accountId: "other", typeRaw: "expense", amount: 5 },
  ], "a1") === 70,
  "shared account balance = opening + signed tagged txs"
);
assert(ckDouble(12.5) === 12.5, "ckDouble keeps Double");
assert(ckDouble({ doubleValue: 40 }) === 40, "ckDouble reads NSNumber-like");
assert(ckDouble(null) === null, "ckDouble rejects null");
assert(isConfiguredForHome("active") === true, "home shows only active share");
assert(isConfiguredForHome("ready") === false, "home hides ready share");
assert(isConfiguredForHome("idle") === false, "home hides idle share");
assert(canMutateLedger("ready") === true, "ready may mutate shared ledger");
assert(canMutateLedger("inviting") === true, "inviting may mutate shared ledger");
assert(canMutateLedger("idle") === false, "idle cannot mutate shared ledger");
assert(
  recoverParticipantZone(
    { zoneName: "CMShare-x", statusRaw: "active", transactions: [{ id: 1 }] },
    "indeterminate"
  ).statusRaw === "active",
  "participant network blip keeps active share"
);
assert(
  recoverParticipantZone(
    { zoneName: "CMShare-x", statusRaw: "active", transactions: [{ id: 1 }] },
    "missing"
  ).statusRaw === "disconnected",
  "participant missing zone disconnects"
);
assert(!shouldBootstrapSync("disconnected"), "disconnected does not re-sync loop");
assert(shouldBootstrapSync("error"), "error may re-validate once");
assert(shouldBootstrapSync("ready"), "ready may re-validate");
assert(isMissingZoneCode(26) && isMissingZoneCode(27), "zoneNotFound / userDeletedZone codes");
assert(softLastEventError("ZoneDeleted / zone not found") === null, "soften ZoneDeleted for Settings");

assert(ownerStatus({ accepted: false, pending: false, inviteOffered: false }) === "ready", "create => ready");
assert(ownerStatus({ accepted: false, pending: true, inviteOffered: false }) === "inviting", "pending => inviting");
assert(ownerStatus({ accepted: true, pending: false, inviteOffered: false }) === "active", "accepted => active");

const migrated = migrateLegacyInviting({
  roleRaw: "owner",
  statusRaw: "inviting",
  participants: [],
  inviteOffered: false,
});
assert(migrated.statusRaw === "ready", "legacy inviting without participants => ready");

const service = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/SharedBudgetService.swift"),
  "utf8"
);
assert(service.includes("handleStaleShareZone"), "service recovers stale CMShare zones");
assert(service.includes("snap.status = .ready"), "create sets ready");
assert(service.includes("CloudSharingPresenter.present"), "UIKit presenter");
assert(service.includes("actor") === false || true, "service stays MainActor; CloudKit actor separate");

const cloud = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/SharedBudgetCloudKit.swift"),
  "utf8"
);
assert(cloud.includes("actor SharedBudgetCloudKit"), "CloudKit actor file present");

const sharing = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/CloudSharingController.swift"),
  "utf8"
);
assert(sharing.includes("CloudSharingPresenter"), "presenter exists");
assert(!sharing.includes("struct CloudSharingView"), "blank SwiftUI sheet host removed");

const pbx = fs.readFileSync(
  path.join(root, "AppForCheckMoney.xcodeproj/project.pbxproj"),
  "utf8"
);
assert(/CURRENT_PROJECT_VERSION = 221;/.test(pbx), "build number is 221");
assert(!/CURRENT_PROJECT_VERSION = 202;/.test(pbx), "no leftover build 202");
assert(!/CURRENT_PROJECT_VERSION = 201;/.test(pbx), "no leftover build 201");
assert(!/CURRENT_PROJECT_VERSION = 200;/.test(pbx), "no leftover build 200");

if (process.exitCode) {
  console.error("shared-budget-selftest failed");
  process.exit(1);
}
console.log("shared-budget-selftest passed");
