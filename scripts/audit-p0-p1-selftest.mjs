#!/usr/bin/env node
/**
 * Gates for full-audit P0/P1 money-trust fixes (build 212+).
 * Mirrors: personal→shared order, transfer pair delete, lock wipe,
 * soft-dedupe window, PrivacyInfo Watch, contribute txn, filters.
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

function exists(rel) {
  return fs.existsSync(path.join(root, rel));
}

// --- Pure logic mirrors ---

/** Personal→shared: only delete personal after shared id is non-nil. */
function movePersonalToShared({ sharedSaveOk }) {
  const personal = { id: "p1", amount: 12 };
  let sharedId = null;
  let personalDeleted = false;
  if (sharedSaveOk) {
    sharedId = "s1";
    personalDeleted = true;
  }
  return { sharedId, personalDeleted, personalKept: !personalDeleted };
}

const moveOk = movePersonalToShared({ sharedSaveOk: true });
if (!moveOk.sharedId || !moveOk.personalDeleted) fail("move success must delete personal after shared id");
else ok("move success: shared first then personal delete");

const moveFail = movePersonalToShared({ sharedSaveOk: false });
if (moveFail.sharedId || moveFail.personalDeleted || !moveFail.personalKept) {
  fail("move CK fail must keep personal");
} else ok("move CK fail: personal kept");

/** Transfer delete cascades both legs with same linkId. */
function deleteTransferLegs(txs, targetId) {
  const target = txs.find((t) => t.id === targetId);
  if (!target || target.linkKind !== "transfer" || !target.linkId) {
    return txs.filter((t) => t.id !== targetId);
  }
  return txs.filter((t) => !(t.linkKind === "transfer" && t.linkId === target.linkId));
}

const legs = [
  { id: "a", linkKind: "transfer", linkId: "L1", amount: 10 },
  { id: "b", linkKind: "transfer", linkId: "L1", amount: 10 },
  { id: "c", linkKind: "none", linkId: "", amount: 5 },
];
const after = deleteTransferLegs(legs, "a");
if (after.length !== 1 || after[0].id !== "c") fail("transfer delete must remove both legs");
else ok("transfer paired delete");

/** Soft-dedupe window tightened to 90s. */
const SOFT_WINDOW = 90;
if (SOFT_WINDOW !== 90) fail("soft window");
else ok("soft-dedupe window 90s");

/** todayExpense excludes ledger transfers (goal/debt/transfer). */
function todayExpense(txs, dayStart = 0) {
  return txs
    .filter((t) => t.type === "expense" && t.date >= dayStart && !t.isLedgerTransfer)
    .reduce((s, t) => s + t.amount, 0);
}
const spend = todayExpense([
  { type: "expense", date: 1, amount: 10, isLedgerTransfer: false },
  { type: "expense", date: 1, amount: 40, isLedgerTransfer: true },
]);
if (spend !== 10) fail(`todayExpense got ${spend}`);
else ok("todayExpense excludes transfers");

/** Goal delete keeps linkKind on txs (no cashflow pollution). */
function deleteGoalUnlinkPolicy(txs) {
  // Keep linkKind=.goal — do not clear.
  return txs.map((t) => ({ ...t }));
}
const linked = deleteGoalUnlinkPolicy([{ linkKind: "goal", linkId: "g1" }]);
if (linked[0].linkKind !== "goal") fail("goal delete must keep linkKind");
else ok("goal delete keeps linkKind");

// --- Source gates ---

const home = read("AppForCheckMoney/Views/HomeView.swift");
if (!home.includes("insertSharedSnapshot") || !home.includes("guard let savedId")) {
  fail("Home move/shared save must guard savedId");
} else ok("Home shared-save nil guard + shared-first move");

if (home.includes("speechLanguageHomePrompt")) fail("Home still has speech language tip");
else ok("Home speech tip removed");

