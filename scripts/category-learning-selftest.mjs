#!/usr/bin/env node
/**
 * Mirrors Shared/SharedCategoryMatcher.swift SharedCategoryLearning suggest +
 * TextNormalizer.learnableTokens (CM-7 on-device word/merchant → category).
 * Run: node scripts/category-learning-selftest.mjs
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const bugs = [];
const eq = (label, got, want) => {
  const g = JSON.stringify(got);
  const w = JSON.stringify(want);
  if (g !== w) bugs.push(`${label}: got ${g}, want ${w}`);
};
const ok = (label, cond) => {
  if (!cond) bugs.push(label);
};

const observationWeight = 1;
const correctionWeight = 3;
const minConfidenceWeight = 2;
const minLeadMargin = 1;
const maxPairWeight = 50;

const learningStopwords = new Set([
  "это", "будет", "было", "были", "меня", "мне", "мой", "моя", "мое", "мои",
  "свой", "своя", "свое", "свои", "туда", "сюда", "когда", "потом", "затем",
  "также", "еще", "сегодня", "вчера", "утром", "вечером", "пожалуйста",
  "итого", "около", "примерно", "порядка",
  "потратил", "потратила", "потрачено", "оплатил", "оплатила", "купил", "купила",
  "заказал", "заказала", "получил", "получила", "закинул", "закинула",
  "пополнил", "пополнила", "добавь", "добавить", "напиши", "тратил", "тратить",
  "рубл", "рубль", "рубля", "рублей", "рублях", "рублями", "доллар", "доллара",
  "долларов", "евро", "фунт", "фунта", "фунтов", "бел", "белорусск", "российск",
  "русск", "byn", "rub", "usd", "eur", "gbp", "dollar", "dollars", "buck", "bucks", "ruble", "rubles",
  "pound", "pounds",
  "this", "that", "with", "from", "have", "been", "were", "please", "about",
  "around", "approximately", "roughly", "spent", "spend", "paid", "pay",
  "bought", "buy", "order", "ordered", "got", "received", "earned", "every",
  "month", "week", "weekly", "monthly",
  "сумма", "amount", "expense", "income", "расход", "доход", "категор",
  "category", "note", "заметка", "комментарий",
]);

const cyrEndings = [
  "ами", "ями", "ого", "ему", "ому", "ыми", "ими",
  "ах", "ях", "ов", "ев", "ей", "ой", "ая", "яя", "ое", "ее", "ые", "ие",
  "ую", "юю", "ам", "ям", "ом", "ем", "ый", "ий", "ою", "ею",
  "у", "ю", "а", "я", "ы", "и", "е", "о", "ь",
];

function normalize(text) {
  return String(text ?? "")
    .toLowerCase()
    .replace(/ё/g, "е")
    .replace(/і/g, "и")
    .replace(/ў/g, "у")
    .replace(/ґ/g, "г")
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim()
    .split(/\s+/)
    .filter(Boolean)
    .join(" ");
}

function stemToken(raw) {
  const token = normalize(raw);
  if (token.length < 3) return token;
  if ([...token].every((ch) => ch.codePointAt(0) < 128)) {
    if (token.length > 5 && token.endsWith("ing")) return token.slice(0, -3);
    if (token.length > 4 && token.endsWith("ies")) return token.slice(0, -3) + "y";
    // Sibilant/affricate plurals only — never coffees→coffe.
    if (
      token.length > 4 &&
      (token.endsWith("xes") ||
        token.endsWith("zes") ||
        token.endsWith("ches") ||
        token.endsWith("shes") ||
        token.endsWith("sses"))
    ) {
      return token.slice(0, -2);
    }
    if (token.length > 3 && token.endsWith("ed")) return token.slice(0, -2);
    if (token.length > 3 && token.endsWith("s") && !token.endsWith("ss")) return token.slice(0, -1);
    return token;
  }
  for (const ending of cyrEndings) {
    if (token.length - ending.length >= 4 && token.endsWith(ending)) {
      return token.slice(0, -ending.length);
    }
  }
  return token;
}

function learnableTokens(text, minLength = 4) {
  const normalized = normalize(text);
  if (!normalized) return [];
  const seen = new Set();
  const result = [];
  for (const raw of normalized.split(" ")) {
    if (raw.length < minLength) continue;
    if (/\p{Nd}/u.test(raw)) continue;
    const stem = stemToken(raw);
    if (stem.length < minLength) continue;
    if (learningStopwords.has(stem) || learningStopwords.has(raw)) continue;
    if (!seen.has(stem)) {
      seen.add(stem);
      result.push(stem);
    }
  }
  return result;
}

function emptyBook() {
  return { weights: {} };
}

function apply(book, text, categoryId, delta) {
  const tokens = learnableTokens(text);
  if (!tokens.length || !categoryId) return book;
  const next = { weights: { ...book.weights } };
  for (const token of tokens) {
    const byCategory = { ...(next.weights[token] || {}) };
    const cur = byCategory[categoryId] || 0;
    byCategory[categoryId] = Math.min(maxPairWeight, cur + delta);
    next.weights[token] = byCategory;
  }
  return next;
}

function rememberObservation(book, text, categoryId) {
  return apply(book, text, categoryId, observationWeight);
}

function rememberCorrection(book, text, categoryId) {
  return apply(book, text, categoryId, correctionWeight);
}

function allEntries(book) {
  return Object.entries(book.weights)
    .map(([token, byCategory]) => {
      const best = Object.entries(byCategory).sort((a, b) => b[1] - a[1])[0];
      if (!best) return null;
      return { token, categoryId: best[0], weight: best[1] };
    })
    .filter(Boolean)
    .sort((a, b) => a.token.localeCompare(b.token));
}

function removeTokens(book, tokens) {
  const drop = new Set(tokens);
  const weights = Object.fromEntries(
    Object.entries(book.weights).filter(([token]) => !drop.has(token))
  );
  return { weights };
}

function suggestCategoryId(book, text, categories, preferredTypeRaw = null) {
  const table = book.weights;
  if (!Object.keys(table).length) return null;
  const tokens = learnableTokens(text);
  if (!tokens.length) return null;

  const allowed = new Set(
    (preferredTypeRaw
      ? categories.filter((c) => c.kind === "both" || c.kind === preferredTypeRaw)
      : categories
    ).map((c) => c.id)
  );
  if (!allowed.size) return null;

  const scores = {};
  for (const token of tokens) {
    const byCategory = table[token];
    if (byCategory) {
      for (const [categoryId, weight] of Object.entries(byCategory)) {
        if (!allowed.has(categoryId)) continue;
        scores[categoryId] = (scores[categoryId] || 0) + weight;
      }
    }
    for (const [stored, byCat] of Object.entries(table)) {
      if (stored === token) continue;
      if (stored.length < 4) continue;
      if (!(token.startsWith(stored) || stored.startsWith(token))) continue;
      for (const [categoryId, weight] of Object.entries(byCat)) {
        if (!allowed.has(categoryId)) continue;
        scores[categoryId] = (scores[categoryId] || 0) + weight * 0.85;
      }
    }
  }

  const ranked = Object.entries(scores).sort((a, b) => b[1] - a[1]);
  if (!ranked.length) return null;
  const [bestId, bestVal] = ranked[0];
  if (bestVal < minConfidenceWeight) return null;
  const second = ranked[1]?.[1] ?? 0;
  if (bestVal - second < minLeadMargin) return null;
  return bestId;
}

const cats = [
  { id: "food", kind: "expense" },
  { id: "entertainment", kind: "expense" },
  { id: "transport", kind: "expense" },
  { id: "salary", kind: "income" },
];

// Tokens
eq("tokens merchant", learnableTokens("45р пятерочка"), ["пятерочк"]);
eq("tokens skip stopwords/currency", learnableTokens("потратил 10 рублей кофе"), ["кофе"]);
eq("tokens stem ru", learnableTokens("кофейню"), ["кофейн"]);
eq("tokens stem en coffees→coffee", learnableTokens("coffees"), ["coffee"]);
eq("stemToken coffees→coffee", stemToken("coffees"), "coffee");
eq("stemToken boxes→box", stemToken("boxes"), "box");
eq("stemToken watches→watch", stemToken("watches"), "watch");

// Confidence: one observation is weak
let book = emptyBook();
book = rememberObservation(book, "пятерочка", "food");
eq("one observation below confidence", suggestCategoryId(book, "пятерочка молоко", cats), null);
book = rememberObservation(book, "пятерочка", "food");
eq("two observations suggest food", suggestCategoryId(book, "пятерочка", cats), "food");

// Correction outweighs observations
book = emptyBook();
book = rememberObservation(book, "кофе", "food");
book = rememberObservation(book, "кофе", "food");
book = rememberCorrection(book, "кофе", "entertainment");
eq("correction beats food keywords path", suggestCategoryId(book, "кофе", cats), "entertainment");

// Selective remove keeps other stems
book = emptyBook();
book = rememberObservation(book, "пятерочка", "food");
book = rememberObservation(book, "пятерочка", "food");
book = rememberObservation(book, "кофе", "entertainment");
book = rememberObservation(book, "кофе", "entertainment");
eq(
  "entries list both stems",
  allEntries(book).map((e) => e.token).sort(),
  ["кофе", "пятерочк"].sort()
);
book = removeTokens(book, new Set(["пятерочк"]));
eq("selective remove drops one stem", Object.keys(book.weights).sort(), ["кофе"]);
eq("selective remove keeps other suggest", suggestCategoryId(book, "кофе", cats), "entertainment");
eq("selective remove clears removed suggest", suggestCategoryId(book, "пятерочка", cats), null);

// Preferred type filter
book = emptyBook();
book = rememberObservation(book, "такси", "transport");
book = rememberObservation(book, "такси", "transport");
eq("expense preferred", suggestCategoryId(book, "такси", cats, "expense"), "transport");
eq("income preferred blocks", suggestCategoryId(book, "такси", cats, "income"), null);

// Prefix stem match
book = emptyBook();
book = rememberObservation(book, "кофейню", "entertainment");
book = rememberObservation(book, "кофейне", "entertainment");
eq("stem prefix hit", suggestCategoryId(book, "кофейня", cats), "entertainment");

// Clear all empties suggestions
book = emptyBook();
book = rememberObservation(book, "магазинчик", "food");
book = rememberObservation(book, "магазинчик", "food");
eq("before clear", suggestCategoryId(book, "магазинчик", cats), "food");
book = emptyBook();
eq("after clear", suggestCategoryId(book, "магазинчик", cats), null);

// Source wiring: learning still in SharedCategoryMatcher resolve path + Settings reset UI
const matcher = fs.readFileSync(path.join(root, "Shared/SharedCategoryMatcher.swift"), "utf8");
ok("SharedCategoryLearning.suggestCategoryId exists", matcher.includes("static func suggestCategoryId"));
ok("learnedTokenCount for Settings", matcher.includes("learnedTokenCount"));
ok("clearAll wipes learning", matcher.includes("static func clearAll"));
ok("SharedCategoryLearning.removeTokens API", matcher.includes("static func removeTokens"));
ok("SharedCategoryLearning.allEntries API", matcher.includes("static func allEntries"));

const add = fs.readFileSync(path.join(root, "AppForCheckMoney/Views/AddTransactionView.swift"), "utf8");
ok("Add form remembers smart category", add.includes("rememberSmartCategory"));
ok("Add shows learned hint", add.includes("category.hint.learned"));

const settings = fs.readFileSync(path.join(root, "AppForCheckMoney/Views/SettingsView.swift"), "utf8");
ok("Settings reset category learning", settings.includes("confirmResetCategoryLearning"));
ok("Settings privacy.categoryLearning", settings.includes("privacy.categoryLearning"));

const intent = fs.readFileSync(path.join(root, "AppForCheckMoney/Services/AddExpenseIntent.swift"), "utf8");
ok("Apple Pay records feed learning", intent.includes("SharedCategoryLearning.rememberObservation"));
ok("Apple Pay uses MerchantCategoryRules first", intent.includes("MerchantCategoryRules.categoryId"));

const month = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/MonthSummaryCardView.swift"),
  "utf8"
);
ok("Month card respects Reduce Motion", month.includes("accessibilityReduceMotion"));
ok("Month card DwC progress", month.includes("accessibilityDifferentiateWithoutColor"));
ok("Month card animateEntrance off for share", month.includes("animateEntrance"));

const stats = fs.readFileSync(path.join(root, "AppForCheckMoney/Views/StatsView.swift"), "utf8");
ok("Stats export toolbar button", stats.includes("stats.exportShare") && stats.includes("showExportSheet"));
ok("Stats export preview sheet", stats.includes("StatsExportPreviewSheet"));

const share = fs.readFileSync(path.join(root, "AppForCheckMoney/Services/MonthSummaryShare.swift"), "utf8");
ok("Share PNG disables entrance", share.includes("animateEntrance: false"));
ok("Share PNG passes referenceDate", share.includes("referenceDate"));
ok(
  "Share PNG does not write Reduce Motion env",
  !share.includes("accessibilityReduceMotion")
);
ok("Share allows original file access", share.includes("allowAccessingOriginalFile: true"));
ok("Share exports DataRepresentation", share.includes("DataRepresentation(exportedContentType: .png)"));

ok("Stats has no embedded month summary card", !stats.includes("showsMonthSummary") && !stats.includes("monthCardExpanded"));
ok("Stats share uses ShareSheet path via preview", fs.readFileSync(path.join(root, "AppForCheckMoney/Views/Components/StatsExportPreviewSheet.swift"), "utf8").includes("ShareSheet"));

for (const lang of ["en", "ru", "be"]) {
  const strings = fs.readFileSync(
    path.join(root, `AppForCheckMoney/Resources/${lang}.lproj/Localizable.strings`),
    "utf8"
  );
  for (const key of [
    "category.hint.learned",
    "category.learning.reset",
    "category.learning.pickerTitle",
    "category.learning.pickerEmpty",
    "category.learning.weight",
    "common.reset",
    "common.resetAll",
    "common.resetCount",
    "common.select",
    "privacy.categoryLearning",
    "stats.monthSwipeHint",
    "stats.monthPrevious",
    "stats.monthNext",
  ]) {
    ok(`${lang} ${key}`, strings.includes(`"${key}"`));
  }
}
const ru = fs.readFileSync(path.join(root, "AppForCheckMoney/Resources/ru.lproj/Localizable.strings"), "utf8");
ok("ru Localizable has no ё", !ru.includes("ё"));

if (bugs.length) {
  console.error("FAIL category-learning-selftest");
  for (const b of bugs) console.error(" -", b);
  process.exit(1);
}
console.log("PASS  category-learning-selftest");
