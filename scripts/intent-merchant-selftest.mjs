#!/usr/bin/env node
/**
 * Mirrors merchant / card / date / fallback-category logic in Shared/IntentTransactionParsing.swift
 * (RecordExpenseIntent, Apple Pay Wallet automation).
 * Run: node scripts/intent-merchant-selftest.mjs
 */


/** Mirrors IntentTransactionParsing.detectCurrencyCode / normalizeCurrencyCode / currencyFieldHoldsText. */
function detectCurrencyCode(raw) {
  const text = String(raw ?? "").trim();
  if (!text) return null;
  const lower = text.toLowerCase();
  if (lower.includes("byn") || lower.includes("byr") || lower.includes("бел")) return "byn";
  if (/(?<![a-z])br(?![a-z])/i.test(text)) return "byn";
  if (text.includes("₽") || lower.includes("rub") || lower.includes("rur") || lower.includes("руб") || lower.includes("рф")) return "rub";
  if (text.includes("$") || lower.includes("usd") || lower.includes("dollar")) return "usd";
  if (text.includes("€") || lower.includes("eur") || lower.includes("euro")) return "eur";
  if (text.includes("£") || lower.includes("gbp") || lower.includes("pound") || lower.includes("фунт")) return "gbp";
  switch (lower) {
    case "byn": case "br": return "byn";
    case "rub": case "rur": case "р": case "руб": return "rub";
    case "usd": case "$": return "usd";
    case "eur": case "€": return "eur";
    case "gbp": case "£": return "gbp";
    default: return null;
  }
}

function normalizeCurrencyCode(raw) {
  const trimmed = String(raw ?? "").trim();
  if (!trimmed) return null;
  const detected = detectCurrencyCode(trimmed);
  if (detected) return detected;
  const code = trimmed.toLowerCase();
  return ["byn", "rub", "usd", "eur", "gbp"].includes(code) ? code : null;
}

function currencyFieldHoldsText(raw) {
  const trimmed = String(raw ?? "").trim();
  if (!trimmed) return false;
  if ([...trimmed].length > 4) return true;
  return normalizeCurrencyCode(trimmed) === null;
}

const FALLBACK_EXPENSE_CATEGORY_ID = "other-expense";

function foldForCompare(s) {
  return String(s ?? "")
    .normalize("NFD")
    .replace(/\p{M}/gu, "")
    .toLowerCase()
    .split(/[^\p{L}\p{N}]+/u)
    .filter(Boolean)
    .join(" ");
}

const CARD_RE =
  /(?<![\p{L}])(mastercard|master card|visa|maestro|belcard|белкарт|amex|american express|unionpay|union pay|apple card|apple cash|virtual card|виртуальн\p{L}*)(?![\p{L}])|•{2,}|\*{2,}|(?<![\p{L}])card(?![\p{L}])|(?<![\p{L}])(карта|карточка|картка)(?![\p{L}])/iu;

function looksLikeCardLabel(raw, cardField = "", accountNames = []) {
  const text = String(raw ?? "").trim();
  if (!text) return false;
  const norm = foldForCompare(text);
  const cardNorm = foldForCompare(cardField);
  if (cardNorm && norm === cardNorm) return true;
  if (accountNames.some((n) => foldForCompare(n) && foldForCompare(n) === norm)) return true;
  return CARD_RE.test(text);
}

function letterCount(s) {
  return (String(s).match(/\p{L}/gu) || []).length;
}

function stripCurrencyWords(s) {
  return String(s).replace(/(BYN|BYR|USD|EUR|GBP|RUB|RUR|Br\b|бел\.?|руб\.?|р\.)/gi, "");
}

function isCurrencyCode(s) {
  const t = String(s).trim().toLowerCase();
  return ["byn", "br", "rub", "rur", "р", "руб", "usd", "$", "eur", "€", "gbp", "£"].includes(t);
}

