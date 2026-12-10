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
    }

    var vehicleName: String
    var colorHex: String
    var startedAt: Date
    var isAutomatic: Bool
}
#endif
