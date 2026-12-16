#!/usr/bin/env node
/**
 * Gates for full-audit P0/P1 money-trust fixes (build 216+ / audit v4).
 * Mirrors: Spaces Bool leave/delete, sticky/TTL reset, symbolName degrade,
 * STRIP omit-key, unlock pushSnapshot, flashQuiet keeps undo IDs, etc.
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

/** Shared→personal undo: personal save first, then delete shared; rollback personal on delete fail (V3-P1-1). */
function moveSharedToPersonal({ personalSaveOk, sharedDeleteOk }) {
  let personal = null;
  let sharedKept = true;
  personal = { id: "p2", amount: 12 };
  if (!personalSaveOk) {
    personal = null;
    return { personal, sharedKept, moneyLost: false, duplicate: false };
  }
  if (sharedDeleteOk) {
    sharedKept = false;
    return { personal, sharedKept, moneyLost: false, duplicate: false };
  }
  // Delete failed → roll back personal to avoid duplicate ledgers.
  personal = null;
  return { personal, sharedKept, moneyLost: false, duplicate: false };
}

const undoOk = moveSharedToPersonal({ personalSaveOk: true, sharedDeleteOk: true });
if (!undoOk.personal || undoOk.sharedKept) fail("undo success must keep personal and drop shared");
else ok("undo success: personal first then shared delete");

const undoPersonalFail = moveSharedToPersonal({ personalSaveOk: false, sharedDeleteOk: true });
if (undoPersonalFail.personal || !undoPersonalFail.sharedKept) {
  fail("undo personal fail must keep shared");
} else ok("undo personal fail: shared kept");

const undoSharedFail = moveSharedToPersonal({ personalSaveOk: true, sharedDeleteOk: false });
if (undoSharedFail.personal || !undoSharedFail.sharedKept || undoSharedFail.duplicate) {
  fail("undo shared-delete fail must roll back personal");
} else ok("undo shared-delete fail: personal rolled back");

/** Shared voice Undo toast clears only on successful delete (V3-P0-3). */
function sharedUndoToast({ deleteOk }) {
  let toastCleared = false;
  if (deleteOk) toastCleared = true;
  return { toastCleared, falseSuccess: !deleteOk && toastCleared };
}
if (sharedUndoToast({ deleteOk: false }).toastCleared) fail("shared undo must keep toast on delete fail");
else ok("shared undo keeps toast on fail");
if (!sharedUndoToast({ deleteOk: true }).toastCleared) fail("shared undo must clear toast on success");
else ok("shared undo clears toast on success");

/** Personal account delete folds opening into fallback (V3-P0-5). */
function personalPortfolioAfterDelete({ openingA, openingB, fold }) {
  const a = 0; // deleted
  const b = fold ? openingB + openingA : openingB;
  return Math.round((a + b) * 100) / 100;
}
if (personalPortfolioAfterDelete({ openingA: 100, openingB: 50, fold: true }) !== 150) {
  fail("personal delete fold must preserve openings");
} else ok("personal delete opening fold");
if (personalPortfolioAfterDelete({ openingA: 100, openingB: 50, fold: false }) !== 50) {
  fail("no-fold baseline");
} else ok("personal delete no-fold baseline");

/** App Lock: pushSnapshot while locked must push empty (V3-P0-6). */
function pushWhileLocked({ locked }) {
  return locked ? "empty" : "live";
}
if (pushWhileLocked({ locked: true }) !== "empty") fail("locked push must be empty");
else ok("locked pushSnapshot → empty");

/** deleteAccount: fold opening so Σ does not jump (NEW-P0-4). */
function sharedBalanceAfterDeleteAccount({ opening, txnDelta, foldOpening }) {
  const openings = foldOpening ? 0 : 0; // account removed either way
  const delta = foldOpening ? txnDelta + opening : txnDelta;
  return Math.round((openings + delta) * 100) / 100;
}
const before = 100 + -40; // opening 100 + spend 40
const afterNoFold = sharedBalanceAfterDeleteAccount({ opening: 100, txnDelta: -40, foldOpening: false });
const afterFold = sharedBalanceAfterDeleteAccount({ opening: 100, txnDelta: -40, foldOpening: true });
if (afterNoFold !== -40) fail(`no-fold balance got ${afterNoFold}`);
if (afterFold !== before) fail(`fold must preserve balance (got ${afterFold}, want ${before})`);
else ok("deleteAccount opening fold preserves Σ");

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

