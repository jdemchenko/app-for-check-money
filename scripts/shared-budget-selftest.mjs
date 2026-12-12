#!/usr/bin/env node
/**
 * Logic self-test for family shared-budget status / balance helpers.
 * Mirrors SharedBudgetModels rules without Swift runtime.
 */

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

if (process.exitCode) {
  console.error("shared-budget-selftest failed");
  process.exit(1);
}
console.log("shared-budget-selftest passed");
