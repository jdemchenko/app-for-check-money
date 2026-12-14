import Foundation

/// Per-app Documents JSON cache for Watch glance data + pending Watch→phone adds.
/// No App Groups / no `group.*` lookups (those log `client is not entitled` when absent).
///
/// On watchOS, `writeSnapshot` also mirrors a compact glance into Keychain Sharing so
/// `CheckMoneyWatchWidgets` can read totals (Documents are not shared across sandboxes).
enum LocalSyncStore {
    private static let snapshotFileName = "watch-snapshot.json"
    private static let pendingWatchAddsFileName = "pending-watch-adds.json"

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    static var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CheckMoneyShared", isDirectory: true)
    }

    private static func ensureDir() {
        try? FileManager.default.createDirectory(at: documentsURL, withIntermediateDirectories: true)
    }

    static var snapshotURL: URL {
        ensureDir()
        return documentsURL.appendingPathComponent(snapshotFileName)
    }

    static var pendingURL: URL {
        ensureDir()
        return documentsURL.appendingPathComponent(pendingWatchAddsFileName)
    }

    static func writeSnapshot(_ snapshot: WatchSnapshot) throws {
        let data = try encoder.encode(snapshot)
        try data.write(to: snapshotURL, options: [.atomic])
        #if os(watchOS)
        // Compact Keychain mirror for complications / Smart Stack (separate sandbox).
        // Empty App Lock / never-synced snapshots stay unseeded so zeros are not "live" (V3-P1-4).
        SharedWatchGlanceStore.save(
            SharedWatchGlanceSnapshot(from: snapshot, seeded: snapshot.hasSyncedData)
        )
        #endif
    }

    static func readSnapshot() -> WatchSnapshot? {
        guard let data = try? Data(contentsOf: snapshotURL) else { return nil }
        return try? decoder.decode(WatchSnapshot.self, from: data)
    }

    static func readPendingAdds() -> [WatchPendingAdd] {
        guard let data = try? Data(contentsOf: pendingURL),
              let items = try? decoder.decode([WatchPendingAdd].self, from: data)
        else { return [] }
        return items
    }

    static func writePendingAdds(_ items: [WatchPendingAdd]) throws {
        let data = try encoder.encode(items)
        try data.write(to: pendingURL, options: [.atomic])
    }

    static func appendPendingAdd(_ item: WatchPendingAdd) throws {
        var all = readPendingAdds()
        // Idempotent by id — sendMessage + transferUserInfo can both deliver the same add.
        if all.contains(where: { $0.id == item.id }) { return }
        all.append(item)
        try writePendingAdds(all)
    }

    static func clearPendingAdds(ids: Set<String>) throws {
        let left = readPendingAdds().filter { !ids.contains($0.id) }
        try writePendingAdds(left)
    }
}
