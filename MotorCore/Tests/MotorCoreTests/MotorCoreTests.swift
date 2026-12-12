import XCTest
@testable import MotorCore

final class EstimatorTests: XCTestCase {
    let day: TimeInterval = 86_400
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func makeVehicle(odo: Double = 70_000, dailyKm: Double? = 25) -> Vehicle {
        Vehicle(name: "Redo", model: .nmaxOld, colorHex: "#C8102E", odometerKm: odo, manualDailyKm: dailyKm,
                createdAt: now.addingTimeInterval(-100 * day))
    }

    func oil(lastOdo: Double?, lastDate: Date?) -> TrackedComponent {
        var c = ComponentCatalog.template(forKey: "oli_mesin", model: .nmaxOld)!.makeComponent()
        c.lastServiceOdometerKm = lastOdo
        c.lastServiceDate = lastDate
        return c
    }

    func testNoDataStatus() {
        let e = MaintenanceEstimator.estimate(oil(lastOdo: nil, lastDate: nil), vehicle: makeVehicle(), now: now)
        XCTAssertEqual(e.status, .noData)
        XCTAssertTrue(e.status.needsAttention)
    }

    func testFreshServiceIsOK() {
        let e = MaintenanceEstimator.estimate(oil(lastOdo: 69_900, lastDate: now.addingTimeInterval(-4 * day)),
                                              vehicle: makeVehicle(dailyKm: 40), now: now)
        XCTAssertEqual(e.status, .ok)
        XCTAssertEqual(e.remainingKm!, 2_400, accuracy: 0.01)
        XCTAssertEqual(e.dueOdometerKm!, 72_400, accuracy: 0.01)
        XCTAssertEqual(e.limitingFactor, .distance) // 2.400 km / 40 = 60 hari, lebih cepat dari 3 bulan
    }

    func testTimeLimitWinsWhenRidingLittle() {
        let v = makeVehicle(dailyKm: 5)
        let e = MaintenanceEstimator.estimate(oil(lastOdo: 69_900, lastDate: now.addingTimeInterval(-4 * day)), vehicle: v, now: now)
        XCTAssertEqual(e.limitingFactor, .time)
        XCTAssertEqual(e.remainingDays!, 88, accuracy: 4)
    }

    func testDueSoonByKm() {
        let e = MaintenanceEstimator.estimate(oil(lastOdo: 67_750, lastDate: now.addingTimeInterval(-20 * day)),
                                              vehicle: makeVehicle(), now: now)
        XCTAssertEqual(e.remainingKm!, 250, accuracy: 0.01)
        XCTAssertEqual(e.status, .dueSoon)
    }

    func testOverdue() {
        let e = MaintenanceEstimator.estimate(oil(lastOdo: 66_000, lastDate: now.addingTimeInterval(-40 * day)),
                                              vehicle: makeVehicle(), now: now)
        XCTAssertEqual(e.status, .overdue)
        XCTAssertEqual(Fmt.estimateDetail(e), "Lewat 1.500 km")
    }

    func testOnlyDateKnownEstimatesOdometer() {
        // Servis 40 hari lalu, 25 km/hari → odometer servis ≈ 69.000, sisa ≈ 1.500 km.
        let e = MaintenanceEstimator.estimate(oil(lastOdo: nil, lastDate: now.addingTimeInterval(-40 * day)),
                                              vehicle: makeVehicle(), now: now)
        XCTAssertEqual(e.remainingKm!, 1_500, accuracy: 1)
    }

    func testBatteryTimeOnly() {
        var aki = ComponentCatalog.template(forKey: "aki", model: .nmaxOld)!.makeComponent()
        aki.lastServiceDate = now.addingTimeInterval(-700 * day)
        let e = MaintenanceEstimator.estimate(aki, vehicle: makeVehicle(), now: now)
        XCTAssertNil(e.remainingKm)
        XCTAssertEqual(e.limitingFactor, .time)
        XCTAssertEqual(e.status, .dueSoon) // sisa ±31 dari ±731 hari (< 12%)
    }

    func testDailyKmFromLog() {
        var v = makeVehicle(odo: 70_000, dailyKm: nil)
        v.odometerLog = [OdometerReading(date: now.addingTimeInterval(-30 * day), km: 69_100, source: .manual),
                         OdometerReading(date: now, km: 70_000, source: .trip)]
        XCTAssertEqual(MaintenanceEstimator.dailyKm(for: v, now: now), 30, accuracy: 0.01)
    }

