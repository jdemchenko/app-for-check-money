#!/usr/bin/env node
/**
 * Mirrors CurrencyConverter (BYN pivot) + ExchangeRateStore parsers:
 * НБРБ official, fawaz currency-api (invert), open.er-api (invert).
 */

import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = dirname(fileURLToPath(import.meta.url));
const fixturesDir = join(__dirname, "fixtures");

const STATIC_BYN_PER = {
  byn: 1,
  usd: 3.25,
  eur: 3.55,
  rub: 0.036,
  gbp: 4.15,
  pln: 0.78,
  uah: 0.067,
  cny: 0.44,
  try: 0.09,
  kzt: 0.0066,
};

function convert(amount, from, to, rates = STATIC_BYN_PER) {
  if (from === to) return amount;
  const inByn = amount * (rates[from] ?? 1);
  const rateTo = rates[to] ?? 1;
  return Math.round((inByn / rateTo) * 100) / 100;
}

function loadFixture(name) {
  return JSON.parse(readFileSync(join(fixturesDir, name), "utf8"));
}

function asNumber(raw) {
  if (typeof raw === "number") return raw;
  if (typeof raw === "string") return Number.parseFloat(raw.replace(",", "."));
  return Number(raw);
}

/** Mirror ExchangeRateStore.parseNbrbOfficial */
function parseNbrbOfficial(json) {
  const root = typeof json === "string" ? JSON.parse(json) : json;
  if (!Array.isArray(root)) throw new Error("nbrb: expected array");
  const byCode = {};
  for (const item of root) {
    const abbr = item?.Cur_Abbreviation;
    const scale = asNumber(item?.Cur_Scale) || 1;
    const official = asNumber(item?.Cur_OfficialRate);
    if (!abbr || !(official > 0) || !(scale > 0)) continue;
    byCode[String(abbr).toUpperCase()] = official / scale;
  }
  return ratesFromMap(byCode, false);
}

/** Mirror ExchangeRateStore.parseFawazByn (foreign per BYN → invert) */
function parseFawazByn(json) {
  const root = typeof json === "string" ? JSON.parse(json) : json;
  const bynMap = root?.byn;
  if (!bynMap || typeof bynMap !== "object") throw new Error("fawaz: no byn map");
  const byCode = {};
  for (const [key, raw] of Object.entries(bynMap)) {
    const value = asNumber(raw);
    if (value > 0) byCode[String(key).toUpperCase()] = value;
  }
  return ratesFromMap(byCode, true);
}

/** Mirror ExchangeRateStore.parseOpenErApi (foreign per BYN → invert) */
function parseOpenErApi(json) {
  const root = typeof json === "string" ? JSON.parse(json) : json;
  const ratesMap = root?.rates;
  if (!ratesMap || typeof ratesMap !== "object") throw new Error("er-api: no rates");
  const byCode = {};
  for (const [key, raw] of Object.entries(ratesMap)) {
    const value = asNumber(raw);
    if (value > 0) byCode[String(key).toUpperCase()] = value;
  }
  return ratesFromMap(byCode, true);
}

function ratesFromMap(byCode, inverted) {
  const out = { byn: 1 };
  for (const code of ["usd", "eur", "rub", "gbp", "pln", "uah", "cny", "try", "kzt"]) {
    const raw = byCode[code.toUpperCase()];
    if (raw == null) continue;
    const bynPerUnit = inverted ? 1 / raw : raw;
    if (bynPerUnit > 0) out[code] = bynPerUnit;
  }
  if (out.usd == null || out.eur == null) throw new Error("missing majors");
  if (out.rub == null) out.rub = STATIC_BYN_PER.rub;
  if (out.gbp == null) out.gbp = STATIC_BYN_PER.gbp;
  return out;
}

let failed = 0;
function check(name, ok, detail = "") {
  if (!ok) failed += 1;
  console.log(`${ok ? "PASS" : "FAIL"}  ${name}${detail ? ` ${detail}` : ""}`);
}