function hasAmount(s) {
  return /\d/.test(String(s));
}

function merchantCandidate(raw, cardField, accountNames) {
  const lines = String(raw ?? "")
    .split(/\r?\n/)
    .map((l) => l.trim())
    .filter(Boolean);
  for (const line of lines) {
    if (looksLikeCardLabel(line, cardField, accountNames)) continue;
    if (isCurrencyCode(line) && letterCount(line) <= 3) continue;
    if (hasAmount(line) && letterCount(stripCurrencyWords(line)) < 2) continue;
    if (letterCount(line) < 2) continue;
    return line;
  }
  return null;
}

function resolveParty({ merchant, misplaced = [], card, accountNames = [] }) {
  let cardOut = String(card ?? "").trim();
  const merchantTrim = String(merchant ?? "").trim();
  const clean = merchantCandidate(merchantTrim, cardOut, accountNames);
  if (clean) return { merchant: clean, card: cardOut };
  if (merchantTrim && !cardOut && looksLikeCardLabel(merchantTrim, "", accountNames)) {
    cardOut = merchantTrim;
  }
  for (const raw of misplaced) {
    const c = merchantCandidate(raw, cardOut, accountNames);
    if (c) return { merchant: c, card: cardOut };
  }
  return { merchant: "", card: cardOut };
}

function resolveDate(date, now) {
  if (!date) return now;
  if (date > new Date(now.getTime() + 10 * 60 * 1000)) return now;
  if (date < new Date(now.getTime() - 60 * 24 * 60 * 60 * 1000)) return now;
  return date;
}

const GROCERY_CHAINS = [
  "евроопт",
  "evroopt",
  "euroopt",
  "eurooopt",
  "е доставка",
  "edostavka",
  "e dostavka",
  "гиппо",
  "hippo",
  "gippo",
  "соседи",
  "sosedi",
  "алми",
  "almi",
  "санта",
  "santa",
  "белмаркет",
  "belmarket",
  "виталюр",
  "vitalur",
  "vitalyur",
  "копеечка",
  "kopeechka",
  "грин",
  "green",
  "простор",
  "prostor",
  "радзивилловский",
  "радзівілаўскі",
  "radzivillovskiy",
  "radzivillovsky",
  "radzivilovsky",
  "корона",
  "korona",
  "табрис",
  "tabris",
  "мила",
  "mila",
  "рублевский",
  "rublevskiy",
  "rublevsky",
  "доброном",
  "dobronom",
  "белкоопсоюз",
  "belkoopsoyuz",
  "mart inn",
  "март инн",
  "магнит",
  "magnit",
  "пятерочка",
  "pyaterochka",
  "5ka",
  "перекресток",
  "perekrestok",
  "лента",
  "lenta",
  "ашан",
  "auchan",
  "ashan",
  "дикси",
  "dixy",
  "вкусвилл",
  "vkusvill",
  "глобус",
  "globus",
  "spar",
  "спар",
  "eurospar",
  "евроспар",
  "lidl",
  "лидл",
  "aldi",
  "альди",
  "carrefour",
  "карфур",
  "walmart",
  "tesco",
  "kaufland",
  "rewe",
  "edeka",
  "netto",
  "penny",
  "billa",
  "biedronka",
  "maxima",
  "максима",
  "rimi",
  "costco",
  "kroger",
  "whole foods",
  "trader joe",
  "sainsbury",
  "asda",
  "albert heijn",
];
const GROCERY_CATEGORY_NAMES = new Set(["продукты", "прадукты", "groceries", "grocery", "супермаркет", "supermarket"]);
const GROCERY_FALLBACK_CATEGORY_ID = "food";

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