    func testDailyKmFallback() {
        let v = makeVehicle(dailyKm: nil)
        XCTAssertEqual(MaintenanceEstimator.dailyKm(for: v, now: now), EstimatorSettings().fallbackDailyKm)
    }
}

final class GarageTests: XCTestCase {
    func testServiceResetsComponentAndBumpsOdometer() {
        var g = Garage()
        let id = g.addVehicle(Vehicle(name: "Redo", model: .nmaxOld, colorHex: "#C8102E", odometerKm: 70_000))
        let oil = g.vehicles[0].components.first { $0.key == "oli_mesin" }!
        let rec = ServiceRecord(date: Date(), odometerKm: 70_120,
                                items: [.init(componentID: oil.id, componentName: oil.name, action: .replaced)],
                                costRupiah: 65_000)
        g.addService(rec, to: id)
        let updated = g.vehicles[0].components.first { $0.id == oil.id }!
        XCTAssertEqual(updated.lastServiceOdometerKm, 70_120)
        XCTAssertEqual(g.vehicles[0].vehicle.odometerKm, 70_120)

        g.removeService(rec.id, from: id)
        XCTAssertEqual(g.vehicles[0].services.count, 0)
    }

    func testInspectionDoesNotReset() {
        var g = Garage()
        let id = g.addVehicle(Vehicle(name: "Redo", model: .nmaxOld, colorHex: "#C8102E", odometerKm: 70_000))
        let pad = g.vehicles[0].components.first { $0.key == "kampas_rem_depan" }!
        g.addService(ServiceRecord(date: Date(), odometerKm: 70_000,
                                   items: [.init(componentID: pad.id, componentName: pad.name, action: .inspected)]), to: id)
        XCTAssertNil(g.vehicles[0].components.first { $0.id == pad.id }!.lastServiceOdometerKm)
    }

    func testTripAddsAndRemovesDistance() {
        var g = Garage()
        let id = g.addVehicle(Vehicle(name: "Redo", model: .nmaxOld, colorHex: "#C8102E", odometerKm: 1_000))
        let trip = TripSummary(vehicleID: id, startedAt: Date().addingTimeInterval(-600), endedAt: Date(),
                               distanceKm: 12.5, movingSeconds: 500, maxSpeedKmh: 70, origin: .manual, addedToOdometer: false)
        g.addTrip(trip, addToOdometer: true)
        XCTAssertEqual(g.vehicles[0].vehicle.odometerKm, 1_012.5, accuracy: 0.001)
        g.removeTrip(trip.id, subtractFromOdometer: true)
        XCTAssertEqual(g.vehicles[0].vehicle.odometerKm, 1_000, accuracy: 0.001)
        XCTAssertTrue(g.trips.isEmpty)
    }

    func testPendingTripConfirmation() {
        var g = Garage()
        let id = g.addVehicle(Vehicle(name: "Redo", model: .nmaxOld, colorHex: "#A8232B", odometerKm: 1_000))
        let a = TripSummary(vehicleID: id, startedAt: Date().addingTimeInterval(-900), endedAt: Date(),
                            distanceKm: 10, movingSeconds: 800, maxSpeedKmh: 60, origin: .automatic, addedToOdometer: false)
        let b = TripSummary(vehicleID: id, startedAt: Date().addingTimeInterval(-400), endedAt: Date(),
                            distanceKm: 4, movingSeconds: 300, maxSpeedKmh: 40, origin: .automatic, addedToOdometer: false)
        g.addPendingTrip(a)
        g.addPendingTrip(b)
        XCTAssertEqual(g.vehicles[0].vehicle.odometerKm, 1_000)
        XCTAssertEqual(g.pendingTrips(for: id).map(\.id), [a.id, b.id])
        XCTAssertTrue(g.resolveTrip(a.id, confirmed: true, addToOdometer: true))
        XCTAssertFalse(g.resolveTrip(a.id, confirmed: true, addToOdometer: true)) // tidak dobel
        g.resolveTrip(b.id, confirmed: false, addToOdometer: true)
        XCTAssertEqual(g.vehicles[0].vehicle.odometerKm, 1_010, accuracy: 0.001)
        XCTAssertTrue(g.pendingTrips().isEmpty)
        // Ganti jawaban: a ternyata bukan → odometer dikurangi
        g.changeTripConfirmation(a.id, to: false, addToOdometer: true)
        XCTAssertEqual(g.vehicles[0].vehicle.odometerKm, 1_000, accuracy: 0.001)
        g.changeTripConfirmation(b.id, to: true, addToOdometer: true)
        XCTAssertEqual(g.vehicles[0].vehicle.odometerKm, 1_004, accuracy: 0.001)

        let snap = WidgetSnapshot.make(from: g.vehicles[0], pendingTrips: g.trips)
        XCTAssertEqual(snap.pendingTrips?.count, 0)
    }

