#!/usr/bin/env node
/**
 * Mirrors Shared/WatchDailyLimit.swift math for CI without Swift.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

function assert(cond, msg) {
  if (!cond) {
    console.error("FAIL:", msg);
    process.exitCode = 1;
  } else {
    console.log("ok:", msg);
  }
}

function daysInMonth(year, monthIndex) {
  return new Date(year, monthIndex + 1, 0).getDate();
}

function dailyAllotment(budgetAmount, days) {
  if (!(budgetAmount > 0) || !(days > 0)) return 0;
  return Math.round((budgetAmount / days) * 100) / 100;
}

function remainingToday(budgetEnabled, budgetAmount, todayExpense, days) {
  if (!budgetEnabled || !(budgetAmount > 0)) return null;
  const allotment = dailyAllotment(budgetAmount, days);
  return Math.round((allotment - todayExpense) * 100) / 100;
}

function remainingMonth(budgetEnabled, budgetAmount, budgetSpent) {
  if (!budgetEnabled || !(budgetAmount > 0)) return null;
  return Math.round((budgetAmount - budgetSpent) * 100) / 100;
}

function todayProgress(budgetEnabled, budgetAmount, todayExpense, days) {
  if (!budgetEnabled || !(budgetAmount > 0)) return 0;
  const allotment = dailyAllotment(budgetAmount, days);
  if (!(allotment > 0)) return 0;
  return Math.min(1, Math.max(0, todayExpense / allotment));
}

const days = daysInMonth(2026, 3); // April 2026
assert(days === 30, "April 2026 has 30 days");
assert(dailyAllotment(930, days) === 31, "930 / 30 = 31");
assert(remainingToday(true, 930, 10, days) === 21, "remaining 21 after 10 spent");
assert(remainingToday(true, 930, 40, days) === -9, "negative when over daily");
assert(remainingToday(false, 930, 10, days) === null, "null when budget off");
assert(remainingMonth(true, 1000, 250) === 750, "month remaining 750");
assert(todayProgress(true, 930, 15.5, days) === 0.5, "half day progress");
assert(todayProgress(true, 930, 100, days) === 1, "progress clamps at 1");

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const files = [
  "Shared/WatchDailyLimit.swift",
  "Shared/WatchQuickAction.swift",
  "CheckMoneyWatch/WatchBalanceView.swift",
  "CheckMoneyWatch/WatchDictateIntent.swift",
  "CheckMoneyWatchWidgets/CheckMoneyWatchWidgets.swift",
];
for (const rel of files) {
  assert(fs.existsSync(path.join(root, rel)), `present ${rel}`);
}

const widgets = fs.readFileSync(
  path.join(root, "CheckMoneyWatchWidgets/CheckMoneyWatchWidgets.swift"),
  "utf8"
);
assert(widgets.includes("DailyRemainingWidget"), "DailyRemainingWidget registered");
assert(widgets.includes("DictateComplicationWidget"), "DictateComplicationWidget registered");
assert(widgets.includes("TodaySpendWidget"), "TodaySpendWidget kept");
assert(widgets.includes("WatchOpenDictateIntent"), "dictate intent wired in widgets");

const sync = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/PhoneWatchSync.swift"),
  "utf8"
);
assert(sync.includes("budgetEnabled:"), "PhoneWatchSync pushes budgetEnabled");
assert(sync.includes("budgetAmount:"), "PhoneWatchSync pushes budgetAmount");
assert(sync.includes("budgetSpent:"), "PhoneWatchSync pushes budgetSpent");

const snap = fs.readFileSync(path.join(root, "Shared/SyncModels.swift"), "utf8");
assert(snap.includes("budgetEnabled"), "WatchSnapshot has budgetEnabled");
assert(
  snap.includes("decodeIfPresent(Bool.self, forKey: .budgetEnabled)"),
  "legacy-safe decode"
);

const rootView = fs.readFileSync(
  path.join(root, "CheckMoneyWatch/WatchRootView.swift"),
  "utf8"
);
assert(rootView.includes("WatchBalanceView"), "WatchRootView exposes balance page");

const pbx = fs.readFileSync(
  path.join(root, "AppForCheckMoney.xcodeproj/project.pbxproj"),
  "utf8"
);
assert(pbx.includes("WatchBalanceView.swift in Sources"), "WatchBalanceView in pbxproj");
assert(pbx.includes("WatchDictateIntent.swift in Sources"), "WatchDictateIntent in pbxproj");
assert(pbx.includes("WatchDailyLimit.swift in Sources"), "WatchDailyLimit in pbxproj");

if (process.exitCode) {
  console.error("watch-daily-limit-selftest failed");
  process.exit(1);
}
console.log("watch-daily-limit-selftest passed");
