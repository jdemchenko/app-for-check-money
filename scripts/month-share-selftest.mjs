#!/usr/bin/env node
/**
 * Static guards for Stats Export / Share PNG pipeline.
 * Cannot run ImageRenderer here; asserts Transferable / ShareSheet wiring,
 * no GeometryReader / drawingGroup in shareLayout, failure logging, and
 * UIWindow hosting fallback stay wired.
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
const preview = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/StatsExportPreviewSheet.swift"),
  "utf8"
);
const theme = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/Theme.swift"),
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
ok("Share sets proposedSize for ImageRenderer", share.includes("proposedSize"));
ok("Share rejects visually empty bitmaps", share.includes("isVisuallyEmpty"));
ok("Share logs render failure reasons", share.includes("MonthSummaryShareRenderFailure") && share.includes("lastRenderFailure"));
ok("Share has UIWindow hosting fallback", share.includes("renderWithHostingWindow") && share.includes("UIWindow(windowScene:"));
ok("Share parks hosting window off-screen", share.includes("-size.width * 2") || share.includes("size.width * 2"));
ok("Share uses OSLog category", share.includes('category: "MonthSummaryShare"'));
ok(
  "Share package uses ExportFileNames helper",
  share.includes("ExportFileNames.suggestedName")
    && share.includes("appendingPathComponent(suggestedName, isDirectory: false)")
);
ok(
  "Share package avoids FormatStyle date stamp",
  !share.includes(".dateTime.year().month(.twoDigits).day(.twoDigits)")
);

const csvExport = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/CSVExport.swift"),
  "utf8"
);
ok(
  "ExportFileNames uses yyyy-MM-dd DateFormatter (no slash path components)",
  csvExport.includes("enum ExportFileNames")
    && csvExport.includes('dateFormat = "yyyy-MM-dd"')
    && csvExport.includes('replacingOccurrences(of: "/", with: "-")')
    && csvExport.includes("suggestedName(periodRaw:")
);
ok(
  "CSV writeTempFile uses isDirectory false",
  csvExport.includes("appendingPathComponent(name, isDirectory: false)")
);
// Contract: export file names must stay a single path component (no / or :).
{
  const formatStyleStamp = "12/13/2026"; // what .dateTime + en_US_POSIX emits
  const safeStamp = "2026-12-13"; // DateFormatter yyyy-MM-dd
  const unsafeName = `CheckMoney-month-${formatStyleStamp}.png`;
  const safeName = `CheckMoney-month-${safeStamp}.png`;
  ok("Unsafe FormatStyle stamp nests path components", unsafeName.includes("/"));
  ok("Safe yyyy-MM-dd export name has no slash or colon", !safeName.includes("/") && !safeName.includes(":"));
  ok(
    "periodTag sanitize would flatten slashes",
    "week".replaceAll("/", "-").replaceAll(":", "-") === "week"
      && "a/b:c".replaceAll("/", "-").replaceAll(":", "-") === "a-b-c"
  );
}

ok(
  "CSV export uses ExportFileNames (no DateFormatter in Views)",
  preview.includes("ExportFileNames.suggestedName")
    && !preview.includes("DateFormatter()")
);
ok(
  "CSV export avoids FormatStyle date stamp",
  !preview.includes(".dateTime.year().month(.twoDigits).day(.twoDigits)")
);

ok("Stats has no in-list month summary card", !stats.includes("monthSummaryCompact") && !stats.includes("showsMonthSummary"));
ok("Stats has no monthCardExpanded", !stats.includes("monthCardExpanded"));
ok("Stats toolbar export button", stats.includes('systemImage: "square.and.arrow.up"') || stats.includes('Image(systemName: "square.and.arrow.up")'));
ok("Stats opens export preview sheet", stats.includes("StatsExportPreviewSheet") && stats.includes("showExportSheet"));
ok("Stats accessibility export label", stats.includes("stats.exportShare"));
ok("Stats screenshotStatsPeriod wiring", stats.includes("screenshotStatsPeriod"));

ok("Month card quietInApp flag", card.includes("quietInApp"));
ok("Month card hides totals when quiet", card.includes("showsTotals"));
ok("Share layout avoids GeometryReader for bars", card.includes("shareBarTrackWidth") && card.includes("if shareLayout"));
ok("Card accepts periodTitle", card.includes("periodTitle"));
ok("BrandMark has exportSafe mode", theme.includes("var exportSafe: Bool = false"));
ok(
  "BrandMark exportSafe skips drawingGroup",
  /if exportSafe \{[\s\S]*?\} else \{[\s\S]*?\.drawingGroup\(\)/.test(theme)
);
ok(
  "Share card omits BrandMark (quiet CheckMoney footer instead)",
  /if !shareLayout \{[\s\S]*?BrandMark\(size: 22\)/.test(card)
    && card.includes("brandFooter")
    && !card.includes("stats.shareMonthFooter")
);
ok(
  "Share card is content-height (no bottom Spacer filler)",
  !card.includes("Spacer(minLength: 0)\n                brandFooter")
    && !/if shareLayout \{\s*Spacer\(minLength: 0\)/.test(card)
    && card.includes("fixedSize(horizontal: false, vertical: shareLayout)")
);
ok(
  "Share uses compact canvas width + @3x scale",
  share.includes("shareCanvasWidth")
    && share.includes("shareScale")
    && share.includes("shareScale: CGFloat = 3")
    && share.includes("fittedShareSize")
    && !share.includes("height: 960")
);

ok(
  "Preview shares one ready file URL (no UIImage duplicate)",
  preview.includes("ShareSheet(items: [item.url])")
    && preview.includes("ExportSharePayload(url: payload.fileURL)")
    && !preview.includes("payload.image")
    && !preview.includes("activityItems = [payload.image")
);
ok("Preview sheet uses sheet(item:) for share", preview.includes(".sheet(item: $shareItem)"));
ok("Preview Share button loads while rendering", preview.includes("isRendering") && preview.includes("stats.exportPreparing"));
ok("Preview sheet offers CSV export", preview.includes("CSVExport.makeCSV") && preview.includes("export.csv"));
ok("Preview CSV also uses ExportSharePayload", preview.includes("ExportSharePayload(url: url)"));
ok("Preview sheet empty state", preview.includes("stats.exportEmptyTitle"));
ok("Preview sheet renders after present", preview.includes("renderShareImage"));
ok("Preview sheet logs nil payload reason", preview.includes("lastRenderFailure") && preview.includes("Stats export PNG failed"));
ok("Preview sheet waits for live scene", preview.includes("Task.yield") || preview.includes("Task.sleep"));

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
    "stats.exportTitle",
    "stats.exportShare",
    "stats.exportShareHint",
    "stats.exportShareImage",
    "stats.exportEmptyTitle",
    "stats.exportEmptyHint",
    "stats.exportRenderFailed",
    "stats.exportPreparing",
    "stats.weekSummary",
    "stats.allSummary",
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
