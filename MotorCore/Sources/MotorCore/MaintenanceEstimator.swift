import Foundation

/// Status satu komponen, diurutkan dari yang paling mendesak.
public enum ComponentStatus: Int, Codable, Comparable, Sendable, CaseIterable {
    case overdue = 0     // Sudah lewat jadwal
    case dueSoon = 1     // Periksa segera
    case noData = 2      // Belum ada data servis
    case ok = 3          // Aman
    case untracked = 4   // Tidak ada interval (hanya catatan)

    public static func < (lhs: ComponentStatus, rhs: ComponentStatus) -> Bool { lhs.rawValue < rhs.rawValue }

    public var title: String {
        switch self {
        case .overdue: return "Lewat Jadwal"
        case .dueSoon: return "Periksa Segera"
        case .noData: return "Belum Ada Data"
        case .ok: return "Aman"
        case .untracked: return "Tanpa Jadwal"
        }
    }

    /// Status yang perlu perhatian pengguna (ditampilkan di kartu atas).
    public var needsAttention: Bool { self == .overdue || self == .dueSoon || self == .noData }
}

public struct ComponentEstimate: Hashable, Sendable {
    public var componentID: UUID
    public var status: ComponentStatus
    /// Sisa km sampai jadwal berdasarkan jarak (negatif = lewat).
    public var remainingKm: Double?
    /// Sisa hari sampai jadwal (gabungan jarak dan waktu, mana yang lebih cepat).
    public var remainingDays: Double?
    /// Perkiraan tanggal jatuh tempo.
    public var dueDate: Date?
    /// Odometer saat jatuh tempo berdasarkan jarak.
    public var dueOdometerKm: Double?
    /// Sisa umur 0…1 (1 = baru diservis). Nil kalau belum ada data.
    public var lifeFraction: Double?
    /// Penentu jatuh tempo: jarak atau waktu.
    public var limitingFactor: LimitingFactor?

    public enum LimitingFactor: String, Sendable { case distance, time }
}

public struct EstimatorSettings: Hashable, Sendable {
    /// Sisa umur di bawah nilai ini dianggap "periksa segera".
    public var dueSoonFraction: Double = 0.12
    /// Sisa km di bawah nilai ini dianggap "periksa segera".
    public var dueSoonKm: Double = 300
    /// Sisa hari di bawah nilai ini dianggap "periksa segera".
    public var dueSoonDays: Double = 10
    /// Rata-rata km per hari yang dipakai kalau datanya belum cukup.
    public var fallbackDailyKm: Double = 25

    public init() {}
}

public enum MaintenanceEstimator {
    static let secondsPerDay: Double = 86_400

    /// Rata-rata km per hari dari catatan odometer (jendela 60 hari terakhir, minimal 3 hari data).
    public static func dailyKm(for vehicle: Vehicle, now: Date = Date(), settings: EstimatorSettings = .init()) -> Double {
        if let manual = vehicle.manualDailyKm, manual > 0 { return manual }
        let log = vehicle.odometerLog.sorted { $0.date < $1.date }
        guard let last = log.last else { return settings.fallbackDailyKm }
        let windowStart = now.addingTimeInterval(-60 * secondsPerDay)
        // Titik awal: catatan paling lama di dalam jendela, atau catatan terakhir sebelum jendela.
        let base = log.last(where: { $0.date <= windowStart }) ?? log.first!
        let days = last.date.timeIntervalSince(base.date) / secondsPerDay
        let km = last.km - base.km
        guard days >= 3, km > 0 else { return settings.fallbackDailyKm }
        // Hitung sampai hari ini supaya hari-hari tanpa perjalanan juga ikut terhitung.
        let daysToNow = max(days, now.timeIntervalSince(base.date) / secondsPerDay)
        return max(km / daysToNow, 0.5)
    }

