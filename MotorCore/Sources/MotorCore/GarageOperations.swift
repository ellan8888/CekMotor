import Foundation

/// Semua perubahan data garasi lewat sini, supaya aturan (odometer, riwayat, status komponen) selalu konsisten.
public extension Garage {

    // MARK: Kendaraan

    @discardableResult
    mutating func addVehicle(_ vehicle: Vehicle, components: [TrackedComponent]? = nil) -> UUID {
        let comps = components ?? ComponentCatalog.defaultComponents(for: vehicle.model)
        vehicles.append(VehicleRecord(vehicle: vehicle, components: comps))
        if selectedVehicleID == nil { selectedVehicleID = vehicle.id }
        touch()
        return vehicle.id
    }

    mutating func removeVehicle(_ id: UUID) {
        vehicles.removeAll { $0.id == id }
        trips.removeAll { $0.vehicleID == id }
        if selectedVehicleID == id { selectedVehicleID = vehicles.first?.id }
        touch()
    }

    mutating func updateVehicle(_ vehicle: Vehicle) {
        guard let i = index(of: vehicle.id) else { return }
        vehicles[i].vehicle = vehicle
        touch()
    }

    // MARK: Odometer

    /// Set odometer secara manual. Nilai lebih kecil dari sebelumnya dianggap koreksi.
    mutating func setOdometer(_ km: Double, for vehicleID: UUID, at date: Date = Date(), source: OdometerReading.Source = .manual) {
        guard let i = index(of: vehicleID), km >= 0 else { return }
        var v = vehicles[i].vehicle
        if km < v.odometerKm {
            // Koreksi: buang catatan yang lebih besar dari nilai baru supaya rata-rata harian tidak kacau.
            v.odometerLog.removeAll { $0.km > km }
        }
        v.odometerKm = km
        Garage.appendReading(OdometerReading(date: date, km: km, source: source), to: &v)
        vehicles[i].vehicle = v
        touch()
    }

    mutating func addDistance(_ km: Double, to vehicleID: UUID, at date: Date = Date()) {
        guard let i = index(of: vehicleID), km > 0 else { return }
        setOdometer(vehicles[i].vehicle.odometerKm + km, for: vehicleID, at: date, source: .trip)
    }

    /// Satu catatan per hari cukup; catatan lama dipadatkan agar ukuran file tetap kecil.
    static func appendReading(_ r: OdometerReading, to v: inout Vehicle, calendar: Calendar = .init(identifier: .gregorian)) {
        if let last = v.odometerLog.last, calendar.isDate(last.date, inSameDayAs: r.date) {
            v.odometerLog[v.odometerLog.count - 1] = r
        } else {
            v.odometerLog.append(r)
        }
        v.odometerLog.sort { $0.date < $1.date }
        if v.odometerLog.count > 400 {
            v.odometerLog.removeFirst(v.odometerLog.count - 400)
        }
    }

    // MARK: Komponen

    /// Samakan tag model 3D komponen bawaan dengan katalog terbaru (dipanggil saat aplikasi dibuka).
    /// Mengembalikan true kalau ada yang berubah.
    @discardableResult
    mutating func refreshCatalogPartTags() -> Bool {
        var changed = false
        for vi in vehicles.indices {
            let model = vehicles[vi].vehicle.model
            for ci in vehicles[vi].components.indices {
                let key = vehicles[vi].components[ci].key
                guard let t = ComponentCatalog.template(forKey: key, model: model),
                      vehicles[vi].components[ci].partTags != t.partTags else { continue }
                vehicles[vi].components[ci].partTags = t.partTags
                changed = true
            }
        }
        return changed
    }

    mutating func updateComponent(_ component: TrackedComponent, in vehicleID: UUID) {
        guard let vi = index(of: vehicleID),
              let ci = vehicles[vi].components.firstIndex(where: { $0.id == component.id }) else { return }
        vehicles[vi].components[ci] = component
        touch()
    }

    mutating func addComponent(_ component: TrackedComponent, to vehicleID: UUID) {
        guard let vi = index(of: vehicleID) else { return }
        vehicles[vi].components.append(component)
        touch()
    }

    mutating func removeComponent(_ componentID: UUID, from vehicleID: UUID) {
        guard let vi = index(of: vehicleID) else { return }
        vehicles[vi].components.removeAll { $0.id == componentID }
        touch()
    }

    // MARK: Servis

    /// Simpan catatan servis lalu perbarui status tiap komponen yang diganti/dibersihkan.
    mutating func addService(_ record: ServiceRecord, to vehicleID: UUID) {
        guard let vi = index(of: vehicleID) else { return }
        vehicles[vi].services.append(record)
        vehicles[vi].services.sort { $0.date > $1.date }
        recomputeLastService(vehicleIndex: vi)
        if record.odometerKm > vehicles[vi].vehicle.odometerKm {
            setOdometer(record.odometerKm, for: vehicleID, at: record.date, source: .service)
        }
        touch()
    }

