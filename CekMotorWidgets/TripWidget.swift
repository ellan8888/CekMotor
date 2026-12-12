import WidgetKit
import SwiftUI
import MapKit
import MotorCore

// MARK: - Widget "Perjalanan"
// Halaman: [sedang berkendara] → perjalanan yang menunggu jawaban → 5 perjalanan terakhir (tombol ‹ ›).

struct TripWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.trip, provider: TripProvider()) { entry in
            TripWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetBackground(hex: entry.snapshot?.colorHex ?? "#A8232B") }
                .widgetURL(entry.url)
        }
        .configurationDisplayName("Perjalanan")
        .description("Perjalanan yang sedang berjalan dan yang terakhir, lengkap dengan jejak di peta. Jawab \"Tadi naik motor?\" langsung dari sini.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

// MARK: - Data

/// Peta yang sudah jadi: gambar (kalau berhasil diunduh) + posisi titik jejak (0...1) di atasnya.
struct RouteMap {
    var image: UIImage?
    /// Rasio lebar/tinggi bidang peta tempat `points` dihitung.
    var aspect: CGFloat
    var points: [CGPoint]
    var speeds: [Double]
}

/// Isi satu halaman widget Perjalanan.
enum TripPage {
    case live(LiveTripState)
    case trip(WidgetSnapshot.TripCard)

    var route: [WidgetSnapshot.RoutePoint] {
        switch self {
        case .live(let l): return l.route
        case .trip(let c): return c.route
        }
    }

    /// Kunci berkas peta (per perjalanan; untuk yang berjalan, per waktu mulai).
    var mapID: String {
        switch self {
        case .live(let l): return "live-\(Int(l.startedAt.timeIntervalSince1970))"
        case .trip(let c): return c.id.uuidString
        }
    }
}

struct TripEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    let page: TripPage?
    let map: RouteMap?
    let isPlaceholder: Bool
    /// Urutan halaman (untuk tombol ‹ ›) dan halaman aktif.
    var pageIDs: [String] = []
    var pageIndex: Int = 0
    var relevance: TimelineEntryRelevance? = nil

    init(date: Date, snapshot: WidgetSnapshot?, page: TripPage?, map: RouteMap?, isPlaceholder: Bool,
         pageIDs: [String] = [], pageIndex: Int = 0, relevance: TimelineEntryRelevance? = nil) {
        self.date = date
        self.snapshot = snapshot
        self.page = page
        self.map = map
        self.isPlaceholder = isPlaceholder
        self.pageIDs = pageIDs
        self.pageIndex = pageIndex
        self.relevance = relevance
    }

    init(date: Date, snapshot: WidgetSnapshot?, card: WidgetSnapshot.TripCard?, map: RouteMap?, isPlaceholder: Bool) {
        self.init(date: date, snapshot: snapshot, page: card.map { .trip($0) }, map: map, isPlaceholder: isPlaceholder)
    }

    var card: WidgetSnapshot.TripCard? {
        if case .trip(let c) = page { return c }
        return nil
    }

    var live: LiveTripState? {
        if case .live(let l) = page { return l }
        return nil
    }

    var url: URL {
        if let card { return URL(string: "cekmotor://perjalanan/\(card.id.uuidString)")! }
        return URL(string: live != nil ? "cekmotor://berkendara" : "cekmotor://perjalanan")!
    }
}

