import WidgetKit
import SwiftUI
import ActivityKit
import MotorCore

@main
struct CekMotorWidgetBundle: WidgetBundle {
    var body: some Widget {
        StatusWidget()
        TripWidget()
        TripLiveActivity()
    }
}

// MARK: - Data widget

struct StatusEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let isPlaceholder: Bool
}

struct StatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> StatusEntry {
        StatusEntry(date: Date(), snapshot: .placeholder, isPlaceholder: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (StatusEntry) -> Void) {
        completion(load() ?? placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StatusEntry>) -> Void) {
        let entry = load() ?? StatusEntry(date: Date(), snapshot: .placeholder, isPlaceholder: true)
        // Perbarui tiap 6 jam (estimasi berbasis waktu ikut bergeser); aplikasi juga memicu reload saat data berubah.
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(6 * 3600))))
    }

    private func load() -> StatusEntry? {
        guard AppGroup.isShared,
              let data = try? Data(contentsOf: AppGroup.widgetSnapshotURL),
              let snap = try? CoderFactory.decoder().decode(WidgetSnapshot.self, from: data) else { return nil }
        return StatusEntry(date: Date(), snapshot: snap, isPlaceholder: false)
    }
}

// MARK: - Widget status komponen

struct StatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CekMotorStatus", provider: StatusProvider()) { entry in
            StatusWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetBackground(hex: entry.snapshot.colorHex) }
                .widgetURL(URL(string: "cekmotor://komponen"))
        }
        .configurationDisplayName("Status Motor")
        .description("Odometer dan komponen yang perlu dicek.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct WidgetBackground: View {
    var hex: String
    var body: some View {
        ZStack {
            Color(hex: "#0C0C0F")
            RadialGradient(colors: [Theme.glow.opacity(0.35), .clear], center: .topTrailing, startRadius: 5, endRadius: 180)
        }
    }
}

struct StatusWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: StatusEntry

    private var snap: WidgetSnapshot { entry.snapshot }

    var body: some View {
        if let pending = snap.pendingTrips?.first, !entry.isPlaceholder,
           family == .systemSmall || family == .systemMedium || family == .accessoryRectangular {
            ConfirmTripWidgetView(snap: snap, trip: pending, family: family)
        } else {
            statusBody
        }
    }

    @ViewBuilder
    private var statusBody: some View {
        switch family {
        case .systemSmall: small
        case .systemMedium: medium
        case .accessoryRectangular: rectangular
        case .accessoryCircular: circular
        case .accessoryInline: inline
        default: small
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "scooter").font(.caption.weight(.bold)).foregroundStyle(Theme.glow)
            Text(snap.vehicleName).font(.caption.weight(.bold)).lineLimit(1)
            Spacer(minLength: 0)
            if snap.attentionCount > 0 {
                Text("\(snap.attentionCount)")
                    .font(.caption2.weight(.heavy))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(Theme.color(for: .dueSoon)))
                    .foregroundStyle(.black)
            }
        }
    }

    private var odometer: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(Fmt.int(snap.odometerKm)).font(.system(size: 24, weight: .bold, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
            Text("km").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            odometer
            Spacer(minLength: 0)
            if let top = snap.items.first {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        ComponentGlyph(key: top.key ?? "", color: Theme.color(for: top.status), fallbackSymbol: top.icon)
                            .frame(width: 16, height: 16)
                        Text(top.name).font(.caption.weight(.semibold)).lineLimit(1)
                    }
                    LifeBar(fraction: top.lifeFraction, status: top.status)
                    Text(top.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .foregroundStyle(.white)
    }

    private var medium: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                header
                odometer
                Spacer(minLength: 0)
                Link(destination: URL(string: "cekmotor://rekam")!) {
                    Label("Rekam", systemImage: "record.circle")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Capsule().fill(Theme.accent))
                }
            }
            .frame(maxWidth: 120, alignment: .leading)
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(snap.items.prefix(3).enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            ComponentGlyph(key: item.key ?? "", color: Theme.color(for: item.status), fallbackSymbol: item.icon)
                                .frame(width: 14, height: 14)
                            Text(item.name).font(.caption.weight(.semibold)).lineLimit(1)
                            Spacer(minLength: 0)
                            Text(item.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        LifeBar(fraction: item.lifeFraction, status: item.status)
                    }
                }
            }
        }
        .foregroundStyle(.white)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(snap.vehicleName) · \(Fmt.km(snap.odometerKm))").font(.caption.weight(.bold)).lineLimit(1)
            if let top = snap.items.first {
                Text("\(top.name): \(top.detail)").font(.caption2).lineLimit(1)
                ProgressView(value: max(0, min(1, top.lifeFraction ?? 0)))
            }
        }
    }

    private var circular: some View {
        let top = snap.items.first
        return Gauge(value: max(0, min(1, top?.lifeFraction ?? 0))) {
            Image(systemName: top?.icon ?? "scooter")
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }

    private var inline: some View {
        if let top = snap.items.first {
            return Text("\(top.name): \(top.detail)")
        }
        return Text("\(snap.vehicleName) \(Fmt.km(snap.odometerKm))")
    }
}

