import Foundation

/// Perjalanan yang sedang direkam, untuk widget Perjalanan ("Sedang berkendara").
/// Ditulis aplikasi beberapa menit sekali selama merekam, dihapus saat perjalanan selesai.
public struct LiveTripState: Codable, Hashable, Sendable {
    public var startedAt: Date
    public var isAutomatic: Bool
    public var distanceKm: Double
    public var maxSpeedKmh: Double
    public var speedKmh: Double
    public var updatedAt: Date
    public var route: [WidgetSnapshot.RoutePoint]

    public init(startedAt: Date, isAutomatic: Bool, distanceKm: Double, maxSpeedKmh: Double, speedKmh: Double,
                updatedAt: Date, route: [WidgetSnapshot.RoutePoint]) {
        self.startedAt = startedAt
        self.isAutomatic = isAutomatic
        self.distanceKm = distanceKm
        self.maxSpeedKmh = maxSpeedKmh
        self.speedKmh = speedKmh
        self.updatedAt = updatedAt
        self.route = route
    }

    /// Kalau aplikasi mati tanpa sempat menghapus berkasnya, widget berhenti menganggapnya berjalan.
    public static let staleAfter: TimeInterval = 15 * 60
    public static let fileName = "live-trip.json"

    public func isFresh(now: Date = Date()) -> Bool { now.timeIntervalSince(updatedAt) < Self.staleAfter }

    public static func load(from directory: URL, now: Date = Date()) -> LiveTripState? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(fileName)),
              let state = try? CoderFactory.decoder().decode(LiveTripState.self, from: data),
              state.isFresh(now: now) else { return nil }
        return state
    }

    public func save(to directory: URL) {
        guard let data = try? CoderFactory.encoder().encode(self) else { return }
        try? data.write(to: directory.appendingPathComponent(Self.fileName), options: .atomic)
    }

    public static func clear(in directory: URL) {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(fileName))
    }
}

/// Status untuk tombol di Pusat Kontrol (dibaca widget extension, ditulis aplikasi).
public struct ControlState: Codable, Hashable, Sendable {
    public var autoTrackEnabled: Bool
    public var isRecording: Bool

    public init(autoTrackEnabled: Bool, isRecording: Bool) {
        self.autoTrackEnabled = autoTrackEnabled
        self.isRecording = isRecording
    }

    public static let fileName = "control-state.json"

    public static func load(from directory: URL) -> ControlState {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(fileName)),
              let s = try? JSONDecoder().decode(ControlState.self, from: data) else {
            return ControlState(autoTrackEnabled: false, isRecording: false)
        }
        return s
    }

    public func save(to directory: URL) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: directory.appendingPathComponent(Self.fileName), options: .atomic)
    }
}

/// Halaman yang dipilih lewat tombol ‹ › di widget.
/// Pilihan disimpan sebagai ID item (bukan nomor), jadi tetap benar walau isi daftar berubah,
/// dan kembali ke halaman utama setelah beberapa saat supaya hal penting (mis. perjalanan baru) muncul lagi.
public struct WidgetPageStore: Codable, Sendable {
    public struct Selection: Codable, Hashable, Sendable {
        public var id: String
        public var at: Date
    }

    public var selections: [String: Selection] = [:]

    public init() {}

    public static let fileName = "widget-pages.json"
    /// Setelah selama ini tanpa sentuhan, widget kembali ke halaman utama.
    public static let timeout: TimeInterval = 30 * 60

    public static func load(from directory: URL) -> WidgetPageStore {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(fileName)),
              let s = try? CoderFactory.decoder().decode(WidgetPageStore.self, from: data) else { return WidgetPageStore() }
        return s
    }

    public func save(to directory: URL) {
        guard let data = try? CoderFactory.encoder().encode(self) else { return }
        try? data.write(to: directory.appendingPathComponent(Self.fileName), options: .atomic)
    }

    public mutating func select(_ id: String, for kind: String, at now: Date = Date()) {
        selections[kind] = Selection(id: id, at: now)
    }

    /// Indeks halaman aktif untuk daftar `ids` (0 = halaman utama).
    public func index(for kind: String, ids: [String], now: Date = Date()) -> Int {
        guard let sel = selections[kind], now.timeIntervalSince(sel.at) < Self.timeout,
              let i = ids.firstIndex(of: sel.id) else { return 0 }
        return i
    }

    /// ID tetangga (berputar di ujung). Nil kalau hanya ada satu halaman.
    public static func neighbor(of index: Int, in ids: [String], delta: Int) -> String? {
        guard ids.count > 1 else { return nil }
        let n = ids.count
        return ids[((index + delta) % n + n) % n]
    }
}

public extension WidgetSnapshot {
    /// Urutan halaman widget Perjalanan: yang menunggu jawaban (terlama dulu), lalu yang tercatat (terbaru dulu).
    var pagedTrips: [TripCard] {
        let cards = tripCards ?? []
        let pending = cards.filter(\.isPending).sorted { $0.startedAt < $1.startedAt }
        let rides = cards.filter { !$0.isPending }.sorted { $0.startedAt > $1.startedAt }
        return pending + rides
    }
}
