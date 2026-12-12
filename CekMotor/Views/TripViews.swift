import SwiftUI
import MapKit
import Charts
import MotorCore

struct TripsView: View {
    @Environment(AppModel.self) private var model
    @Environment(TripRecorder.self) private var recorder
    @Environment(Router.self) private var router
    @State private var showAutoInfo = false
    @State private var path: [TripSummary] = []

    private func openRequestedTrip() {
        guard let id = router.openTripID else { return }
        router.openTripID = nil
        if let trip = model.garage.trips.first(where: { $0.id == id }) { path = [trip] }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 18) {
                    RecordPanel()
                    HStack(spacing: 10) {
                        Chip(title: "Lacak Otomatis", active: recorder.autoEnabled) { showAutoInfo = true }
                        Spacer()
                    }
                    PendingTripsCard()
                    if let message = recorder.lastMessage {
                        Label(message, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    tripList
                }
                .padding(18)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Perjalanan")
            .navigationDestination(for: TripSummary.self) { TripDetailView(trip: $0) }
            .sheet(isPresented: $showAutoInfo) { AutoTrackSheet().presentationDetents([.medium, .large]) }
            .onAppear {
                if DemoMode.openTrip, path.isEmpty, let first = model.garage.trips.first { path = [first] }
                openRequestedTrip()
            }
            .onChange(of: router.openTripID) { _, _ in openRequestedTrip() }
        }
    }

    @ViewBuilder
    private var tripList: some View {
        let trips = model.garage.trips.filter { $0.vehicleID == model.vehicle?.id }
        if trips.isEmpty {
            ContentUnavailableView {
                Label("Belum ada perjalanan", systemImage: "map")
            } description: {
                Text("Tekan Mulai Rekam sebelum berangkat, atau nyalakan Lacak Otomatis supaya perjalanan tercatat sendiri.")
            }
            .padding(.top, 20)
        } else {
            let groups = Dictionary(grouping: trips) { Calendar.current.startOfDay(for: $0.startedAt) }
            let days = groups.keys.sorted(by: >)
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(days, id: \.self) { day in
                    let list = groups[day] ?? []
                    HStack {
                        Text(dayTitle(day)).font(.headline)
                        Spacer()
                        Text(Fmt.tripDistance(list.filter(\.countsAsRide).reduce(0) { $0 + $1.distanceKm }))
                            .font(.subheadline).foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.top, 6)
                    ForEach(list) { trip in
                        NavigationLink(value: trip) { TripRow(trip: trip) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func dayTitle(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return "Hari ini" }
        if Calendar.current.isDateInYesterday(d) { return "Kemarin" }
        return Fmt.dateLong(d)
    }
}

/// Panel rekam: tombol besar + statistik langsung + peta saat merekam.
struct RecordPanel: View {
    @Environment(TripRecorder.self) private var recorder
    @Environment(AppModel.self) private var model
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)

    var body: some View {
        VStack(spacing: 14) {
            if recorder.isRecording {
                Map(position: $camera) {
                    UserAnnotation()
                    if recorder.livePoints.count > 1 {
                        MapPolyline(coordinates: recorder.livePoints.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) })
                            .stroke(Theme.glow, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    }
                }
                .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 18))

                HStack(spacing: 10) {
                    liveStat("Jarak", Fmt.tripDistance(recorder.liveDistanceKm))
                    liveStat("Kecepatan", Fmt.speed(recorder.liveSpeedKmh))
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        liveStat("Durasi", Fmt.duration(ctx.date.timeIntervalSince(recorder.startedAt ?? ctx.date)))
                    }
                }
            }
            Button {
                if recorder.isRecording { recorder.stopManual() } else { recorder.startManual() }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: recorder.isRecording ? "stop.fill" : "record.circle")
                        .font(.title2.weight(.bold))
                    Text(recorder.isRecording ? "Selesai & Simpan" : "Mulai Rekam")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(RoundedRectangle(cornerRadius: 18).fill(recorder.isRecording ? Color.red : Theme.accent))
                .foregroundStyle(.white)
            }
            if recorder.phase == .probing {
                Label("Lacak Otomatis sedang memastikan kamu berkendara…", systemImage: "location.magnifyingglass")
                    .font(.footnote).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(14)
        .card(radius: 24, tint: recorder.isRecording ? .red : nil)
    }

    private func liveStat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.caption).foregroundStyle(Theme.textSecondary)
            Text(value).font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.cardRaised))
    }
}

