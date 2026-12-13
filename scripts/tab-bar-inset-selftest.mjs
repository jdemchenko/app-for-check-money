#!/usr/bin/env node
/**
 * Guards floating Liquid Glass tab bar / sheet bottom clearance:
 * last Form section cards must not clip; soft bottom scroll edge must not ghost.
 * `liquidScreen` / `metalListScreen` bake in `tabRootScrollFit`.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const read = (rel) => fs.readFileSync(path.join(root, rel), "utf8");

let failed = 0;
const check = (cond, msg) => {
  if (!cond) {
    console.error(`FAIL: ${msg}`);
    failed += 1;
  } else {
    console.log(`ok: ${msg}`);
  }
};

const theme = read("AppForCheckMoney/Views/Components/Theme.swift");
const home = read("AppForCheckMoney/Views/HomeView.swift");
const stats = read("AppForCheckMoney/Views/StatsView.swift");
const history = read("AppForCheckMoney/Views/HistoryView.swift");
const categories = read("AppForCheckMoney/Views/CategoriesView.swift");
const settings = read("AppForCheckMoney/Views/SettingsView.swift");
const accounts = read("AppForCheckMoney/Views/AccountsView.swift");
const goals = read("AppForCheckMoney/Views/GoalsView.swift");
const debts = read("AppForCheckMoney/Views/DebtsView.swift");
const ledger = read("AppForCheckMoney/Views/LedgerHubView.swift");
const recurring = read("AppForCheckMoney/Views/RecurringListView.swift");
const budgets = read("AppForCheckMoney/Views/CategoryBudgetsView.swift");
const addTx = read("AppForCheckMoney/Views/AddTransactionView.swift");
const editTx = read("AppForCheckMoney/Views/EditTransactionView.swift");
const docs = read("AppForCheckMoney/Views/DocumentDetailView.swift");
const applePay = read("AppForCheckMoney/Views/ApplePayGuideView.swift");
const onboarding = read("AppForCheckMoney/Views/OnboardingView.swift");
const exportSheet = read(
  "AppForCheckMoney/Views/Components/StatsExportPreviewSheet.swift"
);
const bareRuble = read(
  "AppForCheckMoney/Views/Components/BareRublePromptSheet.swift"
);
const initialBalance = read(
  "AppForCheckMoney/Views/Components/InitialBalancePromptSheet.swift"
);
const pbx = read("AppForCheckMoney.xcodeproj/project.pbxproj");

check(
  /static let tabBarContentClearance: CGFloat = 72/.test(theme),
  "AppTheme.tabBarContentClearance = 72"
);
check(/func tabRootScrollFit\(/.test(theme), "tabRootScrollFit() helper exists");
check(
  /struct TabRootScrollFitModifier/.test(theme),
  "TabRootScrollFitModifier exists"
);
check(
  /scrollEdgeEffectHidden\(true, for: \.bottom\)/.test(theme),
  "hides iOS 26 bottom soft scroll edge (ghost/blur)"
);
check(
  /contentMargins\(\.bottom, clearance, for: \.scrollContent\)/.test(theme),
  "adds bottom contentMargins for scroll content"
);

const liquidIdx = theme.indexOf("func liquidScreen()");
const metalIdx = theme.indexOf("func metalListScreen()");
const liquidBlock = theme.slice(liquidIdx, liquidIdx + 280);
const metalBlock = theme.slice(metalIdx, metalIdx + 320);
check(
  liquidBlock.includes("extendUnderTabBar: true") &&
    liquidBlock.includes(".tabRootScrollFit()"),
  "liquidScreen extends metal under bar and applies tabRootScrollFit"
);
check(
  metalBlock.includes("extendUnderTabBar: true") &&
    metalBlock.includes(".tabRootScrollFit()"),
  "metalListScreen extends metal under bar and applies tabRootScrollFit"
);

check(home.includes(".liquidScreen()"), "Home uses liquidScreen (baked fit)");
check(
  !/\.padding\(\.bottom,\s*48\)/.test(home),
  "Home no longer uses hardcoded bottom 48 padding"
);
check(
  !home.includes(".tabRootScrollFit()"),
  "Home does not double-apply tabRootScrollFit"
);
check(stats.includes(".metalListScreen()"), "Stats uses metalListScreen (baked fit)");
check(
  !stats.includes(".tabRootScrollFit()"),
  "Stats does not double-apply tabRootScrollFit"
);
check(
  stats.includes(".opaqueNavScrollEdge()"),
  "Stats uses opaqueNavScrollEdge (no chart ghost under large title)"
);
check(
  /func opaqueNavScrollEdge\(/.test(theme) &&
    /struct OpaqueNavScrollEdge/.test(theme) &&
    /scrollEdgeEffectHidden\(true, for: \.top\)/.test(theme) &&
    /toolbarBackground\(\.visible, for: \.navigationBar\)/.test(theme),
  "opaqueNavScrollEdge hides soft top edge and keeps toolbar visible"
);
check(
  /\.clipped\(\)/.test(stats.slice(stats.indexOf("dailyChartContent"))),
  "Stats daily chart clips bar fills inside the row"
);
check(
  (history.match(/\.tabRootScrollFit\(\)/g) || []).length >= 2,
  "History applies tabRootScrollFit on empty + list paths"
);
check(
  history.includes("MetalCanvasBackground(extendUnderTabBar: true)"),
  "History canvas extends under tab bar"
);
check(
  (history.match(/\.liquidScreen\(\)/g) || []).length >= 2,
  "History filters + detail sheets use liquidScreen"
);
check(
  categories.includes(".metalListScreen()"),
  "Categories list uses metalListScreen (baked fit)"
);
check(
  !categories.split("struct CategoriesView")[1]?.includes(".tabRootScrollFit()") ||
    categories.includes(".liquidScreen()"),
  "Categories root list relies on metalListScreen bake-in"
);

check(
  (settings.match(/\.metalListScreen\(\)/g) || []).length >= 2,
  "Settings hub + destinations use metalListScreen"
);
check(
  (accounts.match(/\.metalListScreen\(\)/g) || []).length >= 3,
  "Accounts list + edit + transfer use metalListScreen"
);
check(
  (goals.match(/\.metalListScreen\(\)/g) || []).length >= 3,
  "Goals list + top-up + edit use metalListScreen"
);
check(
  (debts.match(/\.metalListScreen\(\)/g) || []).length >= 3,
  "Debts list + settle + edit use metalListScreen"
);
check(ledger.includes(".liquidScreen()"), "Ledger hub uses liquidScreen");
check(
  recurring.includes(".metalListScreen()") && recurring.includes(".liquidScreen()"),
  "Recurring list/empty/editor use metal/liquid screen"
);
check(budgets.includes(".metalListScreen()"), "Category budgets uses metalListScreen");
check(addTx.includes(".liquidScreen()"), "Add transaction uses liquidScreen");
check(editTx.includes(".liquidScreen()"), "Edit transaction uses liquidScreen");
check(docs.includes(".liquidScreen()"), "Document detail uses liquidScreen");
check(applePay.includes(".liquidScreen()"), "Apple Pay guide uses liquidScreen");
check(
  onboarding.includes(".tabRootScrollFit()"),
  "Onboarding scroll cards apply tabRootScrollFit"
);
check(exportSheet.includes(".metalListScreen()"), "Stats export sheet uses metalListScreen");
check(
  (bareRuble.match(/\.metalListScreen\(\)/g) || []).length >= 2,
  "Bare ruble prompt + settings form use metalListScreen"
);
check(
  initialBalance.includes(".metalListScreen()"),
  "Initial balance prompt uses metalListScreen"
);

const versions = [...pbx.matchAll(/CURRENT_PROJECT_VERSION = (\d+);/g)].map(
  (m) => m[1]
);
check(versions.length >= 8, "pbx has CURRENT_PROJECT_VERSION on all configs");
check(
  versions.every((v) => v === "198"),
  `all targets share build 198 (got ${[...new Set(versions)].join(",")})`
);

if (failed) {
  console.error(`tab-bar-inset-selftest: ${failed} failure(s)`);
  process.exit(1);
}
console.log("tab-bar-inset-selftest passed");
