import Foundation
import CoreLocation
import MotorCore

/// Memberi nama perjalanan dari lokasi tujuan, mis. "Ke Medan Baru".
@MainActor
enum TripNamer {
    static func nameIfPossible(trip: TripSummary, points: [TrackPoint], model: AppModel) async {
        guard let last = points.last, let first = points.first else { return }
        let geocoder = CLGeocoder()
        let end = CLLocation(latitude: last.latitude, longitude: last.longitude)
        let start = CLLocation(latitude: first.latitude, longitude: first.longitude)
        guard let endMark = try? await geocoder.reverseGeocodeLocation(end, preferredLocale: Locale(identifier: "id_ID")).first else { return }
        let startMark = try? await geocoder.reverseGeocodeLocation(start, preferredLocale: Locale(identifier: "id_ID")).first
        let endName = endMark.subLocality ?? endMark.locality ?? endMark.name
        let startName = startMark?.subLocality ?? startMark?.locality
        guard let endName else { return }
        let title: String
        if let startName, startName != endName {
            title = "\(startName) → \(endName)"
        } else {
            title = "Sekitar \(endName)"
        }
        model.mutate { g in
            if let i = g.trips.firstIndex(where: { $0.id == trip.id }), !g.trips[i].title.contains("(dipulihkan)") {
                g.trips[i].title = title
            }
        }
    }
}

/// Cadangan online otomatis sekali sehari kalau kode cadangan sudah dibuat.
@MainActor
enum AutoBackup {
    static func runIfDue(model: AppModel) async {
        guard CloudBackupConfig.isConfigured,
              let code = Preferences.defaults.string(forKey: Preferences.Key.backupCode),
              model.hasVehicle else { return }
        let last = Preferences.defaults.object(forKey: Preferences.Key.lastBackupAt) as? Date ?? .distantPast
        let lastTry = Preferences.defaults.object(forKey: Preferences.Key.lastAutoBackupAttempt) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > 20 * 3600, Date().timeIntervalSince(lastTry) > 3600 else { return }
        guard model.garage.updatedAt > last else { return }
        Preferences.defaults.set(Date(), forKey: Preferences.Key.lastAutoBackupAttempt)
        let payload = model.makeBackup()
        if (try? await CloudBackupService.shared.upload(payload, code: code)) != nil {
            Preferences.defaults.set(Date(), forKey: Preferences.Key.lastBackupAt)
        }
    }
}
