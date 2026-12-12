import Foundation

/// Data ringkas yang ditulis aplikasi untuk dibaca widget (lewat App Group).
public struct WidgetSnapshot: Codable, Hashable, Sendable {
    public struct Item: Codable, Hashable, Sendable {
        public var name: String
        public var icon: String
        /// Kunci komponen (untuk ikon buatan CekMotor). Opsional supaya snapshot lama tetap terbaca.
        public var key: String?
        public var status: ComponentStatus
        public var lifeFraction: Double?
        public var detail: String

        public init(name: String, icon: String, key: String? = nil, status: ComponentStatus, lifeFraction: Double?, detail: String) {
            self.name = name
            self.icon = icon
            self.key = key
            self.status = status
            self.lifeFraction = lifeFraction
            self.detail = detail
        }
    }

    /// Perjalanan otomatis yang menunggu konfirmasi ("Tadi naik NMAX?").
    public struct PendingTrip: Codable, Hashable, Sendable {
        public var id: UUID
        public var title: String
        public var distanceKm: Double
        public var startedAt: Date

        public init(id: UUID, title: String, distanceKm: Double, startedAt: Date) {
            self.id = id
            self.title = title
            self.distanceKm = distanceKm
            self.startedAt = startedAt
        }
    }

    /// Satu titik jejak untuk peta di widget (sudah dijarangkan).
    public struct RoutePoint: Codable, Hashable, Sendable {
        public var lat: Double
        public var lon: Double
        public var kmh: Double

        public init(lat: Double, lon: Double, kmh: Double) {
            self.lat = lat
            self.lon = lon
            self.kmh = kmh
        }
    }

    /// Kartu perjalanan untuk widget "Perjalanan": info berkendara + jejak peta.
    public struct TripCard: Codable, Hashable, Sendable, Identifiable {
        public var id: UUID
        public var title: String
        public var startedAt: Date
        public var endedAt: Date
        public var distanceKm: Double
        public var movingSeconds: Double
        public var maxSpeedKmh: Double
        public var isPending: Bool
        public var route: [RoutePoint]

        public init(id: UUID, title: String, startedAt: Date, endedAt: Date, distanceKm: Double,
                    movingSeconds: Double, maxSpeedKmh: Double, isPending: Bool, route: [RoutePoint]) {
            self.id = id
            self.title = title
            self.startedAt = startedAt
            self.endedAt = endedAt
            self.distanceKm = distanceKm
            self.movingSeconds = movingSeconds
            self.maxSpeedKmh = maxSpeedKmh
            self.isPending = isPending
            self.route = route
        }

        public init(_ trip: TripSummary, route: [RoutePoint]) {
            self.init(id: trip.id, title: trip.title, startedAt: trip.startedAt, endedAt: trip.endedAt,
                      distanceKm: trip.distanceKm, movingSeconds: trip.movingSeconds, maxSpeedKmh: trip.maxSpeedKmh,
                      isPending: trip.isPending, route: route)
        }

        public var averageSpeedKmh: Double {
            movingSeconds > 0 ? distanceKm / (movingSeconds / 3600) : 0
        }
    }

    public var vehicleName: String
    public var colorHex: String
    public var odometerKm: Double
    public var attentionCount: Int
    /// Komponen paling mendesak dulu (maks. 6).
    public var items: [Item]
    public var generatedAt: Date
    /// Opsional supaya snapshot versi lama tetap bisa dibaca.
    public var pendingTrips: [PendingTrip]?
    /// Perjalanan yang menunggu jawaban (maks. 3, terlama dulu) lalu perjalanan terakhir yang tercatat.
    public var tripCards: [TripCard]?
    /// Jumlah perjalanan tercatat yang ikut dikirim ke widget.
    public static let recentRideLimit = 5

    /// Yang ditampilkan widget Perjalanan: yang menunggu jawaban dulu, kalau tidak ada yang terakhir.
    public var featuredTrip: TripCard? {
        guard let cards = tripCards, !cards.isEmpty else { return nil }
        if let pending = cards.first(where: { $0.isPending }) { return pending }
        return cards.max { $0.startedAt < $1.startedAt }
    }

    public var pendingTripCount: Int { tripCards?.filter(\.isPending).count ?? pendingTrips?.count ?? 0 }

    /// Dipanggil setelah tombol Ya/Bukan ditekan supaya widget langsung berubah tanpa menunggu aplikasi.
    public mutating func applyAnswer(tripID: UUID, confirmed: Bool) {
        if let trip = pendingTrips?.first(where: { $0.id == tripID }) {
            if confirmed { odometerKm += trip.distanceKm }
            pendingTrips?.removeAll { $0.id == tripID }
        }
        guard var cards = tripCards, let i = cards.firstIndex(where: { $0.id == tripID }) else { return }
        if confirmed {
            cards[i].isPending = false
            // Simpan paling banyak `recentRideLimit` perjalanan tercatat (yang terbaru).
            let keep = Set(cards.filter { !$0.isPending }.sorted { $0.startedAt > $1.startedAt }
                .prefix(Self.recentRideLimit).map(\.id))
            cards.removeAll { !$0.isPending && !keep.contains($0.id) }
        } else {
            cards.remove(at: i)
        }
        tripCards = cards
    }

    public static let fileName = "widget-snapshot.json"

