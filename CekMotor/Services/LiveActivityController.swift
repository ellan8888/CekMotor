import Foundation
import MotorCore
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Mengatur Live Activity perjalanan (layar kunci & Dynamic Island).
/// Live Activity hanya bisa dimulai saat aplikasi terbuka; perjalanan otomatis yang mulai di latar belakang tetap terekam tanpa Live Activity.
@MainActor
final class LiveActivityController {
    #if canImport(ActivityKit)
    private var activity: Activity<TripActivityAttributes>?
    #endif

    var isEnabled: Bool { Preferences.defaults.bool(forKey: Preferences.Key.liveActivityEnabled) }

    func start(vehicle: Vehicle, startedAt: Date, automatic: Bool) {
        #if canImport(ActivityKit)
        guard isEnabled, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        endAll()
        let attrs = TripActivityAttributes(vehicleName: vehicle.name, colorHex: vehicle.colorHex,
                                           startedAt: startedAt, isAutomatic: automatic)
        let state = TripActivityAttributes.ContentState(distanceKm: 0, speedKmh: 0, maxSpeedKmh: 0,
                                                        odometerKm: vehicle.odometerKm, isPaused: false)
        do {
            activity = try Activity.request(attributes: attrs, content: .init(state: state, staleDate: nil), pushType: nil)
        } catch {
            activity = nil
        }
        #endif
    }

    func update(distanceKm: Double, speedKmh: Double, maxSpeedKmh: Double, odometerKm: Double) {
        #if canImport(ActivityKit)
        guard let activity else { return }
        let state = TripActivityAttributes.ContentState(distanceKm: distanceKm, speedKmh: speedKmh,
                                                        maxSpeedKmh: maxSpeedKmh, odometerKm: odometerKm, isPaused: false)
        Task { await activity.update(.init(state: state, staleDate: Date().addingTimeInterval(120))) }
        #endif
    }

    func end(distanceKm: Double) {
        #if canImport(ActivityKit)
        guard let activity else { return }
        var state = activity.content.state
        state.distanceKm = distanceKm
        state.speedKmh = 0
        let final = ActivityContent(state: state, staleDate: nil)
        Task { await activity.end(final, dismissalPolicy: .after(Date().addingTimeInterval(60))) }
        self.activity = nil
        #endif
    }

    /// Bersihkan Live Activity yang tertinggal (mis. setelah aplikasi tertutup paksa).
    func endAll() {
        #if canImport(ActivityKit)
        for a in Activity<TripActivityAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        activity = nil
        #endif
    }
}