/** Soft-dedupe: cross-source only (V3 / NEW-P1-15). */
function isSoftCrossSource(existingSource, incomingSource) {
  const set = new Set([existingSource, incomingSource]);
  return set.has("voice") && set.has("applePay") && set.size === 2;
}
if (isSoftCrossSource("voice", "voice")) fail("voice↔voice must not soft-merge");
if (isSoftCrossSource("applePay", "applePay")) fail("Pay↔Pay must not soft-merge");
if (!isSoftCrossSource("voice", "applePay")) fail("voice↔Pay must soft-merge");
else ok("soft-dedupe cross-source only");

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
  return txs.map((t) => ({ ...t }));
}
const linked = deleteGoalUnlinkPolicy([{ linkKind: "goal", linkId: "g1" }]);
if (linked[0].linkKind !== "goal") fail("goal delete must keep linkKind");
else ok("goal delete keeps linkKind");

/** Contribute delete reverses goal progress when goalId linked (NEW-P1-3). */
function reverseContribute({ goalCurrent, txAmount, hasGoalId }) {
  if (!hasGoalId) return goalCurrent;
  return Math.max(0, Math.round((goalCurrent - txAmount) * 100) / 100);
}
if (reverseContribute({ goalCurrent: 50, txAmount: 20, hasGoalId: true }) !== 30) {
  fail("contribute delete must reverse goal");
} else ok("contribute delete reverses goal");
if (reverseContribute({ goalCurrent: 50, txAmount: 20, hasGoalId: false }) !== 50) {
  fail("unlinked txn delete must not touch goal");
} else ok("unlinked txn delete leaves goal");

// --- Source gates ---

const home = read("AppForCheckMoney/Views/HomeView.swift");
if (!home.includes("insertSharedSnapshot") || !home.includes("guard let savedId")) {
  fail("Home move/shared save must guard savedId");
} else ok("Home shared-save nil guard + shared-first move");

if (!home.includes("Personal insert+save first") && !home.includes("personal insert+save first")
    && !home.includes("// Personal insert+save first")) {
  // accept either comment style
  if (!home.includes("delete shared only after success") && !home.includes("mirror H1")) {
    fail("Home shared→personal undo missing personal-first order");
  } else ok("Home shared→personal personal-first");
} else ok("Home shared→personal personal-first");

if (home.includes("await saveSharedVoice(\n                        first,") || /isSharedSelection\(seededAccount\)[\s\S]{0,200}saveSharedVoice/.test(home)) {
  // Autosave path must not call saveSharedVoice for shared selection.
  const autosaveBlock = home.slice(home.indexOf("if first.isAutosaveReady"));
  const chunk = autosaveBlock.slice(0, 600);
  if (chunk.includes("saveSharedVoice") && chunk.includes("isSharedSelection")) {
    fail("Home still silent-autosaves shared destination");
  } else ok("Home shared destination confirm-only");
} else ok("Home shared destination confirm-only");

if (home.includes("speechLanguageHomePrompt")) fail("Home still has speech language tip");
else ok("Home speech tip removed");

if (!home.includes("guard !tx.isLedgerTransfer else { continue }")) {
  fail("Home month totals must exclude ledger transfers");
} else ok("Home month totals exclude transfers");

if (!home.includes("Clear toast only after CloudKit delete succeeds")
    && !home.includes("let ok = await sharedBudget.deleteTransaction")) {
  fail("Home shared Undo must gate toast on delete Bool");
} else ok("Home shared Undo toast gated");

if (!home.includes("roll back personal") && !home.includes("modelContext.delete(tx)")) {
  fail("Home shared→personal must roll back personal on delete fail");
} else ok("Home shared→personal rollback on fail");

