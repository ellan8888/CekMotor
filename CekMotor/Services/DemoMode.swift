import Foundation
import MotorCore

/// Mode demo untuk preview di Simulator (dipakai workflow screenshot).
/// Argumen peluncuran:
///   -CMDemo            (atau dijalankan di Appetize.io) pakai data contoh di folder sementara (data asli tidak tersentuh)
///   -CMTab <nama>      vehicle | trips | history | settings
///   -CMXray            nyalakan mode X-ray
///   -CMSelect <kunci>  tunjuk komponen di model 3D, mis. oli_mesin (+ -CMDetail untuk membuka detailnya)
///   -CMTrip            buka detail perjalanan pertama
///   -CMStats           tab Riwayat langsung ke Statistik
///   -CMScroll          gulir tab Kendaraan ke daftar komponen
///   -CMWidgets         halaman pratinjau widget Perjalanan
///   -CMWidgetsLive     pratinjau widget saat sedang berkendara
enum DemoMode {
    static let args = ProcessInfo.processInfo.arguments

    /// Appetize.io (preview di browser) otomatis memakai data contoh.
    static var isAppetize: Bool { UserDefaults.standard.bool(forKey: "isAppetize") }
    static var isOn: Bool { args.contains("-CMDemo") || isAppetize }
    static var xray: Bool { args.contains("-CMXray") }
    static var openTrip: Bool { args.contains("-CMTrip") }
    static var stats: Bool { args.contains("-CMStats") }
    static var scrollToComponents: Bool { args.contains("-CMScroll") }
    static var widgetGallery: Bool { args.contains("-CMWidgets") || args.contains("-CMWidgetsLive") }
    static var widgetGalleryLive: Bool { args.contains("-CMWidgetsLive") }

    static func value(after flag: String) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static var selectKey: String? { value(after: "-CMSelect") }
    static var openDetail: Bool { args.contains("-CMDetail") }

    static var tab: Router.Tab? {
        switch value(after: "-CMTab") {
        case "vehicle": return .vehicle
        case "trips": return .trips
        case "history": return .history
        case "settings": return .settings
        default: return nil
        }
    }

