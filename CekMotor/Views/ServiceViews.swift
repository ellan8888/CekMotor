import SwiftUI
import MotorCore

// MARK: - Form catat servis

struct ServiceFormView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var vehicleID: UUID
    var existing: ServiceRecord?

    @State private var date = Date()
    @State private var odometer: Double?
    @State private var actions: [UUID: ServiceAction] = [:]
    @State private var cost: Double?
    @State private var workshop = ""
    @State private var note = ""
    @State private var search = ""
    @State private var confirmDelete = false

    init(vehicleID: UUID, preselected: [UUID], existing: ServiceRecord? = nil) {
        self.vehicleID = vehicleID
        self.existing = existing
        var map: [UUID: ServiceAction] = [:]
        for id in preselected { map[id] = .replaced }
        if let e = existing {
            for item in e.items { map[item.componentID] = item.action }
            _date = State(initialValue: e.date)
            _odometer = State(initialValue: e.odometerKm)
            _cost = State(initialValue: e.costRupiah.map(Double.init))
            _workshop = State(initialValue: e.workshop)
            _note = State(initialValue: e.note)
        }
        _actions = State(initialValue: map)
    }

    private var record: VehicleRecord? { model.garage.vehicles.first { $0.id == vehicleID } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Tanggal", selection: $date, in: ...Date(), displayedComponents: .date)
                        .environment(\.locale, Fmt.locale)
                    NumberField(placeholder: "Odometer", value: $odometer, suffix: "km")
                } header: {
                    Text("Kapan")
                }

                if let record {
                    Section {
                        ForEach(filtered(record.components)) { c in
                            componentRow(c)
                        }
                    } header: {
                        Text("Komponen (\(actions.count) dipilih)")
                    } footer: {
                        Text("Ketuk untuk memilih. Ketuk label tindakan untuk mengganti: Ganti / Bersihkan / Periksa. \"Periksa\" saja tidak mengulang jadwal.")
                    }
                }

                Section("Biaya & bengkel") {
                    NumberField(placeholder: "Total biaya (opsional)", value: $cost, suffix: "Rp")
                    TextField("Nama bengkel (opsional)", text: $workshop)
                    TextField("Catatan", text: $note, axis: .vertical).lineLimit(1...4)
                }

                if existing != nil {
                    Section {
                        Button("Hapus catatan servis", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Cari komponen")
            .navigationTitle(existing == nil ? "Catat Servis" : "Ubah Servis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Batal") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan", action: save).fontWeight(.semibold).disabled(actions.isEmpty || odometer == nil)
                }
            }
            .onAppear {
                if odometer == nil { odometer = record?.vehicle.odometerKm.rounded() }
            }
            .confirmationDialog("Hapus catatan ini?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Hapus", role: .destructive) {
                    if let e = existing { model.mutate { $0.removeService(e.id, from: vehicleID) } }
                    dismiss()
                }
            } message: {
                Text("Jadwal komponen dihitung ulang dari catatan yang tersisa.")
            }
        }
    }

    private func filtered(_ list: [TrackedComponent]) -> [TrackedComponent] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        let base = list.filter { $0.isEnabled || actions[$0.id] != nil }
        guard !q.isEmpty else { return base }
        return base.filter { $0.name.lowercased().contains(q) }
    }

    private func componentRow(_ c: TrackedComponent) -> some View {
        let action = actions[c.id]
        return HStack(spacing: 12) {
            Image(systemName: action == nil ? "circle" : "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(action == nil ? Theme.textSecondary : Theme.accent)
            ComponentGlyph(key: c.key, color: .white.opacity(0.85), fallbackSymbol: c.icon).frame(width: 24, height: 24)
            Text(c.name)
            Spacer()
            if let action {
                Menu {
                    ForEach(ServiceAction.allCases, id: \.self) { a in
                        Button(a.displayName) { actions[c.id] = a }
                    }
                } label: {
                    Text(action.displayName)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(Theme.accent.opacity(0.2)))
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if actions[c.id] == nil { actions[c.id] = defaultAction(for: c) } else { actions[c.id] = nil }
        }
    }

    private func defaultAction(for c: TrackedComponent) -> ServiceAction {
        switch c.key {
        case "servis_cvt", "throttle_body": return .cleaned
        default: return .replaced
        }
    }

    private func save() {
        guard let record, let odo = odometer else { return }
        let items = record.components.compactMap { c -> ServiceRecord.Item? in
            guard let a = actions[c.id] else { return nil }
            return .init(componentID: c.id, componentName: c.name, action: a)
        }
        let costValue = cost.map { Int($0) }
        if var e = existing {
            e.date = date
            e.odometerKm = odo
            e.items = items
            e.costRupiah = costValue
            e.workshop = workshop
            e.note = note
            model.mutate { $0.updateService(e, in: vehicleID) }
        } else {
            let rec = ServiceRecord(date: date, odometerKm: odo, items: items, costRupiah: costValue,
                                    workshop: workshop.trimmingCharacters(in: .whitespaces),
                                    note: note.trimmingCharacters(in: .whitespaces))
            model.mutate { $0.addService(rec, to: vehicleID) }
        }
        model.saveNow()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }
}

// MARK: - Baris & daftar riwayat servis

struct ServiceRow: View {
    var service: ServiceRecord
    var highlight: UUID? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(Fmt.date(service.date)).font(.subheadline.weight(.semibold))
                Text("· \(Fmt.km(service.odometerKm))").font(.subheadline).foregroundStyle(Theme.textSecondary)
                Spacer()
                if let cost = service.costRupiah {
                    Text(Fmt.rupiah(cost)).font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                }
            }
            FlowLayout(spacing: 6) {
                ForEach(service.items, id: \.componentID) { item in
                    Text("\(item.action.displayName) \(item.componentName)")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(Capsule().fill(item.componentID == highlight ? Theme.accent.opacity(0.35) : Color.white.opacity(0.08)))
                }
            }
            if !service.workshop.isEmpty || !service.note.isEmpty {
                Text([service.workshop, service.note].filter { !$0.isEmpty }.joined(separator: " — "))
                    .font(.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 18)
    }
}

