import Foundation
import Observation
import SwiftUI
import MotorCore
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Sumber data utama aplikasi. Semua perubahan garasi lewat sini lalu otomatis tersimpan.
@MainActor
@Observable
final class AppModel {
    private(set) var garage: Garage
    var loadError: String?
    var settings = EstimatorSettings()

    let store: GarageFileStore
    private var saveTask: Task<Void, Never>?

    init(store: GarageFileStore? = nil) {
        Preferences.migrateIfNeeded()
        if DemoMode.isOn {
            let demoStore = GarageFileStore(directory: DemoMode.directory)
            self.store = demoStore
            garage = DemoMode.seed(into: demoStore)
            return
        }
        let store = store ?? GarageFileStore(directory: AppGroup.dataDirectory)
        self.store = store
        do {
            garage = try store.loadGarage()
            if garage.refreshCatalogPartTags() { try? store.saveGarage(garage) }
        } catch {
            garage = Garage()
            loadError = error.localizedDescription
        }
    }

    // MARK: Akses cepat

    var vehicle: VehicleRecord? { garage.selectedVehicle }
    var hasVehicle: Bool { !garage.vehicles.isEmpty }

    func estimates(for record: VehicleRecord, now: Date = Date()) -> [UUID: ComponentEstimate] {
        MaintenanceEstimator.estimates(for: record, now: now, settings: settings)
    }

    func estimate(_ component: TrackedComponent, in record: VehicleRecord) -> ComponentEstimate {
        MaintenanceEstimator.estimate(component, vehicle: record.vehicle, settings: settings)
    }

    func attention(for record: VehicleRecord) -> [(TrackedComponent, ComponentEstimate)] {
        MaintenanceEstimator.attentionList(for: record, settings: settings)
    }

    // MARK: Perubahan

    func mutate(_ change: (inout Garage) -> Void) {
        change(&garage)
        scheduleSave()
    }

    func select(vehicleID: UUID) {
        mutate { $0.selectedVehicleID = vehicleID }
    }

    /// Ganti seluruh data (dipakai saat memulihkan cadangan).
    func replaceAll(with garage: Garage, tripPoints: [UUID: [TrackPoint]]) throws {
        for id in store.allTripPointIDs() { store.deleteTripPoints(id) }
        for (id, pts) in tripPoints { try store.saveTripPoints(pts, for: id) }
        self.garage = garage
        try store.saveGarage(garage)
        refreshWidgets()
    }

