import SwiftUI
import WidgetKit
import MotorCore

/// Pratinjau widget Perjalanan di dalam aplikasi (mode demo -CMWidgets), untuk screenshot.
/// Memakai tampilan dan pembuat peta yang sama persis dengan widget sungguhan.
struct WidgetGalleryView: View {
    @Environment(AppModel.self) private var model
    @State private var tiles: [Tile] = []

    struct Tile: Identifiable {
        let id: String
        let family: WidgetFamily
        let size: CGSize
        let entry: TripEntry
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ForEach(tiles) { tile in
                    TripWidgetView(entry: tile.entry, familyOverride: tile.family)
                        .frame(width: tile.size.width, height: tile.size.height)
                        .background(WidgetBackground(hex: tile.entry.snapshot?.colorHex ?? "#A8232B"))
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .frame(maxWidth: .infinity, alignment: tile.family == .systemSmall ? .leading : .center)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
        }
        .background(
            LinearGradient(colors: [Color(hex: "#2B1A3A"), Color(hex: "#0E1A2E")], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
        .task { await build() }
    }

    private func build() async {
        guard let record = model.garage.selectedVehicle else { return }
        let store = model.store
        let snap = WidgetSnapshot.make(from: record, pendingTrips: model.garage.trips,
                                       routeFor: { store.loadTripPoints($0) })
        guard let pending = snap.featuredTrip else { return }
        var answered = snap
        answered.applyAnswer(tripID: pending.id, confirmed: true)

        let large = CGSize(width: 364, height: 382), medium = CGSize(width: 364, height: 170), small = CGSize(width: 170, height: 170)
        let ids = snap.pagedTrips.map(\.id.uuidString)
        var out: [Tile] = []

        if DemoMode.widgetGalleryLive {
            // Contoh "sedang berkendara": separuh jejak perjalanan contoh, mulai 18 menit lalu.
            let full = pending.route
            let half = Array(full.prefix(max(2, full.count * 3 / 5)))
            let live = LiveTripState(startedAt: Date().addingTimeInterval(-18 * 60), isAutomatic: true,
                                     distanceKm: pending.distanceKm * 0.6, maxSpeedKmh: pending.maxSpeedKmh,
                                     speedKmh: 34, updatedAt: Date().addingTimeInterval(-70), route: half)
            let liveIDs = ["live"] + ids
            for (id, family, size) in [("live-large", WidgetFamily.systemLarge, large),
                                       ("live-medium", .systemMedium, medium),
                                       ("live-small", .systemSmall, small)] {
                let page = TripPage.live(live)
                let map = await RouteMapRenderer.map(id: "gallery-" + page.mapID, route: live.route,
                                                     size: MapLayout.mapSize(family, size),
                                                     topReserve: MapLayout.topReserve(family))
                out.append(Tile(id: id, family: family, size: size,
                                entry: TripEntry(date: Date(), snapshot: snap, page: page, map: map, isPlaceholder: false,
                                                 pageIDs: liveIDs, pageIndex: 0)))
            }
            tiles = out
            return
        }

        let specs: [(String, WidgetFamily, CGSize, WidgetSnapshot)] = [
            ("large", .systemLarge, large, snap),
            ("medium", .systemMedium, medium, snap),
            ("small", .systemSmall, small, snap),
            ("medium-done", .systemMedium, medium, answered),
        ]
        for (id, family, size, s) in specs {
            guard let card = s.featuredTrip else { continue }
            let map = await RouteMapRenderer.map(for: card, size: MapLayout.mapSize(family, size),
                                                 topReserve: MapLayout.topReserve(family))
            let pageIDs = s.pagedTrips.map(\.id.uuidString)
            out.append(Tile(id: id, family: family, size: size,
                            entry: TripEntry(date: Date(), snapshot: s, page: .trip(card), map: map, isPlaceholder: false,
                                             pageIDs: pageIDs, pageIndex: pageIDs.firstIndex(of: card.id.uuidString) ?? 0)))
        }
        tiles = out
    }
}
