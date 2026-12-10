import Foundation

public enum Geo {
    public static let earthRadius = 6_371_000.0

    /// Jarak dua titik dalam meter (haversine).
    public static func distance(_ a: TrackPoint, _ b: TrackPoint) -> Double {
        distance(lat1: a.latitude, lon1: a.longitude, lat2: b.latitude, lon2: b.longitude)
    }

    public static func distance(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let p1 = lat1 * .pi / 180, p2 = lat2 * .pi / 180
        let dp = (lat2 - lat1) * .pi / 180, dl = (lon2 - lon1) * .pi / 180
        let h = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }
}

public struct TripStats: Hashable, Sendable {
    public var distanceMeters: Double
    public var movingSeconds: Double
    public var maxSpeedKmh: Double
    public var startedAt: Date?
    public var endedAt: Date?

    public var distanceKm: Double { distanceMeters / 1000 }
}

public enum TripProcessor {
    public static let maxAcceptedAccuracy = 35.0       // meter
    public static let maxPlausibleSpeed = 150.0 / 3.6   // m/s; lompatan lebih cepat dari ini dianggap GPS meleset
    public static let movingSpeedThreshold = 1.5        // m/s (~5 km/j)

    /// Buang titik yang akurasinya buruk atau lompatannya tidak masuk akal.
    public static func clean(_ points: [TrackPoint]) -> [TrackPoint] {
        var out: [TrackPoint] = []
        out.reserveCapacity(points.count)
        for p in points.sorted(by: { $0.timestamp < $1.timestamp }) {
            guard p.horizontalAccuracy >= 0, p.horizontalAccuracy <= maxAcceptedAccuracy else { continue }
            if let last = out.last {
                let dt = p.timestamp.timeIntervalSince(last.timestamp)
                guard dt > 0 else { continue }
                let d = Geo.distance(last, p)
                if d / dt > maxPlausibleSpeed { continue }
            }
            out.append(p)
        }
        return out
    }

    public static func stats(for raw: [TrackPoint]) -> TripStats {
        let pts = clean(raw)
        var dist = 0.0, moving = 0.0
        for (a, b) in zip(pts, pts.dropFirst()) {
            let d = Geo.distance(a, b)
            let dt = b.timestamp.timeIntervalSince(a.timestamp)
            // Abaikan "jalan di tempat" akibat GPS goyang saat berhenti.
            let jitter = max(3, min(a.horizontalAccuracy, b.horizontalAccuracy) * 0.5)
            if d < jitter && (b.speed < movingSpeedThreshold) { continue }
            dist += d
            if dt > 0, dt < 120, d / dt >= movingSpeedThreshold { moving += dt }
        }
        return TripStats(distanceMeters: dist, movingSeconds: moving,
                         maxSpeedKmh: maxSpeed(pts) * 3.6,
                         startedAt: raw.map(\.timestamp).min(), endedAt: raw.map(\.timestamp).max())
    }

    /// Kecepatan maksimum dari median 3 titik berurutan supaya lonjakan GPS sesaat tidak ikut terhitung.
    static func maxSpeed(_ pts: [TrackPoint]) -> Double {
        let speeds: [Double] = pts.enumerated().map { i, p in
            if p.speed >= 0 { return p.speed }
            guard i > 0 else { return 0 }
            let dt = p.timestamp.timeIntervalSince(pts[i - 1].timestamp)
            return dt > 0 ? Geo.distance(pts[i - 1], p) / dt : 0
        }
        guard speeds.count >= 3 else { return speeds.max() ?? 0 }
        var best = 0.0
        for i in 1..<(speeds.count - 1) {
            let window = [speeds[i - 1], speeds[i], speeds[i + 1]].sorted()
            best = max(best, window[1])
        }
        return min(best, maxPlausibleSpeed)
    }

    /// Kurangi jumlah titik untuk disimpan/ditampilkan (Douglas–Peucker sederhana, toleransi meter).
    public static func simplify(_ pts: [TrackPoint], tolerance: Double = 4) -> [TrackPoint] {
        guard pts.count > 2 else { return pts }
        var keep = [Bool](repeating: false, count: pts.count)
        keep[0] = true
        keep[pts.count - 1] = true
        var stack = [(0, pts.count - 1)]
        while let range = stack.popLast() {
            let (s, e) = range
            guard e > s + 1 else { continue }
            var maxD = 0.0, idx = s
            for i in (s + 1)..<e {
                let d = perpendicularDistance(pts[i], pts[s], pts[e])
                if d > maxD { maxD = d; idx = i }
            }
            if maxD > tolerance {
                keep[idx] = true
                stack.append((s, idx))
                stack.append((idx, e))
            }
        }
        return pts.enumerated().compactMap { keep[$0.offset] ? $0.element : nil }
    }

