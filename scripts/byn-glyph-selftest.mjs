/**
 * Guard: BYN UI amounts must use CheckMoneyBYN cascade (BynCurrencySymbol / AppTheme.TypeScale).
 * Fails if MoneyFormat / SharedMoneyFormat / displaySymbol / currencySymbol Text is followed
 * by a .font(...) that does not mention BynCurrencySymbol or AppTheme.TypeScale / moneyHero|moneyTitle.
 *
 * AccessibilityValue strings are ignored (VoiceOver, not drawn glyphs).
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

function walk(dir, out = []) {
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    if (ent.name === ".git" || ent.name === "node_modules") continue;
    const p = path.join(dir, ent.name);
    if (ent.isDirectory()) walk(p, out);
    else if (ent.name.endsWith(".swift")) out.push(p);
  }
  return out;
}

const amountRe =
  /MoneyFormat\.(?:currency|signed|plainCurrency)|SharedMoneyFormat\.(?:currency|plainCurrency)|displaySymbol|currencySymbol|BynCurrencySymbol\.character/;
const fontRe = /\.font\(/;
const okFontRe = /BynCurrencySymbol|AppTheme\.TypeScale|moneyHero|moneyTitle/;
const skipContextRe = /accessibilityValue|accessibilityLabel|plainCurrency|plainSymbol/;

const bugs = [];
for (const file of walk(root)) {
  const rel = path.relative(root, file);
  if (rel.startsWith("Promo/") || rel.startsWith("site/")) continue;
  const lines = fs.readFileSync(file, "utf8").split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    if (!amountRe.test(line)) continue;
    if (skipContextRe.test(line)) continue;
    // Look ahead for .font on this or following lines (same statement / modifiers).
    let window = "";
    for (let j = i; j < Math.min(i + 8, lines.length); j++) {
      window += lines[j] + "\n";
      if (fontRe.test(lines[j])) {
        if (!okFontRe.test(window) && !skipContextRe.test(window)) {
          // Ignore pure non-UI string building without Text(
          const lookBack = lines.slice(Math.max(0, i - 3), i + 1).join("\n");
          if (!/Text\s*\(|Text\s*\{|Label\s*\{|ExpandableText|Picker|tag\s*\(/.test(lookBack + window)) {
            break;
          }
          bugs.push(`${rel}:${i + 1}: amount UI font missing BYN cascade → ${lines[j].trim()}`);
        }
        break;
      }
      // Stop at blank line or new statement that isn't a modifier
      if (j > i && /^\S/.test(lines[j]) && !/^\s*\./.test(lines[j])) break;
    }
  }
}

if (bugs.length) {
  console.error("BYN glyph self-test FAILED:");
  for (const b of bugs) console.error(" ", b);
  process.exit(1);
}
console.log("PASS  byn-glyph-selftest (MoneyFormat UI fonts use BynCurrencySymbol cascade)");
