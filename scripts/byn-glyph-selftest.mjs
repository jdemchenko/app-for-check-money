/**
 * Guard: BYN UI amounts must render via BynText / BynCurrencySymbol.attributed
 * (explicit Font.custom run on U+E000). Cascade-only .font(BynCurrencySymbol…) on
 * Text(MoneyFormat…) is rejected — device drops cascade with monospacedDigit/rounded.
 *
 * Also verifies CheckMoneyBYN.ttf cmap contains U+E000 and PostScript name CheckMoneyBYN.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const ttfPath = path.join(root, "Shared/Fonts/CheckMoneyBYN.ttf");

function walk(dir, out = []) {
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    if (ent.name === ".git" || ent.name === "node_modules") continue;
    const p = path.join(dir, ent.name);
    if (ent.isDirectory()) walk(p, out);
    else if (ent.name.endsWith(".swift")) out.push(p);
  }
  return out;
}

function readU32(buf, off) {
  return buf.readUInt32BE(off);
}
function readU16(buf, off) {
  return buf.readUInt16BE(off);
}

/** Minimal TrueType name + cmap reader (format 4 / 12). */
function inspectTtf(file) {
  const buf = fs.readFileSync(file);
  const numTables = readU16(buf, 4);
  const tables = {};
  for (let i = 0; i < numTables; i++) {
    const o = 12 + i * 16;
    const tag = buf.slice(o, o + 4).toString("ascii");
    tables[tag] = { offset: readU32(buf, o + 8), length: readU32(buf, o + 12) };
  }
  if (!tables.name || !tables.cmap) {
    throw new Error("TTF missing name/cmap");
  }

  // name
  const nOff = tables.name.offset;
  const count = readU16(buf, nOff + 2);
  const stringOffset = readU16(buf, nOff + 4);
  let psName = null;
  let family = null;
  for (let i = 0; i < count; i++) {
    const rec = nOff + 6 + i * 12;
    const platformID = readU16(buf, rec);
    const nameID = readU16(buf, rec + 6);
    const length = readU16(buf, rec + 8);
    const offset = readU16(buf, rec + 10);
    const start = nOff + stringOffset + offset;
    let s;
    if (platformID === 3) {
      s = buf.slice(start, start + length).toString("utf16le");
      // BE in file — swap
      const be = buf.slice(start, start + length);
      let out = "";
      for (let j = 0; j < be.length; j += 2) out += String.fromCharCode((be[j] << 8) | be[j + 1]);
      s = out;
    } else {
      s = buf.slice(start, start + length).toString("latin1");
    }
    if (nameID === 6) psName = s;
    if (nameID === 1) family = s;
  }

  // cmap — look for U+E000
  const cOff = tables.cmap.offset;
  const numTablesC = readU16(buf, cOff + 2);
  let hasE000 = false;
  for (let i = 0; i < numTablesC; i++) {
    const enc = cOff + 4 + i * 8;
    const subOffset = cOff + readU32(buf, enc + 4);
    const format = readU16(buf, subOffset);
    if (format === 4) {
      const segCountX2 = readU16(buf, subOffset + 6);
      const segCount = segCountX2 / 2;
      const endCountOff = subOffset + 14;
      const startCountOff = endCountOff + segCountX2 + 2;
      const idDeltaOff = startCountOff + segCountX2;
      const idRangeOff = idDeltaOff + segCountX2;
      for (let s = 0; s < segCount; s++) {
        const end = readU16(buf, endCountOff + s * 2);
        const start = readU16(buf, startCountOff + s * 2);
        if (0xe000 >= start && 0xe000 <= end) {
          hasE000 = true;
          break;
        }
      }
    } else if (format === 12) {
      const nGroups = readU32(buf, subOffset + 12);
      for (let g = 0; g < nGroups; g++) {
        const go = subOffset + 16 + g * 12;
        const start = readU32(buf, go);
        const end = readU32(buf, go + 4);
        if (0xe000 >= start && 0xe000 <= end) {
          hasE000 = true;
          break;
        }
      }
    }
  }
  return { psName, family, hasE000 };
}

const fontInfo = inspectTtf(ttfPath);
if (fontInfo.psName !== "CheckMoneyBYN" || fontInfo.family !== "CheckMoneyBYN") {
  console.error("TTF name mismatch:", fontInfo);
  process.exit(1);
}
if (!fontInfo.hasE000) {
  console.error("TTF cmap missing U+E000");
  process.exit(1);
}
console.log("PASS  ttf CheckMoneyBYN has U+E000 (ps/family CheckMoneyBYN)");

const amountRe =
  /MoneyFormat\.(?:currency|signed)|SharedMoneyFormat\.(?:currency|plainCurrency)|displaySymbol|currencySymbol|BynCurrencySymbol\.character/;
const skipContextRe = /accessibilityValue|accessibilityLabel|plainCurrency|plainSymbol|dayLabel/;
const bugs = [];