struct TripProvider: TimelineProvider {
    func placeholder(in context: Context) -> TripEntry {
        let card = Self.sampleCard
        return TripEntry(date: Date(), snapshot: .placeholder, page: .trip(card),
                         map: RouteMapRenderer.fallback(for: card.route, size: MapLayout.mapSize(context.family, context.displaySize),
                                                        topReserve: MapLayout.topReserve(context.family)),
                         isPlaceholder: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (TripEntry) -> Void) {
        if context.isPreview, loadSnapshot()?.featuredTrip == nil {
            completion(placeholder(in: context))
            return
        }
        Task { completion(await makeEntry(context)) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TripEntry>) -> Void) {
        Task {
            let entry = await makeEntry(context)
            let next: Date
            if entry.live != nil {
                // Sedang berkendara: aplikasi mengirim pembaruan; ini cadangan kalau pembaruannya tertahan iOS.
                next = Date().addingTimeInterval(5 * 60)
            } else if entry.page != nil && entry.map?.image == nil {
                next = Date().addingTimeInterval(30 * 60)   // peta gagal diunduh (offline) → coba lagi
            } else if entry.pageIndex != 0 {
                next = Date().addingTimeInterval(WidgetPageStore.timeout + 60) // kembali ke halaman utama
            } else {
                next = Date().addingTimeInterval(6 * 3600)
            }
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }

    private func makeEntry(_ context: Context) async -> TripEntry {
        let dir = AppGroup.dataDirectory
        let snap = loadSnapshot()
        let live = AppGroup.isShared ? LiveTripState.load(from: dir) : nil

        var pages: [TripPage] = []
        var ids: [String] = []
        if let live {
            pages.append(.live(live))
            ids.append("live")
        }
        for c in snap?.pagedTrips ?? [] {
            pages.append(.trip(c))
            ids.append(c.id.uuidString)
        }
        let index = WidgetPageStore.load(from: dir).index(for: WidgetKinds.trip, ids: ids)
        let page = pages.isEmpty ? nil : pages[index]

        var map: RouteMap?
        if let page, page.route.count > 1 {
            let size = MapLayout.mapSize(context.family, context.displaySize)
            map = await RouteMapRenderer.map(id: page.mapID, route: page.route, size: size,
                                             topReserve: MapLayout.topReserve(context.family))
        }
        RouteMapRenderer.prune(keeping: Set(pages.map(\.mapID)))
        return TripEntry(date: Date(), snapshot: snap, page: page, map: map, isPlaceholder: false,
                         pageIDs: ids, pageIndex: index, relevance: Self.relevance(live: live, snap: snap))
    }

    /// Smart Stack: widget ini naik ke atas tumpukan saat sedang berkendara atau ada yang perlu dijawab.
    static func relevance(live: LiveTripState?, snap: WidgetSnapshot?) -> TimelineEntryRelevance {
        if live != nil { return TimelineEntryRelevance(score: 100, duration: 10 * 60) }
        if (snap?.pendingTripCount ?? 0) > 0 { return TimelineEntryRelevance(score: 80, duration: 6 * 3600) }
        if let last = snap?.featuredTrip, Date().timeIntervalSince(last.endedAt) < 2 * 3600 {
            return TimelineEntryRelevance(score: 20, duration: 2 * 3600)
        }
        return TimelineEntryRelevance(score: 1)
    }

    private func loadSnapshot() -> WidgetSnapshot? {
        guard AppGroup.isShared,
              let data = try? Data(contentsOf: AppGroup.widgetSnapshotURL) else { return nil }
        return try? CoderFactory.decoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Jejak contoh untuk galeri widget.
    static let sampleCard: WidgetSnapshot.TripCard = {
        let route = (0..<60).map { i -> WidgetSnapshot.RoutePoint in
            let t = Double(i) / 59
            return .init(lat: 3.56 + t * 0.03 + sin(t * 7) * 0.004, lon: 98.62 + t * 0.045 + cos(t * 5) * 0.003,
                         kmh: 25 + 30 * sin(t * .pi))
        }
        return .init(id: UUID(), title: "Perjalanan pagi", startedAt: Date().addingTimeInterval(-1800),
                     endedAt: Date().addingTimeInterval(-300), distanceKm: 8.4, movingSeconds: 1260,
                     maxSpeedKmh: 62, isPending: true, route: route)
    }()
}

// MARK: - Tata letak

enum MapLayout {
    static let pad: CGFloat = 14
    /// Widget kecil: peta di bagian atas, angka & tombol di bawahnya (tidak menimpa logo Peta).
    static let smallMapFraction: CGFloat = 0.56

    /// Bagian atas peta yang tertutup judul (jejak digeser ke bawahnya).
    static func topReserve(_ family: WidgetFamily) -> CGFloat {
        switch family {
        case .systemSmall: return 0.32
        case .systemMedium: return 0.22   // tombol ‹ › di pojok kanan atas peta
        default: return 0
        }
    }

    /// Ukuran bidang peta per ukuran widget (dipakai saat membuat gambar peta).
    static func mapSize(_ family: WidgetFamily, _ display: CGSize) -> CGSize {
        let d = CGSize(width: max(display.width, 100), height: max(display.height, 100))
        switch family {
        case .systemMedium: return CGSize(width: d.width * 0.47, height: d.height)
        case .systemLarge: return CGSize(width: d.width - pad * 2, height: d.height * 0.5)
        default: return CGSize(width: d.width, height: (d.height * smallMapFraction).rounded())
        }
    }
}

// MARK: - Pembuat gambar peta (MKMapSnapshotter) + cache di App Group

enum RouteMapRenderer {
    private static var cacheDir: URL {
        let dir = AppGroup.dataDirectory.appendingPathComponent("widget-maps", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private struct CachedPoints: Codable { var aspect: Double; var xs: [Double]; var ys: [Double] }

    static func map(for card: WidgetSnapshot.TripCard, size: CGSize, topReserve: CGFloat = 0) async -> RouteMap {
        await map(id: card.id.uuidString, route: card.route, size: size, topReserve: topReserve)
    }

    /// - id: kunci berkas (ID perjalanan, atau "live-…" untuk yang sedang berjalan).
    static func map(id: String, route: [WidgetSnapshot.RoutePoint], size: CGSize, topReserve: CGFloat = 0) async -> RouteMap {
        let key = "\(id)-\(Int(size.width))x\(Int(size.height))-\(route.count)-t\(Int(topReserve * 100))"
        let png = cacheDir.appendingPathComponent(key + ".png")
        let json = cacheDir.appendingPathComponent(key + ".json")
        let speeds = route.map(\.kmh)

        if let image = UIImage(contentsOfFile: png.path),
           let data = try? Data(contentsOf: json),
           let cached = try? JSONDecoder().decode(CachedPoints.self, from: data) {
            let pts = zip(cached.xs, cached.ys).map { CGPoint(x: $0, y: $1) }
            return RouteMap(image: image, aspect: CGFloat(cached.aspect), points: pts, speeds: speeds)
        }

        let frame = RouteFrame(route: route, aspect: size.width / size.height, topReserve: topReserve)
        guard let shot = await snapshot(frame.rect, size: size) else {
            return RouteMap(image: nil, aspect: size.width / size.height, points: frame.normalized, speeds: speeds)
        }
        let pts = route.map { p -> CGPoint in
            let pt = shot.point(for: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon))
            return CGPoint(x: pt.x / size.width, y: pt.y / size.height)
        }
        if let data = shot.image.pngData() {
            removeVersions(of: id, sameSize: size)
            try? data.write(to: png, options: .atomic)
            let cached = CachedPoints(aspect: size.width / size.height, xs: pts.map { Double($0.x) }, ys: pts.map { Double($0.y) })
            try? JSONEncoder().encode(cached).write(to: json, options: .atomic)
        }
        return RouteMap(image: shot.image, aspect: size.width / size.height, points: pts, speeds: speeds)
    }

    /// Tanpa gambar peta (galeri widget / offline): jejak di atas latar kisi.
    static func fallback(for route: [WidgetSnapshot.RoutePoint], size: CGSize, topReserve: CGFloat = 0) -> RouteMap {
        let frame = RouteFrame(route: route, aspect: size.width / size.height, topReserve: topReserve)
        return RouteMap(image: nil, aspect: size.width / size.height, points: frame.normalized, speeds: route.map(\.kmh))
    }

    /// Hapus peta perjalanan yang sudah tidak ada di widget.
    static func prune(keeping ids: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil)) ?? []
        for f in files where !ids.contains(where: { f.lastPathComponent.hasPrefix($0 + "-") }) {
            try? FileManager.default.removeItem(at: f)
        }
    }

    /// Versi lama peta yang sama (mis. jejak yang terus bertambah saat berkendara) dibuang.
    private static func removeVersions(of id: String, sameSize size: CGSize) {
        let prefix = "\(id)-\(Int(size.width))x\(Int(size.height))-"
        let files = (try? FileManager.default.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil)) ?? []
        for f in files where f.lastPathComponent.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: f)
        }
    }

    private static func snapshot(_ rect: MKMapRect, size: CGSize) async -> MKMapSnapshotter.Snapshot? {
        let options = MKMapSnapshotter.Options()
        options.mapRect = rect
        options.size = size
        options.scale = 2
        options.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        options.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        options.pointOfInterestFilter = .excludingAll
        let snapshotter = MKMapSnapshotter(options: options)

        return await withTaskGroup(of: MKMapSnapshotter.Snapshot?.self) { group in
            group.addTask { try? await snapshotter.start() }
            group.addTask {
                try? await Task.sleep(nanoseconds: 9_000_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            snapshotter.cancel()
            group.cancelAll()
            return first
        }
    }
}

/// Bingkai peta di sekitar jejak, dengan rasio sama dengan bidang widget.
struct RouteFrame {
    let rect: MKMapRect
    let normalized: [CGPoint]

    /// - topReserve: bagian atas bingkai (0...0.6) yang dibiarkan kosong, mis. tertutup judul.
    init(route: [WidgetSnapshot.RoutePoint], aspect: CGFloat, topReserve: CGFloat = 0) {
        let mps = route.map { MKMapPoint(CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon)) }
        var minX = mps.map(\.x).min() ?? 0, maxX = mps.map(\.x).max() ?? 0
        var minY = mps.map(\.y).min() ?? 0, maxY = mps.map(\.y).max() ?? 0
        // Minimal ±500 m supaya perjalanan pendek tidak terlalu diperbesar.
        let lat = route.first?.lat ?? 0
        let minSpan = 500 * MKMapPointsPerMeterAtLatitude(lat)
        var w = max(maxX - minX, minSpan), h = max(maxY - minY, minSpan)
        let cx = (minX + maxX) / 2
        var cy = (minY + maxY) / 2
        w *= 1.35; h *= 1.35 // ruang di tepi untuk titik awal/akhir
        // Ruang kosong di atas: bingkai diperbesar ke atas, jejak tetap di bagian bawahnya.
        let reserve = Double(min(max(topReserve, 0), 0.6))
        if reserve > 0 {
            let total = h / (1 - reserve)
            cy -= (total - h) / 2
            h = total
        }
        let a = Double(aspect)
        if w / h < a { w = h * a } else { h = w / a }
        minX = cx - w / 2; maxX = cx + w / 2; minY = cy - h / 2; maxY = cy + h / 2
        rect = MKMapRect(x: minX, y: minY, width: w, height: h)
        normalized = mps.map { CGPoint(x: ($0.x - minX) / w, y: ($0.y - minY) / h) }
    }
}