    func testWidgetTripCards() {
        var g = Garage()
        let id = g.addVehicle(Vehicle(name: "Redo", model: .nmaxOld, colorHex: "#A8232B", odometerKm: 1_000))
        let now = Date()
        let old = TripSummary(vehicleID: id, startedAt: now.addingTimeInterval(-7200), endedAt: now.addingTimeInterval(-6000),
                              distanceKm: 8, movingSeconds: 900, maxSpeedKmh: 55, origin: .manual, addedToOdometer: false)
        let p1 = TripSummary(vehicleID: id, startedAt: now.addingTimeInterval(-900), endedAt: now,
                             distanceKm: 10, movingSeconds: 800, maxSpeedKmh: 60, origin: .automatic, addedToOdometer: false)
        let p2 = TripSummary(vehicleID: id, startedAt: now.addingTimeInterval(-400), endedAt: now,
                             distanceKm: 4, movingSeconds: 300, maxSpeedKmh: 40, origin: .automatic, addedToOdometer: false)
        g.addTrip(old, addToOdometer: true)
        g.addPendingTrip(p1)
        g.addPendingTrip(p2)
        let pts = (0..<500).map { i in
            TrackPoint(latitude: 3.5 + Double(i) * 0.0001, longitude: 98.6, timestamp: now.addingTimeInterval(Double(i)),
                       speed: 10, horizontalAccuracy: 5)
        }
        var snap = WidgetSnapshot.make(from: g.vehicles[0], pendingTrips: g.trips, routeFor: { $0 == p1.id ? pts : [] })
        XCTAssertEqual(snap.tripCards?.map(\.id), [p1.id, p2.id, old.id])
        XCTAssertEqual(snap.featuredTrip?.id, p1.id)
        XCTAssertEqual(snap.featuredTrip?.route.count, 160)
        XCTAssertEqual(snap.featuredTrip?.route.first?.lat ?? 0, 3.5, accuracy: 1e-9)
        XCTAssertEqual(snap.featuredTrip?.route.last?.lat ?? 0, 3.5 + 499 * 0.0001, accuracy: 1e-9)
        XCTAssertEqual(snap.featuredTrip?.route[5].kmh ?? 0, 36, accuracy: 0.01)

        snap.applyAnswer(tripID: p1.id, confirmed: true)
        XCTAssertEqual(snap.featuredTrip?.id, p2.id)            // berikutnya yang menunggu
        XCTAssertEqual(snap.odometerKm, 1_018, accuracy: 0.001)
        snap.applyAnswer(tripID: p2.id, confirmed: false)
        XCTAssertEqual(snap.featuredTrip?.id, p1.id)            // tinggal yang baru dikonfirmasi
        XCTAssertEqual(snap.featuredTrip?.isPending, false)
        XCTAssertEqual(snap.pendingTripCount, 0)
    }

    func testWidgetPager() {
        var store = WidgetPageStore()
        let ids = ["a", "b", "c"]
        let now = Date()
        XCTAssertEqual(store.index(for: "trip", ids: ids, now: now), 0)
        XCTAssertEqual(WidgetPageStore.neighbor(of: 0, in: ids, delta: 1), "b")
        XCTAssertEqual(WidgetPageStore.neighbor(of: 0, in: ids, delta: -1), "c")   // berputar
        XCTAssertNil(WidgetPageStore.neighbor(of: 0, in: ["a"], delta: 1))
        store.select("c", for: "trip", at: now)
        XCTAssertEqual(store.index(for: "trip", ids: ids, now: now.addingTimeInterval(60)), 2)
        XCTAssertEqual(store.index(for: "status", ids: ids, now: now), 0)          // per widget
        XCTAssertEqual(store.index(for: "trip", ids: ["a", "b"], now: now), 0)     // item hilang → utama
        XCTAssertEqual(store.index(for: "trip", ids: ids, now: now.addingTimeInterval(31 * 60)), 0) // kedaluwarsa

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        store.save(to: dir)
        XCTAssertEqual(WidgetPageStore.load(from: dir).index(for: "trip", ids: ids, now: now), 2)

        let live = LiveTripState(startedAt: now, isAutomatic: true, distanceKm: 2, maxSpeedKmh: 50, speedKmh: 30,
                                 updatedAt: now, route: [])
        live.save(to: dir)
        XCTAssertEqual(LiveTripState.load(from: dir, now: now)?.distanceKm, 2)
        XCTAssertNil(LiveTripState.load(from: dir, now: now.addingTimeInterval(16 * 60)))  // basi
        LiveTripState.clear(in: dir)
        XCTAssertNil(LiveTripState.load(from: dir, now: now))

        XCTAssertFalse(ControlState.load(from: dir).autoTrackEnabled)
        ControlState(autoTrackEnabled: true, isRecording: false).save(to: dir)
        XCTAssertTrue(ControlState.load(from: dir).autoTrackEnabled)
    }

