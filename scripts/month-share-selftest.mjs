#!/usr/bin/env node
/**
 * Static guards for month ShareLink PNG export + Month-only quiet card.
 * Cannot run ImageRenderer here; asserts the Transferable / file pipeline
 * and Stats period gating stay wired.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const bugs = [];
const ok = (label, cond) => {
  if (!cond) bugs.push(label);
};

const share = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/MonthSummaryShare.swift"),
  "utf8"
);
const stats = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/StatsView.swift"),
  "utf8"
);
const card = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/MonthSummaryCardView.swift"),
  "utf8"
);
const workflow = fs.readFileSync(
  path.join(root, ".github/workflows/ios-build.yml"),
  "utf8"
);

ok("Share uses DataRepresentation PNG", share.includes("DataRepresentation(exportedContentType: .png)"));
ok("Share uses FileRepresentation PNG", share.includes("FileRepresentation(exportedContentType: .png)"));
ok(
  "Share allows original file access",
  share.includes("allowAccessingOriginalFile: true")
);
ok("Share writes into temporaryDirectory", share.includes("temporaryDirectory"));
ok("Share file URL ends with .png", share.includes('.png"') || share.includes(".png)"));
ok("Share ImageRenderer has scale", share.includes("renderer.scale"));
ok("Share makeImage is MainActor", share.includes("@MainActor"));
ok("Share writePNGForTesting exists", share.includes("writePNGForTesting"));
ok("Share rejects empty PNG", share.includes("size.intValue > 64") || share.includes("!data.isEmpty"));
ok("Share SharePreview-friendly UIImage kept", share.includes("let image: UIImage"));
ok("Share animateEntrance false for renderer", share.includes("animateEntrance: false"));

ok("Stats month card gated on period == .month", stats.includes("period == .month"));
ok("Stats monthCardExpanded collapsed default", stats.includes("monthCardExpanded = false"));
ok("Stats quietInApp avoids Overview duplicate", stats.includes("quietInApp: true"));
ok("Stats share in toolbar or row ShareLink", stats.includes("ShareLink("));
ok(
  "Stats labeled export button on card",
  stats.includes("monthShareExportButton")
    && stats.includes('systemImage: "square.and.arrow.up"')
    && stats.includes("stats.exportMonth")
);
ok(
  "Stats month section has no privacy/swipe footer",
  !stats.includes("stats.shareMonthPrivacy") && !stats.includes("stats.monthSwipeHint")
);
ok("Stats screenshotStatsPeriod wiring", stats.includes("screenshotStatsPeriod"));
ok("Stats screenshotMonthExpanded wiring", stats.includes("screenshotMonthExpanded"));

ok("Month card quietInApp flag", card.includes("quietInApp"));
ok("Month card hides totals when quiet", card.includes("showsTotals"));

ok(
  "CI shoots stats period week/month/all",
  workflow.includes("screenshotStatsPeriod week")
    && workflow.includes("screenshotStatsPeriod month")
    && workflow.includes("screenshotStatsPeriod all")
);
ok(
  "CI shoots month share button screen",
  workflow.includes("stats-month-share-dark") && workflow.includes("stats-month-share-light")
);

for (const lang of ["en", "ru", "be"]) {
  const strings = fs.readFileSync(
    path.join(root, `AppForCheckMoney/Resources/${lang}.lproj/Localizable.strings`),
    "utf8"
  );
  for (const key of [
    "stats.monthExpand",
    "stats.monthCollapse",
    "stats.monthExpanded",
    "stats.monthCollapsed",
    "stats.monthToggleHint",
    "stats.shareMonth",
    "stats.exportMonth",
    "stats.shareMonthUnavailable",
  ]) {
    ok(`${lang} ${key}`, strings.includes(`"${key}"`));
  }
}

const ru = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Resources/ru.lproj/Localizable.strings"),
  "utf8"
);
ok("ru Localizable has no ё", !ru.includes("ё"));

if (bugs.length) {
  console.error("FAIL month-share-selftest");
  for (const b of bugs) console.error(" -", b);
  process.exit(1);
}
console.log("PASS  month-share-selftest");