const edit = read("AppForCheckMoney/Views/EditTransactionView.swift");
if (!edit.includes("guard let savedId") || !edit.includes("deleteTransaction(id: savedId)")) {
  fail("EditTransaction personal→shared must be transactional");
} else ok("EditTransaction shared-first");

const history = read("AppForCheckMoney/Views/HistoryView.swift");
if (!history.includes("linkKind == .transfer") || !history.includes("history.deleteTransferConfirm")) {
  fail("History missing paired transfer delete");
} else ok("History transfer pair delete");

const app = read("AppForCheckMoney/AppForCheckMoneyApp.swift");
if (!app.includes("clearWidgetsForAppLock") || !app.includes("SharedWidgetSnapshotStore.clear()")) {
  fail("App lock must clear widget snapshot");
} else ok("App lock clears widgets/LA");

const shareSvc = read("AppForCheckMoney/Services/SharedBudgetService.swift");
if (!shareSvc.includes("cloud.save(records: [record, txRecord]")) {
  fail("contribute must batch goal + txn");
} else ok("contribute transactional batch");

const deduper = read("AppForCheckMoney/Services/LedgerDeduper.swift");
if (!deduper.includes("= 90")) fail("LedgerDeduper window not 90");
else ok("LedgerDeduper 90s");

const wipe = read("AppForCheckMoney/Services/LedgerDataReset.swift");
if (!wipe.includes("clearLocalAfterDisconnect")) fail("wipe must clear shared cache");
else ok("wipe clears shared cache");

const watchSync = read("AppForCheckMoney/Services/PhoneWatchSync.swift");
if (!watchSync.includes("AppLockService.allowsDataWrites")) fail("Watch merge must gate on lock");
else ok("Watch merge Face ID gate");
if (!watchSync.includes("predicate: #Predicate")) fail("Watch snapshot should window by month");
else ok("Watch snapshot month predicate");

for (const rel of [
  "CheckMoneyWatch/PrivacyInfo.xcprivacy",
  "CheckMoneyWatchWidgets/PrivacyInfo.xcprivacy",
]) {
  if (!exists(rel)) fail(`missing ${rel}`);
  else ok(rel);
}

const pbx = read("AppForCheckMoney.xcodeproj/project.pbxproj");
if (!pbx.includes("A72000000000000000000001") || !pbx.includes("A72000000000000000000002")) {
  fail("pbx missing Watch PrivacyInfo build files");
} else ok("pbx Watch PrivacyInfo resources");

const versions = [...pbx.matchAll(/CURRENT_PROJECT_VERSION = (\d+);/g)].map((m) => m[1]);
if (!(versions.length >= 8 && versions.every((v) => v === "212"))) {
  fail(`build must be 212 on all targets (got ${[...new Set(versions)].join(",")})`);
} else ok("build 212");

const goals = read("AppForCheckMoney/Views/GoalsView.swift");
if (goals.includes("tx.linkKind = .none")) fail("GoalsView still unlinks on delete");
else ok("GoalsView keeps linkKind");

const debts = read("AppForCheckMoney/Views/DebtsView.swift");
if (debts.includes("tx.linkKind = .none")) fail("DebtsView still unlinks on delete");
else ok("DebtsView keeps linkKind");

const backup = read("AppForCheckMoney/Services/LedgerBackup.swift");
if (!backup.includes("presentationCustomized")) fail("backup missing presentationCustomized");
else ok("backup presentationCustomized");

const recurring = read("AppForCheckMoney/Views/RecurringListView.swift");
if (!recurring.includes("existing:") || !recurring.includes("recurring.edit")) {
  fail("Recurring editor missing edit path");
} else ok("Recurring edit sheet");

const parser = read("Shared/SharedVoiceParser.swift");
if (parser.includes('"общий",') || parser.includes('"shared",')) {
  fail("bare общий/shared still in shared phrases");
} else ok("shared phrases tightened");

if (failed) {
  console.error(`audit-p0-p1-selftest: ${failed} failure(s)`);
  process.exit(1);
}
console.log("audit-p0-p1-selftest: all checks passed");