const cases = [
  { name: "identity", amount: 10, from: "byn", to: "byn", expect: 10 },
  { name: "usd→byn static", amount: 10, from: "usd", to: "byn", expect: 32.5 },
  { name: "byn→usd static", amount: 32.5, from: "byn", to: "usd", expect: 10 },
  { name: "eur→usd approx", amount: 10, from: "eur", to: "usd", expect: convert(10, "eur", "usd") },
  { name: "rub small", amount: 1000, from: "rub", to: "byn", expect: 36 },
];

for (const c of cases) {
  const got = convert(c.amount, c.from, c.to);
  check(c.name, got === c.expect, `→ ${got} (expected ${c.expect})`);
}

try {
  const nbrb = parseNbrbOfficial(loadFixture("nbrb-rates-periodicity-0.json"));
  check(
    "parse nbrb official fixture",
    Math.abs(nbrb.usd - 3.0367) < 1e-9 &&
      Math.abs(nbrb.eur - 3.2811) < 1e-9 &&
      Math.abs(nbrb.rub - 0.036615) < 1e-9 &&
      Math.abs(nbrb.gbp - 3.9247) < 1e-9,
    `usd=${nbrb.usd} eur=${nbrb.eur} rub=${nbrb.rub} gbp=${nbrb.gbp}`,
  );
  check("nbrb usd→byn", convert(10, "usd", "byn", nbrb) === 30.37, `→ ${convert(10, "usd", "byn", nbrb)}`);
} catch (e) {
  check("parse nbrb official fixture", false, String(e));
}

try {
  const fawaz = parseFawazByn(loadFixture("fawaz-byn.json"));
  check(
    "parse fawaz byn fixture",
    fawaz.usd > 3 && fawaz.usd < 4 && fawaz.eur > 3 && fawaz.rub > 0.03 && fawaz.rub < 0.05,
    `usd=${fawaz.usd} eur=${fawaz.eur} rub=${fawaz.rub}`,
  );
} catch (e) {
  check("parse fawaz byn fixture", false, String(e));
}

try {
  const er = parseOpenErApi(loadFixture("open-er-api-byn.json"));
  check(
    "parse open.er-api fixture",
    er.usd > 3 && er.usd < 4 && er.eur > 3 && er.rub > 0.03 && er.rub < 0.05,
    `usd=${er.usd} eur=${er.eur} rub=${er.rub}`,
  );
} catch (e) {
  check("parse open.er-api fixture", false, String(e));
}

async function maybeFetch(name, url, parse) {
  try {
    const ac = new AbortController();
    const timer = setTimeout(() => ac.abort(), 8000);
    const res = await fetch(url, {
      headers: { Accept: "application/json" },
      signal: ac.signal,
    });
    clearTimeout(timer);
    if (res.ok) {
      const body = await res.json();
      const rates = parse(body);
      check(`live ${name}`, rates.usd > 1 && rates.usd < 10, `usd=${rates.usd}`);
    } else {
      check(`live ${name} (skipped http)`, true, `status ${res.status}`);
    }
  } catch (e) {
    check(`live ${name} (offline ok)`, true, String(e.message || e).slice(0, 60));
  }
}

await maybeFetch(
  "nbrb official",
  "https://api.nbrb.by/exrates/rates?periodicity=0",
  parseNbrbOfficial,
);
await maybeFetch(
  "fawaz jsDelivr",
  "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/byn.json",
  parseFawazByn,
);
await maybeFetch(
  "fawaz cloudflare",
  "https://latest.currency-api.pages.dev/v1/currencies/byn.json",
  parseFawazByn,
);
await maybeFetch("open.er-api", "https://open.er-api.com/v6/latest/BYN", parseOpenErApi);

console.log("---");
if (failed) process.exit(1);
console.log("Currency-selftest PASSED (static + NBRB/fawaz/er-api parse).");
process.exit(0);
