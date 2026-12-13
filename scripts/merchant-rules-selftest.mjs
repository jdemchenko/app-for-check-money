#!/usr/bin/env node
/**
 * Mirrors AppForCheckMoney/Services/MerchantCategoryRules.swift (key, merge, lookup)
 * and the RecordExpenseIntent category order: learned rule > grocery chain > keywords > Other.
 * Run: node scripts/merchant-rules-selftest.mjs
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const CARD_RE =
  /(?<![\p{L}])(mastercard|master card|visa|maestro|belcard|белкарт|amex|american express|unionpay|union pay|apple card|apple cash|virtual card|виртуальн\p{L}*)(?![\p{L}])|•{2,}|\*{2,}|(?<![\p{L}])card(?![\p{L}])|(?<![\p{L}])(карта|карточка|картка)(?![\p{L}])/iu;

function normalizeMerchant(raw) {
  return String(raw ?? "")
    .toLowerCase()
    .replace(/ё/g, "е")
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim()
    .split(/\s+/)
    .filter(Boolean)
    .join(" ");
}

function key(merchant) {
  const trimmed = String(merchant ?? "").trim();
  if (!trimmed || CARD_RE.test(trimmed)) return null;
  const k = normalizeMerchant(trimmed)
    .split(" ")
    .map((w) => w.replace(/\p{Nd}/gu, ""))
    .filter(Boolean)
    .join(" ");
  if ((k.match(/\p{L}/gu) || []).length < 2) return null;
  return k;
}

function merge(a, b) {
  const out = { rules: { ...a.rules }, resetAt: Math.max(a.resetAt, b.resetAt) };
  for (const [k, rule] of Object.entries(b.rules)) {
    const mine = out.rules[k];
    if (mine && mine.updatedAt >= rule.updatedAt) continue;
    out.rules[k] = rule;
  }
  out.rules = Object.fromEntries(Object.entries(out.rules).filter(([, r]) => r.updatedAt > out.resetAt));
  return out;
}

function lookup(merchant, book, validIds) {
  const k = key(merchant);
  if (!k) return null;
  const rule = book.rules[k];
  if (!rule || rule.updatedAt <= book.resetAt || !rule.categoryId || !validIds.has(rule.categoryId)) return null;
  return rule.categoryId;
}

function remember(book, merchant, categoryId, now) {
  const k = key(merchant);
  if (!categoryId || !k) return book;
  return { ...book, rules: { ...book.rules, [k]: { categoryId, updatedAt: now } } };
}

const isGrocery = (m) => /(?<![\p{L}\p{N}])(евроопт|euroopt|evroopt|green|гиппо)(?![\p{L}])/u.test(normalizeMerchant(m));

function pickCategory(merchant, book, categories) {
  const valid = new Set(categories.map((c) => c.id));
  if (merchant) {
    const learned = lookup(merchant, book, valid);
    if (learned) return learned;
  }
  if (isGrocery(merchant)) return "food";
  const norm = normalizeMerchant(merchant);
  if (norm) {
    const hit = categories.find((c) => c.keywords.some((k) => norm.includes(k)));
    if (hit) return hit.id;
  }
  return "other-expense";
}

const bugs = [];
const eq = (label, got, want) => {
  const g = JSON.stringify(got);
  const w = JSON.stringify(want);
  if (g !== w) bugs.push(`${label}: got ${g}, want ${w}`);
};

// Keys
eq("key basic", key("Евроопт"), "евроопт");
eq("key case/ё/noise", key("  РУБЛЁВСКИЙ•12 "), "рублевский");
eq("key store number", key("EVROOPT 123 MINSK"), "evroopt minsk");
eq("key glued digits", key("Euroopt123"), "euroopt");
eq("key card label", key("Mastercard Virtual"), null);
eq("key empty", key("   "), null);
eq("key digits only", key("12345"), null);

// Remember + lookup
const empty = { rules: {}, resetAt: 0 };
const valid = new Set(["food", "housing", "cafe", "other-expense"]);
let book = remember(empty, "Евроопт", "housing", 100);
eq("lookup same", lookup("ЕВРООПТ", book, valid), "housing");
eq("lookup with store number", lookup("Евроопт 45", book, valid), "housing");
eq("lookup unknown", lookup("Гиппо", book, valid), null);
eq("lookup deleted category", lookup("Евроопт", book, new Set(["food"])), null);
eq("manual no merchant not remembered", remember(empty, "", "cafe", 1), empty);
eq("card text not remembered", remember(empty, "Visa •• 1234", "cafe", 1), empty);

// Priority: learned beats grocery list and keywords
const cats = [
  { id: "food", keywords: ["евроопт"] },
  { id: "cafe", keywords: ["кофе"] },
  { id: "housing", keywords: ["аренда"] },
  { id: "other-expense", keywords: [] },
];
const taught = remember(empty, "Green", "cafe", 10);
eq("learned beats grocery", pickCategory("GREEN•7", taught, cats), "cafe");
eq("untaught grocery", pickCategory("Евроопт", taught, cats), "food");
eq("no merchant → Other", pickCategory("", taught, cats), "other-expense");

// Merge: per merchant, newest wins; devices editing different merchants keep both
const phone = remember(remember(empty, "Евроопт", "food", 10), "Green", "cafe", 20);
const ipad = remember(remember(empty, "Евроопт", "housing", 30), "Гиппо", "food", 5);
const m1 = merge(phone, ipad);
const m2 = merge(ipad, phone);
eq("merge commutative", m1, { ...m2, rules: Object.fromEntries(Object.keys(m1.rules).map((k) => [k, m2.rules[k]])) });
eq("merge newest wins", m1.rules["евроопт"].categoryId, "housing");
eq("merge keeps both sides", Object.keys(m1.rules).sort(), ["green", "гиппо", "евроопт"].sort());

// Reset hides older rules on every device, newer rules survive
const reset = { rules: {}, resetAt: 40 };
const afterReset = merge(m1, reset);
eq("reset clears", Object.keys(afterReset.rules).length, 0);
const newer = remember(afterReset, "Green", "food", 50);
eq("rule after reset", lookup("Green", merge(newer, m1), valid), "food");
eq("stale peer cannot resurrect", lookup("Евроопт", merge(newer, m1), valid), null);

// Tombstone (category deleted) wins over older rule
const tomb = { rules: { "евроопт": { categoryId: "", updatedAt: 60 } }, resetAt: 0 };
eq("tombstone hides", lookup("Евроопт", merge(m1, tomb), valid), null);

function allEntries(book) {
  return Object.entries(book.rules)
    .filter(([, rule]) => rule.categoryId && rule.updatedAt > book.resetAt)
    .map(([k, rule]) => ({ key: k, categoryId: rule.categoryId, updatedAt: rule.updatedAt }))
    .sort((a, b) => a.key.localeCompare(b.key));
}

function removeKeys(book, keys, now) {
  const drop = new Set(keys);
  const rules = { ...book.rules };
  for (const k of drop) {
    if (!rules[k] || !rules[k].categoryId) continue;
    rules[k] = { categoryId: "", updatedAt: now };
  }
  return { ...book, rules };
}

let selective = remember(remember(empty, "Евроопт", "food", 10), "Green", "cafe", 20);
eq(
  "merchant entries both",
  allEntries(selective).map((e) => e.key).sort(),
  ["green", "евроопт"].sort()
);
selective = removeKeys(selective, ["евроопт"], 25);
eq("merchant selective removes one", lookup("Евроопт", selective, valid), null);
eq("merchant selective keeps other", lookup("Green", selective, valid), "cafe");
eq(
  "merchant entries after selective",
  allEntries(selective).map((e) => e.key),
  ["green"]
);

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const merchantSwift = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/MerchantCategoryRules.swift"),
  "utf8"
);
if (!merchantSwift.includes("static func removeKeys")) bugs.push("MerchantCategoryRules.removeKeys missing");
if (!merchantSwift.includes("static func allEntries")) bugs.push("MerchantCategoryRules.allEntries missing");
for (const lang of ["en", "ru", "be"]) {
  const strings = fs.readFileSync(
    path.join(root, `AppForCheckMoney/Resources/${lang}.lproj/Localizable.strings`),
    "utf8"
  );
  for (const key of [
    "applePay.merchantRules.pickerTitle",
    "applePay.merchantRules.pickerEmpty",
    "common.reset",
    "common.resetAll",
    "common.select",
  ]) {
    if (!strings.includes(`"${key}"`)) bugs.push(`${lang} missing ${key}`);
  }
}

if (bugs.length) {
  console.error("FAIL merchant-rules-selftest");
  for (const b of bugs) console.error(" -", b);
  process.exit(1);
}
console.log("PASS  merchant-rules-selftest");