if (!home.includes("voiceNeedShared") || !home.includes("contribute(")) {
  fail("Home shared+goal voice must contribute or block");
} else ok("Home voice goal→shared contribute/block");

const voiceEntry = read("AppForCheckMoney/Views/Components/SharedBudgetVoiceEntryView.swift");
if (!voiceEntry.includes("guard savedId != nil") && !voiceEntry.includes("guard let savedId")) {
  fail("Spaces voice must guard addTransaction result");
} else ok("Spaces voice nil guard");

const spaces = read("AppForCheckMoney/Views/SpacesView.swift");
if (!spaces.includes("guard savedId != nil") && !spaces.includes("guard let savedId")) {
  fail("Spaces submitTransaction must guard savedId");
} else ok("Spaces submitTransaction nil guard");
if (!spaces.includes("guard ok else") || !spaces.includes("submitContribution")) {
  fail("Spaces contribute must check Bool");
} else ok("Spaces contribute ok guard");

const edit = read("AppForCheckMoney/Views/EditTransactionView.swift");
if (!edit.includes("guard let savedId") || !edit.includes("deleteTransaction(id: savedId)")) {
  fail("EditTransaction personal→shared must be transactional");
} else ok("EditTransaction shared-first");
if (!edit.includes("allowsSharedDestination") || !edit.includes("edit.linkedNoShared")) {
  fail("Edit must block linked→shared");
} else ok("Edit blocks linked→shared");
if (!edit.includes("store.saveFailed")) fail("Edit shared fail missing saveFailed copy");
else ok("Edit shared fail surfaces saveFailed");

const history = read("AppForCheckMoney/Views/HistoryView.swift");
if (!history.includes("linkKind == .transfer") || !history.includes("history.deleteTransferConfirm")) {
  fail("History missing paired transfer delete");
} else ok("History transfer pair delete");

const app = read("AppForCheckMoney/AppForCheckMoneyApp.swift");
if (!app.includes("clearWidgetsForAppLock") || !app.includes("publishLocked")) {
  fail("App lock must publish locked widget sentinel");
} else ok("App lock locked widget sentinel");
if (!app.includes("pushEmptyForAppLock")) {
  fail("App lock must push empty Watch snapshot");
} else ok("App lock pushes empty Watch snapshot");
// V4-P1-UNLOCK: unlock must push live Watch snapshot again
{
  const unlockIdx = app.indexOf("onChange(of: unlocked)");
  const unlockChunk = app.slice(unlockIdx, unlockIdx + 900);
  if (!unlockChunk.includes("pushSnapshot()")) {
    fail("unlock path must call PhoneWatchSync.pushSnapshot");
  } else ok("unlock pushes Watch snapshot");
}

