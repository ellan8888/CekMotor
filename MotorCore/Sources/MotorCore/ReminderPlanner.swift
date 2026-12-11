import Foundation

/// Tahap pengingat satu komponen.
public enum ReminderStage: String, Codable, Sendable {
    case soon      // "Periksa segera"
    case overdue   // "Sudah lewat jadwal"
}

public struct PlannedReminder: Hashable, Sendable {
    public var identifier: String
    public var componentID: UUID
    public var vehicleID: UUID
    public var stage: ReminderStage
    /// Kunci "sudah diingatkan" (komponen + siklus servis + tahap + urutan ulang).
    public var logKey: String
    public var fireDate: Date
    public var title: String
    public var body: String
}

public struct ReminderSettings: Hashable, Sendable {
    public var enabled = true
    /// Jam pengingat dikirim (waktu lokal).
    public var hour = 8
    public var minute = 0
    public var importantOnly = false
    /// Pengingat "lewat jadwal" diulang tiap N hari, maksimal sekian kali.
    public var overdueRepeatDays = 7
    public var overdueRepeatCount = 3
    /// Rentang jam yang dianggap wajar untuk mengirim pengingat segera.
    public var quietStartHour = 21
    public var quietEndHour = 7

    public init() {}
}

/// Menyusun jadwal notifikasi pengingat servis dari perkiraan komponen. Murni logika, bisa dites.
///
/// Aturan:
/// - Komponen aman: dua pengingat dijadwalkan, saat mulai "periksa segera" dan saat jatuh tempo, pada jam pengingat.
/// - Komponen yang sudah "periksa segera"/"lewat jadwal" tapi belum pernah diingatkan di siklus ini: diingatkan
///   sebentar lagi (atau besok pagi kalau sedang malam).
/// - "Lewat jadwal" diulang tiap 7 hari, maksimal 3 kali, sampai diservis.
/// - Siklus berganti setiap kali komponen diservis, jadi pengingat dimulai lagi dari awal.
public enum ReminderPlanner {
    public static let identifierPrefix = "svc-"

    public static func cycleKey(_ c: TrackedComponent) -> String {
        let d = c.lastServiceDate.map { String(Int($0.timeIntervalSince1970)) } ?? "x"
        let o = c.lastServiceOdometerKm.map { String(Int($0)) } ?? "x"
        return "\(c.id.uuidString)|\(d)|\(o)"
    }

    public static func plan(for record: VehicleRecord, now: Date = Date(), settings: ReminderSettings = .init(),
                            estimator: EstimatorSettings = .init(), alreadyNotified: Set<String>,
                            calendar: Calendar = .current) -> [PlannedReminder] {
        guard settings.enabled else { return [] }
        let rate = MaintenanceEstimator.dailyKm(for: record.vehicle, now: now, settings: estimator)
        var out: [PlannedReminder] = []

        for c in record.components where c.isEnabled && (!settings.importantOnly || c.isImportant) {
            let e = MaintenanceEstimator.estimate(c, vehicle: record.vehicle, now: now, settings: estimator)
            guard let dueDate = e.dueDate, e.status != .noData, e.status != .untracked else { continue }
            let cycle = cycleKey(c)
            let lead = leadDays(for: c, estimate: e, rate: rate, estimator: estimator)
            let soonDate = dueDate.addingTimeInterval(-lead * 86_400)

            func make(_ stage: ReminderStage, n: Int, at date: Date) -> PlannedReminder {
                let key = "\(cycle)|\(stage.rawValue)|\(n)"
                return PlannedReminder(identifier: "\(identifierPrefix)\(c.id.uuidString)-\(stage.rawValue)-\(n)",
                                       componentID: c.id, vehicleID: record.id, stage: stage, logKey: key,
                                       fireDate: date,
                                       title: title(c, stage: stage, vehicle: record.vehicle.name),
                                       body: body(c, estimate: e, stage: stage, dueDate: dueDate, now: now, fireDate: date, rate: rate))
            }

            // Tahap "periksa segera"
            let soonKey = "\(cycle)|soon|0"
            if e.status == .ok {
                out.append(make(.soon, n: 0, at: atReminderTime(soonDate, settings, calendar, notBefore: now)))
            } else if e.status == .dueSoon, !alreadyNotified.contains(soonKey) {
                out.append(make(.soon, n: 0, at: nextSlot(after: now, settings, calendar)))
            }

            // Tahap "lewat jadwal" + pengulangan
            for n in 0...settings.overdueRepeatCount {
                let key = "\(cycle)|overdue|\(n)"
                if alreadyNotified.contains(key) { continue }
                let base = dueDate.addingTimeInterval(Double(n * settings.overdueRepeatDays) * 86_400)
                let fire = base <= now ? nextSlot(after: now, settings, calendar) : atReminderTime(base, settings, calendar, notBefore: now)
                out.append(make(.overdue, n: n, at: fire))
                // Hanya satu pengingat lewat jadwal yang "segera"; sisanya menyusul di siklus berikutnya.
                if base <= now { break }
            }
        }
        // Batas iOS: 64 notifikasi tertunda per aplikasi. Sisakan ruang untuk notifikasi lain.
        return Array(out.sorted { $0.fireDate < $1.fireDate }.prefix(48))
    }

