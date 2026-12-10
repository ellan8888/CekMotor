import Foundation

// MARK: - Kendaraan

/// Jenis model kendaraan. Menentukan model 3D dan katalog komponen bawaan.
public enum VehicleModel: String, Codable, CaseIterable, Sendable {
    case nmaxOld = "nmax_old"
    case genericScooter = "generic_scooter"

    public var displayName: String {
        switch self {
        case .nmaxOld: return "Yamaha NMAX (2015–2019)"
        case .genericScooter: return "Skuter matik"
        }
    }

    /// Nama file data model 3D di bundle aplikasi (tanpa ekstensi).
    public var sceneResource: String {
        switch self {
        case .nmaxOld, .genericScooter: return "nmax_old"
        }
    }
}

public struct Vehicle: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var model: VehicleModel
    /// Warna bodi, format "#RRGGBB".
    public var colorHex: String
    public var plate: String
    public var year: Int?
    /// Odometer saat ini dalam km.
    public var odometerKm: Double
    /// Catatan odometer dari waktu ke waktu, dipakai untuk menghitung rata-rata km per hari.
    public var odometerLog: [OdometerReading]
    /// Rata-rata km per hari yang diisi manual. Dipakai kalau datanya belum cukup.
    public var manualDailyKm: Double?
    public var createdAt: Date

    public init(id: UUID = UUID(), name: String, model: VehicleModel, colorHex: String,
                plate: String = "", year: Int? = nil, odometerKm: Double,
                manualDailyKm: Double? = nil, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.model = model
        self.colorHex = colorHex
        self.plate = plate
        self.year = year
        self.odometerKm = odometerKm
        self.odometerLog = [OdometerReading(date: createdAt, km: odometerKm, source: .manual)]
        self.manualDailyKm = manualDailyKm
        self.createdAt = createdAt
    }
}

public struct OdometerReading: Codable, Hashable, Sendable {
    public enum Source: String, Codable, Sendable { case manual, trip, service }
    public var date: Date
    public var km: Double
    public var source: Source

    public init(date: Date, km: Double, source: Source) {
        self.date = date
        self.km = km
        self.source = source
    }
}

// MARK: - Komponen

public enum ComponentCategory: String, Codable, CaseIterable, Sendable {
    case mesin, cvt, rem, ban, kelistrikan, cairan, lainnya

    public var displayName: String {
        switch self {
        case .mesin: return "Mesin"
        case .cvt: return "CVT"
        case .rem: return "Rem"
        case .ban: return "Ban"
        case .kelistrikan: return "Kelistrikan"
        case .cairan: return "Cairan"
        case .lainnya: return "Lainnya"
        }
    }
}

/// Komponen yang dipantau pada satu kendaraan.
public struct TrackedComponent: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    /// Kunci katalog (mis. "oli_mesin"). Komponen buatan sendiri memakai "custom_<uuid>".
    public var key: String
    public var name: String
    public var category: ComponentCategory
    public var intervalKm: Double?
    public var intervalMonths: Int?
    /// Nama SF Symbol untuk ikon.
    public var icon: String
    /// Tag bagian di model 3D yang menyala untuk komponen ini.
    public var partTags: [String]
    public var isImportant: Bool
    public var isEnabled: Bool
    public var lastServiceDate: Date?
    public var lastServiceOdometerKm: Double?
    public var note: String

    public init(id: UUID = UUID(), key: String, name: String, category: ComponentCategory,
                intervalKm: Double?, intervalMonths: Int?, icon: String, partTags: [String],
                isImportant: Bool = false, isEnabled: Bool = true,
                lastServiceDate: Date? = nil, lastServiceOdometerKm: Double? = nil, note: String = "") {
        self.id = id
        self.key = key
        self.name = name
        self.category = category
        self.intervalKm = intervalKm
        self.intervalMonths = intervalMonths
        self.icon = icon
        self.partTags = partTags
        self.isImportant = isImportant
        self.isEnabled = isEnabled
        self.lastServiceDate = lastServiceDate
        self.lastServiceOdometerKm = lastServiceOdometerKm
        self.note = note
    }

    public var hasTrackingData: Bool {
        lastServiceDate != nil || lastServiceOdometerKm != nil
    }
}

// MARK: - Riwayat servis

public enum ServiceAction: String, Codable, CaseIterable, Sendable {
    case replaced, cleaned, inspected

    public var displayName: String {
        switch self {
        case .replaced: return "Ganti"
        case .cleaned: return "Bersihkan"
        case .inspected: return "Periksa"
        }
    }
}

/// Satu kali servis. Bisa mencakup beberapa komponen sekaligus.
public struct ServiceRecord: Codable, Identifiable, Hashable, Sendable {
    public struct Item: Codable, Hashable, Sendable {
        public var componentID: UUID
        /// Nama disimpan juga supaya riwayat tetap terbaca walaupun komponennya dihapus.
        public var componentName: String
        public var action: ServiceAction

