import Foundation

/// Format angka dan tanggal gaya Indonesia ("70.000 km", "10 Mar 2027").
public enum Fmt {
    public static let locale = Locale(identifier: "id_ID")

    static func intFormatter() -> NumberFormatter {
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        f.groupingSeparator = "."
        f.decimalSeparator = ","
        return f
    }

    static func decimalFormatter(_ digits: Int) -> NumberFormatter {
        let f = intFormatter()
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = digits
        return f
    }

    public static func int(_ value: Double) -> String {
        intFormatter().string(from: NSNumber(value: value.rounded())) ?? "\(Int(value.rounded()))"
    }

    public static func decimal(_ value: Double, digits: Int = 1) -> String {
        decimalFormatter(digits).string(from: NSNumber(value: value)) ?? String(format: "%.\(digits)f", value)
    }

    public static func km(_ value: Double) -> String { "\(int(value)) km" }

    /// Jarak perjalanan: "850 m", "12,4 km".
    public static func tripDistance(_ km: Double) -> String {
        if km < 1 { return "\(int(km * 1000)) m" }
        return "\(decimal(km, digits: km < 100 ? 1 : 0)) km"
    }

    public static func speed(_ kmh: Double) -> String { "\(int(kmh)) km/j" }

    public static func rupiah(_ value: Int) -> String { "Rp\(int(Double(value)))" }

    public static func date(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.dateFormat = "d MMM yyyy"
        return f.string(from: d)
    }

    public static func dateLong(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.dateFormat = "EEEE, d MMMM yyyy"
        return f.string(from: d)
    }

    public static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.dateFormat = "HH.mm"
        return f.string(from: d)
    }

    /// Durasi: "1 j 05 m", "12 m", "45 d".
    public static func duration(_ seconds: Double) -> String {
        let s = Int(max(0, seconds).rounded())
        let h = s / 3600, m = (s % 3600) / 60
        if h > 0 { return String(format: "%d j %02d m", h, m) }
        if m > 0 { return "\(m) m" }
        return "\(s) d"
    }

    /// "± 3 bulan lagi", "12 hari lagi", "lewat 5 hari".
    public static func relativeDays(_ days: Double) -> String {
        let d = Int(days.rounded())
        if d < 0 { return "lewat \(relativeSpan(-d))" }
        if d == 0 { return "hari ini" }
        return "\(relativeSpan(d)) lagi"
    }

    static func relativeSpan(_ d: Int) -> String {
        if d < 45 { return "\(d) hari" }
        if d < 365 { return "± \(Int((Double(d) / 30.4).rounded())) bulan" }
        return "± \(decimal(Double(d) / 365, digits: 1)) tahun"
    }

    /// Interval singkat: "2.500 km · 3 bln", "24 bln" → "2 thn". Nil kalau tanpa jadwal.
    public static func interval(_ c: TrackedComponent) -> String? {
        var parts: [String] = []
        if let km = c.intervalKm, km > 0 { parts.append(Fmt.km(km)) }
        if let m = c.intervalMonths, m > 0 {
            parts.append(m % 12 == 0 ? "\(m / 12) thn" : "\(m) bln")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Kata kerja perawatan komponen: "Ganti", "Servis", "Bersihkan".
    public static func serviceVerb(_ c: TrackedComponent) -> String {
        switch c.key {
        case "servis_cvt": return "Servis"
        case "throttle_body": return "Bersihkan"
        default: return "Ganti"
        }
    }

    /// "Ganti tiap 2.500 km · 3 bln"
    public static func intervalLine(_ c: TrackedComponent) -> String? {
        interval(c).map { "\(serviceVerb(c)) tiap \($0)" }
    }

    /// Keterangan singkat untuk satu komponen.
    public static func estimateDetail(_ e: ComponentEstimate) -> String {
        switch e.status {
        case .noData: return "Belum ada data servis"
        case .untracked: return "Tanpa jadwal"
        case .overdue:
            if let km = e.remainingKm, km < 0, e.limitingFactor == .distance { return "Lewat \(Fmt.km(-km))" }
            if let days = e.remainingDays { return relativeDays(days).capitalizedFirst }
            return "Lewat jadwal"
        case .dueSoon, .ok:
            if e.limitingFactor == .distance, let km = e.remainingKm { return "\(Fmt.km(max(0, km))) lagi" }
            if let date = e.dueDate { return "est. \(Fmt.date(date))" }
            return ""
        }
    }
}

extension String {
    var capitalizedFirst: String { self.prefix(1).uppercased() + String(self.dropFirst()) }
}