    /// Berapa hari sebelum jatuh tempo komponen dianggap "periksa segera" (sama dengan aturan MaintenanceEstimator).
    static func leadDays(for c: TrackedComponent, estimate e: ComponentEstimate, rate: Double, estimator: EstimatorSettings) -> Double {
        var lead = estimator.dueSoonDays
        if e.limitingFactor == .distance, let km = c.intervalKm {
            lead = max(lead, estimator.dueSoonKm / max(rate, 0.1), estimator.dueSoonFraction * km / max(rate, 0.1))
        } else if let months = c.intervalMonths {
            lead = max(lead, estimator.dueSoonFraction * Double(months) * 30.4)
        }
        return lead
    }

    /// Tanggal yang sama pada jam pengingat; kalau sudah lewat, waktu wajar berikutnya.
    static func atReminderTime(_ date: Date, _ s: ReminderSettings, _ cal: Calendar, notBefore now: Date) -> Date {
        let d = cal.date(bySettingHour: s.hour, minute: s.minute, second: 0, of: date) ?? date
        return d > now ? d : nextSlot(after: now, s, cal)
    }

    /// Sebentar lagi kalau sedang jam wajar, atau pagi berikutnya kalau sedang malam.
    static func nextSlot(after now: Date, _ s: ReminderSettings, _ cal: Calendar) -> Date {
        let hour = cal.component(.hour, from: now)
        if hour >= s.quietEndHour && hour < s.quietStartHour {
            return now.addingTimeInterval(60)
        }
        var day = now
        if hour >= s.quietStartHour { day = cal.date(byAdding: .day, value: 1, to: now) ?? now }
        return cal.date(bySettingHour: s.hour, minute: s.minute, second: 0, of: day) ?? now.addingTimeInterval(3600)
    }

    static func title(_ c: TrackedComponent, stage: ReminderStage, vehicle: String) -> String {
        switch stage {
        case .soon: return "\(c.name) \(vehicle) perlu dicek"
        case .overdue: return "\(c.name) \(vehicle) lewat jadwal"
        }
    }

    static func body(_ c: TrackedComponent, estimate e: ComponentEstimate, stage: ReminderStage, dueDate: Date, now: Date,
                     fireDate: Date, rate: Double) -> String {
        let action = actionVerb(c)
        switch stage {
        case .soon:
            if e.limitingFactor == .distance, let km = e.remainingKm {
                // Perkiraan sisa km saat notifikasi muncul (bisa beberapa hari dari sekarang).
                let days = max(0, fireDate.timeIntervalSince(now) / 86_400)
                let left = max(0, km - rate * days)
                return "Sisa ±\(Fmt.km(left.rounded(to: 50))) lagi. Jadwalkan \(action) dalam waktu dekat."
            }
            return "Jatuh tempo sekitar \(Fmt.date(dueDate)). Jadwalkan \(action) dalam waktu dekat."
        case .overdue:
            return "Sudah waktunya \(action). Catat servisnya di CekMotor setelah selesai supaya jadwal berikutnya terhitung."
        }
    }

    static func actionVerb(_ c: TrackedComponent) -> String {
        switch c.key {
        case "servis_cvt", "throttle_body": return "servis/bersihkan \(c.name.lowercased())"
        case "kampas_rem_depan", "kampas_rem_belakang": return "cek & ganti \(c.name.lowercased())"
        default: return "ganti \(c.name.lowercased())"
        }
    }
}

extension Double {
    func rounded(to step: Double) -> Double { (self / step).rounded() * step }
}