        public init(componentID: UUID, componentName: String, action: ServiceAction) {
            self.componentID = componentID
            self.componentName = componentName
            self.action = action
        }
    }

    public var id: UUID
    public var date: Date
    public var odometerKm: Double
    public var items: [Item]
    /// Biaya dalam rupiah.
    public var costRupiah: Int?
    public var workshop: String
    public var note: String

    public init(id: UUID = UUID(), date: Date, odometerKm: Double, items: [Item],
                costRupiah: Int? = nil, workshop: String = "", note: String = "") {
        self.id = id
        self.date = date
        self.odometerKm = odometerKm
        self.items = items
        self.costRupiah = costRupiah
        self.workshop = workshop
        self.note = note
    }
}

// MARK: - Perjalanan

public struct TrackPoint: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var timestamp: Date
    /// Kecepatan dari GPS dalam m/s. Negatif berarti tidak valid.
    public var speed: Double
    public var horizontalAccuracy: Double

    public init(latitude: Double, longitude: Double, timestamp: Date, speed: Double, horizontalAccuracy: Double) {
        self.latitude = latitude
        self.longitude = longitude
        self.timestamp = timestamp
        self.speed = speed
        self.horizontalAccuracy = horizontalAccuracy
    }
}

public enum TripOrigin: String, Codable, Sendable { case manual, automatic }

/// Status konfirmasi perjalanan otomatis ("Tadi naik NMAX?").
public enum TripConfirmation: String, Codable, Sendable {
    case pending    // menunggu jawaban
    case confirmed  // ya, naik kendaraan ini
    case rejected   // bukan (naik mobil, dibonceng, dll.)
}

/// Ringkasan perjalanan. Titik GPS disimpan terpisah (lihat `TripStore`).
public struct TripSummary: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var vehicleID: UUID
    public var startedAt: Date
    public var endedAt: Date
    public var distanceKm: Double
    public var movingSeconds: Double
    public var maxSpeedKmh: Double
    public var origin: TripOrigin
    /// Apakah jarak perjalanan ini sudah ditambahkan ke odometer.
    public var addedToOdometer: Bool
    public var title: String
    /// Nil = data lama (dianggap sudah dikonfirmasi).
    public var confirmation: TripConfirmation?

    public init(id: UUID = UUID(), vehicleID: UUID, startedAt: Date, endedAt: Date,
                distanceKm: Double, movingSeconds: Double, maxSpeedKmh: Double,
                origin: TripOrigin, addedToOdometer: Bool, title: String = "",
                confirmation: TripConfirmation? = nil) {
        self.id = id
        self.vehicleID = vehicleID
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.distanceKm = distanceKm
        self.movingSeconds = movingSeconds
        self.maxSpeedKmh = maxSpeedKmh
        self.origin = origin
        self.addedToOdometer = addedToOdometer
        self.title = title
        self.confirmation = confirmation
    }

    public var isPending: Bool { confirmation == .pending }
    /// Perjalanan yang dihitung sebagai pemakaian kendaraan (bukan yang ditolak/menunggu).
    public var countsAsRide: Bool { confirmation == nil || confirmation == .confirmed }

    public var durationSeconds: Double { endedAt.timeIntervalSince(startedAt) }

    public var averageMovingSpeedKmh: Double {
        movingSeconds > 0 ? distanceKm / (movingSeconds / 3600) : 0
    }
}

// MARK: - Garasi (seluruh data aplikasi)

public struct VehicleRecord: Codable, Identifiable, Hashable, Sendable {
    public var vehicle: Vehicle
    public var components: [TrackedComponent]
    public var services: [ServiceRecord]

    public var id: UUID { vehicle.id }

    public init(vehicle: Vehicle, components: [TrackedComponent], services: [ServiceRecord] = []) {
        self.vehicle = vehicle
        self.components = components
        self.services = services
    }
}

public struct Garage: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var vehicles: [VehicleRecord]
    public var selectedVehicleID: UUID?
    public var trips: [TripSummary]
    public var updatedAt: Date

    public init(vehicles: [VehicleRecord] = [], selectedVehicleID: UUID? = nil,
                trips: [TripSummary] = [], updatedAt: Date = Date()) {
        self.schemaVersion = Garage.currentSchemaVersion
        self.vehicles = vehicles
        self.selectedVehicleID = selectedVehicleID
        self.trips = trips
        self.updatedAt = updatedAt
    }

    public var selectedVehicle: VehicleRecord? {
        if let id = selectedVehicleID, let v = vehicles.first(where: { $0.id == id }) { return v }
        return vehicles.first
    }

    public func index(of vehicleID: UUID) -> Int? {
        vehicles.firstIndex(where: { $0.id == vehicleID })
    }
}