// MARK: - Kartu konfirmasi "Tadi naik NMAX?"

struct ConfirmTripWidgetView: View {
    let snap: WidgetSnapshot
    let trip: WidgetSnapshot.PendingTrip
    let family: WidgetFamily

    private var remaining: Int { max(0, (snap.pendingTrips?.count ?? 1) - 1) }

    var body: some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("Tadi naik \(snap.vehicleName)?").font(.caption.weight(.bold)).lineLimit(1)
                Text("\(Fmt.tripDistance(trip.distanceKm)) · \(Fmt.time(trip.startedAt))").font(.caption2).lineLimit(1)
                Text("Ketuk untuk menjawab").font(.caption2).foregroundStyle(.secondary)
            }
            .widgetURL(URL(string: "cekmotor://konfirmasi"))
        case .systemMedium:
            HStack(spacing: 14) {
                info
                VStack(spacing: 8) {
                    answerButton(confirmed: true)
                    answerButton(confirmed: false)
                }
                .frame(width: 118)
            }
            .foregroundStyle(.white)
        default:
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "questionmark.bubble.fill").font(.caption).foregroundStyle(Theme.glow)
                    Text("Tadi naik \(snap.vehicleName)?").font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
                }
                Text(Fmt.tripDistance(trip.distanceKm)).font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
                Text(Fmt.time(trip.startedAt) + (remaining > 0 ? " · +\(remaining) lagi" : ""))
                    .font(.caption2).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    answerButton(confirmed: false, compact: true)
                    answerButton(confirmed: true, compact: true)
                }
            }
            .foregroundStyle(.white)
        }
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "questionmark.bubble.fill").foregroundStyle(Theme.glow)
                Text("Tadi naik \(snap.vehicleName)?").font(.subheadline.weight(.bold)).lineLimit(1)
            }
            Text(trip.title.isEmpty ? "Perjalanan otomatis" : trip.title).font(.caption).lineLimit(2).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Fmt.tripDistance(trip.distanceKm)).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit()
                Text(Fmt.time(trip.startedAt)).font(.caption).foregroundStyle(.secondary)
            }
            if remaining > 0 {
                Text("+\(remaining) perjalanan lagi").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func answerButton(confirmed: Bool, compact: Bool = false) -> some View {
        Button(intent: ConfirmTripIntent(tripID: trip.id, confirmed: confirmed)) {
            Text(confirmed ? (compact ? "Ya" : "Ya, naik") : "Bukan")
                .font(.caption.weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, compact ? 7 : 9)
                .background(RoundedRectangle(cornerRadius: 10).fill(confirmed ? Color(hex: "#30D158") : Color.white.opacity(0.14)))
                .foregroundStyle(confirmed ? Color.black : Color.white)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Live Activity perjalanan

struct TripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripActivityAttributes.self) { context in
            LockScreenTripView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.85))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "cekmotor://rekam"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Jarak").font(.caption2).foregroundStyle(.secondary)
                        Text(Fmt.tripDistance(context.state.distanceKm)).font(.title3.weight(.bold)).monospacedDigit()
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Kecepatan").font(.caption2).foregroundStyle(.secondary)
                        Text(Fmt.speed(context.state.speedKmh)).font(.title3.weight(.bold)).monospacedDigit()
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Label(context.attributes.vehicleName, systemImage: "scooter")
                        Spacer()
                        Text(context.attributes.startedAt, style: .timer).monospacedDigit()
                        Spacer()
                        Text("ODO \(Fmt.int(context.state.odometerKm))")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            } compactLeading: {
                Image(systemName: "scooter").foregroundStyle(Theme.glow)
            } compactTrailing: {
                Text(Fmt.tripDistance(context.state.distanceKm)).monospacedDigit().font(.caption.weight(.semibold))
            } minimal: {
                Image(systemName: "scooter").foregroundStyle(Theme.glow)
            }
            .keylineTint(Theme.glow)
        }
    }
}

struct LockScreenTripView: View {
    let context: ActivityViewContext<TripActivityAttributes>

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().fill(Theme.glow.opacity(0.2))
                Image(systemName: "scooter").font(.title2).foregroundStyle(Theme.glow)
            }
            .frame(width: 50, height: 50)
            VStack(alignment: .leading, spacing: 4) {
                Text(context.attributes.isAutomatic ? "Merekam otomatis" : "Merekam perjalanan")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(Fmt.tripDistance(context.state.distanceKm))
                    .font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(context.attributes.startedAt, style: .timer).font(.headline).monospacedDigit()
                Text(Fmt.speed(context.state.speedKmh)).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .foregroundStyle(.white)
    }
}