struct TripRow: View {
    var trip: TripSummary

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(Theme.glow.opacity(0.15))
                Image(systemName: trip.origin == .automatic ? "location.fill.viewfinder" : "scooter")
                    .foregroundStyle(Theme.glow)
            }
            .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 4) {
                Text(trip.title.isEmpty ? "Perjalanan" : trip.title).font(.headline).lineLimit(1)
                Text("\(Fmt.time(trip.startedAt))–\(Fmt.time(trip.endedAt)) · \(Fmt.duration(trip.durationSeconds))")
                    .font(.caption).foregroundStyle(Theme.textSecondary)
                if trip.confirmation == .pending {
                    Label("Menunggu konfirmasi", systemImage: "questionmark.circle.fill")
                        .font(.caption2.weight(.semibold)).foregroundStyle(Theme.color(for: .dueSoon))
                } else if trip.confirmation == .rejected {
                    Label("Bukan naik motor ini", systemImage: "xmark.circle")
                        .font(.caption2.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(Fmt.tripDistance(trip.distanceKm)).font(.headline).monospacedDigit()
                Text("maks \(Fmt.speed(trip.maxSpeedKmh))").font(.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(12)
        .card(radius: 18)
        .opacity(trip.confirmation == .rejected ? 0.55 : 1)
    }
}

/// Kartu "Tadi naik NMAX?" untuk perjalanan otomatis yang belum dijawab.
struct PendingTripsCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let vehicle = model.vehicle
        let pending = model.garage.pendingTrips(for: vehicle?.id)
        if let first = pending.first, let vehicle {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Tadi naik \(vehicle.vehicle.name)?", systemImage: "questionmark.bubble.fill")
                        .font(.headline)
                    Spacer()
                    if pending.count > 1 {
                        Text("+\(pending.count - 1) lagi").font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                    }
                }
                NavigationLink(value: first) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(first.title.isEmpty ? "Perjalanan" : first.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text("\(Fmt.dateLong(first.startedAt)), \(Fmt.time(first.startedAt))").font(.caption).foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        Text(Fmt.tripDistance(first.distanceKm)).font(.title3.weight(.bold)).monospacedDigit()
                    }
                    .foregroundStyle(.white)
                }
                HStack(spacing: 10) {
                    Button {
                        withAnimation { model.answer(trip: first.id, confirmed: false) }
                    } label: {
                        Text("Bukan").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.cardRaised))
                    }
                    Button {
                        withAnimation { model.answer(trip: first.id, confirmed: true) }
                    } label: {
                        Text("Ya, tambah \(Fmt.tripDistance(first.distanceKm))").font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity).padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: "#30D158")))
                            .foregroundStyle(.black)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
            }
            .padding(16)
            .card(radius: 22, tint: Theme.color(for: .dueSoon))
        }
    }
}

// MARK: - Detail perjalanan

