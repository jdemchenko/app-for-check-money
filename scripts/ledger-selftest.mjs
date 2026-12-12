#!/usr/bin/env node
/**
 * Pure-logic gate for AccountLedger / debt settle / goal progress / piggy migration / undo.
 * Mirrors AppForCheckMoney/Services/AccountLedger.swift (+ AccountLimitService, AccountCatalog).
 */

const RATES = { byn: 1, usd: 3.25, eur: 3.55, rub: 0.036 };

function convert(amount, from, to) {
  if (from === to) return amount;
  const byn = amount * (RATES[from] ?? 1);
  return byn / (RATES[to] ?? 1);
}

function round2(n) {
  return Math.round(n * 100) / 100;
}

function signedTransactionSum(account, txs) {
  const mine = txs.filter((tx) => {
    if (tx.accountId) return tx.accountId === account.id;
    return account.id === "account-cash-byn";
  });
  return mine.reduce(
    (s, tx) => s + convert(tx.signed, tx.currency, account.currency),
    0
  );
}

function balance(account, txs) {
  return round2(account.opening + signedTransactionSum(account, txs));
}

/** Mirrors AccountLedger.openingBalanceForDesiredCurrent — adjust opening only. */
function openingBalanceForDesiredCurrent(desiredCurrent, signedSum) {
  return round2(round2(desiredCurrent) - round2(signedSum));
}

function applyDesiredCurrentBalance(account, txs, desiredCurrent) {
  const businessId = account.id;
  const signed = signedTransactionSum(account, txs);
  account.opening = openingBalanceForDesiredCurrent(desiredCurrent, signed);
  // Identity must survive balance edits (no delete/reinsert / id regen).
  if (account.id !== businessId) account.id = businessId;
  return account;
}

function totals(accounts, txs, display, includeInHomeOnly = false) {
  const lines = accounts
    .filter((a) => !a.archived)
    .filter((a) => (includeInHomeOnly ? a.includeInHome !== false : true))
    .map((a) => {
      const native = balance(a, txs);
      return {
        id: a.id,
        native,
        display: round2(convert(native, a.currency, display)),
      };
    });
  return {
    lines,
    total: round2(lines.reduce((s, l) => s + l.display, 0)),
  };
}

function goalProgress(goal, accounts, txs) {
  // Piggy: progress from linked History transfers, not account balance.
  const linked = txs.filter((tx) => tx.linkKind === "goal" && tx.linkId === goal.id);
  let current = linked.reduce((s, tx) => {
    const amt = convert(Math.abs(tx.signed), tx.currency, goal.currency);
    return s + (tx.signed < 0 ? amt : -amt);
  }, 0);
  current = Math.max(0, round2(current));
  const ratio = goal.target > 0 ? Math.min(1, Math.max(0, current / goal.target)) : 0;
  return { current, ratio };
}

function debtProgress(debt, txs) {
  const linked = txs.filter((tx) => tx.linkKind === "debt" && tx.linkId === debt.id);
  const paid = round2(
    linked.reduce((s, tx) => s + convert(Math.abs(tx.signed), tx.currency, debt.currency), 0)
  );
  const remaining = Math.max(0, round2(debt.amount - paid));
  const ratio = debt.amount > 0 ? Math.min(1, Math.max(0, paid / debt.amount)) : 0;
  return { paid, remaining, ratio };
}

function monthSpend(account, txs, countTransfers) {
  return round2(
    txs
      .filter((tx) => tx.signed < 0)
      .filter((tx) => (tx.accountId || "account-cash-byn") === account.id)
      .filter((tx) => (countTransfers ? true : !tx.linkKind))
      .reduce((s, tx) => s + convert(Math.abs(tx.signed), tx.currency, account.currency), 0)
  );
}

/** Mirrors AccountCatalog.primaryId */
function primaryId(accounts) {
  const live = accounts.filter((a) => !a.archived);
  const primary = live.find((a) => a.isPrimary);
  if (primary) return primary.id;
  const cash = live.find((a) => a.id === "account-cash-byn");
  if (cash) return cash.id;
  return live[0]?.id ?? "account-cash-byn";
}

/** Resolve voice account: named id wins; else primary. */
function resolveVoiceAccountId(namedId, accounts) {
  if (namedId && accounts.some((a) => a.id === namedId && !a.archived)) return namedId;
  return primaryId(accounts);
}