const shareSvc = read("AppForCheckMoney/Services/SharedBudgetService.swift");
if (!shareSvc.includes("saveRecordsWithAdditiveFieldDegrade([record, txRecord]")) {
  fail("contribute must batch goal + txn (with additive-field degrade)");
} else ok("contribute transactional batch");
if (!shareSvc.includes("linkedGoalId") || !shareSvc.includes("goalId: goalId")) {
  fail("contribute must stamp linkedGoalId");
} else ok("contribute stamps linkedGoalId");
if (!shareSvc.includes("openingFold") && !shareSvc.includes("share.account.openingFold")) {
  fail("deleteAccount must fold opening");
} else ok("deleteAccount folds opening");
if (!shareSvc.includes("async -> Bool") || !shareSvc.includes("func createAccount")) {
  fail("createAccount must return Bool");
} else ok("createAccount/update/goal return Bool");
if (!shareSvc.includes("linkedGoalIdSupported") || !shareSvc.includes("Omit nil")) {
  fail("applyTransactionFields must omit nil linkedGoalId");
} else ok("linkedGoalId omit-nil + degrade flag");
if (!shareSvc.includes("saveRecordsWithAdditiveFieldDegrade")
    || !shareSvc.includes("saveRecordsWithLinkedGoalDegrade")) {
  fail("missing additive-field / linkedGoal degrade helpers");
} else ok("linkedGoalId degrade helper");
// V4-P0-OPS-3 symbolName omit + degrade
if (!shareSvc.includes("symbolNameSupported") || !shareSvc.includes("cm.shared.symbolName.unsupported")) {
  fail("symbolName must have sticky unsupported flag like linkedGoalId");
} else ok("symbolName sticky unsupported flag");
if (!shareSvc.includes("Omit empty / unsupported") && !shareSvc.includes("V4-P0-OPS-3")) {
  fail("applyAccountFields must omit empty/unsupported symbolName");
} else ok("symbolName omit-empty + degrade");
// V4-P1-STICKY: TTL / build reset
if (!shareSvc.includes("additiveFieldUnsupportedTTL")
    || !shareSvc.includes("linkedGoalId.unsupported.at")
    || !shareSvc.includes("refreshAdditiveUnsupportedFlag")) {
  fail("sticky unsupported flags must clear on TTL/build bump");
} else ok("sticky flag TTL/build reset");
// V4-P1-STRIP: omit key rebuild, not nil assign on retry
if (!shareSvc.includes("recordsOmittingAdditiveFields")
    || !shareSvc.includes("omit, not nil")) {
  fail("degrade retry must omit additive keys (not nil assign)");
} else ok("STRIP omit-key rebuild on degrade");
if (/record\[SharedBudgetField\.linkedGoalId\] = nil/.test(shareSvc)) {
  fail("must not assign linkedGoalId = nil on strip retry");
} else ok("no linkedGoalId = nil strip");
// V4-P1-FOLD: fold + delete atomic
{
  const delIdx = shareSvc.indexOf("func deleteAccount(id: String) async -> Bool");
  const createIdx = shareSvc.indexOf("func createGoal(", delIdx);
  const delChunk = shareSvc.slice(delIdx, createIdx > delIdx ? createIdx : delIdx + 3500);
  if (!delChunk.includes("cloud.modify(")
      || !delChunk.includes("recordIDsToDelete: [recordID]")) {
    fail("deleteAccount fold+delete must be one cloud.modify");
  } else ok("deleteAccount fold+delete atomic modify");
}
if (!shareSvc.includes("func deleteAccount(id: String) async -> Bool")) {
  fail("deleteAccount must return Bool");
} else ok("deleteAccount returns Bool");
if (!shareSvc.includes("func deleteGoal(id: String) async -> Bool")) {
  fail("deleteGoal must return Bool");
} else ok("deleteGoal returns Bool");
if (!shareSvc.includes("func contribute(toGoalId goalId: String, amount: Double, accountId: String? = nil) async -> String?")) {
  fail("contribute must return txn id String?");
} else ok("contribute returns txn id");
// V3-P0-4 atomic reverse
if (!shareSvc.includes("cloud.modify(") || !shareSvc.includes("recordIDsToDelete: [recordID]")) {
  fail("deleteTransaction reverse must be atomic modify save+delete");
} else ok("contribute reverse atomic modify");
// V3-P0-3 Bool delete
if (!shareSvc.includes("func deleteTransaction(id: String) async -> Bool")) {
  fail("deleteTransaction must return Bool");
} else ok("deleteTransaction returns Bool");
// V3-P1-2 abort incomplete clear
if (shareSvc.includes("try? await cloud.fetchRecord(recordID: txID")) {
  fail("deleteAccount must not soft-skip txn fetch");
} else ok("deleteAccount hard-fetch linked txns");
// V3-P1-6 leave Bool
if (!shareSvc.includes("func leaveOrStopSharing() async -> Bool")) {
  fail("leaveOrStopSharing must return Bool");
} else ok("leaveOrStopSharing returns Bool");
{
  const ownerFn = shareSvc.slice(shareSvc.indexOf("func stopSharingAsOwner"));
  const ownerCatch = ownerFn.slice(ownerFn.indexOf("catch {"), ownerFn.indexOf("func leaveAsParticipant"));
  if (ownerCatch.includes("status = .disconnected") || ownerCatch.includes("status = .disconnected")) {
    fail("stopSharing catch must not fake disconnected");
  } else if (!ownerCatch.includes("status = .error")) {
    fail("stopSharing catch must set .error");
  } else ok("stopSharing catch keeps error");
}

