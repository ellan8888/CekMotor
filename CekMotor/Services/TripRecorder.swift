import Foundation
import CoreLocation
import Observation
import MotorCore
import WidgetKit

/// Perekam perjalanan: manual (tombol) dan otomatis (Lacak Otomatis).
///
/// Lacak Otomatis bekerja hemat baterai:
/// 1. Saat diam, hanya memantau *perubahan lokasi signifikan* dan *keluar dari area 150 m* di sekitar titik parkir.
/// 2. Kalau iPhone dibangunkan karena berpindah, GPS penuh dinyalakan sebentar (maks. 4 menit) untuk memastikan.
/// 3. Kalau kecepatan stabil di atas 15 km/j, perjalanan dicatat mulai dari titik pertama gerakan.
/// 4. Diam 4 menit = perjalanan selesai, lalu kembali ke mode hemat.
@MainActor
@Observable
final class TripRecorder: NSObject {
    enum Phase: Equatable {
        case idle
        case probing            // GPS menyala sebentar untuk memastikan sedang berkendara
        case recording(TripOrigin)
    }

    private(set) var phase: Phase = .idle
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var liveDistanceKm: Double = 0
    private(set) var liveSpeedKmh: Double = 0
    private(set) var liveMaxSpeedKmh: Double = 0
    private(set) var startedAt: Date?
    private(set) var livePoints: [TrackPoint] = []
    private(set) var lastMessage: String?

    var isRecording: Bool { if case .recording = phase { return true } else { return false } }

    private(set) var autoEnabled: Bool

    func setAutoEnabled(_ on: Bool) {
        guard on != autoEnabled else { publishControlState(); return }
        autoEnabled = on
        Preferences.defaults.set(on, forKey: Preferences.Key.autoTrackEnabled)
        applyMonitoringMode()
        publishControlState()
    }

    /// Dipanggil saat perjalanan selesai (untuk disimpan ke garasi).
    /// Kembalian true = perjalanan ini menunggu jawaban "Tadi naik …?" (Live Activity ikut bertanya).
    @ObservationIgnored var onFinish: (@MainActor (TripSummary, [TrackPoint]) -> Bool)?
    /// Kendaraan aktif (perjalanan dicatat untuk kendaraan ini).
    @ObservationIgnored var vehicleProvider: (@MainActor () -> VehicleRecord?)?

    let liveActivity = LiveActivityController()

    private let manager = CLLocationManager()
    @ObservationIgnored private var detector = AutoTripDetector()
    @ObservationIgnored private var probeBuffer: [TrackPoint] = []
    @ObservationIgnored private var probeStartedAt: Date?
    @ObservationIgnored private var silenceTimer: Timer?
    @ObservationIgnored private var lastPersist = Date.distantPast
    @ObservationIgnored private var lastActivityUpdate = Date.distantPast
    private static let parkingRegionID = "cekmotor.parkir"
    private static let probeTimeout: TimeInterval = 4 * 60
    /// Batas jeda untuk melanjutkan perjalanan yang terputus (lebih lama = dianggap perjalanan baru).
    private static let resumeWindow: TimeInterval = 10 * 60

    private var activeTripURL: URL { AppGroup.dataDirectory.appendingPathComponent("active-trip.json") }

    override init() {
        autoEnabled = Preferences.defaults.bool(forKey: Preferences.Key.autoTrackEnabled)
        super.init()
        manager.delegate = self
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        authorization = manager.authorizationStatus
    }

    /// Panggil sekali saat aplikasi mulai.
    func start() {
        recoverInterruptedTrip()
        applyMonitoringMode()
        if !isRecording { LiveTripState.clear(in: AppGroup.dataDirectory) }
        publishControlState()
    }

    // MARK: Izin

    func requestPermissionIfNeeded(always: Bool) {
        switch manager.authorizationStatus {
        case .notDetermined:
            if always { manager.requestAlwaysAuthorization() } else { manager.requestWhenInUseAuthorization() }
        case .authorizedWhenInUse where always:
            manager.requestAlwaysAuthorization()
        default:
            break
        }
    }

    var hasAlwaysPermission: Bool { authorization == .authorizedAlways }
    var isDenied: Bool { authorization == .denied || authorization == .restricted }

    // MARK: Manual