/**
 * Legacy goal progress = account balance. Seed top-up + opening bump so
 * progress and net balance do not jump (mirrors AccountLedger.planGoalPiggyMigration).
 */
function planGoalPiggyMigration(goals, accounts, txs) {
  const seeds = [];
  const openingDeltas = {};
  let synthetic = [...txs];
  for (const goal of goals) {
    if (synthetic.some((tx) => tx.linkKind === "goal" && tx.linkId === goal.id)) continue;
    const account = accounts.find((a) => a.id === goal.accountId);
    if (!account) continue;
    const bumpedOpening = account.opening + (openingDeltas[account.id] ?? 0);
    const signed = synthetic
      .filter((tx) => (tx.accountId || "account-cash-byn") === account.id)
      .reduce((s, tx) => s + convert(tx.signed, tx.currency, account.currency), 0);
    const native = round2(bumpedOpening + signed);
    const seed = round2(convert(Math.max(0, native), account.currency, goal.currency));
    if (seed <= 0.009) continue;
    const bump = round2(convert(seed, goal.currency, account.currency));
    openingDeltas[account.id] = (openingDeltas[account.id] ?? 0) + bump;
    seeds.push({ goalId: goal.id, accountId: account.id, seedAmount: seed, openingBump: bump });
    synthetic.push({
      accountId: account.id,
      currency: goal.currency,
      signed: -seed,
      linkKind: "goal",
      linkId: goal.id,
    });
  }
  return seeds;
}

function applyGoalPiggyMigration(seeds, accounts, txs) {
  const nextAccounts = accounts.map((a) => ({ ...a }));
  const nextTxs = [...txs];
  for (const seed of seeds) {
    const account = nextAccounts.find((a) => a.id === seed.accountId);
    if (!account) continue;
    account.opening = round2(account.opening + seed.openingBump);
    nextTxs.push({
      accountId: seed.accountId,
      currency: "byn",
      signed: -seed.seedAmount,
      linkKind: "goal",
      linkId: seed.goalId,
    });
  }
  return { accounts: nextAccounts, txs: nextTxs };
}

let failed = 0;
function check(name, cond, detail = "") {
  if (!cond) {
    failed += 1;
    console.log(`FAIL  ${name}${detail ? " — " + detail : ""}`);
  } else {
    console.log(`PASS  ${name}`);
  }
}

const cash = {
  id: "account-cash-byn",
  currency: "byn",
  opening: 100,
  archived: false,
  includeInHome: true,
  isPrimary: true,
};
const usdCard = {
  id: "account-usd",
  currency: "usd",
  opening: 50,
  archived: false,
  includeInHome: true,
  isPrimary: false,
};
const rentOffHome = {
  id: "account-rent",
  currency: "byn",
  opening: 500,
  archived: false,
  includeInHome: false,
  isPrimary: false,
};

const txs = [
  { accountId: "account-cash-byn", currency: "byn", signed: -15 },
  { accountId: "account-cash-byn", currency: "byn", signed: 40 },
  { accountId: "", currency: "byn", signed: -10 }, // legacy → cash
  { accountId: "account-usd", currency: "usd", signed: -5 },
];

const cashBal = balance(cash, txs);
check("cash balance opening+txs", cashBal === 115, `got ${cashBal}`);

const usdBal = balance(usdCard, txs);
check("usd card balance", usdBal === 45, `got ${usdBal}`);

const tot = totals([cash, usdCard], txs, "byn");
const expectedUsdInByn = round2(45 * 3.25);
check(
  "FX total BYN",
  tot.total === round2(115 + expectedUsdInByn),
  `got ${tot.total} expected ${round2(115 + expectedUsdInByn)}`
);

const homeTot = totals([cash, usdCard, rentOffHome], txs, "byn", true);
check(
  "Home total skips includeInHome=false",
  homeTot.total === round2(115 + expectedUsdInByn),
  `got ${homeTot.total}`
);
const allTot = totals([cash, usdCard, rentOffHome], txs, "byn", false);
check(
  "All-accounts total includes off-Home",
  allTot.total === round2(115 + expectedUsdInByn + 500),
  `got ${allTot.total}`
);