    public static func estimate(_ component: TrackedComponent, vehicle: Vehicle, now: Date = Date(),
                                calendar: Calendar = .init(identifier: .gregorian),
                                settings: EstimatorSettings = .init()) -> ComponentEstimate {
        var result = ComponentEstimate(componentID: component.id, status: .noData)
        let hasKm = (component.intervalKm ?? 0) > 0
        let hasTime = (component.intervalMonths ?? 0) > 0
        guard hasKm || hasTime else {
            result.status = .untracked
            return result
        }
        guard component.hasTrackingData else { return result }

        let rate = dailyKm(for: vehicle, now: now, settings: settings)
        var fractions: [(Double, ComponentEstimate.LimitingFactor)] = []
        var daysCandidates: [(Double, ComponentEstimate.LimitingFactor)] = []

        if hasKm, let interval = component.intervalKm {
            // Kalau odometer servis tidak diketahui tapi tanggalnya ada, perkirakan dari rata-rata harian.
            let baseOdo: Double
            if let odo = component.lastServiceOdometerKm {
                baseOdo = odo
            } else if let date = component.lastServiceDate {
                let days = max(0, now.timeIntervalSince(date) / secondsPerDay)
                baseOdo = max(0, vehicle.odometerKm - days * rate)
            } else {
                baseOdo = vehicle.odometerKm
            }
            let dueOdo = baseOdo + interval
            let remainingKm = dueOdo - vehicle.odometerKm
            result.remainingKm = remainingKm
            result.dueOdometerKm = dueOdo
            fractions.append((remainingKm / interval, .distance))
            daysCandidates.append((remainingKm / rate, .distance))
        }

        if hasTime, let months = component.intervalMonths {
            let start = component.lastServiceDate ?? estimatedDate(forOdometer: component.lastServiceOdometerKm ?? vehicle.odometerKm,
                                                                    vehicle: vehicle, rate: rate, now: now)
            let due = calendar.date(byAdding: .month, value: months, to: start) ?? start
            let total = due.timeIntervalSince(start)
            let remainingDays = due.timeIntervalSince(now) / secondsPerDay
            if total > 0 { fractions.append((due.timeIntervalSince(now) / total, .time)) }
            daysCandidates.append((remainingDays, .time))
        }

        let worstFraction = fractions.min { $0.0 < $1.0 }
        let soonest = daysCandidates.min { $0.0 < $1.0 }
        result.lifeFraction = worstFraction.map { min(1, $0.0) }
        result.remainingDays = soonest?.0
        result.limitingFactor = soonest?.1
        if let days = soonest?.0 {
            result.dueDate = now.addingTimeInterval(days * secondsPerDay)
        }

        let fraction = worstFraction?.0 ?? 1
        let kmLeft = result.remainingKm ?? .infinity
        let daysLeft = result.remainingDays ?? .infinity
        if fraction <= 0 || kmLeft <= 0 || daysLeft <= 0 {
            result.status = .overdue
        } else if fraction <= settings.dueSoonFraction || kmLeft <= settings.dueSoonKm || daysLeft <= settings.dueSoonDays {
            result.status = .dueSoon
        } else {
            result.status = .ok
        }
        return result
    }

    /// Perkiraan tanggal saat odometer berada di angka tertentu (dari catatan, atau mundur dari rata-rata harian).
    static func estimatedDate(forOdometer km: Double, vehicle: Vehicle, rate: Double, now: Date) -> Date {
        let log = vehicle.odometerLog.sorted { $0.date < $1.date }
        if let hit = log.first(where: { $0.km >= km }) { return hit.date }
        let daysBack = max(0, (vehicle.odometerKm - km) / max(rate, 0.1))
        return now.addingTimeInterval(-daysBack * secondsPerDay)
    }

    public static func estimates(for record: VehicleRecord, now: Date = Date(),
                                 settings: EstimatorSettings = .init()) -> [UUID: ComponentEstimate] {
        var map: [UUID: ComponentEstimate] = [:]
        for c in record.components where c.isEnabled {
            map[c.id] = estimate(c, vehicle: record.vehicle, now: now, settings: settings)
        }
        return map
    }

    /// Komponen yang perlu perhatian, paling mendesak dulu.
    public static func attentionList(for record: VehicleRecord, now: Date = Date(),
                                     settings: EstimatorSettings = .init()) -> [(TrackedComponent, ComponentEstimate)] {
        let map = estimates(for: record, now: now, settings: settings)
        return record.components
            .compactMap { c -> (TrackedComponent, ComponentEstimate)? in
                guard let e = map[c.id], e.status.needsAttention else { return nil }
                return (c, e)
            }
            .sorted { a, b in
                if a.1.status != b.1.status { return a.1.status < b.1.status }
                if a.0.isImportant != b.0.isImportant { return a.0.isImportant }
                return (a.1.remainingDays ?? .infinity) < (b.1.remainingDays ?? .infinity)
            }
    }
}