function escapeRe(s) {
  return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function isGroceryMerchant(raw) {
  const text = normalizeMerchant(raw);
  if (!text) return false;
  return GROCERY_CHAINS.some((chain) =>
    new RegExp(`(?<![\\p{L}\\p{N}])${escapeRe(chain)}(?![\\p{L}])`, "u").test(text)
  );
}

function groceryCategoryId(categories) {
  const named = categories.find((c) => (c.names || []).some((n) => GROCERY_CATEGORY_NAMES.has(normalizeMerchant(n))));
  if (named) return named.id;
  return categories.find((c) => c.id === GROCERY_FALLBACK_CATEGORY_ID)?.id ?? null;
}

/** Mirrors RecordExpenseIntent: grocery chain, then keyword match, else «other-expense», else lowest sortOrder. */
function pickCategory(merchant, categories) {
  if (isGroceryMerchant(merchant)) {
    const g = groceryCategoryId(categories);
    if (g) return g;
  }
  const norm = foldForCompare(merchant);
  if (norm) {
    const hit = categories.find((c) => c.keywords.some((k) => norm.includes(foldForCompare(k))));
    if (hit) return hit.id;
  }
  const other = categories.find((c) => c.id === FALLBACK_EXPENSE_CATEGORY_ID);
  if (other) return other.id;
  return [...categories].sort((a, b) => a.sortOrder - b.sortOrder)[0]?.id ?? null;
}

const bugs = [];
const eq = (label, got, want) => {
  const g = JSON.stringify(got);
  const w = JSON.stringify(want);
  if (g !== w) bugs.push(`${label}: got ${g}, want ${w}`);
};

// Card labels
for (const s of ["Mastercard Virtual", "Visa •• 1234", "Apple Cash", "Карта Приорбанк", "Card", "**** 4321"]) {
  eq(`card label ${s}`, looksLikeCardLabel(s), true);
}
for (const s of ["Евроопт", "Green", "Starbucks", "Картофан", "Yandex Go", "Кофейня Зерно"]) {
  eq(`not card ${s}`, looksLikeCardLabel(s), false);
}
eq("single bullet is noise, not card", looksLikeCardLabel("GREEN•7"), false);
eq("merchant with bullet noise", resolveParty({ merchant: "EUROOPT•45", card: "Mastercard Virtual" }).merchant, "EUROOPT•45");
eq("account name is card", looksLikeCardLabel("Приор", "", ["Приор"]), true);

// Correct mapping
eq("plain merchant", resolveParty({ merchant: "Евроопт", card: "Mastercard Virtual" }), {
  merchant: "Евроопт",
  card: "Mastercard Virtual",
});
// Ivan: Card or Pass in Merchant, whole Transaction in Currency, Card empty
eq(
  "card in merchant slot + transaction in currency",
  resolveParty({ merchant: "Mastercard Virtual", misplaced: ["Green\n5,96 Br"], card: "" }),
  { merchant: "Green", card: "Mastercard Virtual" }
);
eq("card in merchant slot only", resolveParty({ merchant: "Mastercard Virtual", card: "" }), {
  merchant: "",
  card: "Mastercard Virtual",
});
eq("merchant equals card field", resolveParty({ merchant: "Priorbank", card: "Priorbank" }), {
  merchant: "",
  card: "Priorbank",
});
eq("currency code is not merchant", resolveParty({ merchant: "", misplaced: ["BYN"], card: "" }), {
  merchant: "",
  card: "",
});
eq("amount text is not merchant", resolveParty({ merchant: "", misplaced: ["5,96 Br"], card: "" }), {
  merchant: "",
  card: "",
});

// Date
const now = new Date("2026-12-11T10:00:00Z");
eq("nil date → now", resolveDate(null, now).toISOString(), now.toISOString());
const paid = new Date("2026-12-11T09:41:00Z");
eq("tx date kept", resolveDate(paid, now).toISOString(), paid.toISOString());
eq("future → now", resolveDate(new Date("2026-12-12T10:00:00Z"), now).toISOString(), now.toISOString());
eq("too old → now", resolveDate(new Date("2026-01-01T00:00:00Z"), now).toISOString(), now.toISOString());

// Category fallback (seed order: housing before other)
const cats = [
  { id: "food", sortOrder: 0, keywords: ["продукты", "евроопт", "green", "магазин"] },
  { id: "housing", sortOrder: 2, keywords: ["жилье", "аренда", "rent"] },
  { id: "other-expense", sortOrder: 9, keywords: ["другое", "other"] },
];
eq("merchant keyword", pickCategory("Евроопт", cats), "food");
eq("card name never picks housing", pickCategory("", cats), "other-expense");
eq("unknown merchant → other", pickCategory("ZZ Unknown LLC", cats), "other-expense");

// Grocery chains → groceries, priority over other keyword rules
const groceryHits = [
  "Евроопт", "EVROOPT MINSK BY", "Euroopt*123", "EUROOPT•45", "Гиппо", "HIPPO", "Соседи", "Sosedi",
  "Алми", "ALMI 12", "Санта", "SANTA", "Белмаркет", "Виталюр", "Копеечка", "GREEN", "Green•Minsk",
  "Простор", "Радзивилловский", "Корона", "KORONA", "Табрис", "Mila", "Рублёвский", "Рублевский",
  "Магнит", "Пятёрочка", "Лента", "Ашан", "AUCHAN", "SPAR", "Lidl", "ALDI SUED", "Carrefour Market",
  "Walmart Supercenter", "TESCO STORES", "Whole Foods Market", "e-dostavka.by",
];
for (const s of groceryHits) eq(`grocery ${s}`, isGroceryMerchant(s), true);
for (const s of ["Mastercard Virtual", "Starbucks", "Shell АЗС", "Яндекс Go", "Milano Pizza", "Greenwich Hotel", "Лентяй бар", ""]) {
  eq(`not grocery ${s}`, isGroceryMerchant(s), false);
}
const catsWithHousingRent = [
  { id: "food", sortOrder: 0, keywords: ["еда"], names: ["Еда", "Food"] },
  { id: "housing", sortOrder: 2, keywords: ["корона"], names: ["Жилье", "Housing"] },
  { id: "other-expense", sortOrder: 9, keywords: ["другое"], names: ["Другое", "Other"] },
];
eq("grocery beats other keyword rules", pickCategory("Корона", catsWithHousingRent), "food");
eq("Euroopt → food", pickCategory("EUROOPT•45", catsWithHousingRent), "food");
const withProducts = [...catsWithHousingRent, { id: "u-groceries", sortOrder: 1, keywords: [], names: ["Продукты", "Groceries"] }];
eq("user Продукты preferred", pickCategory("Евроопт", withProducts), "u-groceries");

// Short merchant in the Currency slot (wrong mapping) is recovered, codes are not
for (const s of ["Алми", "Mila", "Spar", "Hit", "Гиппо", "Green 5,96 Br"]) eq(`currency slot text ${s}`, currencyFieldHoldsText(s), true);
for (const s of ["", " ", "BYN", "byn", "Br", "USD", "$", "€", "₽", "руб", "EUR"]) eq(`currency slot code ${JSON.stringify(s)}`, currencyFieldHoldsText(s), false);
const misplacedShort = (cur) => (currencyFieldHoldsText(cur) ? [cur] : []);
eq(
  "Алми in Currency, card in Merchant",
  resolveParty({ merchant: "Mastercard Virtual", misplaced: misplacedShort("Алми"), card: "" }),
  { merchant: "Алми", card: "Mastercard Virtual" }
);
eq(
  "BYN in Currency is not a merchant",
  resolveParty({ merchant: "Mastercard Virtual", misplaced: misplacedShort("BYN"), card: "" }),
  { merchant: "", card: "Mastercard Virtual" }
);

if (bugs.length) {
  console.error("FAIL intent-merchant-selftest");
  for (const b of bugs) console.error(" -", b);
  process.exit(1);
}
console.log("PASS  intent-merchant-selftest");
