#!/usr/bin/env node
/**
 * Guards Add / Edit transaction ScrollView keyboard fit:
 * accessory bar must not permanently cover the category grid.
 * Form-based editors (Accounts/Goals/Limits/Debts/Recurring) keep their own
 * checkMoneyFormKeyboard path and must NOT pick up scroll padding.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const read = (rel) => fs.readFileSync(path.join(root, rel), "utf8");

let failed = 0;
const check = (cond, msg) => {
  if (!cond) {
    console.error(`FAIL: ${msg}`);
    failed += 1;
  } else {
    console.log(`ok: ${msg}`);
  }
};

const theme = read("AppForCheckMoney/Views/Components/Theme.swift");
const addTx = read("AppForCheckMoney/Views/AddTransactionView.swift");
const editTx = read("AppForCheckMoney/Views/EditTransactionView.swift");
const accounts = read("AppForCheckMoney/Views/AccountsView.swift");
const goals = read("AppForCheckMoney/Views/GoalsView.swift");
const debts = read("AppForCheckMoney/Views/DebtsView.swift");
const recurring = read("AppForCheckMoney/Views/RecurringListView.swift");
const pbx = read("AppForCheckMoney.xcodeproj/project.pbxproj");

check(
  /func checkMoneyKeyboardScrollPadding\(/.test(theme),
  "checkMoneyKeyboardScrollPadding() helper exists"
);
check(
  /struct CheckMoneyKeyboardScrollPadding/.test(theme),
  "CheckMoneyKeyboardScrollPadding modifier exists"
);
check(
  /static func bottomOverlap\(from/.test(theme),
  "CheckMoneyKeyboard.bottomOverlap(from:) exists"
);
check(
  theme.includes("UIResponder.keyboardWillChangeFrameNotification"),
  "listens for keyboardWillChangeFrame"
);
check(
  theme.includes("UIResponder.keyboardWillHideNotification"),
  "listens for keyboardWillHide"
);
check(
  /scrollDismissesKeyboard\(\.interactively\)/.test(theme),
  "form keyboard keeps interactive scroll-dismiss"
);
check(
  /struct CheckMoneyKeyboardOverlapTracker/.test(theme),
  "keyboard overlap tracker exists"
);
check(
  /trackCheckMoneyKeyboardOverlap/.test(theme),
  "views can track live keyboard overlap"
);
check(
  /if keyboardOverlap > 0/.test(theme),
  "keyboard toolbar only when software keyboard visible"
);

check(addTx.includes("ScrollViewReader"), "Add uses ScrollViewReader");
check(
  addTx.includes(".checkMoneyKeyboardScrollPadding()"),
  "Add applies keyboard scroll padding"
);
check(
  addTx.includes(".checkMoneyFormKeyboard(focus: $formFocus, orderedFields: formFields)"),
  "Add keeps shared form keyboard accessory"
);
check(addTx.includes(".id(FormFocus.amount)"), "Add tags amount for scrollTo");
check(addTx.includes(".id(FormFocus.note)"), "Add tags note for scrollTo");
check(addTx.includes('.id("add.categories")'), "Add tags category grid");
check(
  /proxy\.scrollTo\(focus,\s*anchor:\s*\.top\)/.test(addTx),
  "Add scrolls focused field into view"
);

check(editTx.includes("ScrollViewReader"), "Edit uses ScrollViewReader");
check(
  editTx.includes(".checkMoneyKeyboardScrollPadding()"),
  "Edit applies keyboard scroll padding"
);
check(
  editTx.includes(".checkMoneyFormKeyboard(focus: $focus, orderedFields: fields)"),
  "Edit keeps shared form keyboard accessory"
);
check(editTx.includes(".id(FocusField.amount)"), "Edit tags amount for scrollTo");
check(editTx.includes(".id(FocusField.note)"), "Edit tags note for scrollTo");

check(
  !accounts.includes("checkMoneyKeyboardScrollPadding"),
  "Accounts Form editors skip ScrollView keyboard padding"
);
check(
  !goals.includes("checkMoneyKeyboardScrollPadding"),
  "Goals Form editors skip ScrollView keyboard padding"
);
check(
  !debts.includes("checkMoneyKeyboardScrollPadding"),
  "Debts Form editors skip ScrollView keyboard padding"
);
check(
  !recurring.includes("checkMoneyKeyboardScrollPadding"),
  "Recurring Form editors skip ScrollView keyboard padding"
);

const versions = [...pbx.matchAll(/CURRENT_PROJECT_VERSION = (\d+);/g)].map(
  (m) => m[1]
);
check(versions.length >= 8, "pbx has CURRENT_PROJECT_VERSION on all configs");
check(
  versions.every((v) => v === "214"),
  `all targets share build 214 (got ${[...new Set(versions)].join(",")})`
);

if (failed) {
  console.error(`add-keyboard-scroll-selftest: ${failed} failure(s)`);
  process.exit(1);
}
console.log("add-keyboard-scroll-selftest passed");
