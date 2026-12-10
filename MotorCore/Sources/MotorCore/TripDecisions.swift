import Foundation

/// Jawaban konfirmasi perjalanan dari widget atau notifikasi.
/// Widget/notifikasi tidak mengubah data garasi langsung (supaya tidak bentrok dengan aplikasi),
/// tetapi menulis antrean kecil ini; aplikasi yang menerapkannya.
public struct TripDecision: Codable, Hashable, Sendable {
    public var tripID: UUID
    public var confirmed: Bool
    public var decidedAt: Date

    public init(tripID: UUID, confirmed: Bool, decidedAt: Date = Date()) {
        self.tripID = tripID
        self.confirmed = confirmed
        self.decidedAt = decidedAt
    }
}

public enum TripDecisionQueue {
    public static let fileName = "trip-decisions.json"

    /// Tambah jawaban ke antrean (aman dipanggil dari proses mana pun lewat NSFileCoordinator).
    public static func append(_ decision: TripDecision, directory: URL) {
        let url = directory.appendingPathComponent(fileName)
        coordinate(url) { u in
            var list = read(u)
            list.removeAll { $0.tripID == decision.tripID }
            list.append(decision)
            write(list, to: u)
        }
    }

    /// Ambil semua jawaban lalu kosongkan antrean.
    public static func drain(directory: URL) -> [TripDecision] {
        let url = directory.appendingPathComponent(fileName)
        var result: [TripDecision] = []
        coordinate(url) { u in
            result = read(u)
            if !result.isEmpty { try? FileManager.default.removeItem(at: u) }
        }
        return result
    }

    public static func peek(directory: URL) -> [TripDecision] {
        read(directory.appendingPathComponent(fileName))
    }

    static func read(_ url: URL) -> [TripDecision] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? CoderFactory.decoder().decode([TripDecision].self, from: data)) ?? []
    }

    static func write(_ list: [TripDecision], to url: URL) {
        guard let data = try? CoderFactory.encoder().encode(list) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func coordinate(_ url: URL, _ body: (URL) -> Void) {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var error: NSError?
        var ran = false
        coordinator.coordinate(writingItemAt: url, options: .forMerging, error: &error) { u in
            ran = true
            body(u)
        }
        if !ran { body(url) }
    }
}