    mutating func updateService(_ record: ServiceRecord, in vehicleID: UUID) {
        guard let vi = index(of: vehicleID),
              let si = vehicles[vi].services.firstIndex(where: { $0.id == record.id }) else { return }
        vehicles[vi].services[si] = record
        vehicles[vi].services.sort { $0.date > $1.date }
        recomputeLastService(vehicleIndex: vi)
        touch()
    }

    mutating func removeService(_ serviceID: UUID, from vehicleID: UUID) {
        guard let vi = index(of: vehicleID) else { return }
        vehicles[vi].services.removeAll { $0.id == serviceID }
        recomputeLastService(vehicleIndex: vi)
        touch()
    }

    /// Servis terakhir tiap komponen = catatan "ganti"/"bersihkan" paling baru.
    /// Catatan "periksa" saja tidak mereset jadwal.
    /// Kalau komponen tidak punya riwayat sama sekali, data awal (diisi saat setup) dibiarkan.
    private mutating func recomputeLastService(vehicleIndex vi: Int) {
        let services = vehicles[vi].services
        for ci in vehicles[vi].components.indices {
            let cid = vehicles[vi].components[ci].id
            let latest = services
                .filter { $0.items.contains { $0.componentID == cid && $0.action != .inspected } }
                .max { $0.date < $1.date }
            if let latest {
                vehicles[vi].components[ci].lastServiceDate = latest.date
                vehicles[vi].components[ci].lastServiceOdometerKm = latest.odometerKm
            }
        }
    }

    // MARK: Perjalanan

    /// Tambah perjalanan. Kalau `addToOdometer`, jaraknya langsung menambah odometer.
    mutating func addTrip(_ trip: TripSummary, addToOdometer: Bool) {
        var t = trip
        t.addedToOdometer = addToOdometer && trip.distanceKm > 0
        trips.append(t)
        trips.sort { $0.startedAt > $1.startedAt }
        if t.addedToOdometer {
            addDistance(t.distanceKm, to: t.vehicleID, at: t.endedAt)
        }
        touch()
    }

    /// Perjalanan otomatis yang menunggu konfirmasi: tersimpan, tapi belum menambah odometer.
    mutating func addPendingTrip(_ trip: TripSummary) {
        var t = trip
        t.confirmation = .pending
        t.addedToOdometer = false
        trips.append(t)
        trips.sort { $0.startedAt > $1.startedAt }
        touch()
    }

    /// Jawab "Tadi naik kendaraan ini?". Mengembalikan true kalau ada yang berubah.
    @discardableResult
    mutating func resolveTrip(_ tripID: UUID, confirmed: Bool, addToOdometer: Bool) -> Bool {
        guard let i = trips.firstIndex(where: { $0.id == tripID }), trips[i].confirmation == .pending else { return false }
        if confirmed {
            trips[i].confirmation = .confirmed
            if addToOdometer && trips[i].distanceKm > 0 {
                trips[i].addedToOdometer = true
                addDistance(trips[i].distanceKm, to: trips[i].vehicleID, at: trips[i].endedAt)
            }
        } else {
            trips[i].confirmation = .rejected
        }
        touch()
        return true
    }

    /// Ubah jawaban yang sudah diberikan (mis. salah pencet).
    mutating func changeTripConfirmation(_ tripID: UUID, to confirmed: Bool, addToOdometer: Bool) {
        guard let i = trips.firstIndex(where: { $0.id == tripID }) else { return }
        let trip = trips[i]
        if confirmed, trip.confirmation == .rejected {
            trips[i].confirmation = .pending
            resolveTrip(tripID, confirmed: true, addToOdometer: addToOdometer)
        } else if !confirmed, trip.confirmation != .rejected {
            if trip.addedToOdometer, let vi = index(of: trip.vehicleID) {
                setOdometer(max(0, vehicles[vi].vehicle.odometerKm - trip.distanceKm), for: trip.vehicleID)
            }
            trips[i].addedToOdometer = false
            trips[i].confirmation = .rejected
            touch()
        }
    }

    func pendingTrips(for vehicleID: UUID? = nil) -> [TripSummary] {
        trips.filter { $0.isPending && (vehicleID == nil || $0.vehicleID == vehicleID) }
             .sorted { $0.startedAt < $1.startedAt }
    }

    /// Hapus perjalanan. Kalau jaraknya pernah ditambahkan ke odometer, bisa dikurangi lagi.
    mutating func removeTrip(_ tripID: UUID, subtractFromOdometer: Bool) {
        guard let trip = trips.first(where: { $0.id == tripID }) else { return }
        trips.removeAll { $0.id == tripID }
        if subtractFromOdometer, trip.addedToOdometer, let vi = index(of: trip.vehicleID) {
            let newKm = max(0, vehicles[vi].vehicle.odometerKm - trip.distanceKm)
            setOdometer(newKm, for: trip.vehicleID)
        }
        touch()
    }

    mutating func touch(_ date: Date = Date()) {
        updatedAt = date
    }
}
