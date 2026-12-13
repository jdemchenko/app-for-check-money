import Foundation
import Combine

/// Live FX chain for **display totals** only (never rewrites stored amounts):
/// 1) official `api.nbrb.by` (BYN pairs)
/// 2) fawazahmed0 currency-api (jsDelivr, then Cloudflare Pages mirror)
/// 3) `open.er-api.com` (requires attribution in footnote / About)
/// then last-known disk cache (3h freshness for refresh; never drop last good value),
/// then static BYN-pivot.
@MainActor
final class ExchangeRateStore: ObservableObject {
    static let shared = ExchangeRateStore()

    /// Cache TTL before a background refresh is attempted.
    static let cacheTTL: TimeInterval = 3 * 60 * 60 // 3 hours

    private static let cacheRatesKey = "fx.rates.bynPerUnit"
    private static let cacheDateKey = "fx.rates.updatedAt"
    private static let cacheProviderKey = "fx.rates.provider"
    /// Legacy keys from myfin.by era - still read so upgrades keep last good rates.
    private static let legacyCacheRatesKey = "fx.myfin.bynPerUnit"
    private static let legacyCacheDateKey = "fx.myfin.updatedAt"

    // nonisolated: read from nonisolated network helpers (Swift 6 MainActor isolation).
    nonisolated private static let nbrbEndpoint = URL(string: "https://api.nbrb.by/exrates/rates?periodicity=0")!
    nonisolated private static let fawazJsDelivrEndpoint = URL(
        string: "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/byn.json"
    )!
    nonisolated private static let fawazCloudflareEndpoint = URL(
        string: "https://latest.currency-api.pages.dev/v1/currencies/byn.json"
    )!
    nonisolated private static let openErApiEndpoint = URL(string: "https://open.er-api.com/v6/latest/BYN")!

    nonisolated private static let requestTimeout: TimeInterval = 12

    /// Built-in fallback when network + disk cache are unavailable.
    nonisolated static let staticBynPerUnit: [AppCurrency: Double] = [
        .byn: 1.0,
        .usd: 3.25,
        .eur: 3.55,
        .rub: 0.036,
        .gbp: 4.15,
        .pln: 0.78,
        .uah: 0.067,
        .cny: 0.44,
        .`try`: 0.09,
        .kzt: 0.0066,
    ]

    /// Thread-safe snapshot for `CurrencyConverter.convert` (may run off MainActor).
    nonisolated private static let snapshotLock = NSLock()
    nonisolated(unsafe) private static var rateSnapshot: [AppCurrency: Double] = staticBynPerUnit

    nonisolated static func currentRates() -> [AppCurrency: Double] {
        snapshotLock.lock()
        defer { snapshotLock.unlock() }
        return rateSnapshot
    }

    nonisolated private static func publishSnapshot(_ rates: [AppCurrency: Double]) {
        snapshotLock.lock()
        rateSnapshot = rates
        snapshotLock.unlock()
    }

    @Published private(set) var bynPerUnit: [AppCurrency: Double]
    @Published private(set) var updatedAt: Date?
    /// `live` | `cache` | `static`
    @Published private(set) var sourceKind: SourceKind
    @Published private(set) var liveProvider: LiveProvider?
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastError: String?

    enum SourceKind: String {
        case live
        case cache
        case staticFallback = "static"
    }

    /// Which network source produced the current live/cache rates.
    enum LiveProvider: String {
        case nbrb
        case fawaz
        case openErApi = "open-er-api"
    }

    private init() {
        if let cached = Self.loadCache() {
            bynPerUnit = cached.rates
            updatedAt = cached.date
            sourceKind = .cache
            liveProvider = cached.provider
            Self.publishSnapshot(cached.rates)
        } else {
            bynPerUnit = Self.staticBynPerUnit
            updatedAt = nil
            sourceKind = .staticFallback
            liveProvider = nil
            Self.publishSnapshot(Self.staticBynPerUnit)
        }
    }