for (const file of walk(root)) {
  const rel = path.relative(root, file);
  if (rel.startsWith("Promo/") || rel.startsWith("site/")) continue;
  if (/ProfileEditView|ProfileAvatarCropView/.test(rel)) continue;
  // watchOS emits BYN as plain "Br" (CurrencyAmountFormat.prefersGraphicBynSymbol == false).
  // Custom CheckMoneyBYN / U+E000 is intentionally not required on Watch surfaces.
  if (rel.startsWith("CheckMoneyWatch/") || rel.startsWith("CheckMoneyWatchWidgets/")) {
    continue;
  }
  const lines = fs.readFileSync(file, "utf8").split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    if (!amountRe.test(line)) continue;
    if (skipContextRe.test(line)) continue;

    const lookBack = lines.slice(Math.max(0, i - 4), i + 1).join("\n");
    const lookAhead = lines.slice(i, Math.min(lines.length, i + 8)).join("\n");
    const window = lookBack + "\n" + lookAhead;

    // Must be UI Text-ish
    if (!/Text\s*\(|BynText\s*\(|ExpandableText|Picker|Label\s*\{|tag\s*\(/.test(window)) {
      continue;
    }
    // Lock Screen accessories intentionally use plain Text + systemSafe (no custom font).
    if (/systemSafe\s*:\s*true/.test(window) || /systemSafe\s*=\s*true/.test(window)) {
      continue;
    }
    // Plain Text with amount + cascade font is a bug
    if (/\bText\s*\(/.test(window) && !/BynText\s*\(/.test(window)) {
      if (/\.font\(\s*BynCurrencySymbol|\.font\(\s*AppTheme\.TypeScale\.money/.test(window)) {
        bugs.push(`${rel}:${i + 1}: Text+cascade font — use BynText → ${line.trim()}`);
      } else if (/MoneyFormat\.(?:currency|signed)|SharedMoneyFormat\.currency|displaySymbol|currencySymbol/.test(line)) {
        // Text(...) containing amount without BynText nearby
        if (/\bText\s*\(.*(?:MoneyFormat|SharedMoneyFormat|displaySymbol|currencySymbol)/.test(line) ||
            (/\bText\s*\(/.test(lookBack) && /MoneyFormat|SharedMoneyFormat|displaySymbol|currencySymbol/.test(line))) {
          bugs.push(`${rel}:${i + 1}: amount in Text without BynText → ${line.trim()}`);
        }
      }
    }
  }
}

// Native Picker / Menu / segmented cannot keep CheckMoneyBYN — PUA there is tofu.
const pickerBugs = [];
for (const file of walk(root)) {
  const rel = path.relative(root, file);
  if (rel.startsWith("Promo/") || rel.startsWith("site/")) continue;
  const src = fs.readFileSync(file, "utf8");
  // Rough block scan: Picker(...) { ... } containing displaySymbol / BynText+PUA amount
  const pickerRe = /Picker\s*\([\s\S]*?\{([\s\S]*?)\n\s*\}/g;
  let m;
  while ((m = pickerRe.exec(src))) {
    const body = m[1];
    if (/displaySymbol|BynCurrencySymbol\.character|MoneyFormat\.currency|SharedMoneyFormat\.currency/.test(body)) {
      // Allow only if body clearly uses plainCurrency / plainSymbol / .code / pickerLabel
      if (!/plainCurrency|plainSymbol|pickerLabel|\.code\b/.test(body) ||
          /displaySymbol|MoneyFormat\.currency|SharedMoneyFormat\.currency/.test(body)) {
        if (/displaySymbol|MoneyFormat\.currency(?!\s*\.plain)|SharedMoneyFormat\.currency(?!\s*\.plain)|BynCurrencySymbol\.character/.test(body)) {
          pickerBugs.push(`${rel}: Picker body embeds UI/PUA currency — use CurrencyChipPicker or plainCurrency/code`);
        }
      }
    }
  }
}

// Localizable currency.byn must not embed U+E000 (titles feed Menu/a11y).
const pua = "\uE000";
for (const loc of ["ru", "en", "be"]) {
  const p = path.join(root, `AppForCheckMoney/Resources/${loc}.lproj/Localizable.strings`);
  if (!fs.existsSync(p)) continue;
  const text = fs.readFileSync(p, "utf8");
  const line = text.split(/\r?\n/).find((l) => l.includes('"currency.byn"'));
  if (line && line.includes(pua)) {
    pickerBugs.push(`${path.relative(root, p)}: currency.byn contains U+E000 — use plain title + BynText for glyph`);
  }
}

if (bugs.length || pickerBugs.length) {
  console.error("BYN glyph self-test FAILED:");
  for (const b of bugs) console.error(" ", b);
  for (const b of pickerBugs) console.error(" ", b);
  process.exit(1);
}
// watchOS must keep BYN on the plain "Br" path (no PUA in shared format / BynText).
const watchFormat = fs.readFileSync(path.join(root, "Shared/CurrencyAmountFormat.swift"), "utf8");
if (!/#if os\(watchOS\)[\s\S]*prefersGraphicBynSymbol[\s\S]*return false/.test(watchFormat)
    && !/prefersGraphicBynSymbol[\s\S]*#if os\(watchOS\)[\s\S]*return false/.test(watchFormat)) {
  console.error("FAIL  CurrencyAmountFormat must disable BYN PUA on watchOS (prefersGraphicBynSymbol)");
  process.exit(1);
}
const bynSym = fs.readFileSync(path.join(root, "Shared/BynCurrencySymbol.swift"), "utf8");
if (!/#if os\(watchOS\)[\s\S]*plainifying/.test(bynSym)) {
  console.error("FAIL  BynCurrencySymbol.attributed must plainify U+E000 on watchOS");
  process.exit(1);
}
// Skip CTFontManager when UIAppFonts already loaded the face (GSFont duplicate warning).
if (!/UIFont\(name: fontName[\s\S]*CTFontManagerRegisterFontsForURL/.test(bynSym)) {
  console.error("FAIL  registerFontIfNeeded must check UIFont before CTFontManagerRegister");
  process.exit(1);
}
console.log("PASS  watchOS BYN uses Br (format + BynText plainify)");
console.log("PASS  registerFontIfNeeded skips duplicate CTFontManager when UIAppFonts loaded");
console.log("PASS  byn-glyph-selftest (amounts use BynText / attributed U+E000 runs)");
console.log("PASS  no PUA inside native Picker / currency.byn titles");
