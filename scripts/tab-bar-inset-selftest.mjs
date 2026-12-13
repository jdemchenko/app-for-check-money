#!/usr/bin/env node
/**
 * Guards the floating Liquid Glass tab bar clearance (QA P1 Stats Insights /
 * P2 Home «Недавние» overlap + ghost/blur banding).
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
check(
  /MetalCanvasBackground\(extendUnderTabBar: true\)/.test(theme) &&
    /func liquidScreen\(/.test(theme),
  "liquidScreen extends metal under floating tab bar"
);
check(
  /func metalListScreen\(/.test(theme) &&
    theme.indexOf("extendUnderTabBar: true") !== -1,
  "metalListScreen extends metal under floating tab bar"
);

check(home.includes(".tabRootScrollFit()"), "Home applies tabRootScrollFit");
check(
  !/\.padding\(\.bottom,\s*48\)/.test(home),
  "Home no longer uses hardcoded bottom 48 padding"
);
check(stats.includes(".tabRootScrollFit()"), "Stats applies tabRootScrollFit");
check(
  (history.match(/\.tabRootScrollFit\(\)/g) || []).length >= 2,
  "History applies tabRootScrollFit on empty + list paths"
);
check(
  history.includes("MetalCanvasBackground(extendUnderTabBar: true)"),
  "History canvas extends under tab bar"
);
check(
  categories.includes(".tabRootScrollFit()"),
  "Categories applies tabRootScrollFit"
);

const versions = [...pbx.matchAll(/CURRENT_PROJECT_VERSION = (\d+);/g)].map(
  (m) => m[1]
);
check(versions.length >= 8, "pbx has CURRENT_PROJECT_VERSION on all configs");
check(
  versions.every((v) => v === "190"),
  `all targets share build 190 (got ${[...new Set(versions)].join(",")})`
);

if (failed) {
  console.error(`tab-bar-inset-selftest: ${failed} failure(s)`);
  process.exit(1);
}
console.log("tab-bar-inset-selftest passed");
