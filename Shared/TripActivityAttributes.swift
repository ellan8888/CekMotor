import Foundation
#if canImport(ActivityKit)
import ActivityKit

/// Live Activity perjalanan (layar kunci + Dynamic Island).
struct TripActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var distanceKm: Double
        var speedKmh: Double
        var maxSpeedKmh: Double
        var odometerKm: Double
        var isPaused: Bool
        /// Perjalanan sudah selesai dan menunggu jawaban "Tadi naik motor?" (tombol Ya/Bukan).
        var askTripID: UUID? = nil
        /// Jawaban yang sudah diberikan (tampilan penutup sebentar sebelum hilang).
        var answer: Bool? = nil
        /// Perjalanan sudah selesai (tanpa pertanyaan).
        var finished: Bool? = nil
    }

    var vehicleName: String
    var colorHex: String
    var startedAt: Date
    var isAutomatic: Bool
}
#endif