    var ratesFootnote: String {
        let base: String
        switch sourceKind {
        case .live, .cache:
            let when = updatedAt.map { Self.formatUpdated($0) } ?? "-"
            let key: String
            switch liveProvider {
            case .fawaz:
                key = "settings.ratesLiveFawaz"
            case .openErApi:
                key = "settings.ratesLiveErApi"
            case .nbrb, .none:
                key = "settings.ratesLive"
            }
            base = String(format: L10n.string(key), when)
        case .staticFallback:
            base = L10n.string("settings.ratesStaticFallback")
        }
        if let lastError, sourceKind == .cache {
            return base + "\n" + lastError
        }
        return base
    }

    /// Refresh when cache is missing/stale. Safe to call often.
    func refreshIfNeeded(force: Bool = false) {
        if isRefreshing { return }
        if !force, let updatedAt, Date().timeIntervalSince(updatedAt) < Self.cacheTTL {
            return
        }
        Task { @MainActor [weak self] in
            await self?.refresh(force: force)
        }
    }

    func refresh(force: Bool = false) async {
        if isRefreshing { return }
        if !force, let updatedAt, Date().timeIntervalSince(updatedAt) < Self.cacheTTL,
           sourceKind == .live || sourceKind == .cache {
            return
        }
        isRefreshing = true
        lastError = nil
        defer { isRefreshing = false }

        do {
            let fetched = try await Self.fetchChain()
            applyRates(fetched.rates, kind: .live, provider: fetched.provider, at: .now)
            Self.saveCache(rates: fetched.rates, date: .now, provider: fetched.provider)
        } catch {
            lastError = UserFacingError.ratesRefreshFailed
            // Never drop last good value: keep disk/in-memory rates, mark as cache.
            if updatedAt != nil {
                sourceKind = .cache
            } else {
                applyRates(Self.staticBynPerUnit, kind: .staticFallback, provider: nil, at: nil)
            }
        }
    }

    private func applyRates(
        _ rates: [AppCurrency: Double],
        kind: SourceKind,
        provider: LiveProvider?,
        at: Date?
    ) {
        bynPerUnit = rates
        updatedAt = at
        sourceKind = kind
        liveProvider = provider
        Self.publishSnapshot(rates)
    }

    // MARK: - Network chain

    private struct FetchedRates {
        let rates: [AppCurrency: Double]
        let provider: LiveProvider
    }

    nonisolated private static func fetchChain() async throws -> FetchedRates {
        var lastError: Error = URLError(.cannotConnectToHost)

        do {
            let data = try await fetchData(from: nbrbEndpoint)
            let rates = try parseNbrbOfficial(data)
            return FetchedRates(rates: rates, provider: .nbrb)
        } catch {
            lastError = error
        }

        for url in [fawazJsDelivrEndpoint, fawazCloudflareEndpoint] {
            do {
                let data = try await fetchData(from: url)
                let rates = try parseFawazByn(data)
                return FetchedRates(rates: rates, provider: .fawaz)
            } catch {
                lastError = error
            }
        }

        do {
            let data = try await fetchData(from: openErApiEndpoint)
            let rates = try parseOpenErApi(data)
            return FetchedRates(rates: rates, provider: .openErApi)
        } catch {
            lastError = error
        }

        throw lastError
    }

