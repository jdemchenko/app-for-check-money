#!/usr/bin/env node
/**
 * Pure logic mirrors for QuietMilestoneService gates (first week / limit-held keys).
 */

function fail(msg) {
  console.error(`FAIL: ${msg}`);
  process.exitCode = 1;
}

function ok(msg) {
  console.log(`OK: ${msg}`);
}

function firstWeekEligible(dayCount, txCount) {
  return dayCount >= 7 && txCount >= 3;
}

function limitHeldKey(accountId, prevMonthKey) {
  return `${accountId}|${prevMonthKey}`;
}

if (!firstWeekEligible(7, 3)) fail("7 days + 3 txs should qualify");
if (firstWeekEligible(6, 10)) fail("6 distinct days must not qualify");
if (firstWeekEligible(10, 2)) fail("too few txs must not qualify");
ok("first-week gate");

const key = limitHeldKey("cash-byn", "2026-11");
if (key !== "cash-byn|2026-11") fail(`unexpected key ${key}`);
ok("limit-held persistence key shape");

if (process.exitCode) {
  console.error("quiet-milestone-selftest: failed");
  process.exit(1);
}
console.log("quiet-milestone-selftest: all checks passed");
