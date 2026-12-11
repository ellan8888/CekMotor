import Foundation
import UserNotifications
import MotorCore

/// Menjadwalkan notifikasi pengingat servis (lokal, tanpa server).
///
/// Jadwal disusun ulang setiap kali data berubah (servis dicatat, odometer bertambah, perjalanan selesai)
/// dan setiap aplikasi dibuka, karena tanggal perkiraan ikut bergeser mengikuti pemakaian.
/// Pengingat yang sudah lewat waktunya dicatat sebagai "sudah diingatkan" supaya tidak dikirim dua kali.
@MainActor
final class ServiceReminderScheduler {
    static let shared = ServiceReminderScheduler()

    static let categoryID = "CM_SERVICE"
    static let actionLog = "CM_SERVICE_LOG"

    private struct Log: Codable {
        /// Pengingat yang sedang dijadwalkan: logKey → waktu kirim.
        var scheduled: [String: Date] = [:]
        /// Pengingat yang sudah terkirim (logKey). Dibersihkan otomatis setelah 400 hari.
        var notified: [String: Date] = [:]
    }

    private let logKey = "serviceReminderLog"
    private var pendingTask: Task<Void, Never>?

    var settings: ReminderSettings {
        var s = ReminderSettings()
        let d = Preferences.defaults
        s.enabled = d.bool(forKey: Preferences.Key.remindersEnabled)
        s.importantOnly = d.bool(forKey: Preferences.Key.remindersImportantOnly)
        let minutes = d.integer(forKey: Preferences.Key.reminderMinuteOfDay)
        s.hour = minutes / 60
        s.minute = minutes % 60
        return s
    }

    /// Susun ulang jadwal (dengan jeda singkat supaya perubahan beruntun cukup diproses sekali).
    func reschedule(_ garage: Garage, estimator: EstimatorSettings) {
        pendingTask?.cancel()
        pendingTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            await self?.apply(garage, estimator: estimator)
        }
    }

    private func apply(_ garage: Garage, estimator: EstimatorSettings) async {
        let center = UNUserNotificationCenter.current()
        let now = Date()
        var log = loadLog()

        // Yang waktunya sudah lewat dianggap sudah terkirim.
        for (key, date) in log.scheduled where date <= now { log.notified[key] = date }
        log.notified = log.notified.filter { now.timeIntervalSince($0.value) < 400 * 86_400 }

        // Hapus jadwal lama milik pengingat servis.
        let pending = await center.pendingNotificationRequests()
        let old = pending.map(\.identifier).filter { $0.hasPrefix(ReminderPlanner.identifierPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        log.scheduled = [:]

        let s = settings
        guard s.enabled else { saveLog(log); return }
        let granted = await center.notificationSettings().authorizationStatus
        guard granted == .authorized || granted == .provisional else { saveLog(log); return }

        var all: [PlannedReminder] = []
        for record in garage.vehicles {
            all += ReminderPlanner.plan(for: record, now: now, settings: s, estimator: estimator,
                                        alreadyNotified: Set(log.notified.keys))
        }
        for r in all.sorted(by: { $0.fireDate < $1.fireDate }).prefix(48) {
            let content = UNMutableNotificationContent()
            content.title = r.title
            content.body = r.body
            content.sound = .default
            content.categoryIdentifier = Self.categoryID
            content.threadIdentifier = "service-\(r.vehicleID.uuidString)"
            content.userInfo = ["componentID": r.componentID.uuidString, "vehicleID": r.vehicleID.uuidString]
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: r.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: r.identifier, content: content, trigger: trigger))
            log.scheduled[r.logKey] = r.fireDate
        }
        saveLog(log)
    }

    /// Daftar pengingat terdekat (untuk ditampilkan di Pengaturan).
    func upcoming() async -> [(title: String, date: Date)] {
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return pending
            .filter { $0.identifier.hasPrefix(ReminderPlanner.identifierPrefix) }
            .compactMap { req -> (String, Date)? in
                guard let t = req.trigger as? UNCalendarNotificationTrigger, let d = t.nextTriggerDate() else { return nil }
                return (req.content.title, d)
            }
            .sorted { $0.1 < $1.1 }
            .map { (title: $0.0, date: $0.1) }
    }

    private func loadLog() -> Log {
        guard let data = Preferences.defaults.data(forKey: logKey),
              let log = try? CoderFactory.decoder().decode(Log.self, from: data) else { return Log() }
        return log
    }

    private func saveLog(_ log: Log) {
        if let data = try? CoderFactory.encoder().encode(log) { Preferences.defaults.set(data, forKey: logKey) }
    }
}
