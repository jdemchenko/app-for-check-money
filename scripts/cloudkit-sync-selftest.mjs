#!/usr/bin/env node
/**
 * Pure-logic gate for CloudKit sync helpers (no Xcode).
 * Mirrors LedgerDeduper.recurringTransactionId + soft-dedupe policy
 * and InitialBalanceStore eligibility when opening balance already synced.
 */

function recurringTransactionId(ruleId, fireEpochSeconds) {
  return `recurring-${ruleId}-${fireEpochSeconds}`;
}

function normalizeNote(raw) {
  return String(raw || "")
    .toLowerCase()
    .replace(/\s+/g, " ")
    .trim();
}

/** Keep earliest; prefer applePay over voice when colliding in window. */
function softMergePayments(rows, windowSeconds = 300, now = 0) {
  const cutoff = now - windowSeconds;
  const recent = rows
    .filter((r) => r.date >= cutoff && r.type === "expense")
    .sort((a, b) => a.createdAt - b.createdAt);
  const survivors = [];
  let removed = 0;
  for (const tx of recent) {
    if (tx.source !== "applePay" && tx.source !== "voice") {
      survivors.push(tx);
      continue;
    }
    const note = normalizeNote(tx.note);
    const idx = survivors.findIndex((existing) => {
      if (existing.source !== "applePay" && existing.source !== "voice") return false;
      return (
        Math.abs(existing.amount - tx.amount) < 0.005 &&
        existing.currency === tx.currency &&
        normalizeNote(existing.note) === note
      );
    });
    if (idx >= 0) {
      const match = survivors[idx];
      if (match.source === "voice" && tx.source === "applePay") {
        survivors[idx] = tx;
      }
      removed += 1;
    } else {
      survivors.push(tx);
    }
  }
  return { survivors, removed };
}

function mergeByBusinessId(rows) {
  const buckets = new Map();
  for (const row of rows) {
    if (!row.id) continue;
    if (!buckets.has(row.id)) buckets.set(row.id, []);
    buckets.get(row.id).push(row);
  }
  let removed = 0;
  const kept = [];
  for (const group of buckets.values()) {
    group.sort((a, b) => a.createdAt - b.createdAt);
    kept.push(group[0]);
    removed += group.length - 1;
  }
  return { kept, removed };
}

function shouldOfferInitialBalance({
  shown,
  onboardingDone,
  needsAccountGate,
  transactionCount,
  openingBalances,
}) {
  if (!onboardingDone || needsAccountGate) return false;
  if (shown) return false;
  if (transactionCount > 0) return false;
  if (openingBalances.some((v) => Math.abs(v) > 0.00005)) return false;
  return true;
}

let failed = 0;
function assert( cond, msg) {
  if (!cond) {
    console.error("FAIL:", msg);
    failed += 1;
  } else {
    console.log("ok:", msg);
  }
}

const idA = recurringTransactionId("rule-1", 1_700_000_000);
const idB = recurringTransactionId("rule-1", 1_700_000_000);
assert(idA === idB, "recurring id deterministic across devices");
assert(
  recurringTransactionId("rule-1", 1_700_000_060) !== idA,
  "recurring id changes with fire date"
);

const mergedCats = mergeByBusinessId([
  { id: "food", createdAt: 1, name: "a" },
  { id: "food", createdAt: 2, name: "b" },
  { id: "taxi", createdAt: 3, name: "c" },
]);
assert(mergedCats.removed === 1, "category duplicate removed");
assert(mergedCats.kept.length === 2, "one survivor per business id");
assert(mergedCats.kept[0].createdAt === 1, "keep earliest seed writer");

const soft = softMergePayments(
  [
    {
      amount: 12.5,
      currency: "byn",
      note: "Coffee",
      source: "voice",
      type: "expense",
      date: 100,
      createdAt: 100,
    },
    {
      amount: 12.5,
      currency: "byn",
      note: "coffee",
      source: "applePay",
      type: "expense",
      date: 120,
      createdAt: 120,
    },
  ],
  300,
  200
);
assert(soft.removed === 1, "voice+applePay soft-deduped");
assert(soft.survivors[0].source === "applePay", "prefer applePay survivor");

assert(
  shouldOfferInitialBalance({
    shown: false,
    onboardingDone: true,
    needsAccountGate: false,
    transactionCount: 0,
    openingBalances: [0],
  }) === true,
  "offer opening on empty device"
);
assert(
  shouldOfferInitialBalance({
    shown: false,
    onboardingDone: true,
    needsAccountGate: false,
    transactionCount: 0,
    openingBalances: [50],
  }) === false,
  "suppress opening when synced openingBalance present"
);

if (failed) {
  console.error(`\n${failed} failure(s)`);
  process.exit(1);
}
console.log("\ncloudkit-sync-selftest: PASS");