const goal = { id: "goal-vacation", accountId: "account-cash-byn", currency: "byn", target: 230 };
const goalTxs = [
  { accountId: "account-cash-byn", currency: "byn", signed: -115, linkKind: "goal", linkId: "goal-vacation" },
];
const prog = goalProgress(goal, [cash, usdCard], goalTxs);
check("goal piggy progress 0.5", Math.abs(prog.ratio - 0.5) < 0.001, `got ${prog.ratio}`);
const emptyProg = goalProgress(goal, [cash, usdCard], []);
check("goal piggy starts at 0", emptyProg.current === 0 && emptyProg.ratio === 0);

// Goal top-up moves money off the source account
const beforeTopUp = balance(cash, []);
const afterTopUpTxs = [
  { accountId: "account-cash-byn", currency: "byn", signed: -40, linkKind: "goal", linkId: "goal-vacation" },
];
const afterTopUpBal = balance(cash, afterTopUpTxs);
const afterTopUpProg = goalProgress(goal, [cash], afterTopUpTxs);
check("goal top-up debits account", afterTopUpBal === round2(beforeTopUp - 40), `got ${afterTopUpBal}`);
check("goal top-up raises piggy", afterTopUpProg.current === 40, `got ${afterTopUpProg.current}`);

// Undo = delete linked History row
const undoneProg = goalProgress(goal, [cash], []);
const undoneBal = balance(cash, []);
check("goal undo clears piggy", undoneProg.current === 0);
check("goal undo restores account", undoneBal === beforeTopUp);

// Edit amount on linked row
const editedTxs = [
  { accountId: "account-cash-byn", currency: "byn", signed: -25, linkKind: "goal", linkId: "goal-vacation" },
];
const editedProg = goalProgress(goal, [cash], editedTxs);
const editedBal = balance(cash, editedTxs);
check("goal edit amount updates piggy", editedProg.current === 25, `got ${editedProg.current}`);
check("goal edit amount updates account", editedBal === round2(beforeTopUp - 25), `got ${editedBal}`);

// Debt settle (model-level)
function settle(debt, at = Date.now()) {
  return { ...debt, settledAt: at };
}
const debt = { person: "Ivan", amount: 20, settledAt: null };
const settled = settle(debt);
check("debt settle stamps date", Boolean(settled.settledAt));

const debtObj = { id: "debt-1", amount: 100, currency: "byn", direction: "iOwe" };
const debtTxs = [
  { signed: -40, currency: "byn", linkKind: "debt", linkId: "debt-1", accountId: "account-cash-byn" },
];
const dprog = debtProgress(debtObj, debtTxs);
check("debt partial progress 0.4", Math.abs(dprog.ratio - 0.4) < 0.001, `got ${dprog.ratio}`);
check("debt remaining 60", dprog.remaining === 60, `got ${dprog.remaining}`);

const debtBalBefore = balance(cash, []);
const debtBalAfter = balance(cash, debtTxs);
check("debt iOwe settle debits account", debtBalAfter === round2(debtBalBefore - 40), `got ${debtBalAfter}`);

const owedDebt = { id: "debt-2", amount: 50, currency: "byn", direction: "owedToMe" };
const owedTxs = [
  { signed: 20, currency: "byn", linkKind: "debt", linkId: "debt-2", accountId: "account-cash-byn" },
];
const owedProg = debtProgress(owedDebt, owedTxs);
const owedBal = balance(cash, owedTxs);
check("debt owedToMe progress", owedProg.paid === 20 && owedProg.remaining === 30);
check("debt owedToMe credits account", owedBal === round2(debtBalBefore + 20), `got ${owedBal}`);

// Undo debt settle
const debtUndone = debtProgress(debtObj, []);
check("debt undo clears progress", debtUndone.paid === 0 && debtUndone.remaining === 100);

const limitTxs = [
  { accountId: "account-cash-byn", currency: "byn", signed: -50, linkKind: "" },
  { accountId: "account-cash-byn", currency: "byn", signed: -30, linkKind: "goal" },
];
const spentAll = monthSpend(cash, limitTxs, true);
const spentNoTransfer = monthSpend(cash, limitTxs, false);
check("limit spend counts transfers", spentAll === 80, `got ${spentAll}`);
check("limit spend skips goal transfers", spentNoTransfer === 50, `got ${spentNoTransfer}`);
const remaining = round2(200 - spentNoTransfer);
check("limit remaining threshold hit", remaining <= 200 && remaining === 150, `got ${remaining}`);

/** Mirrors AccountLimitService.pendingNoticeKinds (threshold / reached / exceeded). */
function prefsSignature(prefs) {
  return `${prefs.amount.toFixed(2)}|${prefs.alertThreshold.toFixed(2)}|${prefs.countTransfers === false ? 0 : 1}|${prefs.alertsEnabled === false ? 0 : 1}`;
}