    static var directory: URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("CekMotorDemo", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Isi garasi contoh: NMAX merah 70.000 km dengan riwayat servis dan beberapa perjalanan.
    static func seed(into store: GarageFileStore) -> Garage {
        let now = Date()
        let day: TimeInterval = 86_400
        var vehicle = Vehicle(name: "Redo", model: .nmaxOld, colorHex: "#A8232B", plate: "BK 4517 AEL",
                              year: 2017, odometerKm: 70_000, createdAt: now.addingTimeInterval(-120 * day))
        vehicle.odometerLog = [
            OdometerReading(date: now.addingTimeInterval(-90 * day), km: 67_600, source: .manual),
            OdometerReading(date: now.addingTimeInterval(-45 * day), km: 68_850, source: .service),
            OdometerReading(date: now, km: 70_000, source: .trip),
        ]
        var g = Garage()
        let vid = g.addVehicle(vehicle)

        func id(_ key: String) -> UUID { g.vehicles[0].components.first { $0.key == key }!.id }
        func item(_ key: String, _ a: ServiceAction) -> ServiceRecord.Item {
            let c = g.vehicles[0].components.first { $0.key == key }!
            return .init(componentID: c.id, componentName: c.name, action: a)
        }

        let services: [ServiceRecord] = [
            ServiceRecord(date: now.addingTimeInterval(-82 * day), odometerKm: 67_750,
                          items: [item("oli_mesin", .replaced), item("oli_gardan", .replaced)],
                          costRupiah: 95_000, workshop: "Yamaha Pancur Batu"),
            ServiceRecord(date: now.addingTimeInterval(-60 * day), odometerKm: 68_300,
                          items: [item("servis_cvt", .cleaned), item("roller_slider", .replaced), item("busi", .replaced)],
                          costRupiah: 210_000, workshop: "Bengkel Jaya Motor", note: "Roller 11 gram"),
            ServiceRecord(date: now.addingTimeInterval(-45 * day), odometerKm: 68_850,
                          items: [item("ban_belakang", .replaced), item("kampas_rem_depan", .inspected)],
                          costRupiah: 285_000, workshop: "Toko Ban Sinar"),
            ServiceRecord(date: now.addingTimeInterval(-400 * day), odometerKm: 58_000,
                          items: [item("aki", .replaced), item("air_radiator", .replaced), item("v_belt", .replaced)],
                          costRupiah: 640_000, workshop: "Yamaha Pancur Batu"),
            ServiceRecord(date: now.addingTimeInterval(-300 * day), odometerKm: 61_200,
                          items: [item("ban_depan", .replaced), item("kampas_rem_depan", .replaced), item("kampas_rem_belakang", .replaced), item("minyak_rem", .replaced)],
                          costRupiah: 455_000, workshop: "Bengkel Jaya Motor"),
        ]
        for s in services { g.addService(s, to: vid) }
        g.setOdometer(70_000, for: vid)
        _ = id("oli_mesin")

        // Perjalanan contoh di sekitar Medan
        let routes: [(String, Double, [(Double, Double)])] = [
            ("Pancur Batu → Padang Bulan", 1.6, [(3.4630, 98.5980), (3.4810, 98.6150), (3.5050, 98.6300), (3.5280, 98.6450), (3.5520, 98.6550), (3.5610, 98.6570)]),
            ("Padang Bulan → Medan Baru", 6.2, [(3.5610, 98.6570), (3.5700, 98.6620), (3.5780, 98.6700), (3.5820, 98.6740)]),
            ("Sekitar Pancur Batu", 26, [(3.4630, 98.5980), (3.4580, 98.5900), (3.4500, 98.5950), (3.4560, 98.6050), (3.4630, 98.5980)]),
        ]
        for (i, r) in routes.enumerated() {
            let start = now.addingTimeInterval(-Double(i) * 0.9 * day - r.1 * 3600)
            let pts = synthesize(r.2, start: start)
            let stats = TripProcessor.stats(for: pts)
            let trip = TripSummary(vehicleID: vid, startedAt: stats.startedAt ?? start, endedAt: stats.endedAt ?? start,
                                   distanceKm: stats.distanceKm, movingSeconds: stats.movingSeconds,
                                   maxSpeedKmh: stats.maxSpeedKmh, origin: i == 1 ? .automatic : .manual,
                                   addedToOdometer: i != 1, title: r.0,
                                   confirmation: i == 1 ? .pending : nil)
            try? store.saveTripPoints(pts, for: trip.id)
            g.trips.append(trip)
        }
        g.trips.sort { $0.startedAt > $1.startedAt }
        return g
    }

    /// Titik GPS buatan: interpolasi antar titik jalan dengan kecepatan bervariasi.
    static func synthesize(_ way: [(Double, Double)], start: Date) -> [TrackPoint] {
        var pts: [TrackPoint] = []
        var t = start
        var k = 0
        for (a, b) in zip(way, way.dropFirst()) {
            let d = Geo.distance(lat1: a.0, lon1: a.1, lat2: b.0, lon2: b.1)
            let steps = max(2, Int(d / 40))
            for s in 0..<steps {
                let f = Double(s) / Double(steps)
                let speed = 8 + 9 * (0.5 + 0.5 * sin(Double(k) / 9)) // 8–17 m/s
                let lat = a.0 + (b.0 - a.0) * f + 0.00012 * sin(Double(k) / 5)
                let lon = a.1 + (b.1 - a.1) * f
                pts.append(TrackPoint(latitude: lat, longitude: lon, timestamp: t, speed: speed, horizontalAccuracy: 6))
                t = t.addingTimeInterval(d / Double(steps) / speed)
                k += 1
            }
        }
        if let last = way.last {
            pts.append(TrackPoint(latitude: last.0, longitude: last.1, timestamp: t, speed: 0, horizontalAccuracy: 6))
        }
        return pts
    }
}
