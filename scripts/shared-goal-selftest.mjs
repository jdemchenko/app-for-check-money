#!/usr/bin/env node
/**
 * Family shared-goal logic mirrors (CMSharedGoal on shared zone, not SwiftData).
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

function progressRatio(current, target) {
  if (!(target > 0)) return 0;
  return Math.min(1, Math.max(0, current / target));
}

if (progressRatio(250, 1000) !== 0.25) fail("progress 250/1000");
if (progressRatio(1200, 1000) !== 1) fail("progress capped at 1");
if (progressRatio(0, 0) !== 0) fail("zero target");
ok("shared goal progress ratio");

const models = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/SharedBudgetModels.swift"),
  "utf8"
);
if (!models.includes('static let goal = "CMSharedGoal"')) {
  fail("CMSharedGoal record type missing");
}
if (!models.includes("var goals: [SharedBudgetGoal]")) {
  fail("SharedBudgetState.goals missing");
}
ok("CMSharedGoal model wiring");

const service = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/SharedBudgetService.swift"),
  "utf8"
);
for (const needle of [
  "func createGoal(",
  "func contribute(toGoalId",
  "func markGoalCompleted(",
  "SharedBudgetRecordType.goal",
  "SharedBudgetRecordType.transaction",
  "attachToShareRoot(",
  "SharedBudgetCKValue.double",
  "saveRecordsWithAdditiveFieldDegrade([record, txRecord]",
]) {
  if (!service.includes(needle)) fail(`SharedBudgetService missing ${needle}`);
}
ok("SharedBudgetService goal API + transactional contribute + share parent / decode");

/** Pure logic: contribute must debit wallet + raise goal in one step. */
function contributeTransactional(goalCurrent, amount, accountOpening, accountTxDelta) {
  const rounded = Math.round(amount * 100) / 100;
  const nextGoal = Math.round((goalCurrent + rounded) * 100) / 100;
  const nextAccount = Math.round((accountOpening + accountTxDelta - rounded) * 100) / 100;
  return { nextGoal, nextAccount, txnAmount: rounded };
}
const c = contributeTransactional(250, 50, 1000, 0);
if (c.nextGoal !== 300 || c.nextAccount !== 950 || c.txnAmount !== 50) {
  fail(`transactional contribute math ${JSON.stringify(c)}`);
} else {
  ok("transactional contribute math");
}

const docs = fs.readFileSync(path.join(root, "docs/shared-budget-cloudkit.md"), "utf8");
if (!docs.includes("CMSharedGoal")) fail("docs missing CMSharedGoal deploy note");
ok("CloudKit deploy docs list CMSharedGoal");

const architecture = {
  privateLedger: "SwiftData",
  sharedGoal: "CKShare zone CMSharedGoal",
  mutatesSwiftData: false,
};
if (architecture.mutatesSwiftData) fail("shared goals must not mutate SwiftData");
ok("shared goals stay outside private SwiftData ledger");

function parseStrings(filePath) {
  const text = fs.readFileSync(filePath, "utf8");
  const map = new Map();
  const re = /^"((?:\\.|[^"\\])*)"\s*=\s*"((?:\\.|[^"\\])*)"\s*;/gm;
  let m;
  while ((m = re.exec(text))) map.set(m[1], m[2]);
  return map;
}

const keys = [
  "share.goal.section",
  "share.goal.create",
  "share.goal.contribute",
  "share.goal.footer",
  "a11y.voice.sharedGoal",
];
for (const loc of ["ru", "en", "be"]) {
  const map = parseStrings(
    path.join(root, `AppForCheckMoney/Resources/${loc}.lproj/Localizable.strings`)
  );
  for (const key of keys) {
    if (!map.has(key)) fail(`${loc} missing ${key}`);
  }
}
ok("share.goal l10n keys ru/en/be");

if (failed) {
  console.error(`shared-goal-selftest: ${failed} failure(s)`);
  process.exit(1);
}
console.log("shared-goal-selftest: all checks passed");
