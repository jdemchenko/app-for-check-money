import SwiftUI
import SwiftData
import OSLog

/// Preview + share/export sheet for the Statistics period card.
///
/// Pre-renders a compact PNG while the sheet is open, then shares **one ready
/// file URL** via `ShareSheet`. Never passes `UIImage` into the activity items
/// (that duplicates Telegram previews and blanks the sheet during encode).
struct StatsExportPreviewSheet: View {
    private static let log = Logger(subsystem: "com.jdemchenko.CheckMoney", category: "StatsExport")

    let snapshot: StatsSnapshot
    let transactions: [MoneyTransaction]
    let categories: [MoneyCategory]
    let colorScheme: ColorScheme
    var referenceDate: Date = .now

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.locale) private var locale

    @State private var sharePayload: MonthSummaryShareImage?
    @State private var renderFailed = false
    @State private var isRendering = true
    @State private var shareItem: ExportSharePayload?
    @State private var exportError: String?
    @State private var isPreparingCSV = false

    private var hasData: Bool {
        snapshot.transactionCount > 0 || snapshot.expense > 0 || snapshot.income > 0
    }

    private var periodTitle: String {
        MonthSummaryShare.defaultPeriodTitle(for: snapshot.period, referenceDate: referenceDate)
    }

    private var shareReady: Bool {
        guard let payload = sharePayload else { return false }
        return FileManager.default.fileExists(atPath: payload.fileURL.path)
    }

    var body: some View {
        let _ = locale
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.spaceSection) {
                    previewCard
                        .padding(.horizontal, AppTheme.pageInset)
                        .padding(.top, AppTheme.spaceItem)

                    actions
                        .padding(.horizontal, AppTheme.pageInset)
                        .padding(.bottom, AppTheme.spaceSection)
                }
            }
            .metalListScreen()
            .navigationTitle(L10n.string("stats.exportTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
            .task(id: renderToken) {
                await renderShareImage()
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.url])
            }
            .alert(
                L10n.string("export.share"),
                isPresented: Binding(
                    get: { exportError != nil },
                    set: { if !$0 { exportError = nil } }
                )
            ) {
                Button(L10n.string("common.ok"), role: .cancel) { exportError = nil }
            } message: {
                Text(exportError ?? "")
            }
        }
    }

    private var renderToken: String {
        [
            snapshot.period.rawValue,
            snapshot.displayCurrency.rawValue,
            colorScheme == .dark ? "d" : "l",
            contrast == .increased ? "c" : "n",
            differentiateWithoutColor ? "w" : "c",
            String(snapshot.transactionCount),
            String(Int(snapshot.expense * 100)),
            String(Int(snapshot.income * 100)),
        ].joined(separator: "|")
    }

    @ViewBuilder
    private var previewCard: some View {
        if !hasData {
            QuietEmptyPanel(
                title: L10n.string("stats.exportEmptyTitle"),
                systemImage: "square.and.arrow.up",
                description: L10n.string("stats.exportEmptyHint")
            )
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } else {
            MonthSummaryCardView(
                snapshot: snapshot,
                referenceDate: referenceDate,
                periodTitle: periodTitle,
                shareLayout: false,
                colorScheme: colorScheme,
                animateEntrance: !reduceMotion,
                quietInApp: false
            )
            .padding(16)
            .background {
                RoundedRectangle(cornerRadius: AppTheme.radiusPanel, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: AppTheme.metalPlateStops(colorScheme),
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            .overlay {
                RoundedRectangle(cornerRadius: AppTheme.radiusPanel, style: .continuous)
                    .strokeBorder(
                        Color.primary.opacity(contrast == .increased ? 0.28 : 0.12),
                        lineWidth: contrast == .increased ? 1.5 : 1
                    )
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            Button {
                shareImage()
            } label: {
                Group {
                    if isRendering {
                        ProgressView()
                    } else {
                        Label(L10n.string("stats.exportShareImage"), systemImage: "square.and.arrow.up")
                    }
                }
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: AppTheme.touchMin)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!hasData || isRendering || !shareReady || renderFailed)
            .accessibilityHint(L10n.string("stats.shareMonthHint"))
            .accessibilityLabel(
                isRendering
                    ? L10n.string("stats.exportPreparing")
                    : L10n.string("stats.exportShareImage")
            )

            Button {
                shareCSV()
            } label: {
                Group {
                    if isPreparingCSV {
                        ProgressView()
                    } else {
                        Label(L10n.string("export.csv"), systemImage: "tablecells")
                    }
                }
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: AppTheme.touchMin)
            }
            .buttonStyle(.bordered)
            .disabled(!hasData || isPreparingCSV)
            .accessibilityHint(L10n.string("stats.exportCSVHint"))
        }
    }

    @MainActor
    private func renderShareImage() async {
        guard hasData else {
            sharePayload = nil
            isRendering = false
            renderFailed = false
            return
        }
        isRendering = true
        renderFailed = false
        sharePayload = nil
        // Yield so the sheet / scene is live before ImageRenderer / hosting snapshot.
        await Task.yield()
        let payload = MonthSummaryShare.makeImage(
            snapshot: snapshot,
            colorScheme: colorScheme,
            referenceDate: referenceDate,
            periodTitle: periodTitle
        )
        sharePayload = payload
        renderFailed = payload == nil
        if payload == nil {
            let reason = MonthSummaryShare.lastRenderFailure?.rawValue ?? "unknown"
            Self.log.error("Stats export PNG failed: \(reason, privacy: .public)")
        }
        isRendering = false
    }

    private func shareImage() {
        guard let payload = sharePayload,
              FileManager.default.fileExists(atPath: payload.fileURL.path) else {
            exportError = L10n.string("stats.exportRenderFailed")
            return
        }
        // One ready PNG file only — never UIImage (duplicate + lazy encode).
        shareItem = ExportSharePayload(url: payload.fileURL)
    }

    private func shareCSV() {
        guard !isPreparingCSV else { return }
        isPreparingCSV = true
        let range = Self.csvDateRange(for: snapshot.period, referenceDate: referenceDate)
        let csv = CSVExport.makeCSV(
            transactions: transactions,
            categories: categories,
            from: range.from,
            to: range.to
        )
        do {
            let name = ExportFileNames.suggestedName(
                periodRaw: snapshot.period.rawValue,
                date: referenceDate,
                ext: "csv"
            )
            let url = try CSVExport.writeTempFile(csv: csv, name: name)
            guard FileManager.default.fileExists(atPath: url.path) else {
                exportError = L10n.string("export.failed")
                isPreparingCSV = false
                return
            }
            shareItem = ExportSharePayload(url: url)
        } catch {
            exportError = L10n.string("export.failed")
        }
        isPreparingCSV = false
    }

    /// Inclusive calendar bounds for CSV (nil from/to = all).
    static func csvDateRange(
        for period: StatsPeriod,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> (from: Date?, to: Date?) {
        switch period {
        case .all:
            return (nil, nil)
        case .week:
            guard let start = calendar.date(
                from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: referenceDate)
            ) else { return (nil, nil) }
            return (start, referenceDate)
        case .month:
            let comps = calendar.dateComponents([.year, .month], from: referenceDate)
            guard let start = calendar.date(from: comps) else { return (nil, nil) }
            return (start, referenceDate)
        }
    }
}