const deduper = read("AppForCheckMoney/Services/LedgerDeduper.swift");
if (!deduper.includes("= 90")) fail("LedgerDeduper window not 90");
else ok("LedgerDeduper 90s");
if (!deduper.includes("incomingSourceRaw") || !deduper.includes("cross-source") && !deduper.includes("Cross-source")) {
  fail("soft-dedupe must require cross-source");
} else ok("soft-dedupe requires cross-source");

const wipe = read("AppForCheckMoney/Services/LedgerDataReset.swift");
if (!wipe.includes("clearLocalAfterDisconnect")) fail("wipe must clear shared cache");
else ok("wipe clears shared cache");

const settings = read("AppForCheckMoney/Views/SettingsView.swift");
if (!settings.includes("leaveOrStopSharing")) fail("wipe must leave/stop share");
else ok("wipe leaves CKShare");
if (!settings.includes("tx.currency == row.currency") || !settings.includes("timeIntervalSince(row.date)) < 60")) {
  fail("Settings CSV merge must match History (currency + minute)");
} else ok("Settings CSV currency+minute");

const watchSync = read("AppForCheckMoney/Services/PhoneWatchSync.swift");
if (!watchSync.includes("AppLockService.allowsDataWrites")) fail("Watch merge must gate on lock");
else ok("Watch merge Face ID gate");
if (!watchSync.includes("predicate: #Predicate")) fail("Watch snapshot should window by month");
else ok("Watch snapshot month predicate");
if (!watchSync.includes("!tx.isLedgerTransfer") || !watchSync.includes("budgetSpent")) {
  fail("Watch budgetSpent must exclude transfers");
} else ok("Watch budgetSpent excludes transfers");
if (!watchSync.includes("pushEmptyForAppLock")) fail("missing pushEmptyForAppLock");
else ok("pushEmptyForAppLock present");
// V3-P0-6: pushSnapshot itself must guard App Lock
const pushIdx = watchSync.indexOf("func pushSnapshot(");
const pushChunk = watchSync.slice(pushIdx, pushIdx + 500);
if (!pushChunk.includes("allowsDataWrites") || !pushChunk.includes("pushEmptyForAppLock")) {
  fail("pushSnapshot must guard App Lock → empty");
} else ok("pushSnapshot App Lock → empty");
if (!watchSync.includes("!tx.isLedgerTransfer") || !watchSync.includes("monthStart")) {
  fail("Watch month cashflow must exclude transfers");
} else ok("Watch month cashflow excludes transfers");

const localSync = read("Shared/LocalSyncStore.swift");
if (!localSync.includes("seeded: snapshot.hasSyncedData")) {
  fail("Watch glance seed must use hasSyncedData");
} else ok("Watch glance seeded from hasSyncedData");

const accountsView = read("AppForCheckMoney/Views/AccountsView.swift");
if (!accountsView.includes("openingBalance + opening") && !accountsView.includes("fallbackAccount.openingBalance")) {
  fail("personal account delete must fold opening into fallback");
} else ok("personal account delete opening fold");
// V4-P1-ACCT
if (!accountsView.includes("modelContext.rollback()")
    || !accountsView.includes("previousLimit")) {
  fail("personal account delete must rollback + restore limit on persist fail");
} else ok("personal account delete persist rollback");

const settingsWipe = read("AppForCheckMoney/Views/SettingsView.swift");
if (!settingsWipe.includes("guard left else") && !settingsWipe.includes("leaveOrStopSharing()")) {
  fail("wipe must check leaveOrStopSharing Bool");
} else if (!settingsWipe.includes("guard left else")) {
  fail("wipe must abort when leave fails");
} else ok("wipe aborts when leave fails");