    nonisolated private static func fetchData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = requestTimeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }

    // MARK: - Parse

    /// Official НБРБ: `[{Cur_Abbreviation, Cur_Scale, Cur_OfficialRate}, …]`
    /// `Cur_OfficialRate` is BYN for `Cur_Scale` units → BYN per 1 unit = rate / scale.
    nonisolated static func parseNbrbOfficial(_ data: Data) throws -> [AppCurrency: Double] {
        let root = try JSONSerialization.jsonObject(with: data)
        guard let items = root as? [[String: Any]] else {
            throw URLError(.cannotParseResponse)
        }

        var byCode: [String: Double] = [:]
        for item in items {
            guard let abbr = item["Cur_Abbreviation"] as? String else { continue }
            let scale = doubleValue(item["Cur_Scale"]) ?? 1
            guard let official = doubleValue(item["Cur_OfficialRate"]), official > 0, scale > 0 else {
                continue
            }
            byCode[abbr.uppercased()] = official / scale
        }

        return try ratesFromForeignPerBynOrBynPerUnit(byCode: byCode, inverted: false)
    }

    /// fawaz `byn.json`: `{ "date": "…", "byn": { "usd": 0.32, … } }` values are foreign per 1 BYN → invert.
    nonisolated static func parseFawazByn(_ data: Data) throws -> [AppCurrency: Double] {
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let bynMap = root?["byn"] as? [String: Any]
        guard let bynMap else { throw URLError(.cannotParseResponse) }

        var byCode: [String: Double] = [:]
        for (key, raw) in bynMap {
            if let value = doubleValue(raw), value > 0 {
                byCode[key.uppercased()] = value
            }
        }
        return try ratesFromForeignPerBynOrBynPerUnit(byCode: byCode, inverted: true)
    }

    /// open.er-api `latest/BYN`: `{ "result":"success", "rates": { "USD": 0.32, … } }` foreign per 1 BYN → invert.
    nonisolated static func parseOpenErApi(_ data: Data) throws -> [AppCurrency: Double] {
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let ratesMap = root?["rates"] as? [String: Any]
        guard let ratesMap else { throw URLError(.cannotParseResponse) }

        var byCode: [String: Double] = [:]
        for (key, raw) in ratesMap {
            if let value = doubleValue(raw), value > 0 {
                byCode[key.uppercased()] = value
            }
        }
        return try ratesFromForeignPerBynOrBynPerUnit(byCode: byCode, inverted: true)
    }

    /// Builds AppCurrency map; `inverted` means input values are foreign-per-BYN.
    nonisolated private static func ratesFromForeignPerBynOrBynPerUnit(
        byCode: [String: Double],
        inverted: Bool
    ) throws -> [AppCurrency: Double] {
        var out: [AppCurrency: Double] = [.byn: 1.0]
        for code in AppCurrency.allCases where code != .byn {
            guard let raw = byCode[code.code] else { continue }
            let bynPerUnit = inverted ? (1.0 / raw) : raw
            if bynPerUnit > 0 {
                out[code] = bynPerUnit
            }
        }
        guard out[.usd] != nil, out[.eur] != nil else {
            throw URLError(.cannotParseResponse)
        }
        if out[.rub] == nil {
            out[.rub] = staticBynPerUnit[.rub]!
        }
        if out[.gbp] == nil {
            out[.gbp] = staticBynPerUnit[.gbp]!
        }
        return out
    }

    nonisolated private static func doubleValue(_ raw: Any?) -> Double? {
        if let n = raw as? Double { return n }
        if let n = raw as? Int { return Double(n) }
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String {
            return Double(s.replacingOccurrences(of: ",", with: "."))
        }
        return nil
    }

    // MARK: - Disk cache

    private static func loadCache() -> (rates: [AppCurrency: Double], date: Date, provider: LiveProvider?)? {
        let defaults = UserDefaults.standard
        let ratesRaw = (defaults.dictionary(forKey: cacheRatesKey) as? [String: Double])
            ?? (defaults.dictionary(forKey: legacyCacheRatesKey) as? [String: Double])
        let interval = (defaults.object(forKey: cacheDateKey) as? TimeInterval)
            ?? (defaults.object(forKey: legacyCacheDateKey) as? TimeInterval)
        guard let ratesRaw, let interval else { return nil }

        var rates: [AppCurrency: Double] = [.byn: 1]
        for (key, value) in ratesRaw {
            guard let code = AppCurrency(rawValue: key), value > 0 else { continue }
            rates[code] = value
        }
        guard rates[.usd] != nil else { return nil }

        let providerRaw = defaults.string(forKey: cacheProviderKey)
        let provider = providerRaw.flatMap(LiveProvider.init(rawValue:)) ?? .nbrb
        return (rates, Date(timeIntervalSince1970: interval), provider)
    }

    private static func saveCache(rates: [AppCurrency: Double], date: Date, provider: LiveProvider) {
        var raw: [String: Double] = [:]
        for (code, value) in rates {
            raw[code.rawValue] = value
        }
        let defaults = UserDefaults.standard
        defaults.set(raw, forKey: cacheRatesKey)
        defaults.set(date.timeIntervalSince1970, forKey: cacheDateKey)
        defaults.set(provider.rawValue, forKey: cacheProviderKey)
        // Drop legacy keys after a successful write so myfin.by is fully retired.
        defaults.removeObject(forKey: legacyCacheRatesKey)
        defaults.removeObject(forKey: legacyCacheDateKey)
    }

    private static func formatUpdated(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = L10n.uiLocale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