    func testPagedTripsKeepsRecentRides() {
        var g = Garage()
        let id = g.addVehicle(Vehicle(name: "Redo", model: .nmaxOld, colorHex: "#A8232B", odometerKm: 0))
        let now = Date()
        var rides: [TripSummary] = []
        for i in 0..<7 {
            let t = TripSummary(vehicleID: id, startedAt: now.addingTimeInterval(Double(-i) * 3600), endedAt: now,
                                distanceKm: 1, movingSeconds: 60, maxSpeedKmh: 30, origin: .manual, addedToOdometer: false)
            rides.append(t)
            g.addTrip(t, addToOdometer: false)
        }
        // Yang menunggu jawaban selalu perjalanan paling baru.
        let pending = TripSummary(vehicleID: id, startedAt: now.addingTimeInterval(60), endedAt: now.addingTimeInterval(600),
                                  distanceKm: 3, movingSeconds: 200, maxSpeedKmh: 40, origin: .automatic, addedToOdometer: false)
        g.addPendingTrip(pending)
        var snap = WidgetSnapshot.make(from: g.vehicles[0], pendingTrips: g.trips)
        XCTAssertEqual(snap.pagedTrips.map(\.id), [pending.id] + rides.prefix(5).map(\.id))
        snap.applyAnswer(tripID: pending.id, confirmed: true)
        XCTAssertEqual(snap.pagedTrips.map(\.id), [pending.id] + rides.prefix(4).map(\.id))
        XCTAssertEqual(snap.featuredTrip?.id, pending.id)
    }

    func testRouteSamplerFallbackSpeed() {
        let t = Date()
        let pts = [TrackPoint(latitude: 0, longitude: 0, timestamp: t, speed: -1, horizontalAccuracy: 5),
                   TrackPoint(latitude: 0.001, longitude: 0, timestamp: t.addingTimeInterval(10), speed: -1, horizontalAccuracy: 5)]
        let r = RouteSampler.sample(pts)
        XCTAssertEqual(r.count, 2)
        XCTAssertEqual(r[1].kmh, 40.03, accuracy: 0.1) // ±111 m dalam 10 dtk
    }

    func testRefreshCatalogTags() {
        var g = Garage()
        g.addVehicle(Vehicle(name: "Redo", model: .nmaxOld, colorHex: "#A8232B", odometerKm: 1_000))
        let i = g.vehicles[0].components.firstIndex { $0.key == "v_belt" }!
        g.vehicles[0].components[i].partTags = [PartTag.cvt] // data versi lama
        XCTAssertTrue(g.refreshCatalogPartTags())
        XCTAssertEqual(g.vehicles[0].components[i].partTags, [PartTag.cvtBelt])
        XCTAssertFalse(g.refreshCatalogPartTags())
    }