/** Mirrors AccountLedger.makeAccountTransfer FX pair. */
function makeAccountTransfer(amount, fromCur, toCur) {
  const rounded = round2(amount);
  return {
    from: { signed: -rounded, currency: fromCur, linkKind: "transfer" },
    to: { signed: round2(convert(rounded, fromCur, toCur)), currency: toCur, linkKind: "transfer" },
  };
}
function pendingNoticeKinds(snap, prefs, fireState, monthKey) {
  const signature = prefsSignature(prefs);
  let state = fireState;
  if (!state || state.monthKey !== monthKey || state.prefsSignature !== signature) {
    state = {
      monthKey,
      prefsSignature: signature,
      thresholdFired: false,
      reachedFired: false,
      exceededFired: false,
    };
  }
  const kinds = [];
  const next = { ...state };
  if (snap.remaining <= snap.threshold && snap.limit > 0 && !next.thresholdFired) {
    kinds.push("threshold");
    next.thresholdFired = true;
  }
  if (snap.spent >= snap.limit && snap.limit > 0 && !next.reachedFired) {
    kinds.push("reached");
    next.reachedFired = true;
  }
  if (snap.spent > snap.limit && snap.limit > 0 && !next.exceededFired) {
    kinds.push("exceeded");
    next.exceededFired = true;
  }
  return { kinds, next };
}

// Ivan case: limit 300$, threshold 50$, spent 260$ → remaining 40 → threshold notice
const ivanSnap = { limit: 300, spent: 260, remaining: 40, threshold: 50 };
const ivanPrefs = { amount: 300, alertThreshold: 50 };
const ivanFirst = pendingNoticeKinds(ivanSnap, ivanPrefs, null, "2026-12");
check(
  "limit threshold crossing fires",
  ivanFirst.kinds.length === 1 && ivanFirst.kinds[0] === "threshold",
  `got ${JSON.stringify(ivanFirst.kinds)}`
);
const ivanDedupe = pendingNoticeKinds(ivanSnap, ivanPrefs, ivanFirst.next, "2026-12");
check("limit threshold dedupe same month", ivanDedupe.kinds.length === 0);

// Phone report: limit 300, spent 270, remaining 30, threshold 50 → threshold
const aptSnap = { limit: 300, spent: 270, remaining: 30, threshold: 50 };
const aptFirst = pendingNoticeKinds(aptSnap, ivanPrefs, null, "2026-12");
check(
  "limit remaining 30 of 300 with threshold 50 fires threshold",
  aptFirst.kinds.length === 1 && aptFirst.kinds[0] === "threshold",
  `got ${JSON.stringify(aptFirst.kinds)}`
);

// Legacy/old-scheme fired flag with mismatched signature must re-arm (migrate/edit)
const legacySticky = {
  monthKey: "2026-12",
  prefsSignature: "300.00|200.00", // old default threshold scheme
  thresholdFired: true,
  reachedFired: false,
  exceededFired: false,
};
const afterLegacy = pendingNoticeKinds(aptSnap, ivanPrefs, legacySticky, "2026-12");
check(
  "limit legacy fired flag resets when prefs signature changes",
  afterLegacy.kinds.includes("threshold") && afterLegacy.next.thresholdFired === true,
  `got ${JSON.stringify(afterLegacy.kinds)} sig=${afterLegacy.next.prefsSignature}`
);

// Exactly at limit → threshold + reached (not exceeded)
const atLimitSnap = { limit: 300, spent: 300, remaining: 0, threshold: 50 };
const atLimitFirst = pendingNoticeKinds(atLimitSnap, ivanPrefs, null, "2026-12");
check(
  "limit reached fires threshold+reached",
  atLimitFirst.kinds.includes("threshold") &&
    atLimitFirst.kinds.includes("reached") &&
    !atLimitFirst.kinds.includes("exceeded"),
  `got ${JSON.stringify(atLimitFirst.kinds)}`
);

// Already exceeded on save/launch → all three levels once
const overSnap = { limit: 300, spent: 310, remaining: 0, threshold: 50 };
const overFirst = pendingNoticeKinds(overSnap, ivanPrefs, null, "2026-12");
check(
  "limit already-over fires threshold+reached+exceeded",
  overFirst.kinds.includes("threshold") &&
    overFirst.kinds.includes("reached") &&
    overFirst.kinds.includes("exceeded"),
  `got ${JSON.stringify(overFirst.kinds)}`
);
const overDedupe = pendingNoticeKinds(overSnap, ivanPrefs, overFirst.next, "2026-12");
check("limit exceeded dedupe", overDedupe.kinds.length === 0);

