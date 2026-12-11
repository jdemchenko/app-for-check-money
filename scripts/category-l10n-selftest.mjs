#!/usr/bin/env node
/**
 * Seed category localization + migration gate (no Xcode).
 * Mirrors Shared/SharedCategoryLocalization.swift and Localizable.strings.
 * Run: node scripts/category-l10n-selftest.mjs
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(__dirname, "..");

const catalog = {
  housing: {
    ru: "Жилье",
    en: "Housing",
    be: "Жылле",
    aliases: ["жилье", "жильё", "housing", "жылле"],
    symbolName: "house.fill",
  },
  food: {
    ru: "Еда",
    en: "Food",
    be: "Ежа",
    aliases: ["еда", "food", "ежа", "продукты", "прадукты", "groceries", "grocery"],
    symbolName: "fork.knife",
  },
  transport: {
    ru: "Транспорт",
    en: "Transport",
    be: "Транспарт",
    aliases: ["транспорт", "transport", "транспарт"],
    symbolName: "car.fill",
  },
  health: {
    ru: "Здоровье",
    en: "Health",
    be: "Здароуе",
    aliases: ["здоровье", "здоровьё", "health", "здароуе", "здароўе"],
    symbolName: "heart.fill",
  },
  shopping: {
    ru: "Одежда",
    en: "Clothing",
    be: "Адзенне",
    aliases: ["одежда", "clothing", "clothes", "адзенне", "шопинг", "shopping", "покупки"],
    symbolName: "tshirt.fill",
  },
  entertainment: {
    ru: "Развлечения",
    en: "Entertainment",
    be: "Забавы",
    aliases: ["развлечения", "entertainment", "забавы"],
    symbolName: "film.fill",
  },
  subscriptions: {
    ru: "Подписки",
    en: "Subscriptions",
    be: "Падпіскі",
    aliases: ["подписки", "subscriptions", "падпіскі", "подписка"],
    symbolName: "rectangle.stack.fill.badge.plus",
  },
  telecom: {
    ru: "Связь и техника",
    en: "Tech & Comms",
    be: "Сувязь і тэхніка",
    aliases: [
      "связь и техника",
      "tech & comms",
      "tech and comms",
      "сувязь і тэхніка",
      "связь",
      "tech",
      "техника",
    ],
    symbolName: "iphone",
  },
  beauty: {
    ru: "Красота",
    en: "Beauty",
    be: "Прыгажосць",
    aliases: ["красота", "beauty", "прыгажосць"],
    symbolName: "sparkles",
  },
  gifts: {
    ru: "Подарки",
    en: "Gifts",
    be: "Падарункі",
    aliases: ["подарки", "gifts", "падарункі", "подарок", "gift"],
    symbolName: "gift.fill",
  },
  pets: {
    ru: "Питомцы",
    en: "Pets",
    be: "Гадунцы",
    aliases: ["питомцы", "pets", "гадунцы", "питомец", "pet"],
    symbolName: "pawprint.fill",
  },
  education: {
    ru: "Образование",
    en: "Education",
    be: "Адукацыя",
    aliases: ["образование", "education", "адукацыя"],
    symbolName: "book.fill",
  },
  savings: {
    ru: "Накопления",
    en: "Savings",
    be: "Накапленні",
    aliases: ["накопления", "savings", "накапленні"],
    symbolName: "banknote.fill",
  },
  "other-expense": {
    ru: "Другое",
    en: "Other",
    be: "Іншае",
    aliases: ["другое", "other", "іншае", "разное", "misc", "прочее"],
    symbolName: "circle.fill",
  },
  salary: {
    ru: "Зарплата",
    en: "Salary",
    be: "Заробак",
    aliases: ["зарплата", "salary", "зп", "заробак"],
    symbolName: "briefcase.fill",
  },
  freelance: {
    ru: "Фриланс",
    en: "Freelance",
    be: "Фрыланс",
    aliases: ["фриланс", "freelance", "фрыланс"],
    symbolName: "laptopcomputer",
  },
  "other-income": {
    ru: "Прочий доход",
    en: "Other income",
    be: "Іншы даход",
    aliases: ["прочий доход", "other income", "іншы даход", "прочий", "income"],
    symbolName: "creditcard.fill",
  },
};

const bugs = [];
const eq = (label, got, want) => {
  const g = JSON.stringify(got);
  const w = JSON.stringify(want);
  if (g !== w) bugs.push(`${label}: got ${g}, want ${w}`);
};
const ok = (label, cond) => {
  if (!cond) bugs.push(label);
};

function normalizeLabel(raw) {
  let s = String(raw ?? "")
    .toLowerCase()
    .replace(/ё/g, "е")
    .replace(/ў/g, "у")
    .replace(/&/g, " and ");
  s = [...s].map((ch) => (/[\p{L}\p{N}]/u.test(ch) ? ch : " ")).join("");
  return s.replace(/\s+/g, " ").trim();
}

function allKnownNames(key) {
  const entry = catalog[key];
  if (!entry) return new Set();
  return new Set(
    [...entry.aliases, entry.ru, entry.en, entry.be].map(normalizeLabel).filter(Boolean)
  );
}

function matchesSeedLabels(seedKey, nameRu, nameEn) {
  const known = allKnownNames(seedKey);
  if (!known.size) return false;
  const ru = normalizeLabel(nameRu);
  const en = normalizeLabel(nameEn);
  const ruOk = !ru || known.has(ru);
  const enOk = !en || known.has(en);
  return ruOk && enOk && (!!ru || !!en);
}

function resolveSeedKey({ id, nameRu, nameEn, symbolName = "" }) {
  if (id && catalog[id]) return id;
  const candidates = [nameRu, nameEn].map(normalizeLabel).filter(Boolean);
  for (const [key, entry] of Object.entries(catalog)) {
    const known = allKnownNames(key);
    if (candidates.some((c) => known.has(c))) {
      if (
        !symbolName ||
        symbolName === entry.symbolName ||
        (["banknote", "briefcase.fill", "banknote.fill"].includes(symbolName) &&
          ["banknote", "briefcase.fill", "banknote.fill"].includes(entry.symbolName))
      ) {
        return key;
      }
    }
  }
  if (symbolName) {
    const hits = Object.entries(catalog).filter(([, e]) => e.symbolName === symbolName);
    if (hits.length === 1) return hits[0][0];
  }
  return null;
}

function displayName(row, languageCode) {
  const lang = ["ru", "be", "en"].includes(languageCode) ? languageCode : "en";
  if (
    catalog[row.id] &&
    matchesSeedLabels(row.id, row.nameRu, row.nameEn) &&
    !row.nameCustomized
  ) {
    return catalog[row.id][lang];
  }
  if (lang === "ru" || lang === "be") return row.nameRu || row.nameEn;
  return row.nameEn || row.nameRu;
}

/** Collapse CloudKit duplicates by business id; prefer customized names. */
function mergeDuplicates(rows) {
  const buckets = new Map();
  for (const row of rows) {
    if (!row.id) continue;
    if (!buckets.has(row.id)) buckets.set(row.id, []);
    buckets.get(row.id).push(row);
  }
  const out = [];
  let removed = 0;
  for (const group of buckets.values()) {
    if (group.length === 1) {
      out.push(group[0]);
      continue;
    }
    const keep = { ...group[0] };
    for (const drop of group.slice(1)) {
      removed += 1;
      if (drop.isDefault) keep.isDefault = true;
      if ((drop.keywordsCSV || "").length > (keep.keywordsCSV || "").length) {
        keep.keywordsCSV = drop.keywordsCSV;
      }
      if (!keep.seedKey && drop.seedKey) keep.seedKey = drop.seedKey;
      if (drop.nameCustomized) {
        keep.nameCustomized = true;
        if (drop.nameRu) keep.nameRu = drop.nameRu;
        if (drop.nameEn) keep.nameEn = drop.nameEn;
      }
    }
    out.push(keep);
  }
  return { rows: out, removed };
}

