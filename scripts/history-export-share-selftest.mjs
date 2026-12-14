#!/usr/bin/env node
/**
 * Static guards for History / Settings / Stats share presentation.
 * Empty `.sheet(isPresented)` + conditional ShareSheet content caused blank
 * dark sheets; UIImage+URL duplicates Telegram previews. File must exist
 * before `.sheet(item:)` opens.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const bugs = [];
const ok = (label, cond) => {
  if (!cond) bugs.push(label);
};

const history = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/HistoryView.swift"),
  "utf8"
);
const settings = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/SettingsView.swift"),
  "utf8"
);
const preview = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/StatsExportPreviewSheet.swift"),
  "utf8"
);
const shareHost = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/ApplePayGuideView.swift"),
  "utf8"
);
const csvExport = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/CSVExport.swift"),
  "utf8"
);
const backup = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/LedgerBackup.swift"),
  "utf8"
);
const pbx = fs.readFileSync(
  path.join(root, "AppForCheckMoney.xcodeproj/project.pbxproj"),
  "utf8"
);

ok("ExportSharePayload Identifiable helper exists", shareHost.includes("struct ExportSharePayload: Identifiable"));
ok("ShareSheet comment forbids UIImage+URL pair", shareHost.includes("never a lazy"));

for (const [name, src] of [
  ["History", history],
  ["Settings", settings],
]) {
  ok(`${name} uses sheet(item: $shareItem)`, src.includes(".sheet(item: $shareItem)"));
  ok(
    `${name} does not use empty share sheet pattern`,
    !/\$showShare\b/.test(src)
      && !src.includes("if let exportURL")
      && !src.includes(".sheet(isPresented: $showShare)")
  );
  ok(`${name} builds file via presentShareAfterBuilding`, src.includes("presentShareAfterBuilding"));
  ok(`${name} verifies non-empty file before share`, src.includes("size > 0"));
  ok(`${name} spinner only after delay`, src.includes("450_000_000") && src.includes("showExportSpinner"));
  ok(`${name} dated backup filename`, src.includes('periodRaw: "backup"') && src.includes('ext: "json"'));
  ok(`${name} dated operations CSV filename`, src.includes('ext: "csv"') && src.includes("ExportFileNames.suggestedName"));
  ok(`${name} import still uses fileImporter`, src.includes(".fileImporter("));
}

ok(
  "History filter Reset disabled when idle",
  history.includes("disabled: !hasFilterSelection")
    && history.includes('L10n.string("history.reset")')
);
ok(
  "History filter Reset uses accent cancel role (not gray bordered)",
  /history\.reset"[\s\S]*?role: \.cancel[\s\S]*?disabled: !hasFilterSelection/.test(history)
    || /history\.reset[\s\S]*?role: \.cancel[\s\S]*?disabled: !hasFilterSelection/.test(history)
);
ok(
  "History Reset clears type/payment/category/account/period",
  history.includes("typeFilter = .all")
    && history.includes('categoryFilter = "all"')
    && history.includes('accountFilter = "all"')
    && history.includes("paymentFilter = .all")
    && history.includes("fromDate = nil")
    && history.includes("toDate = nil")
);
ok(
  "History Reset in filters sheet does not clear search query",
  !/AppSheetToolbarButton\(\s*L10n\.string\("history\.reset"\)[\s\S]*?query = ""/.test(history)
);

ok("CSV writeTempFile keeps isDirectory false", csvExport.includes("appendingPathComponent(name, isDirectory: false)"));
ok("LedgerBackup writeTempFile sanitizes name", backup.includes("ExportFileNames.sanitizeComponent") && backup.includes("isDirectory: false"));

ok("Stats preview single-file share", preview.includes("ExportSharePayload(url: payload.fileURL)") && !preview.includes("payload.image"));

const versions = [...pbx.matchAll(/CURRENT_PROJECT_VERSION = (\d+);/g)].map((m) => m[1]);
ok(
  "build 209 on all targets",
  versions.length >= 8 && versions.every((v) => v === "209")
);

if (bugs.length) {
  console.error("FAIL history-export-share-selftest");
  for (const b of bugs) console.error(" -", b);
  process.exit(1);
}
console.log("PASS  history-export-share-selftest");
