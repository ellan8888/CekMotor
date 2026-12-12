import Foundation
import MotorCore
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Mengatur Live Activity perjalanan (layar kunci & Dynamic Island).
/// Live Activity hanya bisa dimulai saat aplikasi terbuka atau dari tombol (Pusat Kontrol);
/// perjalanan otomatis yang mulai di latar belakang tetap terekam dan tampil di widget Perjalanan.
///
/// Alurnya: merekam (tombol Selesai) → selesai. Untuk perjalanan otomatis yang perlu dikonfirmasi,
/// Live Activity tetap tampil dengan pertanyaan "Tadi naik …?" (Ya/Bukan) sampai dijawab.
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

    /// Perjalanan selesai tanpa pertanyaan: tampilkan ringkasan sebentar lalu hilang.
    func end(distanceKm: Double) {
        #if canImport(ActivityKit)
        guard let activity else { return }
        var state = activity.content.state
        state.distanceKm = distanceKm
        state.speedKmh = 0
        state.finished = true
        let final = ActivityContent(state: state, staleDate: nil)
        Task { await activity.end(final, dismissalPolicy: .after(Date().addingTimeInterval(60))) }
        self.activity = nil
        #endif
    }

    /// Perjalanan otomatis selesai dan perlu dijawab: Live Activity tetap tampil dengan tombol Ya/Bukan.
    func ask(tripID: UUID, distanceKm: Double) {
        #if canImport(ActivityKit)
        guard let activity else { return }
        var state = activity.content.state
        state.distanceKm = distanceKm
        state.speedKmh = 0
        state.askTripID = tripID
        // Basi setelah 2 jam (tampilan meredup); jawaban tetap bisa lewat notifikasi/widget/aplikasi.
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(2 * 3600))
        Task { await activity.update(content) }
        #endif
    }

    /// Pertanyaan sudah dijawab (dari mana pun): tutup Live Activity dengan tanda jawabannya.
    func resolve(tripID: UUID, confirmed: Bool) {
        #if canImport(ActivityKit)
        for a in Activity<TripActivityAttributes>.activities where a.content.state.askTripID == tripID {
            var state = a.content.state
            state.answer = confirmed
            Task { await a.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .after(Date().addingTimeInterval(4))) }
            if a.id == activity?.id { activity = nil }
        }
        #endif
    }

    /// Saat aplikasi mulai: Live Activity yang masih bertanya dibiarkan (kecuali sudah terjawab),
    /// sisanya (rekaman yang terputus) dibersihkan.
    func cleanUp(isAnswerPending: (UUID) -> Bool) {
        #if canImport(ActivityKit)
        for a in Activity<TripActivityAttributes>.activities {
            if let id = a.content.state.askTripID, a.content.state.answer == nil {
                if !isAnswerPending(id) {
                    Task { await a.end(nil, dismissalPolicy: .immediate) }
                }
                continue
            }
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        activity = nil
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