struct TripDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var trip: TripSummary
    @State private var points: [TrackPoint] = []
    @State private var confirmDelete = false
    @State private var editingTitle = false
    @State private var title = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                TripMap(points: points)
                    .frame(height: 320)
                    .clipShape(RoundedRectangle(cornerRadius: 22))
                    .overlay(alignment: .bottomLeading) { SpeedLegend().padding(10) }

                HStack(spacing: 12) {
                    StatTile(title: "Jarak", value: Fmt.tripDistance(trip.distanceKm), icon: "point.topleft.down.to.point.bottomright.curvepath")
                    StatTile(title: "Durasi", value: Fmt.duration(trip.durationSeconds), icon: "clock")
                }
                HStack(spacing: 12) {
                    StatTile(title: "Kecepatan maks", value: Fmt.speed(trip.maxSpeedKmh), icon: "bolt.fill")
                    StatTile(title: "Rata-rata bergerak", value: Fmt.speed(trip.averageMovingSpeedKmh), icon: "speedometer")
                }
                VStack(alignment: .leading, spacing: 6) {
                    Label(trip.origin == .automatic ? "Direkam otomatis" : "Direkam manual",
                          systemImage: trip.origin == .automatic ? "location.fill.viewfinder" : "hand.tap")
                    Label(trip.addedToOdometer ? "Jarak sudah ditambahkan ke odometer" : "Tidak menambah odometer",
                          systemImage: "gauge.with.dots.needle.33percent")
                    Label("\(Fmt.dateLong(trip.startedAt)), \(Fmt.time(trip.startedAt))–\(Fmt.time(trip.endedAt))", systemImage: "calendar")
                }
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .card(radius: 18)

                if points.count > 3 { SpeedChart(points: points) }
            }
            .padding(18)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(trip.title.isEmpty ? "Perjalanan" : trip.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { title = trip.title; editingTitle = true } label: { Label("Ganti nama", systemImage: "pencil") }
                    if let current = model.garage.trips.first(where: { $0.id == trip.id }), current.confirmation != nil {
                        if current.confirmation != .confirmed {
                            Button { model.answer(trip: trip.id, confirmed: true) } label: { Label("Tandai naik motor ini", systemImage: "checkmark.circle") }
                        }
                        if current.confirmation != .rejected {
                            Button { model.answer(trip: trip.id, confirmed: false) } label: { Label("Tandai bukan motor ini", systemImage: "xmark.circle") }
                        }
                    }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Hapus", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .task { points = model.store.loadTripPoints(trip.id) }
        .alert("Nama perjalanan", isPresented: $editingTitle) {
            TextField("Nama", text: $title)
            Button("Simpan") {
                model.mutate { g in if let i = g.trips.firstIndex(where: { $0.id == trip.id }) { g.trips[i].title = title } }
            }
            Button("Batal", role: .cancel) {}
        }
        .confirmationDialog("Hapus perjalanan ini?", isPresented: $confirmDelete, titleVisibility: .visible) {
            if trip.addedToOdometer {
                Button("Hapus & kurangi odometer \(Fmt.tripDistance(trip.distanceKm))", role: .destructive) { delete(subtract: true) }
            }
            Button("Hapus saja", role: .destructive) { delete(subtract: false) }
        }
    }

    private func delete(subtract: Bool) {
        model.store.deleteTripPoints(trip.id)
        model.mutate { $0.removeTrip(trip.id, subtractFromOdometer: subtract) }
        dismiss()
    }
}

/// Peta rute dengan warna sesuai kecepatan (hijau pelan → merah kencang).
struct TripMap: View {
    var points: [TrackPoint]

    var body: some View {
        let segments = SpeedSegments.make(points)
        Map(initialPosition: region) {
            ForEach(segments.indices, id: \.self) { i in
                MapPolyline(coordinates: segments[i].coords)
                    .stroke(segments[i].color, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            if let first = points.first {
                Annotation("Mulai", coordinate: first.coordinate) {
                    Circle().fill(.green).frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 2))
                }
            }
            if let last = points.last {
                Annotation("Selesai", coordinate: last.coordinate) {
                    Image(systemName: "flag.checkered.circle.fill").font(.title2).foregroundStyle(.white, .black)
                }
            }
        }
        .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
        .id(points.count)
    }

    private var region: MapCameraPosition {
        guard !points.isEmpty else { return .automatic }
        let lats = points.map(\.latitude), lons = points.map(\.longitude)
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max(0.005, (lats.max()! - lats.min()!) * 1.4),
                                    longitudeDelta: max(0.005, (lons.max()! - lons.min()!) * 1.4))
        return .region(MKCoordinateRegion(center: center, span: span))
    }
}

enum SpeedSegments {
    struct Segment { var coords: [CLLocationCoordinate2D]; var color: Color }

    static func color(kmh: Double) -> Color { Theme.speedColor(kmh: kmh) }

    /// Gabungkan titik berurutan yang warnanya sama supaya jumlah garis di peta tetap sedikit.
    static func make(_ pts: [TrackPoint]) -> [Segment] {
        guard pts.count > 1 else { return [] }
        var out: [Segment] = []
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i]
            let dt = b.timestamp.timeIntervalSince(a.timestamp)
            let v = b.speed >= 0 ? b.speed * 3.6 : (dt > 0 ? Geo.distance(a, b) / dt * 3.6 : 0)
            let c = color(kmh: v)
            if var last = out.last, last.color == c {
                last.coords.append(b.coordinate)
                out[out.count - 1] = last
            } else {
                out.append(Segment(coords: [a.coordinate, b.coordinate], color: c))
            }
        }
        return out
    }
}

