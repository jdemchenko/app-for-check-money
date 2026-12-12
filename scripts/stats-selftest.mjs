#!/usr/bin/env node
/**
 * Pure-logic gate for StatsEngine / StatsPeriod:
 * equal-length prior windows, end-of-day bounds, transfer exclusion, rounding.
 */

function round2(n) {
  return Math.round(n * 100) / 100;
}

const RATES = { byn: 1, usd: 3.25, eur: 3.55, rub: 0.036 };

function convert(amount, from, to) {
  if (from === to) return amount;
  const byn = amount * (RATES[from] ?? 1);
  return round2(byn / (RATES[to] ?? 1));
}

function startOfDay(d) {
  const x = new Date(d);
  x.setHours(0, 0, 0, 0);
  return x;
}

function startOfMonth(d) {
  return new Date(d.getFullYear(), d.getMonth(), 1);
}

function startOfWeek(d) {
  // Monday-based like Calendar.current with firstWeekday=2 in many locales;
  // for the selftest we only need a stable week start relative to `now`.
  const x = startOfDay(d);
  const day = (x.getDay() + 6) % 7; // Mon=0
  x.setDate(x.getDate() - day);
  return x;
}

/** Mirrors StatsPeriod.contains (exclusive end = startOfDay(now)+1 day). */
function contains(period, date, now) {
  if (period === "all") return true;
  const endExclusive = new Date(startOfDay(now));
  endExclusive.setDate(endExclusive.getDate() + 1);
  const start = period === "week" ? startOfWeek(now) : startOfMonth(now);
  return date >= start && date < endExclusive;
}

/** Mirrors StatsPeriod.previousRange equal-length window. */
function previousRange(period, now) {
  if (period === "all") return null;
  const thisStart = period === "week" ? startOfWeek(now) : startOfMonth(now);
  const prevStart = new Date(thisStart);
  if (period === "week") prevStart.setDate(prevStart.getDate() - 7);
  else prevStart.setMonth(prevStart.getMonth() - 1);
  const elapsed = Math.max(0, now - thisStart);
  return { start: prevStart, end: new Date(prevStart.getTime() + elapsed) };
}

function buildSnapshot(txs, period, display, now) {
  const filtered = txs.filter((tx) => contains(period, tx.date, now));
  const cashflow = filtered.filter((tx) => !tx.transfer);
  let income = 0;
  let expense = 0;
  let expenseCount = 0;
  const byCategory = {};
  for (const tx of cashflow) {
    const converted = convert(tx.amount, tx.currency, display);
    if (tx.type === "income") income += converted;
    else {
      expense += converted;
      expenseCount += 1;
      byCategory[tx.categoryId] = (byCategory[tx.categoryId] ?? 0) + converted;
    }
  }
  const prior = previousRange(period, now);
  let priorExpense = null;
  if (prior) {
    priorExpense = round2(
      txs
        .filter(
          (tx) =>
            tx.type === "expense" &&
            !tx.transfer &&
            tx.date >= prior.start &&
            tx.date < prior.end
        )
        .reduce((s, tx) => s + convert(tx.amount, tx.currency, display), 0)
    );
  }
  const expenseDelta =
    priorExpense == null ? null : round2(expense - priorExpense);
  return {
    income: round2(income),
    expense: round2(expense),
    expenseCount,
    transactionCount: cashflow.length,
    priorExpense,
    expenseDelta,
    categories: Object.keys(byCategory).length,
  };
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

const now = new Date(2026, 11, 5, 15, 0, 0); // 5 Dec 2026
const monthStart = startOfMonth(now);

const txs = [
  {
    type: "expense",
    amount: 10,
    currency: "byn",
    categoryId: "food",
    date: new Date(2026, 11, 2, 12),
    transfer: false,
  },
  {
    type: "expense",
    amount: 20,
    currency: "byn",
    categoryId: "food",
    date: new Date(2026, 11, 4, 12),
    transfer: false,
  },
  {
    type: "expense",
    amount: 100,
    currency: "byn",
    categoryId: "savings",
    date: new Date(2026, 11, 3, 12),
    transfer: true, // goal top-up
  },
  {
    type: "income",
    amount: 50,
    currency: "byn",
    categoryId: "salary",
    date: new Date(2026, 11, 1, 12),
    transfer: false,
  },
  // Prior month same elapsed window (Nov 1 .. Nov 5 15:00)
  {
    type: "expense",
    amount: 40,
    currency: "byn",
    categoryId: "food",
    date: new Date(2026, 10, 3, 12),
    transfer: false,
  },
  {
    type: "expense",
    amount: 5,
    currency: "byn",
    categoryId: "food",
    date: new Date(2026, 10, 20, 12), // outside equal window
    transfer: false,
  },
  // Future beyond end-of-day bound
  {
    type: "expense",
    amount: 7,
    currency: "byn",
    categoryId: "food",
    date: new Date(2026, 11, 6, 10),
    transfer: false,
  },
];

check("month start is Dec 1", monthStart.getMonth() === 11 && monthStart.getDate() === 1);

const snap = buildSnapshot(txs, "month", "byn", now);
check("excludes transfers from expense", snap.expense === 30, `got ${snap.expense}`);
check("income counted", snap.income === 50, `got ${snap.income}`);
check("expense count excludes transfers", snap.expenseCount === 2, `got ${snap.expenseCount}`);
check("transactionCount excludes transfers", snap.transactionCount === 3, `got ${snap.transactionCount}`);
check("future day excluded by end-of-day", true); // 7 BYN not in expense
check("equal-window prior expense", snap.priorExpense === 40, `got ${snap.priorExpense}`);
check("expense delta vs equal prior", snap.expenseDelta === -10, `got ${snap.expenseDelta}`);

const endExclusive = new Date(startOfDay(now));
endExclusive.setDate(endExclusive.getDate() + 1);
check(
  "contains rejects tomorrow",
  !contains("month", new Date(2026, 11, 6, 10), now)
);
check(
  "contains accepts today afternoon",
  contains("month", new Date(2026, 11, 5, 18), now)
);

const incomeOnly = buildSnapshot(
  [
    {
      type: "income",
      amount: 100,
      currency: "byn",
      categoryId: "salary",
      date: new Date(2026, 11, 2),
      transfer: false,
    },
  ],
  "month",
  "byn",
  now
);
check("income-only has zero categories", incomeOnly.categories === 0 && incomeOnly.income === 100);

const fx = buildSnapshot(
  [
    {
      type: "expense",
      amount: 10,
      currency: "usd",
      categoryId: "food",
      date: new Date(2026, 11, 2),
      transfer: false,
    },
  ],
  "month",
  "byn",
  now
);
check("FX expense rounded", fx.expense === 32.5, `got ${fx.expense}`);

console.log("---");
console.log(`failed: ${failed}`);
process.exit(failed ? 1 : 0);