    func testReminderPlanner() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Jakarta")!
        // Kamis 10 Des 2026 14.00 WIB
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 14))!
        var v = Vehicle(name: "Redo", model: .nmaxOld, colorHex: "#A8232B", odometerKm: 70_000, manualDailyKm: 25,
                        createdAt: now.addingTimeInterval(-100 * 86_400))
        v.odometerLog = [OdometerReading(date: now, km: 70_000, source: .manual)]
        var record = VehicleRecord(vehicle: v, components: ComponentCatalog.defaultComponents(for: .nmaxOld))
        func set(_ key: String, odo: Double?, daysAgo: Double) {
            let i = record.components.firstIndex { $0.key == key }!
            record.components[i].lastServiceOdometerKm = odo
            record.components[i].lastServiceDate = now.addingTimeInterval(-daysAgo * 86_400)
        }
        set("oli_mesin", odo: 67_750, daysAgo: 20)     // sisa 250 km → periksa segera
        set("servis_cvt", odo: 69_000, daysAgo: 20)    // aman
        set("aki", odo: nil, daysAgo: 800)             // lewat jadwal (24 bulan)

        let plan = ReminderPlanner.plan(for: record, now: now, alreadyNotified: [], calendar: cal)
        let oil = record.components.first { $0.key == "oli_mesin" }!.id
        let cvt = record.components.first { $0.key == "servis_cvt" }!.id
        let aki = record.components.first { $0.key == "aki" }!.id

        // Oli: diingatkan sebentar lagi (jam wajar), lalu saat jatuh tempo.
        let oilSoon = plan.first { $0.componentID == oil && $0.stage == .soon }!
        XCTAssertEqual(oilSoon.fireDate.timeIntervalSince(now), 60, accuracy: 1)
        XCTAssertTrue(plan.contains { $0.componentID == oil && $0.stage == .overdue })
        // CVT: dijadwalkan di masa depan pada jam 08.00
        let cvtSoon = plan.first { $0.componentID == cvt && $0.stage == .soon }!
        XCTAssertGreaterThan(cvtSoon.fireDate, now)
        XCTAssertEqual(cal.component(.hour, from: cvtSoon.fireDate), 8)
        // Aki: lewat jadwal → satu pengingat segera saja
        XCTAssertEqual(plan.filter { $0.componentID == aki }.count, 1)
        // Komponen tanpa data (filter udara) tidak diingatkan
        let filter = record.components.first { $0.key == "filter_udara" }!.id
        XCTAssertFalse(plan.contains { $0.componentID == filter })

        // Sudah diingatkan → tidak diulang
        let again = ReminderPlanner.plan(for: record, now: now, alreadyNotified: [oilSoon.logKey], calendar: cal)
        XCTAssertFalse(again.contains { $0.componentID == oil && $0.stage == .soon })

        // Malam hari → ditunda ke 08.00 besok
        let night = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 22, minute: 30))!
        let p2 = ReminderPlanner.plan(for: record, now: night, alreadyNotified: [], calendar: cal)
        let n = p2.first { $0.componentID == oil && $0.stage == .soon }!
        XCTAssertEqual(cal.component(.day, from: n.fireDate), 11)
        XCTAssertEqual(cal.component(.hour, from: n.fireDate), 8)
    }

    func testDecisionQueue() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let id = UUID()
        TripDecisionQueue.append(TripDecision(tripID: id, confirmed: false), directory: dir)
        TripDecisionQueue.append(TripDecision(tripID: id, confirmed: true), directory: dir) // jawaban terakhir menang
        let list = TripDecisionQueue.drain(directory: dir)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list.first?.confirmed, true)
        XCTAssertTrue(TripDecisionQueue.drain(directory: dir).isEmpty)
    }

    func testCatalogTagsAreKnown() {
        for t in ComponentCatalog.templates(for: .nmaxOld) {
            XCTAssertFalse(t.partTags.isEmpty, t.key)
            for tag in t.partTags { XCTAssertTrue(PartTag.all.contains(tag), tag) }
        }
        let keys = ComponentCatalog.templates(for: .nmaxOld).map(\.key)
        XCTAssertEqual(Set(keys).count, keys.count)
    }

    func testRoundTripStorageAndBackup() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = GarageFileStore(directory: dir)
        var g = Garage()
        g.addVehicle(Vehicle(name: "Redo", model: .nmaxOld, colorHex: "#C8102E", odometerKm: 70_000))
        try store.saveGarage(g)
        let loaded = try store.loadGarage()
        XCTAssertEqual(loaded.vehicles.first?.vehicle.name, "Redo")
        XCTAssertEqual(loaded.vehicles.first?.components.count, g.vehicles.first?.components.count)

        let payload = BackupPayload(garage: g, tripPoints: [:], appVersion: "1.0")
        let back = try BackupPayload.decode(try payload.encoded())
        XCTAssertEqual(back.garage.vehicles.count, 1)
    }

    func testFormatting() {
        XCTAssertEqual(Fmt.km(70_000), "70.000 km")
        XCTAssertEqual(Fmt.tripDistance(0.85), "850 m")
        XCTAssertEqual(Fmt.tripDistance(12.44), "12,4 km")
        XCTAssertEqual(Fmt.rupiah(65_000), "Rp65.000")
        XCTAssertEqual(Fmt.duration(3_900), "1 j 05 m")
        let oil = ComponentCatalog.template(forKey: "oli_mesin", model: .nmaxOld)!.makeComponent()
        XCTAssertEqual(Fmt.intervalLine(oil), "Ganti tiap 2.500 km · 3 bln")
        let aki = ComponentCatalog.template(forKey: "aki", model: .nmaxOld)!.makeComponent()
        XCTAssertEqual(Fmt.intervalLine(aki), "Ganti tiap 2 thn")
        let cvt = ComponentCatalog.template(forKey: "servis_cvt", model: .nmaxOld)!.makeComponent()
        XCTAssertEqual(Fmt.intervalLine(cvt), "Servis tiap 8.000 km · 6 bln")
    }
}