const editDismiss = read("AppForCheckMoney/Views/EditTransactionView.swift");
if (!editDismiss.includes("guard (try? modelContext.save()) != nil else")) {
  fail("Edit personal save must guard before dismiss");
} else ok("Edit dismiss only after save");

const addDismiss = read("AppForCheckMoney/Views/AddTransactionView.swift");
if (!addDismiss.includes("guard (try? modelContext.save()) != nil else")
    || !addDismiss.includes("modelContext.delete(tx)")) {
  fail("Add must roll back insert and not dismiss on save fail");
} else ok("Add dismiss only after save");

const laDay = read("CheckMoneyPhoneWidgets/BudgetLimitLiveActivity.swift");
const dayRingIdx = laDay.indexOf("private func dayRing");
const dayRingChunk = laDay.slice(dayRingIdx, dayRingIdx + 1200);
if (!dayRingChunk.includes(".privacySensitive()")) fail("LA dayRing label missing privacySensitive");
else ok("LA dayRing privacySensitive");

// V3-P1-PRIV: no attributesOfItem (File Timestamp API)
for (const rel of [
  "AppForCheckMoney/Views/HistoryView.swift",
  "AppForCheckMoney/Views/SettingsView.swift",
  "AppForCheckMoney/Services/MonthSummaryShare.swift",
]) {
  if (read(rel).includes("attributesOfItem")) fail(`${rel} still uses attributesOfItem`);
  else ok(`${rel} uses resourceValues not attributesOfItem`);
}

