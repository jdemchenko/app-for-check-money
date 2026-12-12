/**
 * Pure logic mirrors for BudgetLimitLiveMath (daily/weekly pace from monthly budget).
 */

function fail(msg) {
  console.error(`FAIL: ${msg}`);
  process.exitCode = 1;
}

function ok(msg) {
  console.log(`OK: ${msg}`);
}

function roundMoney(value) {
  return Math.round(value * 100) / 100;
}

function limits(monthlyBudget, budgetEnabled, daysInMonth) {
  if (!budgetEnabled || monthlyBudget <= 0) return { daily: 0, weekly: 0 };
  const days = daysInMonth > 0 ? daysInMonth : 30;
  const daily = roundMoney(monthlyBudget / days);
  const weekly = roundMoney(daily * 7);
  return { daily, weekly };
}

function remaining(limit, spent) {
  if (limit <= 0) return 0;
  return Math.max(0, roundMoney(limit - spent));
}

function makeState({
  todaySpent,
  weekSpent,
  monthlyBudget,
  budgetEnabled,
  daysInMonth,
}) {
  const caps = limits(monthlyBudget, budgetEnabled, daysInMonth);
  const today = roundMoney(todaySpent);
  const week = roundMoney(weekSpent);
  return {
    todaySpent: today,
    weekSpent: week,
    dailyLimit: caps.daily,
    weeklyLimit: caps.weekly,
    dailyRemaining: remaining(caps.daily, today),
    weeklyRemaining: remaining(caps.weekly, week),
    budgetEnabled: budgetEnabled && monthlyBudget > 0,
  };
}

// 31-day month, 3100 budget → 100/day, 700/week
{
  const s = makeState({
    todaySpent: 40,
    weekSpent: 500,
    monthlyBudget: 3100,
    budgetEnabled: true,
    daysInMonth: 31,
  });
  if (s.dailyLimit !== 100) fail(`dailyLimit expected 100, got ${s.dailyLimit}`);
  if (s.weeklyLimit !== 700) fail(`weeklyLimit expected 700, got ${s.weeklyLimit}`);
  if (s.dailyRemaining !== 60) fail(`dailyRemaining expected 60, got ${s.dailyRemaining}`);
  if (s.weeklyRemaining !== 200) fail(`weeklyRemaining expected 200, got ${s.weeklyRemaining}`);
  ok("31-day pace math");
}

// Overspend clamps remaining to 0
{
  const s = makeState({
    todaySpent: 150,
    weekSpent: 900,
    monthlyBudget: 3100,
    budgetEnabled: true,
    daysInMonth: 31,
  });
  if (s.dailyRemaining !== 0) fail(`over day remaining ${s.dailyRemaining}`);
  if (s.weeklyRemaining !== 0) fail(`over week remaining ${s.weeklyRemaining}`);
  ok("overspend clamps to zero");
}

// Budget off → no limits
{
  const s = makeState({
    todaySpent: 42,
    weekSpent: 99,
    monthlyBudget: 1000,
    budgetEnabled: false,
    daysInMonth: 30,
  });
  if (s.dailyLimit !== 0 || s.weeklyLimit !== 0) fail("limits must be zero when budget off");
  if (s.budgetEnabled) fail("budgetEnabled flag must be false");
  if (s.todaySpent !== 42) fail("today spent should still publish");
  ok("budget-off state");
}

// February non-leap
{
  const s = makeState({
    todaySpent: 0,
    weekSpent: 0,
    monthlyBudget: 2800,
    budgetEnabled: true,
    daysInMonth: 28,
  });
  if (s.dailyLimit !== 100) fail(`feb daily ${s.dailyLimit}`);
  if (s.weeklyLimit !== 700) fail(`feb weekly ${s.weeklyLimit}`);
  ok("28-day month pace");
}

// Default-off setting key contract (source smoke)
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const settings = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/AppSettingsStore.swift"),
  "utf8"
);
if (!settings.includes('settings.liveActivity.enabled')) {
  fail("missing settings.liveActivity.enabled key");
} else {
  ok("settings key present");
}

const info = fs.readFileSync(path.join(root, "AppForCheckMoney/Resources/Info.plist"), "utf8");
if (!info.includes("NSSupportsLiveActivities")) {
  fail("Info.plist missing NSSupportsLiveActivities");
} else {
  ok("NSSupportsLiveActivities declared");
}

const widgetBundle = fs.readFileSync(
  path.join(root, "CheckMoneyPhoneWidgets/CheckMoneyPhoneWidgets.swift"),
  "utf8"
);
if (!widgetBundle.includes("BudgetLimitLiveActivity()")) {
  fail("WidgetBundle missing BudgetLimitLiveActivity");
} else {
  ok("Live Activity in WidgetBundle");
}

const attrs = fs.readFileSync(path.join(root, "Shared/BudgetLimitAttributes.swift"), "utf8");
if (!attrs.includes("struct BudgetLimitAttributes: ActivityAttributes")) {
  fail("BudgetLimitAttributes missing ActivityAttributes conformance");
} else {
  ok("ActivityAttributes present");
}

const controller = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/LiveActivityController.swift"),
  "utf8"
);
if (!controller.includes("paceCurrency")) {
  fail("LiveActivityController must normalize spend+budget to one currency");
} else {
  ok("Live Activity currency normalization");
}
if (!controller.includes("staleDate")) {
  fail("LiveActivityController missing staleDate");
} else {
  ok("staleDate set for end-of-day");
}

if (process.exitCode) {
  console.error("live-activity-selftest: failed");
  process.exit(1);
}
console.log("live-activity-selftest: all checks passed");
