#!/usr/bin/env node
/**
 * Pure-logic gate for CloudKit sync helpers (no Xcode).
 * Mirrors LedgerDeduper.recurringTransactionId + soft-dedupe policy,
 * KVS timestamp merge rules, and InitialBalanceStore eligibility.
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

function resolvedAccountId(raw) {
  return raw && String(raw).length ? String(raw) : "account-cash-byn";
}

function isSoftPaymentDuplicate(existing, { amount, currency, accountId, noteNorm }) {
  if (existing.source !== "applePay" && existing.source !== "voice") return false;
  const existingNote = normalizeNote(existing.note);
  if (!existingNote || existingNote !== noteNorm) return false;
  return (
    Math.abs(existing.amount - amount) < 0.005 &&
    existing.currency === currency &&
    resolvedAccountId(existing.accountId) === accountId
  );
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
    if (!note) {
      survivors.push(tx);
      continue;
    }
    const accountId = resolvedAccountId(tx.accountId);
    const idx = survivors.findIndex((existing) =>
      isSoftPaymentDuplicate(existing, {
        amount: tx.amount,
        currency: tx.currency,
        accountId,
        noteNorm: note,
      })
    );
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

/** Remote wins when remoteTs >= localTs; never push defaults over existing remote. */
function shouldApplyRemote({ remoteExists, remoteTs, localTs }) {
  if (!remoteExists) return false;
  return remoteTs >= localTs;
}

function shouldPushLocal({
  remoteExists,
  remoteTs,
  localTs,
  receivedInitialSync,
  isUserEdit,
}) {
  if (!isUserEdit && !receivedInitialSync && remoteExists) return false;
  if (remoteExists && remoteTs > localTs) return false;
  if (!remoteExists && !isUserEdit && !receivedInitialSync) return false;
  return isUserEdit || (receivedInitialSync && !remoteExists);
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
function assert(cond, msg) {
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
      accountId: "account-cash-byn",
      note: "Coffee",
      source: "voice",
      type: "expense",
      date: 100,
      createdAt: 100,
    },
    {
      amount: 12.5,
      currency: "byn",
      accountId: "",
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
assert(soft.removed === 1, "voice+applePay soft-deduped with same account+note");
assert(soft.survivors[0].source === "applePay", "prefer applePay survivor");

const distinct = softMergePayments(
  [
    {
      amount: 12.5,
      currency: "byn",
      accountId: "account-cash-byn",
      note: "Coffee",
      source: "voice",
      type: "expense",
      date: 100,
      createdAt: 100,
    },
    {
      amount: 12.5,
      currency: "byn",
      accountId: "account-cash-byn",
      note: "Taxi",
      source: "applePay",
      type: "expense",
      date: 120,
      createdAt: 120,
    },
  ],
  300,
  200
);
assert(distinct.removed === 0, "different notes stay separate");

const blank = softMergePayments(
  [
    {
      amount: 10,
      currency: "byn",
      accountId: "account-cash-byn",
      note: "",
      source: "voice",
      type: "expense",
      date: 100,
      createdAt: 100,
    },
    {
      amount: 10,
      currency: "byn",
      accountId: "account-cash-byn",
      note: "",
      source: "applePay",
      type: "expense",
      date: 120,
      createdAt: 120,
    },
  ],
  300,
  200
);
assert(blank.removed === 0, "blank notes never soft-merge");

const otherAccount = softMergePayments(
  [
    {
      amount: 12.5,
      currency: "byn",
      accountId: "account-cash-byn",
      note: "Coffee",
      source: "voice",
      type: "expense",
      date: 100,
      createdAt: 100,
    },
    {
      amount: 12.5,
      currency: "byn",
      accountId: "account-prompt-card",
      note: "Coffee",
      source: "applePay",
      type: "expense",
      date: 120,
      createdAt: 120,
    },
  ],
  300,
  200
);
assert(otherAccount.removed === 0, "different accounts stay separate");

assert(
  shouldApplyRemote({ remoteExists: true, remoteTs: 5, localTs: 3 }) === true,
  "newer remote applies"
);
assert(
  shouldApplyRemote({ remoteExists: true, remoteTs: 2, localTs: 9 }) === false,
  "stale remote skipped"
);
assert(
  shouldPushLocal({
    remoteExists: true,
    remoteTs: 5,
    localTs: 1,
    receivedInitialSync: false,
    isUserEdit: false,
  }) === false,
  "fresh device defaults do not overwrite remote"
);
assert(
  shouldPushLocal({
    remoteExists: false,
    remoteTs: 0,
    localTs: 1,
    receivedInitialSync: true,
    isUserEdit: false,
  }) === true,
  "after initial sync, seed missing remote keys"
);
assert(
  shouldPushLocal({
    remoteExists: true,
    remoteTs: 1,
    localTs: 4,
    receivedInitialSync: true,
    isUserEdit: true,
  }) === true,
  "user edit with newer local ts pushes"
);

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
