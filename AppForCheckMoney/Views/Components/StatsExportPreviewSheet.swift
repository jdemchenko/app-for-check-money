import SwiftUI
import SwiftData
import OSLog

/// Preview + share/export sheet for the Statistics period card.
///
/// Renders with `ImageRenderer` after the sheet is on-screen, then shares via
/// `ShareSheet` (`UIActivityViewController` + `UIImage`) — the same path Settings
/// uses for CSV. Avoids `ShareLink` + empty `Transferable` / blank bitmaps.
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
    @State private var showActivity = false
    @State private var activityItems: [Any] = []
    @State private var exportError: String?

    private var hasData: Bool {
        snapshot.transactionCount > 0 || snapshot.expense > 0 || snapshot.income > 0
    }

    private var periodTitle: String {
        MonthSummaryShare.defaultPeriodTitle(for: snapshot.period, referenceDate: referenceDate)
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
            .sheet(isPresented: $showActivity) {
                ShareSheet(items: activityItems)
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

            if isRendering {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .accessibilityLabel(L10n.string("stats.exportPreparing"))
            } else if renderFailed {
                Text(L10n.string("stats.exportRenderFailed"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            Button {
                shareImage()
            } label: {
                Label(L10n.string("stats.exportShareImage"), systemImage: "square.and.arrow.up")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: AppTheme.touchMin)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!hasData || sharePayload == nil)
            .accessibilityHint(L10n.string("stats.shareMonthHint"))

            Button {
                shareCSV()
            } label: {
                Label(L10n.string("export.csv"), systemImage: "tablecells")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: AppTheme.touchMin)
            }
            .buttonStyle(.bordered)
            .disabled(!hasData)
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
        // Let the sheet finish presenting so ImageRenderer / hosting snapshot see a live scene.
        await Task.yield()
        try? await Task.sleep(nanoseconds: 120_000_000)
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
        guard let payload = sharePayload else {
            exportError = L10n.string("stats.exportRenderFailed")
            return
        }
        // UIImage first — Messages/Photos pick it up reliably; file URL is a Files fallback.
        activityItems = [payload.image, payload.fileURL]
        showActivity = true
    }

    private func shareCSV() {
        let range = Self.csvDateRange(for: snapshot.period, referenceDate: referenceDate)
        let csv = CSVExport.makeCSV(
            transactions: transactions,
            categories: categories,
            from: range.from,
            to: range.to
        )
        do {
            // Same trap as PNG package(): FormatStyle en_US_POSIX emits MM/dd/yyyy with
            // slashes; appendingPathComponent treats them as directories.
            let stamp: String = {
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US_POSIX")
                f.timeZone = .current
                f.dateFormat = "yyyy-MM-dd"
                return f.string(from: referenceDate)
            }()
            let periodTag = snapshot.period.rawValue
                .replacingOccurrences(of: "/", with: "-")
                .replacingOccurrences(of: ":", with: "-")
            let name = "CheckMoney-\(periodTag)-\(stamp).csv"
            let url = try CSVExport.writeTempFile(csv: csv, name: name)
            activityItems = [url]
            showActivity = true
        } catch {
            exportError = L10n.string("export.failed")
        }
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