    public static let placeholder = WidgetSnapshot(
        vehicleName: "NMAX", colorHex: "#C8102E", odometerKm: 70_000, attentionCount: 2,
        items: [
            Item(name: "Oli Mesin", icon: "drop.fill", key: "oli_mesin", status: .dueSoon, lifeFraction: 0.08, detail: "± 200 km lagi"),
            Item(name: "Filter Udara", icon: "wind", key: "filter_udara", status: .ok, lifeFraction: 0.55, detail: "10 Mar 2027"),
            Item(name: "Servis CVT", icon: "fanblades.fill", key: "servis_cvt", status: .ok, lifeFraction: 0.7, detail: "5.600 km lagi"),
        ],
        generatedAt: Date())

    public init(vehicleName: String, colorHex: String, odometerKm: Double, attentionCount: Int, items: [Item], generatedAt: Date) {
        self.vehicleName = vehicleName
        self.colorHex = colorHex
        self.odometerKm = odometerKm
        self.attentionCount = attentionCount
        self.items = items
        self.generatedAt = generatedAt
    }

    /// - Parameters:
    ///   - pendingTrips: semua perjalanan di garasi (yang menunggu jawaban dan yang terakhir tercatat dipilih di sini).
    ///   - routeFor: titik jejak sebuah perjalanan (dibaca dari penyimpanan); kosong = widget tanpa peta.
    public static func make(from record: VehicleRecord, pendingTrips: [TripSummary] = [], now: Date = Date(),
                            settings: EstimatorSettings = .init(),
                            routeFor: (UUID) -> [TrackPoint] = { _ in [] }) -> WidgetSnapshot {
        let map = MaintenanceEstimator.estimates(for: record, now: now, settings: settings)
        let ranked = record.components
            .filter { $0.isEnabled }
            .compactMap { c -> (TrackedComponent, ComponentEstimate)? in map[c.id].map { (c, $0) } }
            .filter { $0.1.status != .untracked }
            .sorted { a, b in
                if a.1.status != b.1.status { return a.1.status < b.1.status }
                return (a.1.lifeFraction ?? 2) < (b.1.lifeFraction ?? 2)
            }
        let items = ranked.prefix(20).map { pair -> Item in
            let (c, e) = pair
            return Item(name: c.name, icon: c.icon, key: c.key, status: e.status, lifeFraction: e.lifeFraction,
                 detail: Fmt.estimateDetail(e))
        }
        var snap = WidgetSnapshot(vehicleName: record.vehicle.name, colorHex: record.vehicle.colorHex,
                                  odometerKm: record.vehicle.odometerKm,
                                  attentionCount: ranked.filter { $0.1.status.needsAttention }.count,
                                  items: Array(items), generatedAt: now)
        snap.pendingTrips = pendingTrips.filter { $0.isPending && $0.vehicleID == record.id }
            .sorted { $0.startedAt < $1.startedAt }
            .map { PendingTrip(id: $0.id, title: $0.title, distanceKm: $0.distanceKm, startedAt: $0.startedAt) }
        let mine = pendingTrips.filter { $0.vehicleID == record.id }
        var cards = mine.filter(\.isPending).sorted { $0.startedAt < $1.startedAt }.prefix(3)
            .map { TripCard($0, route: RouteSampler.sample(routeFor($0.id))) }
        // Beberapa perjalanan terakhir untuk tombol ‹ › di widget (jejaknya dijarangkan lebih kuat).
        let rides = mine.filter(\.countsAsRide).sorted { $0.startedAt > $1.startedAt }.prefix(Self.recentRideLimit)
        for (i, ride) in rides.enumerated() {
            cards.append(TripCard(ride, route: RouteSampler.sample(routeFor(ride.id), max: i == 0 ? 160 : 90)))
        }
        snap.tripCards = cards
        return snap
    }
}

/// Menjarangkan jejak supaya snapshot widget tetap kecil, tetap menyimpan titik awal dan akhir.
public enum RouteSampler {
    public static func sample(_ points: [TrackPoint], max limit: Int = 160) -> [WidgetSnapshot.RoutePoint] {
        guard points.count > 1 else { return [] }
        let speeds = speedsKmh(points)
        let indices: [Int]
        if points.count <= limit {
            indices = Array(points.indices)
        } else {
            let n = points.count - 1
            indices = (0..<limit).map { $0 * n / (limit - 1) }
        }
        var out: [WidgetSnapshot.RoutePoint] = []
        out.reserveCapacity(indices.count)
        var prev = 0
        for i in indices {
            // Kecepatan titik = rata-rata potongan yang diwakilinya.
            let lo = min(prev + 1, i)
            let slice = speeds[lo...i]
            let kmh = slice.reduce(0, +) / Double(slice.count)
            out.append(.init(lat: points[i].latitude, lon: points[i].longitude, kmh: kmh))
            prev = i
        }
        return out
    }

    /// Kecepatan GPS kalau valid, kalau tidak dihitung dari jarak antar titik.
    static func speedsKmh(_ points: [TrackPoint]) -> [Double] {
        points.indices.map { i in
            let p = points[i]
            if p.speed >= 0 { return p.speed * 3.6 }
            guard i > 0 else { return 0 }
            let a = points[i - 1]
            let dt = p.timestamp.timeIntervalSince(a.timestamp)
            guard dt > 0 else { return 0 }
            return Geo.distance(a, p) / dt * 3.6
        }
    }
}