    // MARK: Penyimpanan

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        do {
            try store.saveGarage(garage)
        } catch {
            loadError = "Gagal menyimpan: \(error.localizedDescription)"
        }
        refreshWidgets()
    }

    func refreshWidgets() {
        guard let record = garage.selectedVehicle else { return }
        let store = self.store
        let snapshot = WidgetSnapshot.make(from: record, pendingTrips: garage.trips, settings: settings,
                                           routeFor: { store.loadTripPoints($0) })
        if let data = try? CoderFactory.encoder().encode(snapshot) {
            try? data.write(to: AppGroup.widgetSnapshotURL, options: .atomic)
        }
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
        ServiceReminderScheduler.shared.reschedule(garage, estimator: settings)
    }

    // MARK: Konfirmasi perjalanan otomatis

    /// Terapkan jawaban dari widget/notifikasi, lalu jawab otomatis perjalanan yang terlalu lama menunggu (kalau diatur).
    /// Dipanggil setiap kali perjalanan yang menunggu jawaban terjawab (dari mana pun),
    /// mis. untuk menutup Live Activity yang sedang bertanya.
    @ObservationIgnored var onTripsResolved: (([(UUID, Bool)]) -> Void)?

    func applyPendingDecisions(now: Date = Date()) {
        let decisions = TripDecisionQueue.drain(directory: AppGroup.dataDirectory)
        let addToOdo = Preferences.defaults.bool(forKey: Preferences.Key.tripsAddToOdometer)
        var resolved: [UUID] = []
        var answers: [(UUID, Bool)] = []
        var changed = false
        for d in decisions.sorted(by: { $0.decidedAt < $1.decidedAt }) {
            if garage.resolveTrip(d.tripID, confirmed: d.confirmed, addToOdometer: addToOdo) {
                resolved.append(d.tripID)
                answers.append((d.tripID, d.confirmed))
                changed = true
            }
        }
        let days = Preferences.defaults.integer(forKey: Preferences.Key.autoConfirmAfterDays)
        if days > 0 {
            for t in garage.pendingTrips() where now.timeIntervalSince(t.endedAt) > Double(days) * 86_400 {
                if garage.resolveTrip(t.id, confirmed: true, addToOdometer: addToOdo) {
                    resolved.append(t.id)
                    answers.append((t.id, true))
                    changed = true
                }
            }
        }
        if !resolved.isEmpty { NotificationManager.shared.clear(tripIDs: resolved) }
        if !answers.isEmpty { onTripsResolved?(answers) }
        if changed { saveNow() } else if !decisions.isEmpty { refreshWidgets() }
    }

    /// Jawab dari dalam aplikasi (kartu di tab Perjalanan).
    func answer(trip id: UUID, confirmed: Bool) {
        let addToOdo = Preferences.defaults.bool(forKey: Preferences.Key.tripsAddToOdometer)
        mutate { g in
            if g.trips.first(where: { $0.id == id })?.isPending == true {
                g.resolveTrip(id, confirmed: confirmed, addToOdometer: addToOdo)
            } else {
                g.changeTripConfirmation(id, to: confirmed, addToOdometer: addToOdo)
            }
        }
        NotificationManager.shared.clear(tripIDs: [id])
        onTripsResolved?([(id, confirmed)])
        saveNow()
    }

    // MARK: Cadangan

    func makeBackup() -> BackupPayload {
        var points: [UUID: [TrackPoint]] = [:]
        for trip in garage.trips {
            let pts = store.loadTripPoints(trip.id)
            if !pts.isEmpty { points[trip.id] = pts }
        }
        return BackupPayload(garage: garage, tripPoints: points, appVersion: Bundle.main.appVersion)
    }

    func restore(_ payload: BackupPayload) throws {
        var map: [UUID: [TrackPoint]] = [:]
        for (key, pts) in payload.tripPoints {
            if let id = UUID(uuidString: key) { map[id] = pts }
        }
        try replaceAll(with: payload.garage, tripPoints: map)
    }
}

/// Pengaturan kecil yang disimpan di UserDefaults.
enum Preferences {
    static let defaults = UserDefaults.standard

    static func migrateIfNeeded() {
        defaults.register(defaults: [
            Key.tripsAddToOdometer: true,
            Key.autoTrackEnabled: false,
            Key.liveActivityEnabled: true,
            Key.confirmAutoTrips: true,
            Key.autoConfirmAfterDays: 3,
            Key.remindersEnabled: true,
            Key.remindersImportantOnly: false,
            Key.reminderMinuteOfDay: 8 * 60,
        ])
    }

    enum Key {
        static let tripsAddToOdometer = "tripsAddToOdometer"
        static let autoTrackEnabled = "autoTrackEnabled"
        static let liveActivityEnabled = "liveActivityEnabled"
        static let confirmAutoTrips = "confirmAutoTrips"
        static let autoConfirmAfterDays = "autoConfirmAfterDays"
        static let remindersEnabled = "remindersEnabled"
        static let remindersImportantOnly = "remindersImportantOnly"
        static let reminderMinuteOfDay = "reminderMinuteOfDay"
        static let backupCode = "backupCode"
        static let lastBackupAt = "lastBackupAt"
        static let lastAutoBackupAttempt = "lastAutoBackupAttempt"
    }
}

extension Bundle {
    var appVersion: String {
        let v = object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(v) (\(b))"
    }
}