// Escalation: threshold already fired, then spend jumps over limit
const afterThreshold = pendingNoticeKinds(
  overSnap,
  ivanPrefs,
  { ...ivanFirst.next, reachedFired: false, exceededFired: false },
  "2026-12"
);
check(
  "limit escalation after threshold fires reached+exceeded only",
  !afterThreshold.kinds.includes("threshold") &&
    afterThreshold.kinds.includes("reached") &&
    afterThreshold.kinds.includes("exceeded"),
  `got ${JSON.stringify(afterThreshold.kinds)}`
);

// Wrong account spend must not affect this account's snapshot inputs (gate uses snap.spent)
const otherAccountSnap = { limit: 300, spent: 0, remaining: 300, threshold: 50 };
const otherPending = pendingNoticeKinds(otherAccountSnap, ivanPrefs, null, "2026-12");
check("limit other-account spend does not fire", otherPending.kinds.length === 0);

// Month reset
const nextMonth = pendingNoticeKinds(ivanSnap, ivanPrefs, ivanFirst.next, "2027-01");
check(
  "limit month reset refires threshold",
  nextMonth.kinds.includes("threshold"),
  `got ${JSON.stringify(nextMonth.kinds)}`
);

// Edit limit/threshold resets fire state via signature
const editedPrefs = { amount: 300, alertThreshold: 80 };
const afterEdit = pendingNoticeKinds(ivanSnap, editedPrefs, ivanFirst.next, "2026-12");
check(
  "limit edit resets fire flags",
  afterEdit.kinds.includes("threshold"),
  `got ${JSON.stringify(afterEdit.kinds)}`
);

// FX: USD spend against USD account limit (spent already in account currency)
const usdSpend = monthSpend(
  usdCard,
  [{ accountId: "account-usd", currency: "usd", signed: -260 }],
  true
);
check("limit spend FX same-currency USD", usdSpend === 260, `got ${usdSpend}`);
const usdFromByn = monthSpend(
  usdCard,
  [{ accountId: "account-usd", currency: "byn", signed: -325 }], // 325 BYN ≈ 100 USD at 3.25
  true
);
check("limit spend FX converts into account currency", usdFromByn === 100, `got ${usdFromByn}`);

// Primary / voice account resolution
check("primary resolves isPrimary", primaryId([cash, usdCard, rentOffHome]) === "account-cash-byn");
const noFlag = [
  { ...cash, isPrimary: false },
  { ...usdCard, isPrimary: false },
];
check("primary falls back to cash BYN", primaryId(noFlag) === "account-cash-byn");
check(
  "voice named account wins",
  resolveVoiceAccountId("account-rent", [cash, usdCard, rentOffHome]) === "account-rent"
);
check(
  "voice unnamed uses primary",
  resolveVoiceAccountId(null, [cash, usdCard, rentOffHome]) === "account-cash-byn"
);
check(
  "voice named account does not require primary change",
  primaryId([cash, usdCard, rentOffHome]) === "account-cash-byn" &&
    resolveVoiceAccountId("account-usd", [cash, usdCard, rentOffHome]) === "account-usd"
);

// Legacy goal → piggy migration (no jump)
const legacyAccount = {
  id: "account-cash-byn",
  currency: "byn",
  opening: 200,
  archived: false,
  includeInHome: true,
  isPrimary: true,
};
const legacyGoal = {
  id: "goal-legacy",
  accountId: "account-cash-byn",
  currency: "byn",
  target: 500,
};
const legacyTxs = [{ accountId: "account-cash-byn", currency: "byn", signed: -50 }];
const legacyBalance = balance(legacyAccount, legacyTxs); // 150
const oldProgressCurrent = legacyBalance; // old model
const seeds = planGoalPiggyMigration([legacyGoal], [legacyAccount], legacyTxs);
check("migration plans one seed", seeds.length === 1 && seeds[0].seedAmount === 150, `got ${JSON.stringify(seeds)}`);
const migrated = applyGoalPiggyMigration(seeds, [legacyAccount], legacyTxs);
const newBal = balance(migrated.accounts[0], migrated.txs);
const newProg = goalProgress(legacyGoal, migrated.accounts, migrated.txs);
check("migration keeps account balance", newBal === legacyBalance, `got ${newBal}`);
check("migration keeps goal progress current", newProg.current === oldProgressCurrent, `got ${newProg.current}`);
check(
  "Home total unchanged after migration",
  totals(migrated.accounts, migrated.txs, "byn", true).total ===
    totals([legacyAccount], legacyTxs, "byn", true).total
);