    func startManual() {
        guard !isRecording else { return }
        requestPermissionIfNeeded(always: false)
        guard !isDenied else {
            lastMessage = "Akses lokasi ditolak. Aktifkan di Pengaturan iPhone → CekMotor → Lokasi."
            return
        }
        beginRecording(origin: .manual, seed: [], at: Date())
    }

    func stopManual() {
        guard isRecording else { return }
        finishRecording(endAt: Date())
    }

    // MARK: Mode pemantauan

    private func applyMonitoringMode() {
        guard !isRecording else { return }
        if autoEnabled {
            requestPermissionIfNeeded(always: true)
            NotificationManager.shared.requestPermissionIfNeeded()
            guard CLLocationManager.significantLocationChangeMonitoringAvailable() else { return }
            manager.startMonitoringSignificantLocationChanges()
            if let loc = manager.location { setParkingRegion(at: loc) }
            // Kadang iPhone baru dibuka sambil sudah jalan: cek sebentar.
            if phase == .idle { beginProbe() }
        } else {
            manager.stopMonitoringSignificantLocationChanges()
            clearParkingRegion()
            if phase == .probing { endProbe() }
        }
    }

    private func setParkingRegion(at location: CLLocation) {
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        clearParkingRegion()
        let region = CLCircularRegion(center: location.coordinate, radius: 150, identifier: Self.parkingRegionID)
        region.notifyOnExit = true
        region.notifyOnEntry = false
        manager.startMonitoring(for: region)
    }

    private func clearParkingRegion() {
        for r in manager.monitoredRegions where r.identifier == Self.parkingRegionID {
            manager.stopMonitoring(for: r)
        }
    }

    private func beginProbe() {
        guard autoEnabled, phase == .idle else { return }
        phase = .probing
        probeBuffer = []
        probeStartedAt = Date()
        detector.reset()
        configureForRecording(precise: false)
        manager.startUpdatingLocation()
        startSilenceTimer()
    }

    private func endProbe() {
        guard phase == .probing else { return }
        phase = .idle
        probeBuffer = []
        manager.stopUpdatingLocation()
        stopSilenceTimer()
        if let loc = manager.location { setParkingRegion(at: loc) }
    }

    private func configureForRecording(precise: Bool) {
        manager.desiredAccuracy = precise ? kCLLocationAccuracyBestForNavigation : kCLLocationAccuracyBest
        manager.distanceFilter = precise ? 5 : 10
        if Bundle.main.hasBackgroundLocationMode {
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
        }
    }

    // MARK: Rekaman

    private func beginRecording(origin: TripOrigin, seed: [TrackPoint], at time: Date) {
        phase = .recording(origin)
        startedAt = seed.first?.timestamp ?? time
        livePoints = seed
        liveDistanceKm = 0
        liveMaxSpeedKmh = 0
        liveSpeedKmh = 0
        if origin == .manual { detector.forceDriving(at: time) }
        configureForRecording(precise: true)
        clearParkingRegion()
        manager.startUpdatingLocation()
        startSilenceTimer()
        recomputeLiveStats()
        persistActiveTrip(force: true)
        if let v = vehicleProvider?() {
            liveActivity.start(vehicle: v.vehicle, startedAt: startedAt ?? time, automatic: origin == .automatic)
        }
        publishControlState()
        publishLiveWidget(force: true)
    }