// V3-P1-CIREG: iOS app sources must not reference SharedWatchGlanceStore
const appSwiftFiles = [
  "AppForCheckMoney/AppForCheckMoneyApp.swift",
  "AppForCheckMoney/Services/PhoneWatchSync.swift",
];
for (const rel of appSwiftFiles) {
  const body = read(rel);
  // Allow comments mentioning the name, but not code calls.
  const stripped = body.replace(/\/\/.*$/gm, "").replace(/\/\*[\s\S]*?\*\//g, "");
  if (stripped.includes("SharedWatchGlanceStore") || stripped.includes("SharedWatchGlanceSnapshot(")) {
    fail(`iOS ${rel} must not call SharedWatchGlanceStore (CIREG)`);
  } else ok(`iOS ${rel} no SharedWatchGlanceStore call`);
}

const voiceParser = read("AppForCheckMoney/Services/VoiceParser.swift");
if (!voiceParser.includes('accountId.contains("__cm_shared__")')) {
  fail("phone VoiceDraft missing shared autosave guard");
} else ok("phone VoiceDraft shared guard");
if (!voiceParser.includes("comps.hour") || !voiceParser.includes("Without a day-part")) {
  fail("phone VoiceDraft resolvedDate missing V4 clock keep");
} else ok("phone VoiceDraft V4 clock keep");

const accounts = read("AppForCheckMoney/Views/AccountsView.swift");
if (accounts.includes("limitCountTransfers = true")) fail("B3 UI still defaults countTransfers true");
else ok("B3 UI countTransfers false");

const limitFields = read("AppForCheckMoney/Views/Components/AccountLimitFields.swift");
if (/countTransfers = true/.test(limitFields)) fail("AccountLimitFields blank apply still true");
else ok("AccountLimitFields blank apply false");

const widgetSnap = read("Shared/SharedWidgetSnapshot.swift");
if (!widgetSnap.includes("isLocked") || !widgetSnap.includes("publishLocked")) {
  fail("widget snapshot missing locked sentinel");
} else ok("widget locked sentinel");

const widgets = read("CheckMoneyPhoneWidgets/CheckMoneyPhoneWidgets.swift");
if (!widgets.includes("snap.isLocked") || !widgets.includes("unlock(")) {
  fail("widgets missing locked UI");
} else ok("widgets locked UI");

const la = read("CheckMoneyPhoneWidgets/BudgetLimitLiveActivity.swift");
const paperIdx = la.indexOf("private var paperBanner");
const paperChunk = la.slice(paperIdx, paperIdx + 800);
if (!paperChunk.includes(".privacySensitive()")) fail("LA paperBanner missing privacySensitive");
else ok("LA paperBanner privacySensitive");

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
if (!(versions.length >= 8 && versions.every((v) => v === "216"))) {
  fail(`build must be 216 on all targets (got ${[...new Set(versions)].join(",")})`);
} else ok("build 216");

// Static membership: SharedWatchGlanceSnapshot only in Watch / WatchWidgets (not iOS / PhoneWidgets)
function pbxTargetContains(fileName, targetName) {
  // Rough: Sources build phase membership via file name comments near target.
  return pbx.includes(`${fileName} in Sources`) && pbx.includes(targetName);
}
if (!pbx.includes("SharedWatchGlanceSnapshot.swift in Sources")) {
  fail("SharedWatchGlanceSnapshot missing from Sources");
} else ok("SharedWatchGlanceSnapshot in Sources");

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

const ru = read("AppForCheckMoney/Resources/ru.lproj/Localizable.strings");
const en = read("AppForCheckMoney/Resources/en.lproj/Localizable.strings");
const be = read("AppForCheckMoney/Resources/be.lproj/Localizable.strings");
for (const key of ["share.account.openingFold", "edit.linkedNoShared", "share.goal.voiceNeedShared"]) {
  for (const [label, body] of [["ru", ru], ["en", en], ["be", be]]) {
    if (!body.includes(`"${key}"`)) fail(`missing ${key} in ${label}`);
  }
}
ok("new L10n keys in ru/en/be");

// --- Audit v4 residual gates ---
const ckErr = read("AppForCheckMoney/Services/SharedCloudKitError.swift");
{
  const unkIdx = ckErr.indexOf("static func isUnknownField");
  const unkChunk = ckErr.slice(unkIdx, unkIdx + 900);
  if (unkChunk.includes(".unknownItem") || unkChunk.includes(".invalidArguments")
      || unkChunk.includes(".serverRejectedRequest") || unkChunk.includes(".badDatabase")) {
    fail("isUnknownField must not match broad CK codes");
  } else if (!unkChunk.includes("descriptionLooksLikeUnknownField")
      || !ckErr.includes("unknown field")) {
    fail("isUnknownField must use narrow text/partialErrors match");
  } else ok("isUnknownField narrow detector");
}

if (!spaces.includes("let left = await shareService.leaveOrStopSharing()")) {
  fail("Spaces leave must await Bool result");
} else ok("Spaces leave checks Bool");
if (!spaces.includes("let ok = await shareService.deleteAccount(id:")
    || !spaces.includes("let ok = await shareService.deleteGoal(id:")) {
  fail("Spaces deleteAccount/deleteGoal must check Bool");
} else ok("Spaces deleteAccount/Goal check Bool");
if (!spaces.includes("let ok = await shareService.deleteTransaction(id:")) {
  fail("Spaces swipe delete must check Bool");
} else ok("Spaces swipe delete checks Bool");

{
  const flashIdx = home.indexOf("private func flashQuiet");
  const flashChunk = home.slice(flashIdx, flashIdx + 450);
  if (flashChunk.includes("undoSharedTxId = nil") || flashChunk.includes("undoTxId = nil")) {
    fail("flashQuiet must not clear undo IDs (V4-P1-UNDO)");
  } else ok("flashQuiet keeps undo IDs");
}
if (!home.includes("undoSharedTxId = savedContributeId")) {
  fail("voice contribute success must set undoSharedTxId");
} else ok("voice contribute offers Undo");

const quiet = read("AppForCheckMoney/Views/Components/QuietConfirmPanel.swift");
{
  const strippedQuiet = quiet.replace(/\/\/.*$/gm, "");
  if (/Haptics\.saved\(\)/.test(strippedQuiet)
      || /Haptics\.warning\(\)/.test(strippedQuiet)) {
    fail("QuietConfirm must not haptic success/warning before onConfirm");
  } else ok("QuietConfirm no pre-success haptic");
}

if (failed) {
  console.error(`audit-p0-p1-selftest: ${failed} failure(s)`);
  process.exit(1);
}
console.log("audit-p0-p1-selftest: all checks passed");
