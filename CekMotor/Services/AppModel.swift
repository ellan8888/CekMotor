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
        let snapshot = WidgetSnapshot.make(from: record, settings: settings)
        if let data = try? CoderFactory.encoder().encode(snapshot) {
            try? data.write(to: AppGroup.widgetSnapshotURL, options: .atomic)
        }
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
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
        ])
    }

    enum Key {
        static let tripsAddToOdometer = "tripsAddToOdometer"
        static let autoTrackEnabled = "autoTrackEnabled"
        static let liveActivityEnabled = "liveActivityEnabled"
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
