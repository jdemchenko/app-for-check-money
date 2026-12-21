/**
 * CM-189: renaming/editing an account must never delete it.
 * Delete is swipe / context / a11y → QuietConfirm only; edit tracks persistentModelID.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const accountsPath = path.join(root, "AppForCheckMoney/Views/AccountsView.swift");
const featuresPath = path.join(root, "Shared/ProductFeatures.swift");
const src = fs.readFileSync(accountsPath, "utf8");
const features = fs.readFileSync(featuresPath, "utf8");

let failures = 0;
function check(ok, msg) {
  if (ok) console.log(`PASS  ${msg}`);
  else {
    console.error(`FAIL  ${msg}`);
    failures += 1;
  }
}

check(src.includes("editingPersistentID"), "edit state uses persistentModelID");
check(
  src.includes("$0.persistentModelID == editingPersistentID"),
  "edit sheet resolves account by persistentModelID"
);
check(
  !src.includes("editingId"),
  "no legacy editingId business-string edit state"
);

check(src.includes("pendingDeletePersistentID"), "delete pending uses persistentModelID");
check(src.includes("AppConfirmationDialog"), "delete uses QuietConfirm / AppConfirmationDialog");
check(src.includes("allowsFullSwipe: false"), "swipe delete does not full-swipe");
check(src.includes("requestDelete("), "delete goes through requestDelete helper");
check(src.includes("beginEdit("), "edit goes through beginEdit helper");

// Edit sheet must not contain a destructive Delete control.
const editSheetStart = src.indexOf("private struct AccountEditSheet");
check(editSheetStart >= 0, "AccountEditSheet present");
const editSheet = editSheetStart >= 0 ? src.slice(editSheetStart) : "";
const transferStart = editSheet.indexOf("private struct AccountTransferSheet");
const editOnly = transferStart >= 0 ? editSheet.slice(0, transferStart) : editSheet;
check(
  !editOnly.includes('L10n.string("common.delete")') &&
    !editOnly.includes("role: .destructive"),
  "AccountEditSheet has no Delete / destructive button"
);
check(
  editOnly.includes('L10n.string("common.save")'),
  "AccountEditSheet keeps nav Save"
);

// Dense row must not put Delete next to Edit (Form tap-stealing / early confirm).
const rowActions = src.includes(
  'Button(L10n.string("common.delete"), role: .destructive) { pendingDelete'
);
check(!rowActions, "list action HStack has no inline Delete button");
check(src.includes(".buttonStyle(.borderless)"), "Form row action buttons use borderless style");

check(
  src.includes("pendingDeletePersistentID = nil") &&
    src.includes("editingPersistentID = nil"),
  "edit and delete clears the other pending state"
);

check(
  /static let sharedBudgetEnabled = false/.test(features),
  "ProductFeatures.sharedBudgetEnabled stays false"
);

if (failures > 0) {
  console.error(`\n${failures} failure(s)`);
  process.exit(1);
}
console.log("\naccount-edit-delete-selftest: ok");