final class TripTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    /// Garis lurus ke utara, `speed` m/s, satu titik per detik.
    func line(seconds: Int, speed: Double, startLat: Double = 3.5, start: Date? = nil) -> [TrackPoint] {
        let s = start ?? t0
        let degPerMeter = 1 / 111_195.0
        return (0...seconds).map { i in
            TrackPoint(latitude: startLat + Double(i) * speed * degPerMeter, longitude: 98.6,
                       timestamp: s.addingTimeInterval(Double(i)), speed: speed, horizontalAccuracy: 5)
        }
    }

    func testDistanceAndSpeed() {
        let stats = TripProcessor.stats(for: line(seconds: 600, speed: 15))
        XCTAssertEqual(stats.distanceKm, 9.0, accuracy: 0.05)
        XCTAssertEqual(stats.maxSpeedKmh, 54, accuracy: 0.5)
        XCTAssertEqual(stats.movingSeconds, 600, accuracy: 1)
    }

    func testGlitchIsDropped() {
        var pts = line(seconds: 60, speed: 10)
        pts[30].latitude += 0.05 // lompatan ±5,5 km dalam 1 detik
        pts[30].speed = 300
        let stats = TripProcessor.stats(for: pts)
        XCTAssertEqual(stats.distanceKm, 0.6, accuracy: 0.03)
        XCTAssertLessThan(stats.maxSpeedKmh, 40)
    }

    func testSimplifyKeepsEnds() {
        let pts = line(seconds: 300, speed: 10)
        let s = TripProcessor.simplify(pts)
        XCTAssertEqual(s.count, 2)
        XCTAssertEqual(s.first, pts.first)
        XCTAssertEqual(s.last, pts.last)
    }

    func testAutoDetectorStartAndStop() {
        var d = AutoTripDetector()
        var events: [AutoTripDetector.Event] = []
        // 10 d diam, 5 menit jalan 40 km/j, lalu 6 menit diam.
        for i in 0..<10 { events.append(d.feed(speed: 0, accuracy: 5, at: t0.addingTimeInterval(Double(i)))) }
        for i in 10..<310 { events.append(d.feed(speed: 11, accuracy: 5, at: t0.addingTimeInterval(Double(i)))) }
        for i in 310..<700 { events.append(d.feed(speed: 0, accuracy: 5, at: t0.addingTimeInterval(Double(i)))) }
        let starts = events.filter { if case .start = $0 { return true } else { return false } }
        let stops = events.filter { if case .stop = $0 { return true } else { return false } }
        XCTAssertEqual(starts, [.start(at: t0.addingTimeInterval(10))])
        XCTAssertEqual(stops, [.stop(at: t0.addingTimeInterval(309))])
    }

    func testAutoDetectorIgnoresShortBurst() {
        var d = AutoTripDetector()
        for i in 0..<15 { XCTAssertEqual(d.feed(speed: 8, accuracy: 5, at: t0.addingTimeInterval(Double(i))), .none) }
        XCTAssertEqual(d.feed(speed: 0, accuracy: 5, at: t0.addingTimeInterval(16)), .none)
        XCTAssertEqual(d.state, .idle)
    }

    func testAutoDetectorSilenceTimeout() {
        var d = AutoTripDetector()
        for i in 0..<60 { _ = d.feed(speed: 10, accuracy: 5, at: t0.addingTimeInterval(Double(i))) }
        XCTAssertTrue(d.isDriving)
        XCTAssertEqual(d.tick(now: t0.addingTimeInterval(59 + 361)), .stop(at: t0.addingTimeInterval(59)))
        XCTAssertFalse(d.isDriving)
    }
}
