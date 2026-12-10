import Foundation

/// Data ringkas yang ditulis aplikasi untuk dibaca widget (lewat App Group).
public struct WidgetSnapshot: Codable, Hashable, Sendable {
    public struct Item: Codable, Hashable, Sendable {
        public var name: String
        public var icon: String
        public var status: ComponentStatus
        public var lifeFraction: Double?
        public var detail: String

        public init(name: String, icon: String, status: ComponentStatus, lifeFraction: Double?, detail: String) {
            self.name = name
            self.icon = icon
            self.status = status
            self.lifeFraction = lifeFraction
            self.detail = detail
        }
    }

    public var vehicleName: String
    public var colorHex: String
    public var odometerKm: Double
    public var attentionCount: Int
    /// Komponen paling mendesak dulu (maks. 6).
    public var items: [Item]
    public var generatedAt: Date

    public static let fileName = "widget-snapshot.json"

    public static let placeholder = WidgetSnapshot(
        vehicleName: "NMAX", colorHex: "#C8102E", odometerKm: 70_000, attentionCount: 2,
        items: [
            Item(name: "Oli Mesin", icon: "drop.fill", status: .dueSoon, lifeFraction: 0.08, detail: "± 200 km lagi"),
            Item(name: "Filter Udara", icon: "wind", status: .ok, lifeFraction: 0.55, detail: "10 Mar 2027"),
            Item(name: "Servis CVT", icon: "fanblades.fill", status: .ok, lifeFraction: 0.7, detail: "5.600 km lagi"),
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

    public static func make(from record: VehicleRecord, now: Date = Date(), settings: EstimatorSettings = .init()) -> WidgetSnapshot {
        let map = MaintenanceEstimator.estimates(for: record, now: now, settings: settings)
        let ranked = record.components
            .filter { $0.isEnabled }
            .compactMap { c -> (TrackedComponent, ComponentEstimate)? in map[c.id].map { (c, $0) } }
            .filter { $0.1.status != .untracked }
            .sorted { a, b in
                if a.1.status != b.1.status { return a.1.status < b.1.status }
                return (a.1.lifeFraction ?? 2) < (b.1.lifeFraction ?? 2)
            }
        let items = ranked.prefix(6).map { pair -> Item in
            let (c, e) = pair
            return Item(name: c.name, icon: c.icon, status: e.status, lifeFraction: e.lifeFraction,
                 detail: Fmt.estimateDetail(e))
        }
        return WidgetSnapshot(vehicleName: record.vehicle.name, colorHex: record.vehicle.colorHex,
                              odometerKm: record.vehicle.odometerKm,
                              attentionCount: ranked.filter { $0.1.status.needsAttention }.count,
                              items: Array(items), generatedAt: now)
    }
}
