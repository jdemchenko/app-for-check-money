#!/usr/bin/env node
/**
 * Inventory of CloudKit record types the app needs in Development before
 * Deploy Schema to Production. Private ledger = SwiftData CD_*; family share = CM*.
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
let failed = 0;

function assert(cond, msg) {
  if (!cond) {
    console.error("FAIL:", msg);
    failed += 1;
  } else {
    console.log("ok:", msg);
  }
}

function read(rel) {
  return fs.readFileSync(path.join(root, rel), "utf8");
}

/** SwiftData @Model classes that mirror to CD_<Name> in private CloudKit. */
const privateModels = [
  "MoneyTransaction",
  "MoneyCategory",
  "RecurringRule",
  "MoneyAccount",
  "MoneyGoal",
  "MoneyDebt",
  "MoneySpace",
];

const sharedTypes = {
  CMSharedBudget: ["budgetId", "name", "currencyRaw", "createdAt"],
  CMSharedTxn: [
    "transactionId",
    "budgetId",
    "amount",
    "typeRaw",
    "note",
    "date",
    "categoryName",
    "createdByDisplay",
    "linkedGoalId",
  ],
  CMSharedGoal: [
    "goalId",
    "budgetId",
    "name",
    "targetAmount",
    "currentAmount",
    "note",
    "createdByDisplay",
    "isCompleted",
    "createdAt",
    "updatedAt",
  ],
  CMSharedAccount: [
    "accountId",
    "budgetId",
    "name",
    "openingBalance",
    "currencyRaw",
    "createdByDisplay",
    "createdAt",
    "updatedAt",
    "symbolName",
  ],
};

const dataStore = read("AppForCheckMoney/Services/DataStore.swift");
const models = read("AppForCheckMoney/Services/SharedBudgetModels.swift");
const service = read("AppForCheckMoney/Services/SharedBudgetService.swift");
const docs = read("docs/shared-budget-cloudkit.md");
const checklistHint = "CMSharedGoal";

for (const name of privateModels) {
  assert(
    dataStore.includes(`${name}.self`),
    `DataStore schema includes ${name} → CD_${name}`
  );
  assert(docs.includes(`CD_${name}`), `docs list CD_${name}`);
}

assert(models.includes('static let budget = "CMSharedBudget"'), "CMSharedBudget type");
assert(models.includes('static let transaction = "CMSharedTxn"'), "CMSharedTxn type");
assert(models.includes('static let goal = "CMSharedGoal"'), "CMSharedGoal type");
assert(models.includes('static let account = "CMSharedAccount"'), "CMSharedAccount type");

for (const [type, fields] of Object.entries(sharedTypes)) {
  assert(docs.includes(type), `docs mention ${type}`);
  // Docs table lists fields comma-separated on the type row.
  const typeRow = docs.split("\n").find((line) => line.includes(`\`${type}\``) || line.includes(`| ${type} `));
  assert(Boolean(typeRow), `docs have a row/section for ${type}`);
  for (const field of fields) {
    assert(
      models.includes(`static let ${field} =`),
      `SharedBudgetField.${field} defined`
    );
    assert(
      service.includes(`SharedBudgetField.${field}`) || models.includes(field),
      `${type} field ${field} used`
    );
    assert(docs.includes(field), `docs mention field ${field}`);
  }
}

assert(service.includes("SharedBudgetRecordType.budget"), "createBudget writes CMSharedBudget");
assert(service.includes("SharedBudgetRecordType.transaction"), "addTxn writes CMSharedTxn");
assert(service.includes("SharedBudgetRecordType.goal"), "createGoal writes CMSharedGoal");
assert(service.includes("SharedBudgetRecordType.account"), "createAccount writes CMSharedAccount");
assert(service.includes("setParent(") || service.includes("attachToShareRoot"), "child records attach parent to share root");
assert(service.includes("SharedBudgetCKValue"), "robust CloudKit number decode");
assert(service.includes("CKShare(rootRecord:"), "CKShare system record created with budget");
assert(docs.includes(checklistHint), "docs mention CMSharedGoal deploy");
assert(docs.includes("CMSharedAccount"), "docs mention CMSharedAccount deploy");
assert(
  docs.includes("recordName") && docs.includes("Queryable"),
  "docs tell Ivan which indexes to enable"
);
assert(
  docs.includes("Deploy Schema"),
  "docs include Deploy Schema to Production step"
);

// How Development schema is force-created (must be documented).
assert(docs.includes("Shared budget") || docs.includes("Settings"), "docs: UI path to create share");
assert(/Debug/.test(docs) && /Development/.test(docs), "docs: Debug + Development for schema");
assert(docs.includes("CMShare-"), "docs name custom share zone prefix");
assert(docs.includes("com.apple.coredata.cloudkit.zone"), "docs name SwiftData CloudKit zone");

if (failed) {
  console.error(`cloudkit-schema-inventory-selftest failed (${failed})`);
  process.exit(1);
}
console.log("cloudkit-schema-inventory-selftest passed");