    static func perpendicularDistance(_ p: TrackPoint, _ a: TrackPoint, _ b: TrackPoint) -> Double {
        // Proyeksi equirectangular lokal, cukup akurat untuk jarak pendek.
        let lat0 = a.latitude * .pi / 180
        func xy(_ q: TrackPoint) -> (Double, Double) {
            ((q.longitude - a.longitude) * .pi / 180 * cos(lat0) * Geo.earthRadius,
             (q.latitude - a.latitude) * .pi / 180 * Geo.earthRadius)
        }
        let (px, py) = xy(p), (bx, by) = xy(b)
        let len2 = bx * bx + by * by
        guard len2 > 0 else { return sqrt(px * px + py * py) }
        let t = max(0, min(1, (px * bx + py * by) / len2))
        let dx = px - t * bx, dy = py - t * by
        return sqrt(dx * dx + dy * dy)
    }
}

// MARK: - Deteksi perjalanan otomatis

/// Mesin status untuk Lacak Otomatis. Murni logika supaya bisa dites.
/// Mulai: kecepatan ≥ `startSpeed` selama `startSustain` detik.
/// Selesai: diam (kecepatan < `stopSpeed`) selama `stopAfter` detik, atau GPS tidak ada kabar selama `silenceTimeout`.
public struct AutoTripDetector: Sendable {
    public enum State: Equatable, Sendable { case idle, arming(since: Date), driving, stopping(since: Date) }
    public enum Event: Equatable, Sendable { case none, start(at: Date), stop(at: Date) }

    public var startSpeed: Double = 15 / 3.6
    public var startSustain: TimeInterval = 25
    public var stopSpeed: Double = 4 / 3.6
    public var stopAfter: TimeInterval = 4 * 60
    public var silenceTimeout: TimeInterval = 6 * 60

    public private(set) var state: State = .idle
    public private(set) var lastSampleAt: Date?
    /// Waktu terakhir benar-benar bergerak, dipakai sebagai akhir perjalanan.
    public private(set) var lastMovingAt: Date?

    public init() {}

    public var isDriving: Bool {
        switch state {
        case .driving, .stopping: return true
        default: return false
        }
    }

    public mutating func feed(speed: Double, accuracy: Double, at time: Date) -> Event {
        defer { lastSampleAt = time }
        if let silence = checkSilence(now: time), case .stop = silence {
            state = .idle
            return silence
        }
        guard accuracy >= 0, accuracy <= 65 else { return .none }
        let v = max(0, speed)
        switch state {
        case .idle:
            if v >= startSpeed { state = .arming(since: time) }
            return .none
        case .arming(let since):
            if v < startSpeed * 0.6 {
                state = .idle
                return .none
            }
            if time.timeIntervalSince(since) >= startSustain {
                state = .driving
                lastMovingAt = time
                return .start(at: since)
            }
            return .none
        case .driving:
            if v < stopSpeed {
                state = .stopping(since: time)
            } else {
                lastMovingAt = time
            }
            return .none
        case .stopping(let since):
            if v >= stopSpeed * 2 {
                state = .driving
                lastMovingAt = time
                return .none
            }
            if time.timeIntervalSince(since) >= stopAfter {
                state = .idle
                return .stop(at: lastMovingAt ?? since)
            }
            return .none
        }
    }

    /// Panggil berkala (mis. dari timer) untuk menutup perjalanan kalau GPS berhenti mengirim data.
    public mutating func tick(now: Date) -> Event {
        if let e = checkSilence(now: now), case .stop = e {
            state = .idle
            return e
        }
        return .none
    }

    private func checkSilence(now: Date) -> Event? {
        guard isDriving, let last = lastSampleAt, now.timeIntervalSince(last) >= silenceTimeout else { return nil }
        return .stop(at: lastMovingAt ?? last)
    }

    public mutating func reset() {
        state = .idle
        lastMovingAt = nil
    }

    /// Untuk perjalanan manual: langsung masuk status mengemudi.
    public mutating func forceDriving(at time: Date) {
        state = .driving
        lastMovingAt = time
        lastSampleAt = time
    }
}
