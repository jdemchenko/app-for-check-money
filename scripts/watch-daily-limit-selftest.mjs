#!/usr/bin/env node
/**
 * Mirrors Shared/WatchDailyLimit.swift math for CI without Swift.
 * Also contracts Watch glance Keychain sharing + budget-currency today spend.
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

// Currency contract: remaining math must use budget-currency today (not display).
{
  const budgetAmount = 3100; // BYN
  const todayExpenseBudget = 100; // BYN
  const todayExpenseDisplay = 30; // USD (must NOT be used for remaining)
  const rem = remainingToday(true, budgetAmount, todayExpenseBudget, 31);
  assert(rem === 0, "budget-currency today drives remaining (100/day allotment)");
  assert(
    remainingToday(true, budgetAmount, todayExpenseDisplay, 31) !== rem,
    "display today must not silently equal budget today in this fixture"
  );
}

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const files = [
  "Shared/WatchDailyLimit.swift",
  "Shared/WatchQuickAction.swift",
  "Shared/SharedWatchGlanceSnapshot.swift",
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
assert(widgets.includes("SharedWatchGlanceStore"), "widgets read Keychain glance store");
assert(widgets.includes("todayExpenseBudget"), "widgets use budget-currency today");
assert(widgets.includes("WatchWidgetTimeline"), "midnight-aware timeline policy");
assert(widgets.includes("waitingPhone"), "cold-start empty copy");

const glance = fs.readFileSync(
  path.join(root, "Shared/SharedWatchGlanceSnapshot.swift"),
  "utf8"
);
assert(glance.includes("com.jdemchenko.CheckMoney.watchGlance"), "glance keychain service");
assert(glance.includes("CheckMoneyKeychainAccessGroup"), "Info.plist access group key");
assert(glance.includes("dayAdjusted"), "overnight today zeroing");

const local = fs.readFileSync(path.join(root, "Shared/LocalSyncStore.swift"), "utf8");
assert(local.includes("SharedWatchGlanceStore.save"), "LocalSyncStore mirrors glance on watchOS");
assert(local.includes("os(watchOS)"), "glance mirror gated to watchOS");

const sync = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/PhoneWatchSync.swift"),
  "utf8"
);
assert(sync.includes("budgetEnabled:"), "PhoneWatchSync pushes budgetEnabled");
assert(sync.includes("budgetAmount:"), "PhoneWatchSync pushes budgetAmount");
assert(sync.includes("budgetSpent:"), "PhoneWatchSync pushes budgetSpent");
assert(sync.includes("todayExpenseBudget"), "PhoneWatchSync pushes todayExpenseBudget");

const snap = fs.readFileSync(path.join(root, "Shared/SyncModels.swift"), "utf8");
assert(snap.includes("budgetEnabled"), "WatchSnapshot has budgetEnabled");
assert(snap.includes("todayExpenseBudget"), "WatchSnapshot has todayExpenseBudget");
assert(
  snap.includes("decodeIfPresent(Bool.self, forKey: .budgetEnabled)"),
  "legacy-safe decode"
);
assert(
  snap.includes("decodeIfPresent(Double.self, forKey: .todayExpenseBudget)"),
  "legacy-safe todayExpenseBudget decode"
);

const rootView = fs.readFileSync(
  path.join(root, "CheckMoneyWatch/WatchRootView.swift"),
  "utf8"
);
assert(rootView.includes("WatchBalanceView"), "WatchRootView exposes balance page");
assert(rootView.includes("WatchQuickAction.peek"), "Root peeks without consuming dictate");

const store = fs.readFileSync(path.join(root, "CheckMoneyWatch/WatchStore.swift"), "utf8");
assert(store.includes("reloadAllTimelines"), "WatchStore reloads widget timelines");
assert(store.includes("todayExpenseBudget"), "optimistic apply updates todayExpenseBudget");
const quick = fs.readFileSync(path.join(root, "Shared/WatchQuickAction.swift"), "utf8");
assert(quick.includes("pendingInProcess"), "dictate launch in-process flag (widget-safe)");
assert(
  !fs
    .readFileSync(path.join(root, "CheckMoneyWatch/WatchDictateIntent.swift"), "utf8")
    .includes("WatchStore.shared"),
  "WatchDictateIntent must not reference WatchStore.shared (widgets target)"
);

const watchEnt = fs.readFileSync(
  path.join(root, "CheckMoneyWatch/CheckMoneyWatch.entitlements"),
  "utf8"
);
const widgetEnt = fs.readFileSync(
  path.join(root, "CheckMoneyWatchWidgets/CheckMoneyWatchWidgets.entitlements"),
  "utf8"
);
assert(watchEnt.includes("keychain-access-groups"), "Watch app keychain entitlement");
assert(widgetEnt.includes("keychain-access-groups"), "Watch widgets keychain entitlement");
assert(
  watchEnt.includes("com.jdemchenko.CheckMoney.watch"),
  "Watch app access group"
);
assert(
  widgetEnt.includes("com.jdemchenko.CheckMoney.watch"),
  "Watch widgets access group matches app"
);

const watchInfo = fs.readFileSync(path.join(root, "CheckMoneyWatch/Info.plist"), "utf8");
const widgetInfo = fs.readFileSync(
  path.join(root, "CheckMoneyWatchWidgets/Info.plist"),
  "utf8"
);
assert(watchInfo.includes("CheckMoneyKeychainAccessGroup"), "Watch Info keychain key");
assert(widgetInfo.includes("CheckMoneyKeychainAccessGroup"), "Watch widgets Info keychain key");

const live = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/LiveActivityController.swift"),
  "utf8"
);
assert(live.includes("paceCurrency"), "Live Activity uses budget currency when limit on");

const phoneWidgets = fs.readFileSync(
  path.join(root, "CheckMoneyPhoneWidgets/CheckMoneyPhoneWidgets.swift"),
  "utf8"
);
assert(phoneWidgets.includes("isDateInToday"), "phone widgets zero today overnight");
assert(phoneWidgets.includes("startOfTomorrow"), "phone widgets midnight reload");

const pbx = fs.readFileSync(
  path.join(root, "AppForCheckMoney.xcodeproj/project.pbxproj"),
  "utf8"
);
assert(pbx.includes("WatchBalanceView.swift in Sources"), "WatchBalanceView in pbxproj");
assert(pbx.includes("WatchDictateIntent.swift in Sources"), "WatchDictateIntent in pbxproj");
assert(pbx.includes("WatchDailyLimit.swift in Sources"), "WatchDailyLimit in pbxproj");
assert(
  pbx.includes("SharedWatchGlanceSnapshot.swift in Sources"),
  "SharedWatchGlanceSnapshot in pbxproj"
);
assert(pbx.includes("INFOPLIST_EXPAND_BUILD_SETTINGS = YES"), "Info.plist expansion enabled");

const balance = fs.readFileSync(
  path.join(root, "CheckMoneyWatch/WatchBalanceView.swift"),
  "utf8"
);
assert(balance.includes("todayExpenseBudget"), "Balance uses budget-currency today");
assert(balance.includes("budgetCurrency"), "Balance formats limit in budget currency");
assert(balance.includes("waitingForPhone") || balance.includes("Откройте CheckMoney"), "cold-start copy");
// RU strings only (BE legitimately uses ё, e.g. Сёння).
const ruChunks = [...balance.matchAll(/ru:\s*"([^"]*)"/g)].map((m) => m[1]).join("\n");
assert(!ruChunks.includes("ё"), "RU Balance copy has no ё");

if (process.exitCode) {
  console.error("watch-daily-limit-selftest failed");
  process.exit(1);
}
console.log("watch-daily-limit-selftest passed");
