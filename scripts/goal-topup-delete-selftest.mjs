/**
 * CM-191: topping up or editing a goal must never offer or perform delete.
 * Delete is swipe / context / a11y → QuietConfirm only; top-up tracks persistentModelID.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const goalsPath = path.join(root, "AppForCheckMoney/Views/GoalsView.swift");
const featuresPath = path.join(root, "Shared/ProductFeatures.swift");
const src = fs.readFileSync(goalsPath, "utf8");
const features = fs.readFileSync(featuresPath, "utf8");

let failures = 0;
function check(ok, msg) {
  if (ok) console.log(`PASS  ${msg}`);
  else {
    console.error(`FAIL  ${msg}`);
    failures += 1;
  }
}

check(src.includes("topUpPersistentID"), "top-up state uses persistentModelID");
check(src.includes("editingPersistentID"), "edit state uses persistentModelID");
check(src.includes("pendingDeletePersistentID"), "delete pending uses persistentModelID");
check(
  src.includes("liveGoal(topUpPersistentID)"),
  "top-up sheet resolves goal by persistentModelID"
);
check(
  src.includes("liveGoal(editingPersistentID)"),
  "edit sheet resolves goal by persistentModelID"
);
check(
  !src.includes("topUpGoal") && !src.includes("editingGoal"),
  "no legacy SwiftData model held in top-up / edit @State"
);

check(src.includes("AppConfirmationDialog"), "delete uses QuietConfirm / AppConfirmationDialog");
check(src.includes("allowsFullSwipe: false"), "swipe delete does not full-swipe");
check(src.includes("requestDelete("), "delete goes through requestDelete helper");
check(src.includes("beginTopUp("), "top-up goes through beginTopUp helper");
check(src.includes("beginEdit("), "edit goes through beginEdit helper");

// Top-up / edit sheets must not contain a destructive Delete control.
const topUpStart = src.indexOf("private struct GoalTopUpSheet");
check(topUpStart >= 0, "GoalTopUpSheet present");
const afterTopUp = topUpStart >= 0 ? src.slice(topUpStart) : "";
const editStart = afterTopUp.indexOf("private struct GoalEditSheet");
const topUpOnly = editStart >= 0 ? afterTopUp.slice(0, editStart) : afterTopUp;
const editOnly = editStart >= 0 ? afterTopUp.slice(editStart) : "";
check(editStart >= 0, "GoalEditSheet present");
check(
  !topUpOnly.includes('L10n.string("common.delete")') &&
    !topUpOnly.includes("role: .destructive"),
  "GoalTopUpSheet has no Delete / destructive button"
);
check(
  topUpOnly.includes('L10n.string("common.save")'),
  "GoalTopUpSheet keeps nav Save"
);
check(
  !editOnly.includes('L10n.string("common.delete")') &&
    !editOnly.includes("role: .destructive"),
  "GoalEditSheet has no Delete / destructive button"
);
check(
  editOnly.includes('L10n.string("common.save")'),
  "GoalEditSheet keeps nav Save"
);
check(
  !editOnly.includes("modelContext.delete"),
  "GoalEditSheet save never deletes the goal"
);

const confirmStart = src.indexOf("private func confirmTopUp");
const confirmEnd = src.indexOf("private func submitSharedContribution");
const confirmTopUp =
  confirmStart >= 0 && confirmEnd > confirmStart
    ? src.slice(confirmStart, confirmEnd)
    : "";
check(confirmTopUp.length > 0, "confirmTopUp present");
check(
  confirmTopUp.includes("makeGoalTopUpTransaction"),
  "confirmTopUp inserts a linked top-up transaction"
);
check(
  !confirmTopUp.includes("modelContext.delete(goal)") &&
    !confirmTopUp.includes("deleteGoal("),
  "confirmTopUp never deletes the goal"
);
check(
  confirmTopUp.includes("modelContext.delete(tx)"),
  "confirmTopUp only rolls back the new transaction on save failure"
);

// Dense row must not put Delete next to Top up (Form tap-stealing / early confirm).
const rowActions = src.includes(
  'Button(L10n.string("common.delete"), role: .destructive)'
);
check(!rowActions, "list action HStack has no inline Delete button");
check(src.includes(".buttonStyle(.borderless)"), "Form row action buttons use borderless style");

check(
  src.includes("pendingDeletePersistentID = nil") &&
    src.includes("topUpPersistentID = nil") &&
    src.includes("editingPersistentID = nil"),
  "top-up, edit, and delete clear the other pending state"
);

check(
  /static let sharedBudgetEnabled = false/.test(features),
  "ProductFeatures.sharedBudgetEnabled stays false"
);

if (failures > 0) {
  console.error(`\n${failures} failure(s)`);
  process.exit(1);
}
console.log("\ngoal-topup-delete-selftest: ok");