struct ServiceListView: View {
    @Environment(AppModel.self) private var model
    var record: VehicleRecord
    var limit: Int?
    @State private var editing: ServiceRecord?

    var body: some View {
        let list = limit.map { Array(record.services.prefix($0)) } ?? record.services
        VStack(alignment: .leading, spacing: 12) {
            if list.isEmpty {
                ContentUnavailableView {
                    Label("Belum ada catatan servis", systemImage: "wrench.and.screwdriver")
                } description: {
                    Text("Tekan \"Catat Servis\" setiap habis ganti oli, servis CVT, ganti ban, dan lain-lain.")
                }
            } else {
                let yearTotal = record.services
                    .filter { Calendar.current.isDate($0.date, equalTo: Date(), toGranularity: .year) }
                    .compactMap(\.costRupiah).reduce(0, +)
                if yearTotal > 0 {
                    Text("Biaya servis tahun ini: \(Fmt.rupiah(yearTotal))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                ForEach(list) { s in
                    ServiceRow(service: s).onTapGesture { editing = s }
                }
            }
        }
        .sheet(item: $editing) { s in ServiceFormView(vehicleID: record.id, preselected: [], existing: s) }
    }
}

// MARK: - Tab Riwayat (servis + perjalanan)

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var filter = DemoMode.stats ? 1 : 0

    var body: some View {
        NavigationStack {
            ScrollView {
                if let record = model.vehicle {
                    VStack(alignment: .leading, spacing: 16) {
                        Picker("", selection: $filter) {
                            Text("Servis").tag(0)
                            Text("Statistik").tag(1)
                        }
                        .pickerStyle(.segmented)
                        if filter == 0 {
                            ServiceListView(record: record, limit: nil)
                        } else {
                            StatsView(record: record)
                        }
                    }
                    .padding(18)
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Riwayat")
        }
    }
}

struct StatsView: View {
    @Environment(AppModel.self) private var model
    var record: VehicleRecord

    var body: some View {
        let trips = model.garage.trips.filter { $0.vehicleID == record.id && $0.countsAsRide }
        let cal = Calendar.current
        let monthTrips = trips.filter { cal.isDate($0.startedAt, equalTo: Date(), toGranularity: .month) }
        let monthKm = monthTrips.reduce(0) { $0 + $1.distanceKm }
        let totalCost = record.services.compactMap(\.costRupiah).reduce(0, +)
        let daily = MaintenanceEstimator.dailyKm(for: record.vehicle)
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                StatTile(title: "Bulan ini", value: Fmt.tripDistance(monthKm), icon: "calendar")
                StatTile(title: "Perjalanan", value: "\(monthTrips.count)x", icon: "point.topleft.down.to.point.bottomright.curvepath")
            }
            HStack(spacing: 12) {
                StatTile(title: "Rata-rata harian", value: "\(Fmt.decimal(daily)) km", icon: "speedometer")
                StatTile(title: "Total biaya servis", value: Fmt.rupiah(totalCost), icon: "banknote")
            }
            HStack(spacing: 12) {
                StatTile(title: "Kecepatan tertinggi", value: Fmt.speed(trips.map(\.maxSpeedKmh).max() ?? 0), icon: "bolt.fill")
                StatTile(title: "Catatan servis", value: "\(record.services.count)", icon: "wrench.and.screwdriver")
            }
            MonthlyDistanceChart(trips: trips)
        }
    }
}

// MARK: - Tata letak mengalir (chip)

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
            maxX = max(maxX, x)
        }
        return CGSize(width: min(maxX, width), height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}