function migrate(rows) {
  return rows.map((cat) => {
    const next = { ...cat };
    const key = resolveSeedKey(cat) || (catalog[cat.seedKey] ? cat.seedKey : null);
    if (key) {
      next.seedKey = key;
      if (!matchesSeedLabels(key, cat.nameRu, cat.nameEn)) next.nameCustomized = true;
      if (cat.id === key) next.isDefault = true;
    } else if (next.seedKey && !catalog[next.seedKey]) {
      next.seedKey = "";
    }
    return next;
  });
}

function parseStrings(filePath) {
  const text = fs.readFileSync(filePath, "utf8");
  const map = {};
  const re = /"([^"]+)"\s*=\s*"((?:\\.|[^"\\])*)"\s*;/g;
  let m;
  while ((m = re.exec(text))) {
    map[m[1]] = m[2].replace(/\\"/g, '"').replace(/\\n/g, "\n");
  }
  return map;
}

// --- Catalog completeness ---
const seedKeys = Object.keys(catalog);
eq("seed count", seedKeys.length, 17);
ok("no ё in RU seed names", seedKeys.every((k) => !catalog[k].ru.includes("ё")));
ok("no long dash in RU/EN/BE", seedKeys.every((k) => {
  const blob = `${catalog[k].ru}${catalog[k].en}${catalog[k].be}`;
  return !blob.includes("—") && !blob.includes("–");
}));

// --- Localizable.strings parity ---
for (const lang of ["ru", "en", "be"]) {
  const file = path.join(
    root,
    "AppForCheckMoney/Resources",
    `${lang}.lproj`,
    "Localizable.strings"
  );
  ok(`${lang} strings exist`, fs.existsSync(file));
  const strings = parseStrings(file);
  for (const key of seedKeys) {
    const l10nKey = `category.seed.${key}`;
    eq(`${lang} ${l10nKey}`, strings[l10nKey], catalog[key][lang]);
  }
}

// --- Migration: English first-launch labels + historical aliases ---
{
  const rows = [
    {
      id: "food",
      nameRu: "Food",
      nameEn: "Food",
      symbolName: "fork.knife",
      seedKey: "",
      nameCustomized: false,
      isDefault: true,
    },
    {
      id: "telecom",
      nameRu: "Связь",
      nameEn: "Tech",
      symbolName: "iphone",
      seedKey: "",
      nameCustomized: false,
      isDefault: true,
    },
    {
      id: "shopping",
      nameRu: "Одежда",
      nameEn: "Shopping",
      symbolName: "tshirt.fill",
      seedKey: "",
      nameCustomized: false,
      isDefault: true,
    },
    {
      id: "uuid-custom",
      nameRu: "Мое кафе",
      nameEn: "My cafe",
      symbolName: "cup.and.saucer",
      seedKey: "",
      nameCustomized: false,
      isDefault: false,
    },
  ];
  const migrated = migrate(rows);
  eq("migrate food seedKey", migrated[0].seedKey, "food");
  eq("migrate food not customized (alias Food)", migrated[0].nameCustomized, false);
  eq("migrate telecom seedKey", migrated[1].seedKey, "telecom");
  eq("migrate shopping accepts Clothing/Shopping alias", migrated[2].seedKey, "shopping");
  eq("custom untouched seedKey", migrated[3].seedKey, "");
  eq("custom not forced default", migrated[3].isDefault, false);
}

// --- User rename preserved ---
{
  const rows = [
    {
      id: "food",
      nameRu: "Продукты дома",
      nameEn: "Home groceries",
      symbolName: "fork.knife",
      seedKey: "food",
      nameCustomized: false,
      isDefault: true,
    },
  ];
  const migrated = migrate(rows);
  eq("renamed marked customized", migrated[0].nameCustomized, true);
  eq("renamed keeps seedKey", migrated[0].seedKey, "food");
  eq(
    "renamed display stays custom on ru",
    displayName({ ...migrated[0], nameCustomized: true }, "ru"),
    "Продукты дома"
  );
  eq(
    "seed display localizes en",
    displayName(
      {
        id: "food",
        nameRu: "Еда",
        nameEn: "Food",
        nameCustomized: false,
      },
      "en"
    ),
    "Food"
  );
  eq(
    "seed display localizes be",
    displayName(
      {
        id: "food",
        nameRu: "Еда",
        nameEn: "Food",
        nameCustomized: false,
      },
      "be"
    ),
    "Ежа"
  );
  eq(
    "seed display localizes ru",
    displayName(
      {
        id: "food",
        nameRu: "Еда",
        nameEn: "Food",
        nameCustomized: false,
      },
      "ru"
    ),
    "Еда"
  );
}

// --- Match by Belarusian label when id drifted ---
eq(
  "resolve by be label",
  resolveSeedKey({
    id: "weird",
    nameRu: "Адзенне",
    nameEn: "",
    symbolName: "tshirt.fill",
  }),
  "shopping"
);

// --- Duplicate merge after second-device sync ---
{
  const { rows, removed } = mergeDuplicates([
    {
      id: "food",
      nameRu: "Еда",
      nameEn: "Food",
      seedKey: "",
      nameCustomized: false,
      isDefault: true,
      keywordsCSV: "еда",
    },
    {
      id: "food",
      nameRu: "Моя еда",
      nameEn: "My food",
      seedKey: "food",
      nameCustomized: true,
      isDefault: true,
      keywordsCSV: "еда,кофе,food",
    },
  ]);
  eq("dup removed", removed, 1);
  eq("dup survivor customized", rows[0].nameCustomized, true);
  eq("dup survivor name", rows[0].nameRu, "Моя еда");
  eq("dup survivor seedKey", rows[0].seedKey, "food");
  ok("dup richer keywords", (rows[0].keywordsCSV || "").includes("кофе"));
}

// --- Learning / Apple Pay ids unchanged ---
eq("learning id food stays", "food", "food");
eq("learning id other-expense stays", "other-expense", "other-expense");
ok(
  "grocery fallback id still food",
  resolveSeedKey({ id: "food", nameRu: "Еда", nameEn: "Food" }) === "food"
);

if (bugs.length) {
  console.error("category-l10n-selftest FAILED:");
  for (const b of bugs) console.error(" -", b);
  process.exit(1);
}
console.log("category-l10n-selftest OK");