struct SpeedLegend: View {
    static let items: [(Double, String)] = [(10, "<20"), (30, "20–40"), (50, "40–60"), (70, ">60")]
    var body: some View {
        HStack(spacing: 8) {
            ForEach(Self.items.indices, id: \.self) { i in
                HStack(spacing: 4) {
                    Capsule().fill(SpeedSegments.color(kmh: Self.items[i].0)).frame(width: 14, height: 5)
                    Text(Self.items[i].1).font(.caption2)
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Capsule().fill(.ultraThinMaterial))
    }
}

struct SpeedChart: View {
    var points: [TrackPoint]

    var body: some View {
        let start = points.first?.timestamp ?? Date()
        let samples = stride(from: 0, to: points.count, by: max(1, points.count / 150)).map { i -> (Double, Double) in
            let p = points[i]
            return (p.timestamp.timeIntervalSince(start) / 60, max(0, p.speed) * 3.6)
        }
        VStack(alignment: .leading, spacing: 8) {
            Text("Kecepatan").font(.headline)
            Chart {
                ForEach(samples.indices, id: \.self) { i in
                    AreaMark(x: .value("Menit", samples[i].0), y: .value("km/j", samples[i].1))
                        .foregroundStyle(LinearGradient(colors: [Theme.glow.opacity(0.5), .clear], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Menit", samples[i].0), y: .value("km/j", samples[i].1))
                        .foregroundStyle(Theme.glow)
                }
            }
            .chartXAxisLabel("menit")
            .chartYAxisLabel("km/j")
            .frame(height: 160)
        }
        .padding(16)
        .card(radius: 18)
    }
}

struct MonthlyDistanceChart: View {
    var trips: [TripSummary]

    var body: some View {
        let cal = Calendar.current
        let months = (0..<6).compactMap { cal.date(byAdding: .month, value: -$0, to: Date()) }.reversed()
        let data: [(String, Double)] = months.map { m in
            let km = trips.filter { $0.countsAsRide && cal.isDate($0.startedAt, equalTo: m, toGranularity: .month) }.reduce(0) { $0 + $1.distanceKm }
            let f = DateFormatter()
            f.locale = Fmt.locale
            f.dateFormat = "MMM"
            return (f.string(from: m), km)
        }
        VStack(alignment: .leading, spacing: 8) {
            Text("Jarak per bulan (dari perjalanan terekam)").font(.headline)
            Chart {
                ForEach(data.indices, id: \.self) { i in
                    BarMark(x: .value("Bulan", data[i].0), y: .value("km", data[i].1))
                        .foregroundStyle(Theme.accent.gradient)
                        .cornerRadius(6)
                }
            }
            .frame(height: 170)
        }
        .padding(16)
        .card(radius: 18)
    }
}

extension TrackPoint {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

// MARK: - Penjelasan & sakelar Lacak Otomatis

struct AutoTrackSheet: View {
    @Environment(TripRecorder.self) private var recorder
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Lacak Otomatis", isOn: Binding(get: { recorder.autoEnabled }, set: { recorder.setAutoEnabled($0) }))
                } footer: {
                    Text("Perjalanan direkam sendiri saat kamu berkendara di atas ±15 km/j, lalu berhenti setelah diam 4 menit. Jaraknya otomatis menambah odometer.")
                }
                Section("Izin lokasi") {
                    HStack {
                        Text("Status")
                        Spacer()
                        Text(permissionText).foregroundStyle(recorder.hasAlwaysPermission ? .green : .orange)
                    }
                    if recorder.autoEnabled && !recorder.hasAlwaysPermission {
                        Text("Lacak Otomatis butuh izin lokasi \"Selalu\". Buka Pengaturan → CekMotor → Lokasi → Selalu, dan nyalakan Lokasi Akurat.")
                            .font(.footnote)
                        Button("Buka Pengaturan iPhone") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                }
                Section("Catatan") {
                    Text("• iPhone memakai mode hemat saat diam, jadi baterai aman.\n• Jangan tutup paksa aplikasi (diusap dari daftar aplikasi): iOS berhenti membangunkannya sampai CekMotor dibuka lagi. Tinggalkan saja di latar belakang; aplikasi yang ditutup sendiri oleh iOS tetap dibangunkan.\n• Perjalanan di bawah 300 m tidak disimpan.")
                        .font(.footnote)
                }
            }
            .navigationTitle("Lacak Otomatis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Selesai") { dismiss() } } }
        }
    }

    private var permissionText: String {
        switch recorder.authorization {
        case .authorizedAlways: return "Selalu"
        case .authorizedWhenInUse: return "Saat dipakai"
        case .denied, .restricted: return "Ditolak"
        case .notDetermined: return "Belum ditanya"
        @unknown default: return "?"
        }
    }
}