// Already-linked goal is skipped
const linkedSeeds = planGoalPiggyMigration(
  [legacyGoal],
  [legacyAccount],
  [
    ...legacyTxs,
    { accountId: "account-cash-byn", currency: "byn", signed: -10, linkKind: "goal", linkId: "goal-legacy" },
  ]
);
check("migration skips goals with links", linkedSeeds.length === 0);

// Piggy not in Home: money already left the account via top-up expense
const homeBeforePiggy = totals([cash], [], "byn", true).total;
const piggyOnlyTxs = [
  { accountId: "account-cash-byn", currency: "byn", signed: -30, linkKind: "goal", linkId: "goal-vacation" },
];
const homeAfterPiggy = totals([cash], piggyOnlyTxs, "byn", true).total;
check(
  "piggy funds leave Home total",
  homeAfterPiggy === round2(homeBeforePiggy - 30),
  `got ${homeAfterPiggy}`
);

// Edit current balance via opening adjust — account identity preserved
const editAcc = {
  id: "account-edit-1",
  currency: "byn",
  opening: 100,
  archived: false,
  includeInHome: true,
  isPrimary: true,
};
const editTxs = [{ accountId: "account-edit-1", currency: "byn", signed: -25 }];
check("pre-edit balance", balance(editAcc, editTxs) === 75);
const beforeId = editAcc.id;
applyDesiredCurrentBalance(editAcc, editTxs, 200);
check("edit balance keeps business id", editAcc.id === beforeId);
check("edit balance opening adjusted", editAcc.opening === 225, `got ${editAcc.opening}`);
check("edit balance current applied", balance(editAcc, editTxs) === 200, `got ${balance(editAcc, editTxs)}`);
check(
  "openingForDesired pure",
  openingBalanceForDesiredCurrent(200, -40) === 240
);

// Account↔account transfer: debit source, credit destination, skip from limit when countTransfers=false
const transferPair = makeAccountTransfer(30, "byn", "byn");
check("transfer pair same-currency amounts", transferPair.from.signed === -30 && transferPair.to.signed === 30);
const afterTransferTxs = [
  { accountId: "account-cash-byn", currency: "byn", signed: -30, linkKind: "transfer" },
  { accountId: "account-usd", currency: "byn", signed: 30, linkKind: "transfer" },
];
const cashAfterTransfer = balance(cash, afterTransferTxs);
const usdAfterTransferNative = balance(
  { ...usdCard, opening: 0 },
  [{ accountId: "account-usd", currency: "byn", signed: 30, linkKind: "transfer" }]
);
check("transfer debits source", cashAfterTransfer === 70, `got ${cashAfterTransfer}`);
check(
  "transfer credits destination via FX into USD books",
  Math.abs(usdAfterTransferNative - round2(convert(30, "byn", "usd"))) < 0.001,
  `got ${usdAfterTransferNative}`
);
const transferSpendCounted = monthSpend(cash, afterTransferTxs, true);
const transferSpendSkipped = monthSpend(cash, afterTransferTxs, false);
check("limit can count transfer spend", transferSpendCounted === 30, `got ${transferSpendCounted}`);
check("limit can skip transfer spend", transferSpendSkipped === 0, `got ${transferSpendSkipped}`);

// Threshold clamp: alertThreshold cannot exceed amount
function clampThreshold(amount, threshold) {
  return amount > 0 ? Math.min(Math.max(0, threshold), amount) : Math.max(0, threshold);
}
check("threshold clamp to limit", clampThreshold(100, 200) === 100);
check("threshold keeps lower value", clampThreshold(300, 50) === 50);

// Desired balance after currency change: convert shown total old→new
const shownByn = 900;
const desiredUsd = round2(convert(shownByn, "byn", "usd"));
check("currency-change converts desired total", desiredUsd === round2(900 / 3.25), `got ${desiredUsd}`);

console.log("---");
console.log(`failed: ${failed}`);
process.exit(failed ? 1 : 0);
