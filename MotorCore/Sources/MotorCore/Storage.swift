import Foundation

public enum StoreError: Error, LocalizedError {
    case unsupportedSchema(Int)
    case corrupted(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedSchema(let v): return "Data dibuat oleh versi aplikasi yang lebih baru (skema \(v)). Perbarui CekMotor dulu."
        case .corrupted(let why): return "File data rusak: \(why)"
        }
    }
}

public enum CoderFactory {
    public static func encoder(pretty: Bool = false) -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
        return e
    }

    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let s = try c.decode(String.self)
            if let date = ISO8601Parsing.parse(s) { return date }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Tanggal tidak valid: \(s)")
        }
        return d
    }
}

enum ISO8601Parsing {
    static func parse(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
}

/// Penyimpanan berbasis file JSON.
/// - `garage.json`: seluruh data kecuali titik GPS.
/// - `trips/<id>.json`: titik GPS tiap perjalanan.
/// - `garage.prev.json`: salinan sebelum penulisan terakhir (cadangan kalau file utama rusak).
public final class GarageFileStore: @unchecked Sendable {
    public let directory: URL
    private let fm = FileManager.default
    private let queue = DispatchQueue(label: "cekmotor.store")

    public init(directory: URL) {
        self.directory = directory
        try? fm.createDirectory(at: tripsDirectory, withIntermediateDirectories: true)
    }

    public var garageURL: URL { directory.appendingPathComponent("garage.json") }
    var previousURL: URL { directory.appendingPathComponent("garage.prev.json") }
    public var tripsDirectory: URL { directory.appendingPathComponent("trips", isDirectory: true) }

    public func loadGarage() throws -> Garage {
        try queue.sync {
            guard fm.fileExists(atPath: garageURL.path) else { return Garage() }
            do {
                return try Self.decodeGarage(Data(contentsOf: garageURL))
            } catch let error as StoreError {
                throw error
            } catch {
                // File utama rusak: coba salinan sebelumnya.
                if let prev = try? Data(contentsOf: previousURL), let g = try? Self.decodeGarage(prev) { return g }
                throw StoreError.corrupted(error.localizedDescription)
            }
        }
    }

    public static func decodeGarage(_ data: Data) throws -> Garage {
        struct Header: Decodable { var schemaVersion: Int }
        let header = try CoderFactory.decoder().decode(Header.self, from: data)
        guard header.schemaVersion <= Garage.currentSchemaVersion else {
            throw StoreError.unsupportedSchema(header.schemaVersion)
        }
        // Tempat migrasi skema lama di masa depan: if header.schemaVersion < 2 { ... }
        var g = try CoderFactory.decoder().decode(Garage.self, from: data)
        g.schemaVersion = Garage.currentSchemaVersion
        return g
    }

    public func saveGarage(_ garage: Garage) throws {
        let data = try CoderFactory.encoder().encode(garage)
        try queue.sync {
            if fm.fileExists(atPath: garageURL.path) {
                try? fm.removeItem(at: previousURL)
                try? fm.copyItem(at: garageURL, to: previousURL)
            }
            try data.write(to: garageURL, options: [.atomic])
        }
    }

    // MARK: Titik perjalanan

    func tripURL(_ id: UUID) -> URL { tripsDirectory.appendingPathComponent("\(id.uuidString).json") }

    public func saveTripPoints(_ points: [TrackPoint], for id: UUID) throws {
        let data = try CoderFactory.encoder().encode(points)
        try queue.sync { try data.write(to: tripURL(id), options: [.atomic]) }
    }

    public func loadTripPoints(_ id: UUID) -> [TrackPoint] {
        queue.sync {
            guard let data = try? Data(contentsOf: tripURL(id)) else { return [] }
            return (try? CoderFactory.decoder().decode([TrackPoint].self, from: data)) ?? []
        }
    }

    public func deleteTripPoints(_ id: UUID) {
        queue.sync { _ = try? fm.removeItem(at: tripURL(id)) }
    }

    public func allTripPointIDs() -> [UUID] {
        queue.sync {
            let names = (try? fm.contentsOfDirectory(atPath: tripsDirectory.path)) ?? []
            return names.compactMap { UUID(uuidString: ($0 as NSString).deletingPathExtension) }
        }
    }
}

// MARK: - Cadangan (backup/restore)

public struct BackupPayload: Codable, Sendable {
    public static let currentFormat = 1

    public var format: Int
    public var exportedAt: Date
    public var appVersion: String
    public var garage: Garage
    /// Titik GPS tiap perjalanan (sudah disederhanakan supaya ukurannya kecil).
    public var tripPoints: [String: [TrackPoint]]

    public init(garage: Garage, tripPoints: [UUID: [TrackPoint]], appVersion: String, exportedAt: Date = Date()) {
        self.format = BackupPayload.currentFormat
        self.exportedAt = exportedAt
        self.appVersion = appVersion
        self.garage = garage
        var map: [String: [TrackPoint]] = [:]
        for (id, pts) in tripPoints { map[id.uuidString] = TripProcessor.simplify(pts, tolerance: 3) }
        self.tripPoints = map
    }

    public func encoded() throws -> Data { try CoderFactory.encoder().encode(self) }

    public static func decode(_ data: Data) throws -> BackupPayload {
        let p = try CoderFactory.decoder().decode(BackupPayload.self, from: data)
        guard p.format <= currentFormat, p.garage.schemaVersion <= Garage.currentSchemaVersion else {
            throw StoreError.unsupportedSchema(max(p.format, p.garage.schemaVersion))
        }
        return p
    }

    /// Ringkasan isi cadangan untuk ditampilkan sebelum dipulihkan.
    public var summary: String {
        let v = garage.vehicles.count
        let s = garage.vehicles.reduce(0) { $0 + $1.services.count }
        return "\(v) kendaraan · \(s) catatan servis · \(garage.trips.count) perjalanan"
    }
}
