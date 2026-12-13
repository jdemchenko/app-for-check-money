/**
 * QuietConfirm unification + Dynamic Type / rotor / contrast gates.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const views = path.join(root, "AppForCheckMoney/Views");

let failures = 0;
function check(ok, msg) {
  if (ok) console.log(`PASS  ${msg}`);
  else {
    console.error(`FAIL  ${msg}`);
    failures += 1;
  }
}

function walk(dir, out = []) {
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, ent.name);
    if (ent.isDirectory()) walk(p, out);
    else if (ent.name.endsWith(".swift")) out.push(p);
  }
  return out;
}

const files = walk(views);
const mustUseQuiet = [
  "GoalsView.swift",
  "DebtsView.swift",
  "CategoriesView.swift",
  "RecurringListView.swift",
  "AccountsView.swift",
  "HistoryView.swift",
  "SettingsView.swift",
];

function usesAppConfirm(src) {
  return (
    src.includes("QuietConfirmOverlay") ||
    src.includes("AppConfirmationDialog") ||
    src.includes("AppConfirmChoiceOverlay")
  );
}

for (const name of mustUseQuiet) {
  const file = files.find((f) => f.endsWith(name));
  check(!!file, `found ${name}`);
  if (!file) continue;
  const src = fs.readFileSync(file, "utf8");
  check(usesAppConfirm(src), `${name} uses AppConfirmationDialog / QuietConfirm`);
  if (name === "SettingsView.swift" || name === "HistoryView.swift") {
    const withoutImport = src.replace(
      /\.confirmationDialog\(\s*L10n\.string\("import\.modeTitle"\)[\s\S]*?\}\s*message:[\s\S]*?\n\s*\}/g,
      ""
    );
    const leftover = withoutImport.match(/\.confirmationDialog\(/g) || [];
    check(leftover.length === 0, `${name} has no delete/reset confirmationDialog`);
  } else {
    check(!src.includes(".confirmationDialog("), `${name} has no confirmationDialog`);
  }
}

const settings = fs.readFileSync(path.join(views, "SettingsView.swift"), "utf8");
check(settings.includes("AppConfirmChoiceOverlay"), "Settings uses choice overlay for learning/merchant reset");
check(settings.includes("LearnedMemoryResetSheet"), "Settings opens selective reset sheet");
check(settings.includes("common.resetAll") && settings.includes("common.select"), "Settings choice uses short reset/select verbs");
check(!settings.includes('confirmTitle: L10n.string("category.learning.reset")'), "Settings confirm does not reuse long category reset label");
check(!settings.includes('confirmTitle: L10n.string("applePay.merchantRules.reset")'), "Settings confirm does not reuse long merchant reset label");

const panel = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/QuietConfirmPanel.swift"),
  "utf8"
);
check(panel.includes("struct QuietConfirmOverlay"), "QuietConfirmOverlay defined");
check(panel.includes("typealias AppConfirmationDialog"), "AppConfirmationDialog alias defined");
check(panel.includes("struct AppConfirmChoiceOverlay"), "AppConfirmChoiceOverlay defined");
check(panel.includes("func appConfirm("), "View.appConfirm modifier defined");
check(panel.includes("lineLimit(1)"), "confirm buttons keep short single-line titles");
check(panel.includes("cardOpaque"), "QuietConfirm opaque path for Reduce Transparency");
check(panel.includes("filled"), "QuietConfirmButtonChrome supports filled Save");

const picker = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/LearnedMemoryResetSheet.swift"),
  "utf8"
);
check(picker.includes("common.resetCount"), "picker Reset (N) uses short count title");
check(picker.includes("swipeActions"), "picker supports swipe-to-reset one row");
check(picker.includes("ContentUnavailableView"), "picker has empty state");

const batch = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/VoiceBatchConfirmView.swift"),
  "utf8"
);
check(
  batch.includes("QuietConfirmButtonChrome") && !batch.includes("BatchConfirmButtonChrome"),
  "VoiceBatch reuses QuietConfirm chrome"
);

const home = fs.readFileSync(path.join(root, "AppForCheckMoney/Views/HomeView.swift"), "utf8");
check(
  home.includes("@ScaledMetric(relativeTo: .largeTitle) private var balanceSize"),
  "Home hero uses ScaledMetric balanceSize"
);
check(home.includes("dynamicTypeSize.isAccessibilitySize"), "Home hero respects accessibility Dynamic Type");

const stats = fs.readFileSync(path.join(root, "AppForCheckMoney/Views/StatsView.swift"), "utf8");
check(
  stats.includes("@ScaledMetric(relativeTo: .title) private var totalsSize"),
  "Stats totals use ScaledMetric"
);
check(stats.includes("metalPrimary(colorScheme, increased:"), "Stats metalPrimary Increase Contrast");

const history = fs.readFileSync(path.join(root, "AppForCheckMoney/Views/HistoryView.swift"), "utf8");
check(history.includes("accessibilityRotor"), "History has accessibilityRotor");
check(
  history.includes('accessibilityAction(named: L10n.string("common.delete"))'),
  "History delete accessibilityAction"
);

const categories = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/CategoriesView.swift"),
  "utf8"
);
check(categories.includes("accessibilityRotor"), "Categories has accessibilityRotor");
check(categories.includes("categoryAccessibilityRow"), "Categories accessibility-size stack layout");

const theme = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/Theme.swift"),
  "utf8"
);
check(theme.includes("quietBorderWidth"), "Theme quietBorderWidth for Increase Contrast");
check(theme.includes("hairline(_ scheme: ColorScheme, increased"), "Theme hairline Increase Contrast");
check(theme.includes("moneyInk(isIncome"), "Theme moneyInk Differentiate Without Color");
check(theme.includes("metalMoneyInk"), "Theme metalMoneyInk Differentiate Without Color");
check(theme.includes('dark: "5AE08A"'), "metalIncome dark matches vivid emerald (not mint wash)");
check(theme.includes('dark: "FF6B6B"'), "metalExpense dark is saturated crimson (not dusty rose)");
check(theme.includes('darkIncreased: "FF8080"'), "metalExpense dark IC stays saturated red");
check(theme.includes('light: "145A32"'), "metalIncome light deepened for Overview AA");
check(theme.includes('light: "9B1C14"'), "metalExpense light matches glass IC crimson");
check(theme.includes("struct QuietTrackHatch"), "Theme QuietTrackHatch for over-budget DwC");
check(
  theme.includes("colorSchemeContrast") && theme.includes("labelSecondary(scheme, increased:"),
  "themeSecondary respects Increase Contrast"
);

check(home.includes("accessibilityDifferentiateWithoutColor"), "Home reads Differentiate Without Color");
check(home.includes("QuietTrackHatch"), "Home budget track hatches when DwC + over");
check(stats.includes("accessibilityDifferentiateWithoutColor"), "Stats reads Differentiate Without Color");
check(stats.includes("moneyKindSymbol"), "Stats income/expense use non-color symbols");
check(stats.includes("metalMoneyInk"), "Stats Overview uses metalMoneyInk");
check(stats.includes("increased: increased"), "Stats metalMoneyInk passes Increase Contrast");
check(
  stats.includes("metalExpense(colorScheme") && !/metalIncome\(colorScheme/.test(stats),
  "Stats daily expense bars use metalExpense (not metalIncome)"
);

const monthSummary = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/MonthSummaryCardView.swift"),
  "utf8"
);
check(monthSummary.includes("metalMoneyInk"), "Month summary card uses metalMoneyInk");
check(
  monthSummary.includes("increased: increased"),
  "Month summary metalMoneyInk respects Increase Contrast"
);
check(
  monthSummary.includes("metalSecondary(colorScheme, increased: increased)"),
  "Month summary top-N index uses metalSecondary (not raw tertiary)"
);
check(
  monthSummary.includes("accessibilityReduceMotion"),
  "Month summary entrance respects Reduce Motion"
);
check(
  monthSummary.includes("barProgress") || monthSummary.includes("row.share"),
  "Month summary shows quiet category progress"
);
check(stats.includes("StatsExportPreviewSheet"), "Stats opens export preview sheet");

const spaces = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/SpacesView.swift"),
  "utf8"
);
check(
  spaces.includes("accessibilityDifferentiateWithoutColor"),
  "Spaces shared budget reads Differentiate Without Color"
);
check(spaces.includes("themeSecondary()"), "Spaces secondary labels densify with Increase Contrast");
check(spaces.includes("moneyInk("), "Spaces balance / tx use moneyInk for DwC");

const workflow = fs.readFileSync(
  path.join(root, ".github/workflows/ios-build.yml"),
  "utf8"
);
check(
  workflow.includes("home-dark-dwc") && workflow.includes("DifferentiateWithoutColor"),
  "CI captures Differentiate Without Color home/stats screenshots"
);

const share = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/MonthSummaryShare.swift"),
  "utf8"
);
check(
  share.includes("forceIncreasedContrast"),
  "Month summary share PNG passes Increase Contrast explicitly"
);
check(
  share.includes("allowAccessingOriginalFile: true"),
  "Month summary ShareLink allows original PNG file access"
);
check(
  share.includes("DataRepresentation(exportedContentType: .png)"),
  "Month summary ShareLink exports PNG DataRepresentation"
);
check(
  stats.includes("showExportSheet") && stats.includes('square.and.arrow.up'),
  "Stats export lives in toolbar Share button"
);
check(
  !stats.includes("monthCardExpanded") && !stats.includes("monthSummaryCompact"),
  "Stats no longer embeds month summary card"
);

const milestone = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/QuietMilestoneOverlay.swift"),
  "utf8"
);
check(
  milestone.includes("labelSecondary(colorScheme, increased:"),
  "Quiet milestone body uses denser secondary on Increase Contrast"
);
check(history.includes("a11y.rotor.income"), "History income accessibilityRotor");
check(history.includes("a11y.rotor.expense"), "History expense accessibilityRotor");

const row = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/TransactionRowView.swift"),
  "utf8"
);
check(row.includes("accessibilityDifferentiateWithoutColor"), "TransactionRow Differentiates Without Color");

const perf = fs.readFileSync(path.join(root, "scripts/home-perf-selftest.mjs"), "utf8");
check(perf.includes("live"), "home-perf selftest still present");

for (const lang of ["en", "ru", "be"]) {
  const strings = fs.readFileSync(
    path.join(root, `AppForCheckMoney/Resources/${lang}.lproj/Localizable.strings`),
    "utf8"
  );
  check(strings.includes('"a11y.rotor.income"'), `${lang} a11y.rotor.income`);
  check(strings.includes('"a11y.rotor.expense"'), `${lang} a11y.rotor.expense`);
}
const ru = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Resources/ru.lproj/Localizable.strings"),
  "utf8"
);
check(!ru.includes("ё"), "ru Localizable has no ё");

if (failures) {
  console.error(`\n${failures} quiet-confirm selftest failure(s)`);
  process.exit(1);
}
console.log("\nAll quiet-confirm / a11y polish checks passed.");