    private func finishRecording(endAt: Date) {
        guard case .recording(let origin) = phase else { return }
        let points = livePoints.filter { $0.timestamp <= endAt.addingTimeInterval(1) }
        let stats = TripProcessor.stats(for: points)
        phase = .idle
        manager.stopUpdatingLocation()
        stopSilenceTimer()
        detector.reset()
        try? FileManager.default.removeItem(at: activeTripURL)

        let minKm = origin == .automatic ? 0.3 : 0.05
        var asked: UUID?
        if stats.distanceKm >= minKm, let v = vehicleProvider?() {
            let trip = TripSummary(vehicleID: v.id, startedAt: stats.startedAt ?? startedAt ?? endAt,
                                   endedAt: min(endAt, stats.endedAt ?? endAt),
                                   distanceKm: stats.distanceKm, movingSeconds: stats.movingSeconds,
                                   maxSpeedKmh: stats.maxSpeedKmh, origin: origin, addedToOdometer: false,
                                   title: TripTitle.defaultTitle(for: stats.startedAt ?? endAt))
            if onFinish?(trip, TripProcessor.simplify(TripProcessor.clean(points), tolerance: 2)) == true { asked = trip.id }
            lastMessage = nil
        } else if origin == .manual {
            lastMessage = "Perjalanan terlalu pendek, tidak disimpan."
        }
        if let asked {
            liveActivity.ask(tripID: asked, distanceKm: stats.distanceKm)
        } else {
            liveActivity.end(distanceKm: stats.distanceKm)
        }
        livePoints = []
        startedAt = nil
        liveDistanceKm = 0
        liveSpeedKmh = 0

        if autoEnabled {
            if let loc = manager.location { setParkingRegion(at: loc) }
        }
        LiveTripState.clear(in: AppGroup.dataDirectory)
        lastWidgetPublish = .distantPast
        publishControlState()
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKinds.trip)
    }

    private func recomputeLiveStats() {
        let stats = TripProcessor.stats(for: livePoints)
        liveDistanceKm = stats.distanceKm
        liveMaxSpeedKmh = stats.maxSpeedKmh
    }

    private func handle(_ locations: [CLLocation]) {
        for loc in locations {
            let p = TrackPoint(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude,
                               timestamp: loc.timestamp, speed: loc.speed, horizontalAccuracy: loc.horizontalAccuracy)
            let event = detector.feed(speed: loc.speed, accuracy: loc.horizontalAccuracy, at: loc.timestamp)
            switch phase {
            case .idle:
                // Bangun karena lokasi signifikan/keluar area: mulai pengecekan.
                if autoEnabled {
                    beginProbe()
                    probeBuffer.append(p)
                }
            case .probing:
                probeBuffer.append(p)
                if case .start(let at) = event {
                    let seed = probeBuffer.filter { $0.timestamp >= at.addingTimeInterval(-60) }
                    beginRecording(origin: .automatic, seed: seed, at: at)
                } else if let started = probeStartedAt, Date().timeIntervalSince(started) > Self.probeTimeout, !detector.isDriving {
                    endProbe()
                }
            case .recording(let origin):
                livePoints.append(p)
                if loc.speed >= 0 { liveSpeedKmh = loc.speed * 3.6 }
                if livePoints.count % 5 == 0 || livePoints.count < 5 { recomputeLiveStats() }
                persistActiveTrip(force: false)
                updateLiveActivityIfNeeded()
                publishLiveWidget(force: false)
                if origin == .automatic, case .stop(let at) = event {
                    finishRecording(endAt: at)
                }
            }
        }
    }

    // MARK: Widget & Pusat Kontrol

    @ObservationIgnored private var lastWidgetPublish = Date.distantPast
    @ObservationIgnored private var lastWidgetDistance = 0.0

    /// Tulis status perjalanan langsung untuk widget Perjalanan.
    /// iOS membatasi jumlah pembaruan widget per hari, jadi dikirim paling cepat tiap 2 menit
    /// dan hanya kalau sudah bertambah ≥ 250 m (atau saat mulai).
    private func publishLiveWidget(force: Bool) {
        guard case .recording(let origin) = phase, let startedAt else { return }
        let now = Date()
        if !force {
            guard now.timeIntervalSince(lastWidgetPublish) >= 120,
                  liveDistanceKm - lastWidgetDistance >= 0.25 else { return }
        }
        lastWidgetPublish = now
        lastWidgetDistance = liveDistanceKm
        LiveTripState(startedAt: startedAt, isAutomatic: origin == .automatic, distanceKm: liveDistanceKm,
                      maxSpeedKmh: liveMaxSpeedKmh, speedKmh: liveSpeedKmh, updatedAt: now,
                      route: RouteSampler.sample(livePoints, max: 120))
            .save(to: AppGroup.dataDirectory)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKinds.trip)
    }

    /// Status untuk tombol Rekam / Lacak Otomatis di Pusat Kontrol.
    private func publishControlState() {
        ControlState(autoTrackEnabled: autoEnabled, isRecording: isRecording).save(to: AppGroup.dataDirectory)
        if #available(iOS 18.0, *) {
            ControlCenter.shared.reloadAllControls()
        }
    }

    private func updateLiveActivityIfNeeded() {
        guard Date().timeIntervalSince(lastActivityUpdate) > 8 else { return }
        lastActivityUpdate = Date()
        let odo = (vehicleProvider?()?.vehicle.odometerKm ?? 0) + liveDistanceKm
        liveActivity.update(distanceKm: liveDistanceKm, speedKmh: liveSpeedKmh, maxSpeedKmh: liveMaxSpeedKmh, odometerKm: odo)
    }

    private func startSilenceTimer() {
        stopSilenceTimer()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func stopSilenceTimer() {
        silenceTimer?.invalidate()
        silenceTimer = nil
    }

    private func tick() {
        let now = Date()
        switch phase {
        case .probing:
            if let started = probeStartedAt, now.timeIntervalSince(started) > Self.probeTimeout, !detector.isDriving { endProbe() }
        case .recording(.automatic):
            if case .stop(let at) = detector.tick(now: now) { finishRecording(endAt: at) }
        default:
            break
        }
    }

    // MARK: Pemulihan kalau aplikasi tertutup paksa saat merekam

    private struct ActiveTrip: Codable {
        var origin: TripOrigin
        var startedAt: Date
        var points: [TrackPoint]
    }

    private func persistActiveTrip(force: Bool) {
        guard case .recording(let origin) = phase, let startedAt else { return }
        guard force || Date().timeIntervalSince(lastPersist) > 20 else { return }
        lastPersist = Date()
        let active = ActiveTrip(origin: origin, startedAt: startedAt, points: livePoints)
        if let data = try? CoderFactory.encoder().encode(active) {
            try? data.write(to: activeTripURL, options: .atomic)
        }
    }

    private func recoverInterruptedTrip() {
        guard let data = try? Data(contentsOf: activeTripURL),
              let active = try? CoderFactory.decoder().decode(ActiveTrip.self, from: data) else { return }
        // Ditutup paksa di tengah jalan lalu iOS menghidupkan lagi aplikasi tak lama kemudian
        // (biasanya beberapa ratus meter kemudian): lanjutkan perjalanan yang sama, jangan dipecah dua.
        let lastAt = active.points.last?.timestamp ?? active.startedAt
        let canResume = active.origin == .manual || autoEnabled
        if canResume, Date().timeIntervalSince(lastAt) <= Self.resumeWindow, !active.points.isEmpty {
            beginRecording(origin: active.origin, seed: active.points, at: lastAt)
            detector.forceDriving(at: lastAt)
            startedAt = active.startedAt
            lastMessage = "Perekaman dilanjutkan setelah aplikasi sempat tertutup."
            return
        }
        try? FileManager.default.removeItem(at: activeTripURL)
        let stats = TripProcessor.stats(for: active.points)
        guard stats.distanceKm >= 0.3, let v = vehicleProvider?() else { return }
        var trip = TripSummary(vehicleID: v.id, startedAt: stats.startedAt ?? active.startedAt,
                               endedAt: stats.endedAt ?? active.startedAt, distanceKm: stats.distanceKm,
                               movingSeconds: stats.movingSeconds, maxSpeedKmh: stats.maxSpeedKmh,
                               origin: active.origin, addedToOdometer: false)
        trip.title = TripTitle.defaultTitle(for: trip.startedAt) + " (dipulihkan)"
        _ = onFinish?(trip, TripProcessor.simplify(TripProcessor.clean(active.points), tolerance: 2))
        lastMessage = "Perjalanan yang terputus sudah dipulihkan."
    }
}

extension TripRecorder: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated {
            self.authorization = status
            if self.autoEnabled { self.applyMonitoringMode() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated { self.handle(locations) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        MainActor.assumeIsolated {
            if region.identifier == TripRecorder.parkingRegionID { self.beginProbe() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Kesalahan sementara (mis. sinyal hilang) diabaikan; perekaman tetap jalan.
    }
}

enum TripTitle {
    static func defaultTitle(for date: Date) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        switch hour {
        case 4..<11: return "Perjalanan pagi"
        case 11..<15: return "Perjalanan siang"
        case 15..<18: return "Perjalanan sore"
        default: return "Perjalanan malam"
        }
    }
}

extension Bundle {
    var hasBackgroundLocationMode: Bool {
        (object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])?.contains("location") ?? false
    }
}