// MARK: - Tampilan

struct TripWidgetView: View {
    @Environment(\.widgetFamily) private var envFamily
    var entry: TripEntry
    /// Untuk pratinjau di aplikasi (environment widgetFamily tidak bisa diisi di luar widget).
    var familyOverride: WidgetFamily? = nil

    private var family: WidgetFamily { familyOverride ?? envFamily }

    var body: some View {
        Group {
            if let live = entry.live {
                switch family {
                case .systemMedium: liveMedium(live)
                case .systemLarge: liveLarge(live)
                default: liveSmall(live)
                }
            } else if let card = entry.card {
                switch family {
                case .systemMedium: medium(card)
                case .systemLarge: large(card)
                default: small(card)
                }
            } else {
                empty
            }
        }
        .foregroundStyle(.white)
    }

    private var vehicleName: String { entry.snapshot?.vehicleName ?? "motor" }
    private var morePending: Int { max(0, (entry.snapshot?.pendingTripCount ?? 1) - 1) }
    private var hasPages: Bool { entry.pageIDs.count > 1 }

    private var pager: some View {
        PagerControl(kind: WidgetKinds.trip, ids: entry.pageIDs, index: entry.pageIndex)
    }

    // MARK: Perjalanan (selesai / menunggu jawaban)

    // Besar: info di atas, peta di bawah, tombol paling bawah.
    private func large(_ card: WidgetSnapshot.TripCard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                header(card)
                if hasPages { pager }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(card.title.isEmpty ? "Perjalanan" : card.title)
                    .font(.headline).lineLimit(1)
                Spacer(minLength: 4)
                Text(dayLabel(card.startedAt)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            stats(card)
            mapView(card.route)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.stroke))
            if card.isPending { answerRow(card, compact: false) }
        }
        .padding(MapLayout.pad)
    }

    // Sedang: info + tombol di kiri, peta di kanan (tombol ‹ › di pojok peta).
    private func medium(_ card: WidgetSnapshot.TripCard) -> some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    header(card, short: true)
                    distance(card.distanceKm, size: 26)
                    Text("\(Fmt.duration(card.movingSeconds)) · maks \(Fmt.speed(card.maxSpeedKmh))")
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    if card.isPending {
                        answerRow(card, compact: true)
                    } else {
                        Text(dayLabel(card.startedAt)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .padding(MapLayout.pad)
                .frame(maxWidth: .infinity, alignment: .leading)
                mediumMap(card.route, width: MapLayout.mapSize(.systemMedium, geo.size).width, height: geo.size.height)
            }
        }
    }

    // Kecil: peta di atas (judul di atasnya), angka & tombol di bawah.
    private func small(_ card: WidgetSnapshot.TripCard) -> some View {
        smallFrame(route: card.route, live: false) {
            header(card, short: true)
        } bottom: {
            distance(card.distanceKm, size: 20)
            if card.isPending {
                answerRow(card, compact: true)
            } else {
                Text(dayLabel(card.startedAt)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    // MARK: Sedang berkendara

    private func liveLarge(_ live: LiveTripState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                liveHeader(live)
                if hasPages { pager }
            }
            Text("\(live.isAutomatic ? "Lacak Otomatis" : "Rekam manual") · mulai \(Fmt.time(live.startedAt))")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            HStack(alignment: .bottom, spacing: 0) {
                distance(live.distanceKm, size: 30).frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Durasi").font(.caption2).foregroundStyle(.secondary)
                    timer(live).font(.caption.weight(.semibold))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                stat("Maks", Fmt.speed(live.maxSpeedKmh))
            }
            mapView(live.route, live: true)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.stroke))
            HStack(spacing: 10) {
                Text("Diperbarui \(Fmt.time(live.updatedAt))")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                finishButton(compact: false)
            }
        }
        .padding(MapLayout.pad)
    }

    private func liveMedium(_ live: LiveTripState) -> some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    liveHeader(live, short: true)
                    distance(live.distanceKm, size: 26)
                    HStack(spacing: 4) {
                        timer(live)
                        Text("· maks \(Fmt.speed(live.maxSpeedKmh))").lineLimit(1)
                    }
                    .font(.caption2).foregroundStyle(.secondary).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    finishButton(compact: true)
                }
                .padding(MapLayout.pad)
                .frame(maxWidth: .infinity, alignment: .leading)
                mediumMap(live.route, live: true, width: MapLayout.mapSize(.systemMedium, geo.size).width, height: geo.size.height)
            }
        }
    }

    private func liveSmall(_ live: LiveTripState) -> some View {
        smallFrame(route: live.route, live: true) {
            liveHeader(live, short: true)
        } bottom: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                distance(live.distanceKm, size: 20)
                timer(live).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            finishButton(compact: true)
        }
    }

    private func liveHeader(_ live: LiveTripState, short: Bool = false) -> some View {
        HStack(spacing: 6) {
            Circle().fill(Color(hex: "#FF453A")).frame(width: 8, height: 8)
                .overlay(Circle().stroke(Color(hex: "#FF453A").opacity(0.35), lineWidth: 4))
            Text(short ? "Berkendara" : "Sedang berkendara")
                .font(.caption.weight(.bold)).lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    /// Penghitung waktu dihitung iOS sendiri, jadi tetap berjalan per detik tanpa pembaruan widget.
    private func timer(_ live: LiveTripState) -> some View {
        HStack(spacing: 3) {
            Image(systemName: "stopwatch")
            Text(live.startedAt, style: .timer).monospacedDigit().lineLimit(1)
        }
    }

    private func finishButton(compact: Bool) -> some View {
        Button(intent: FinishTripIntent()) {
            Label("Selesai", systemImage: "stop.fill")
                .font(.caption.weight(.bold)).lineLimit(1)
                .frame(maxWidth: compact ? .infinity : nil)
                .padding(.horizontal, compact ? 0 : 22)
                .padding(.vertical, compact ? 7 : 10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: "#FF453A")))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    // MARK: Kosong

    private var empty: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "map").font(.title3).foregroundStyle(Theme.glow)
            Text("Belum ada perjalanan").font(.subheadline.weight(.bold))
            Text("Nyalakan Lacak Otomatis atau ketuk Rekam di aplikasi.")
                .font(.caption2).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Link(destination: URL(string: "cekmotor://rekam")!) {
                Label("Rekam", systemImage: "record.circle")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(Theme.accent))
            }
        }
        .padding(MapLayout.pad)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Bagian bersama

    private func mediumMap(_ route: [WidgetSnapshot.RoutePoint], live: Bool = false, width: CGFloat, height: CGFloat) -> some View {
        mapView(route, live: live)
            .frame(width: width, height: height)
            .overlay(alignment: .leading) {
                LinearGradient(stops: [.init(color: Color(hex: "#0C0C0F"), location: 0),
                                       .init(color: Color(hex: "#0C0C0F").opacity(0.6), location: 0.35),
                                       .init(color: .clear, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: 44)
            }
            .overlay(alignment: .topTrailing) {
                if hasPages {
                    pager
                        .padding(4)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .padding(8)
                }
            }
    }

    private func smallFrame<Top: View, Bottom: View>(route: [WidgetSnapshot.RoutePoint], live: Bool,
                                                     @ViewBuilder top: () -> Top,
                                                     @ViewBuilder bottom: () -> Bottom) -> some View {
        // Dibuat di luar GeometryReader (penutupnya escaping).
        let topView = top()
        let bottomView = bottom()
        return GeometryReader { geo in
            VStack(alignment: .leading, spacing: 0) {
                mapView(route, live: live)
                    .frame(height: MapLayout.mapSize(.systemSmall, geo.size).height)
                    .overlay(alignment: .top) {
                        LinearGradient(colors: [Color.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: 40)
                    }
                    .overlay(alignment: .topLeading) {
                        topView.padding(.horizontal, 11).padding(.top, 10)
                    }
                VStack(alignment: .leading, spacing: 5) {
                    bottomView
                }
                .padding(.horizontal, 11)
                .padding(.bottom, 10)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
    }

    private func header(_ card: WidgetSnapshot.TripCard, short: Bool = false) -> some View {
        HStack(spacing: 5) {
            Image(systemName: card.isPending ? "questionmark.bubble.fill" : "checkmark.seal.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(card.isPending ? Theme.glow : Color(hex: "#30D158"))
            Text(card.isPending ? "Tadi naik \(vehicleName)?" : (short ? "Tercatat" : "Perjalanan tercatat"))
                .font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 4)
            // Jumlah lain yang menunggu (kalau tidak ada tombol halaman yang sudah menunjukkan urutan).
            if card.isPending && morePending > 0 && !hasPages {
                Text("+\(morePending)")
                    .font(.caption2.weight(.heavy))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(Color.white.opacity(0.16)))
            }
        }
    }

    private func distance(_ km: Double, size: CGFloat) -> some View {
        Text(Fmt.tripDistance(km))
            .font(.system(size: size, weight: .bold, design: .rounded))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
    }

    private func stats(_ card: WidgetSnapshot.TripCard) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            distance(card.distanceKm, size: 30)
                .frame(maxWidth: .infinity, alignment: .leading)
            stat("Durasi", Fmt.duration(card.movingSeconds))
            stat("Rata-rata", Fmt.speed(card.averageSpeedKmh))
            stat("Maks", Fmt.speed(card.maxSpeedKmh))
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func answerRow(_ card: WidgetSnapshot.TripCard, compact: Bool) -> some View {
        HStack(spacing: 6) {
            answerButton(card, confirmed: false, compact: compact)
            answerButton(card, confirmed: true, compact: compact)
        }
    }

    private func answerButton(_ card: WidgetSnapshot.TripCard, confirmed: Bool, compact: Bool) -> some View {
        Button(intent: ConfirmTripIntent(tripID: card.id, confirmed: confirmed)) {
            Text(confirmed ? (compact ? "Ya" : "Ya, naik \(vehicleName)") : "Bukan")
                .font(.caption.weight(.bold)).lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, compact ? 7 : 10)
                .background(RoundedRectangle(cornerRadius: 10).fill(confirmed ? Color(hex: "#30D158") : Color.white.opacity(0.14)))
                .foregroundStyle(confirmed ? Color.black : Color.white)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func mapView(_ route: [WidgetSnapshot.RoutePoint], live: Bool = false) -> some View {
        if let map = entry.map {
            RouteMapView(map: map, live: live)
        } else {
            RouteMapView(map: RouteMapRenderer.fallback(for: route, size: CGSize(width: 300, height: 200),
                                                        topReserve: MapLayout.topReserve(family)),
                         live: live)
        }
    }

    private func dayLabel(_ d: Date) -> String {
        let cal = Calendar.current
        let day = cal.isDateInToday(d) ? "Hari ini" : cal.isDateInYesterday(d) ? "Kemarin" : Fmt.date(d)
        return "\(day) · \(Fmt.time(d))"
    }
}


/// Gambar peta + jejak berwarna menurut kecepatan. Gambar diisi penuh (crop),
/// titik jejak ikut ditransformasi dengan skala yang sama supaya tetap pas di jalannya.
struct RouteMapView: View {
    let map: RouteMap
    /// Perjalanan yang sedang berjalan: titik akhir = posisi terakhir (biru), bukan garis finis.
    var live: Bool = false

    var body: some View {
        GeometryReader { geo in
            let box = geo.size
            // Bidang peta "virtual" berukuran aspect, diskalakan memenuhi kotak (seperti scaledToFill).
            let base = CGSize(width: map.aspect, height: 1)
            let scale = max(box.width / base.width, box.height / base.height)
            let drawn = CGSize(width: base.width * scale, height: base.height * scale)
            let origin = CGPoint(x: (box.width - drawn.width) / 2, y: (box.height - drawn.height) / 2)
            let pts = map.points.map { CGPoint(x: origin.x + $0.x * drawn.width, y: origin.y + $0.y * drawn.height) }

            ZStack {
                if let image = map.image {
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: drawn.width, height: drawn.height)
                        .position(x: box.width / 2, y: box.height / 2)
                } else {
                    GridBackground()
                }
                Canvas { ctx, _ in
                    guard pts.count > 1 else { return }
                    var outline = Path()
                    outline.addLines(pts)
                    ctx.stroke(outline, with: .color(.black.opacity(0.55)),
                               style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                    // Potongan berwarna (gabungkan titik berurutan yang warnanya sama).
                    var start = 0
                    for i in 1..<pts.count {
                        let c = Theme.speedColor(kmh: map.speeds[safe: i] ?? 0)
                        let next = i + 1 < pts.count ? Theme.speedColor(kmh: map.speeds[safe: i + 1] ?? 0) : nil
                        if next != c {
                            var seg = Path()
                            seg.addLines(Array(pts[start...i]))
                            ctx.stroke(seg, with: .color(c), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                            start = i
                        }
                    }
                    dot(&ctx, at: pts[0], fill: Color(hex: "#30D158"))
                    dot(&ctx, at: pts[pts.count - 1], fill: live ? Color(hex: "#0A84FF") : Color(hex: "#FF453A"))
                }
            }
            .frame(width: box.width, height: box.height)
            .clipped()
        }
    }

    private func dot(_ ctx: inout GraphicsContext, at p: CGPoint, fill: Color) {
        let r: CGFloat = 5.5
        let outer = Path(ellipseIn: CGRect(x: p.x - r - 2, y: p.y - r - 2, width: (r + 2) * 2, height: (r + 2) * 2))
        ctx.fill(outer, with: .color(.white))
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(fill))
    }
}

/// Latar pengganti peta (offline/galeri): kisi tipis seperti peta gelap.
struct GridBackground: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: "#15171C")))
            var grid = Path()
            let step: CGFloat = 22
            var x: CGFloat = 0
            while x < size.width { grid.move(to: .init(x: x, y: 0)); grid.addLine(to: .init(x: x, y: size.height)); x += step }
            var y: CGFloat = 0
            while y < size.height { grid.move(to: .init(x: 0, y: y)); grid.addLine(to: .init(x: size.width, y: y)); y += step }
            ctx.stroke(grid, with: .color(.white.opacity(0.05)), lineWidth: 1)
        }
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
