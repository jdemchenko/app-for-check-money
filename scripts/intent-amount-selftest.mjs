#!/usr/bin/env node
/**
 * Mirrors Shared/IntentTransactionParsing.swift for Wallet / Shortcuts amount text.
 * Run: node scripts/intent-amount-selftest.mjs
 */

function detectCurrencyCode(raw) {
  const text = String(raw ?? "").trim();
  if (!text) return null;
  const lower = text.toLowerCase();

  if (lower.includes("byn") || lower.includes("byr") || lower.includes("бел")) return "byn";
  if (/(?<![a-z])br(?![a-z])/i.test(text)) return "byn";
  if (text.includes("₽") || lower.includes("rur") || lower.includes("рф") || lower.includes("российск") || lower.includes("русск")) {
    return "rub";
  }
  if (lower.includes("ruble") || /(?<![a-z])rub(?![a-z])/.test(lower)) return "rub";
  if (lower.includes("руб")) return "byn"; // Settings default bare ruble
  if (text.includes("$") || lower.includes("usd") || lower.includes("dollar")) return "usd";
  if (text.includes("€") || lower.includes("eur") || lower.includes("euro")) return "eur";
  if (text.includes("£") || lower.includes("gbp") || lower.includes("pound") || lower.includes("фунт")) {
    return "gbp";
  }

  switch (lower) {
    case "byn":
    case "br":
      return "byn";
    case "rub":
    case "rur":
    case "р":
    case "руб":
      return "rub";
    case "usd":
    case "$":
      return "usd";
    case "eur":
    case "€":
      return "eur";
    case "gbp":
    case "£":
      return "gbp";
    default:
      return null;
  }
}

function parseNumericLiteral(raw) {
  let s = String(raw ?? "").trim();
  if (!s) return null;
  s = s.replace(/\u00a0|\u202f| /g, "");
  s = [...s].filter((ch) => /[0-9.,\-]/.test(ch)).join("");
  if (!s || s === "-" || s === "." || s === ",") return null;

  const hasComma = s.includes(",");
  const hasDot = s.includes(".");
  if (hasComma && hasDot) {
    const lastComma = s.lastIndexOf(",");
    const lastDot = s.lastIndexOf(".");
    if (lastComma > lastDot) {
      s = s.replace(/\./g, "").replace(",", ".");
    } else {
      s = s.replace(/,/g, "");
    }
  } else if (hasComma) {
    if (/^-?\d+,\d{1,2}$/.test(s)) {
      s = s.replace(",", ".");
    } else if ((s.match(/,/g) || []).length === 1) {
      s = s.replace(",", ".");
    } else {
      s = s.replace(/,/g, "");
    }
  }

  const value = Number(s);
  if (!Number.isFinite(value) || value <= 0) return null;
  return value;
}

function round2(value) {
  return Math.round(value * 100) / 100;
}

function parseAmount(raw) {
  const trimmed = String(raw ?? "").trim();
  if (!trimmed) return null;
  const currencyHint = detectCurrencyCode(trimmed);

  const direct = parseNumericLiteral(trimmed);
  if (direct != null) {
    return { value: round2(direct), currencyHint };
  }

  let cleaned = trimmed
    .replace(/\u00a0/g, " ")
    .replace(/\u202f/g, " ");
  cleaned = cleaned.replace(
    /(?:BYN|BYR|USD|EUR|GBP|RUB|RUR|Br\b|бел(?:\.?\s*руб)?|руб(?:л(?:ей|я|ь)?)?|р\.?|dollars?|euros?|pounds?|фунт(?:ов|а|ы)?)/gi,
    " "
  );
  for (const symbol of ["$", "€", "£", "₽", "¥"]) {
    cleaned = cleaned.split(symbol).join(" ");
  }
  cleaned = cleaned.trim();

  const value = parseNumericLiteral(cleaned);
  if (value == null) return null;
  return { value: round2(value), currencyHint };
}

function normalizeCurrencyCode(raw) {
  const trimmed = String(raw ?? "").trim();
  if (!trimmed) return null;
  const detected = detectCurrencyCode(trimmed);
  if (detected) return detected;
  const code = trimmed.toLowerCase();
  if (["byn", "rub", "usd", "eur", "gbp"].includes(code)) return code;
  return null;
}

const cases = [
  ["17,00 Br", 17, "byn"],
  ["17.00 Br", 17, "byn"],
  ["$3.00", 3, "usd"],
  ["3,50 €", 3.5, "eur"],
  ["£12.99", 12.99, "gbp"],
  ["250 ₽", 250, "rub"],
  ["10", 10, null],
  ["1 234,56", 1234.56, null],
  ["1,234.56", 1234.56, null],
  ["BYN 8,40", 8.4, "byn"],
  ["", null, null],
  ["abc", null, null],
];

const bugs = [];
for (const [input, expectedValue, expectedHint] of cases) {
  const got = parseAmount(input);
  if (expectedValue == null) {
    if (got != null) bugs.push(`expected null for ${JSON.stringify(input)}, got ${JSON.stringify(got)}`);
    continue;
  }
  if (!got || got.value !== expectedValue) {
    bugs.push(`amount ${JSON.stringify(input)} → ${JSON.stringify(got)} expected value ${expectedValue}`);
  } else if ((got.currencyHint ?? null) !== expectedHint) {
    bugs.push(
      `hint ${JSON.stringify(input)} → ${got.currencyHint} expected ${expectedHint}`
    );
  }
}

const currencyCases = [
  ["BYN", "byn"],
  ["byn", "byn"],
  ["Br", "byn"],
  ["USD", "usd"],
  ["", null],
  ["  eur ", "eur"],
];
for (const [input, expected] of currencyCases) {
  const got = normalizeCurrencyCode(input);
  if (got !== expected) {
    bugs.push(`currency ${JSON.stringify(input)} → ${got} expected ${expected}`);
  }
}

if (bugs.length) {
  console.error("FAIL intent-amount-selftest");
  for (const b of bugs) console.error(" -", b);
  process.exit(1);
}
console.log(`PASS  intent-amount-selftest (${cases.length} amounts, ${currencyCases.length} currencies)`);
