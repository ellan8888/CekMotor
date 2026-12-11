import SwiftUI
import MotorCore

struct VehicleHomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(TripRecorder.self) private var recorder
    @Environment(Router.self) private var router

    enum Segment: String, CaseIterable { case components = "Komponen", maintenance = "Perawatan" }

    @State private var segment: Segment = .components
    @State private var xray = DemoMode.xray
    /// Komponen yang sedang ditunjuk di model 3D (label + garis penunjuk).
    @State private var focused: TrackedComponent?
    /// Komponen yang detailnya sedang dibuka (sheet).
    @State private var selected: TrackedComponent?
    @State private var anchorStore = SceneAnchorStore()
    @State private var showOdometer = false
    @State private var showService = false
    @State private var servicePreselected: [UUID] = []
    @State private var showAddVehicle = false
    @State private var showAutoTrackInfo = false

    var body: some View {
        NavigationStack {
            if let record = model.vehicle {
                content(record)
                    .toolbar(.hidden, for: .navigationBar)
            }
        }
    }

    @ViewBuilder
    private func content(_ record: VehicleRecord) -> some View {
        let estimates = model.estimates(for: record)
        let attention = model.attention(for: record)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 18) {
                    header(record).id("top")
                    trackingCard(record)
                    scene(record, estimates: estimates, attention: attention)
                    if !attention.isEmpty {
                        attentionCard(Array(attention.prefix(3)), total: attention.count) { c in focus(c, proxy: proxy) }
                    }
                    segmentBar.id("components")
                    switch segment {
                    case .components:
                        ComponentGrid(record: record, estimates: estimates) { c in
                            focus(c, proxy: proxy)
                        }
                    case .maintenance:
                        ServiceListView(record: record, limit: nil)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            .background(Theme.background.ignoresSafeArea())
            .onChange(of: router.focusComponentID) { _, id in
                guard let id, let c = record.components.first(where: { $0.id == id }) else { return }
                router.focusComponentID = nil
                focus(c, proxy: proxy)
            }
            .onChange(of: router.logServiceComponentID) { _, id in
                guard let id else { return }
                router.logServiceComponentID = nil
                servicePreselected = [id]
                showService = true
            }
            .onAppear {
                if let id = router.focusComponentID, let c = record.components.first(where: { $0.id == id }) {
                    router.focusComponentID = nil
                    focus(c, proxy: proxy)
                }
                if let id = router.logServiceComponentID {
                    router.logServiceComponentID = nil
                    servicePreselected = [id]
                    showService = true
                }
                guard DemoMode.isOn else { return }
                if let key = DemoMode.selectKey {
                    let c = record.components.first { $0.key == key }
                    focused = c
                    if DemoMode.openDetail { DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { selected = c } }
                }
                if DemoMode.scrollToComponents {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { proxy.scrollTo("components", anchor: .top) }
                }
            }
        }
        .sheet(item: $selected) { c in
            ComponentDetailView(componentID: c.id)
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationCornerRadius(28)
        }
        .sheet(isPresented: $showOdometer) { OdometerSheet(record: record).presentationDetents([.height(380)]) }
        .sheet(isPresented: $showService, onDismiss: { servicePreselected = [] }) {
            ServiceFormView(vehicleID: record.id, preselected: servicePreselected)
        }
        .sheet(isPresented: $showAddVehicle) { VehicleEditView(existing: nil) }
        .sheet(isPresented: $showAutoTrackInfo) { AutoTrackSheet().presentationDetents([.medium]) }
    }

    /// Naik ke atas, lalu tunjuk bagiannya di model 3D (detail baru dibuka lewat tombol di label).
    private func focus(_ c: TrackedComponent, proxy: ScrollViewProxy) {
        withAnimation(.easeInOut(duration: 0.45)) { proxy.scrollTo("top", anchor: .top) }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.86).delay(0.12)) { focused = c }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    // MARK: Header

    private func header(_ record: VehicleRecord) -> some View {
        HStack {
            Button { router.tab = .settings } label: {
                Image(systemName: "gearshape").font(.title2.weight(.semibold))
            }
            .foregroundStyle(.white)
            Spacer()
            Menu {
                ForEach(model.garage.vehicles) { v in
                    Button {
                        model.select(vehicleID: v.id)
                    } label: {
                        if v.id == record.id { Label(v.vehicle.name, systemImage: "checkmark") } else { Text(v.vehicle.name) }
                    }
                }
                Divider()
                Button { showAddVehicle = true } label: { Label("Tambah kendaraan", systemImage: "plus") }
            } label: {
                HStack(spacing: 8) {
                    Text(record.vehicle.name).font(.system(size: 30, weight: .bold))
                    Image(systemName: "chevron.down.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.35))
                }
                .foregroundStyle(.white)
            }
            Spacer()
            Button { showService = true } label: {
                Image(systemName: "plus")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.black)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(.white))
            }
            .accessibilityLabel("Catat servis")
        }
        .padding(.top, 8)
    }

    // MARK: Lacak otomatis + odometer

    private func trackingCard(_ record: VehicleRecord) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Chip(title: "Lacak Otomatis", active: recorder.autoEnabled) { showAutoTrackInfo = true }
                Chip(title: recorder.isRecording ? "Sedang Merekam" : "Rekam", active: recorder.isRecording, activeColor: .red) {
                    router.tab = .trips
                }
                Spacer(minLength: 0)
            }
            Button { showOdometer = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "gauge.with.dots.needle.67percent")
                        .font(.system(size: 30, weight: .semibold))
                    Text(Fmt.int(record.vehicle.odometerKm + (recorder.isRecording ? recorder.liveDistanceKm : 0)))
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .underline(true, color: .white.opacity(0.35))
                    Text("km").font(.system(size: 40, weight: .bold, design: .rounded))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 18).fill(Color.black))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.stroke, lineWidth: 2))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .card(radius: 26)
    }

    // MARK: Model 3D

    private func sceneState(_ record: VehicleRecord, estimates: [UUID: ComponentEstimate],
                            attention: [(TrackedComponent, ComponentEstimate)]) -> MotorSceneState {
        if let sel = focused ?? selected, let c = record.components.first(where: { $0.id == sel.id }) {
            let status = estimates[c.id]?.status ?? .noData
            let hex = Theme.hex(for: status)
            var map: [String: String] = [:]
            for tag in c.partTags { map[tag] = hex }
            return MotorSceneState(xray: true, highlights: map, focusedTag: c.partTags.first)
        }
        if xray {
            var map: [String: String] = [:]
            // Yang paling mendesak menang kalau beberapa komponen memakai bagian yang sama.
            for (c, e) in attention.reversed() { for tag in c.partTags { map[tag] = Theme.hex(for: e.status) } }
            return MotorSceneState(xray: true, highlights: map, focusedTag: nil)
        }
        return MotorSceneState()
    }

    private func scene(_ record: VehicleRecord, estimates: [UUID: ComponentEstimate],
                       attention: [(TrackedComponent, ComponentEstimate)]) -> some View {
        ZStack(alignment: .bottomTrailing) {
            GlowBackground()
                .clipShape(RoundedRectangle(cornerRadius: 28))
            MotorSceneView(resource: record.vehicle.model.sceneResource,
                           bodyHex: record.vehicle.colorHex,
                           state: sceneState(record, estimates: estimates, attention: attention),
                           anchorStore: anchorStore,
                           onTapTag: { tag in
                               if let c = record.components.first(where: { $0.isEnabled && $0.partTags.contains(tag) && (estimates[$0.id]?.status.needsAttention ?? false) })
                                   ?? record.components.first(where: { $0.isEnabled && $0.partTags.contains(tag) }) {
                                   withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { focused = c }
                               }
                           },
                           onTapEmpty: {
                               if focused != nil { withAnimation(.easeInOut(duration: 0.3)) { focused = nil } }
                           })
            if let f = focused, let c = record.components.first(where: { $0.id == f.id }) {
                PartCallout(store: anchorStore, component: c, estimate: estimates[c.id],
                            onDetail: { selected = c },
                            onClose: { withAnimation(.easeInOut(duration: 0.3)) { focused = nil } })
                    .id(c.id)
                    .transition(.opacity)
            } else {
                Button {
                    withAnimation { xray.toggle() }
                } label: {
                    Label(xray ? "Asli" : "X-ray", systemImage: xray ? "eye.fill" : "eye.trianglebadge.exclamationmark")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Capsule().fill(.ultraThinMaterial))
                }
                .foregroundStyle(.white)
                .padding(12)
                .transition(.opacity)
            }
        }
        .frame(height: 330)
    }

    // MARK: Perlu perhatian

    private func attentionCard(_ items: [(TrackedComponent, ComponentEstimate)], total: Int,
                               onSelect: @escaping (TrackedComponent) -> Void) -> some View {
        VStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                let pair = items[i]
                Button { onSelect(pair.0) } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(pair.0.name).font(.headline).foregroundStyle(.white)
                            Text(Fmt.estimateDetail(pair.1)).font(.subheadline).foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        StatusPill(status: pair.1.status)
                        Image(systemName: "chevron.right").foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if i < items.count - 1 { Divider().overlay(Theme.stroke) }
            }
            if total > items.count {
                Divider().overlay(Theme.stroke)
                Button("Lihat semua (\(total))") {
                    segment = .components
                }
                .font(.subheadline.weight(.semibold))
                .padding(.vertical, 12)
            }
        }
        .padding(.horizontal, 18)
        .card(radius: 24, tint: Theme.color(for: items.first?.1.status ?? .dueSoon))
    }

    private var segmentBar: some View {
        HStack(spacing: 10) {
            Picker("", selection: $segment) {
                ForEach(Segment.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            Button { showService = true } label: {
                Text("Catat Servis")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(Capsule().fill(Theme.accent))
                    .foregroundStyle(.white)
            }
        }
    }
}

struct Chip: View {
    var title: String
    var active: Bool
    var activeColor: Color = Color(hex: "#30D158")
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Circle()
                    .fill(active ? activeColor : Color.white.opacity(0.25))
                    .frame(width: 12, height: 12)
                    .shadow(color: active ? activeColor : .clear, radius: 4)
                Text(title).font(.subheadline.weight(.medium))
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Capsule().fill(Theme.cardRaised))
            .foregroundStyle(.white.opacity(0.85))
        }
        .buttonStyle(.plain)
    }
}

extension Theme {
    static func hex(for status: ComponentStatus) -> String {
        switch status {
        case .overdue: return "#FF453A"
        case .dueSoon: return "#FF9F0A"
        case .noData: return "#FFD60A"
        case .ok: return "#30D158"
        case .untracked: return "#8E8E93"
        }
    }
}
