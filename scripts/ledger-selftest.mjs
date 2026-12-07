#!/usr/bin/env node
/**
 * Pure-logic gate for AccountLedger / debt settle / goal progress.
 * Mirrors AppForCheckMoney/Services/AccountLedger.swift (static BYN rates).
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

function balance(account, txs) {
  const mine = txs.filter((tx) => {
    if (tx.accountId) return tx.accountId === account.id;
    return account.id === "account-cash-byn";
  });
  const signed = mine.reduce(
    (s, tx) => s + convert(tx.signed, tx.currency, account.currency),
    0
  );
  return round2(account.opening + signed);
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

// Debt settle (model-level)
function settle(debt, at = Date.now()) {
  return { ...debt, settledAt: at };
}
const debt = { person: "Ivan", amount: 20, settledAt: null };
const settled = settle(debt);
check("debt settle stamps date", Boolean(settled.settledAt));

function debtProgress(debt, txs) {
  const linked = txs.filter((tx) => tx.linkKind === "debt" && tx.linkId === debt.id);
  const paid = round2(
    linked.reduce((s, tx) => s + convert(Math.abs(tx.signed), tx.currency, debt.currency), 0)
  );
  const remaining = Math.max(0, round2(debt.amount - paid));
  const ratio = debt.amount > 0 ? Math.min(1, Math.max(0, paid / debt.amount)) : 0;
  return { paid, remaining, ratio };
}
const debtObj = { id: "debt-1", amount: 100, currency: "byn" };
const debtTxs = [
  { signed: -40, currency: "byn", linkKind: "debt", linkId: "debt-1" },
];
const dprog = debtProgress(debtObj, debtTxs);
check("debt partial progress 0.4", Math.abs(dprog.ratio - 0.4) < 0.001, `got ${dprog.ratio}`);
check("debt remaining 60", dprog.remaining === 60, `got ${dprog.remaining}`);

// Monthly account limit remaining (mirrors AccountLimitService.monthSpend)
function monthSpend(account, txs, countTransfers) {
  return round2(
    txs
      .filter((tx) => tx.signed < 0)
      .filter((tx) => (tx.accountId || "account-cash-byn") === account.id)
      .filter((tx) => (countTransfers ? true : !tx.linkKind))
      .reduce((s, tx) => s + convert(Math.abs(tx.signed), tx.currency, account.currency), 0)
  );
}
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

console.log("---");
console.log(`failed: ${failed}`);
process.exit(failed ? 1 : 0);
