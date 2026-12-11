import SwiftUI
import MotorCore

// MARK: - Grid komponen (dikelompokkan per status)

struct ComponentGrid: View {
    var record: VehicleRecord
    var estimates: [UUID: ComponentEstimate]
    var onSelect: (TrackedComponent) -> Void

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        let groups = grouped()
        VStack(alignment: .leading, spacing: 22) {
            ForEach(groups.indices, id: \.self) { gi in
                let status = groups[gi].0
                let items = groups[gi].1
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: status.title, icon: Theme.icon(for: status),
                                  color: Theme.color(for: status), count: items.count)
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(items) { c in
                            ComponentCard(component: c, estimate: estimates[c.id])
                                .onTapGesture { onSelect(c) }
                        }
                    }
                }
            }
            let disabled = record.components.filter { !$0.isEnabled }
            if !disabled.isEmpty {
                Text("\(disabled.count) komponen dinonaktifkan: \(disabled.map(\.name).joined(separator: ", "))")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private func grouped() -> [(ComponentStatus, [TrackedComponent])] {
        var dict: [ComponentStatus: [TrackedComponent]] = [:]
        for c in record.components where c.isEnabled {
            dict[estimates[c.id]?.status ?? .noData, default: []].append(c)
        }
        return ComponentStatus.allCases.compactMap { s in
            guard var list = dict[s], !list.isEmpty else { return nil }
            list.sort { (estimates[$0.id]?.lifeFraction ?? 2) < (estimates[$1.id]?.lifeFraction ?? 2) }
            return (s, list)
        }
    }
}

struct ComponentCard: View {
    var component: TrackedComponent
    var estimate: ComponentEstimate?

    var body: some View {
        let status = estimate?.status ?? .noData
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                ComponentIcon(symbol: component.icon, status: status, size: 42, key: component.key)
                Spacer()
                if component.isImportant {
                    Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow.opacity(0.8))
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(component.name)
                    .font(.headline)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                // Interval servis langsung terlihat tanpa membuka detail.
                Label {
                    Text(Fmt.intervalLine(component) ?? "Tanpa jadwal tetap")
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                } icon: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 10, weight: .bold))
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.72))
                .labelStyle(TightLabelStyle())
            }
            LifeBar(fraction: estimate?.lifeFraction, status: status)
            Text(estimate.map(Fmt.estimateDetail) ?? "")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 22)
        .contentShape(Rectangle())
    }
}

/// Label dengan jarak ikon-teks yang rapat.
struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            configuration.title
        }
    }
}

// MARK: - Detail komponen

struct ComponentDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var componentID: UUID

    @State private var showService = false
    @State private var showEdit = false

    var body: some View {
        NavigationStack {
            if let record = model.vehicle, let c = record.components.first(where: { $0.id == componentID }) {
                let e = model.estimate(c, in: record)
                ScrollView {
                    VStack(spacing: 18) {
                        HStack(spacing: 18) {
                            LifeRing(fraction: e.lifeFraction, status: e.status, icon: c.icon, key: c.key)
                                .frame(width: 140, height: 140)
                            VStack(alignment: .leading, spacing: 10) {
                                StatusPill(status: e.status)
                                if let km = e.remainingKm {
                                    info(km >= 0 ? "Sisa jarak" : "Lewat", Fmt.km(abs(km)))
                                }
                                if let days = e.remainingDays {
                                    info("Waktu", Fmt.relativeDays(days))
                                }
                                if let due = e.dueDate {
                                    info("Perkiraan", Fmt.date(due))
                                }
                            }
                            Spacer(minLength: 0)
                        }

                        if !c.hasTrackingData {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("Belum ada data servis", systemImage: "questionmark.circle.fill")
                                    .font(.headline).foregroundStyle(Theme.color(for: .noData))
                                Text("Isi kapan terakhir komponen ini diganti/diservis supaya CekMotor bisa menghitung jadwal berikutnya.")
                                    .font(.subheadline).foregroundStyle(Theme.textSecondary)
                                Button("Isi data terakhir") { showEdit = true }
                                    .buttonStyle(.borderedProminent)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .card(tint: Theme.color(for: .noData))
                        }

                        VStack(spacing: 0) {
                            row("Interval jarak", c.intervalKm.map { Fmt.km($0) } ?? "—")
                            Divider().overlay(Theme.stroke)
                            row("Interval waktu", c.intervalMonths.map { "\($0) bulan" } ?? "—")
                            Divider().overlay(Theme.stroke)
                            row("Servis terakhir", lastServiceText(c))
                            if let due = e.dueOdometerKm {
                                Divider().overlay(Theme.stroke)
                                row("Jatuh tempo di", Fmt.km(due))
                            }
                        }
                        .padding(.horizontal, 16)
                        .card(radius: 18)

                        if !c.note.isEmpty {
                            Text(c.note)
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                                .card(radius: 18)
                        }

                        HStack(spacing: 12) {
                            Button { showService = true } label: {
                                Label("Catat Servis", systemImage: "wrench.and.screwdriver.fill")
                                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                            }
                            .buttonStyle(.borderedProminent)
                            Button { showEdit = true } label: {
                                Label("Ubah", systemImage: "slider.horizontal.3")
                                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                            }
                            .buttonStyle(.bordered)
                        }

                        let history = record.services.filter { $0.items.contains { $0.componentID == c.id } }
                        if !history.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Riwayat").font(.headline)
                                ForEach(history) { s in
                                    ServiceRow(service: s, highlight: c.id)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Text("Interval adalah perkiraan umum. Ikuti buku servis dan saran mekanik.")
                            .font(.caption2).foregroundStyle(Theme.textSecondary)
                    }
                    .padding(18)
                }
                .navigationTitle(c.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.4)) }
                    }
                }
                .sheet(isPresented: $showService) { ServiceFormView(vehicleID: record.id, preselected: [c.id]) }
                .sheet(isPresented: $showEdit) { ComponentEditView(vehicleID: record.id, component: c) }
            } else {
                ContentUnavailableView("Komponen tidak ditemukan", systemImage: "questionmark")
            }
        }
    }

    private func lastServiceText(_ c: TrackedComponent) -> String {
        var parts: [String] = []
        if let d = c.lastServiceDate { parts.append(Fmt.date(d)) }
        if let o = c.lastServiceOdometerKm { parts.append(Fmt.km(o)) }
        return parts.isEmpty ? "Belum ada" : parts.joined(separator: " · ")
    }

    private func info(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Theme.textSecondary)
            Text(value).font(.headline)
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value).fontWeight(.semibold)
        }
        .font(.subheadline)
        .padding(.vertical, 13)
    }
}

// MARK: - Ubah komponen (interval & data terakhir)

struct ComponentEditView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var vehicleID: UUID
    @State var component: TrackedComponent

    @State private var intervalKm: Double?
    @State private var intervalMonths: Int = 0
    @State private var hasLastDate = false
    @State private var lastDate = Date()
    @State private var lastOdo: Double?
    @State private var confirmDelete = false

    init(vehicleID: UUID, component: TrackedComponent) {
        self.vehicleID = vehicleID
        _component = State(initialValue: component)
        _intervalKm = State(initialValue: component.intervalKm)
        _intervalMonths = State(initialValue: component.intervalMonths ?? 0)
        _hasLastDate = State(initialValue: component.lastServiceDate != nil || component.lastServiceOdometerKm == nil)
        _lastDate = State(initialValue: component.lastServiceDate ?? Date())
        _lastOdo = State(initialValue: component.lastServiceOdometerKm)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Komponen") {
                    TextField("Nama", text: $component.name)
                    Toggle("Komponen penting", isOn: $component.isImportant)
                    Toggle("Pantau komponen ini", isOn: $component.isEnabled)
                }
                Section {
                    NumberField(placeholder: "Tanpa batas jarak", value: $intervalKm, suffix: "km")
                    Stepper(value: $intervalMonths, in: 0...60) {
                        Text(intervalMonths == 0 ? "Tanpa batas waktu" : "Tiap \(intervalMonths) bulan")
                    }
                } header: {
                    Text("Interval servis")
                } footer: {
                    if let t = ComponentCatalog.template(forKey: component.key, model: model.vehicle?.vehicle.model ?? .nmaxOld) {
                        Text("Bawaan: \(t.intervalKm.map { Fmt.km($0) } ?? "—") / \(t.intervalMonths.map { "\($0) bulan" } ?? "—")")
                    }
                }
                Section {
                    Toggle("Tanggal diketahui", isOn: $hasLastDate)
                    if hasLastDate {
                        DatePicker("Tanggal", selection: $lastDate, in: ...Date(), displayedComponents: .date)
                            .environment(\.locale, Fmt.locale)
                    }
                    NumberField(placeholder: "Odometer saat servis (opsional)", value: $lastOdo, suffix: "km")
                } header: {
                    Text("Terakhir diganti / diservis")
                } footer: {
                    Text("Kalau hanya tanggal yang diingat, odometer saat itu diperkirakan dari rata-rata pemakaian. Data ini juga otomatis terisi setiap kamu mencatat servis.")
                }
                Section("Catatan") {
                    TextField("Catatan", text: $component.note, axis: .vertical).lineLimit(2...5)
                }
                if component.key.hasPrefix("custom_") {
                    Section {
                        Button("Hapus komponen", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle("Ubah \(component.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Batal") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Simpan", action: save).fontWeight(.semibold) }
            }
            .confirmationDialog("Hapus \(component.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Hapus", role: .destructive) {
                    model.mutate { $0.removeComponent(component.id, from: vehicleID) }
                    dismiss()
                }
            }
        }
    }

    private func save() {
        var c = component
        c.name = c.name.trimmingCharacters(in: .whitespaces).isEmpty ? component.name : c.name
        c.intervalKm = intervalKm.flatMap { $0 > 0 ? $0 : nil }
        c.intervalMonths = intervalMonths > 0 ? intervalMonths : nil
        c.lastServiceDate = hasLastDate ? lastDate : nil
        c.lastServiceOdometerKm = lastOdo
        model.mutate { $0.updateComponent(c, in: vehicleID) }
        dismiss()
    }
}

/// Tambah komponen buatan sendiri.
struct NewComponentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var vehicleID: UUID
    @State private var name = ""
    @State private var category: ComponentCategory = .lainnya
    @State private var intervalKm: Double?
    @State private var months = 6
    @State private var tag = PartTag.engineOil

    private static let tagNames: [(String, String)] = [
        (PartTag.engineOil, "Mesin"), (PartTag.cvt, "CVT"), (PartTag.airFilter, "Filter udara"),
        (PartTag.throttleBody, "Throttle body"), (PartTag.sparkPlug, "Busi"), (PartTag.finalGear, "Gardan"),
        (PartTag.brakeFront, "Rem depan"), (PartTag.brakeRear, "Rem belakang"), (PartTag.brakeFluid, "Tabung minyak rem"),
        (PartTag.coolant, "Radiator"), (PartTag.battery, "Aki"), (PartTag.tireFront, "Ban depan"), (PartTag.tireRear, "Ban belakang"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nama komponen", text: $name)
                Picker("Kategori", selection: $category) {
                    ForEach(ComponentCategory.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                Picker("Bagian di model 3D", selection: $tag) {
                    ForEach(Self.tagNames.indices, id: \.self) { i in Text(Self.tagNames[i].1).tag(Self.tagNames[i].0) }
                }
                NumberField(placeholder: "Interval jarak (opsional)", value: $intervalKm, suffix: "km")
                Stepper("Tiap \(months) bulan", value: $months, in: 0...60)
            }
            .navigationTitle("Komponen baru")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Batal") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tambah") {
                        let c = TrackedComponent(key: "custom_\(UUID().uuidString)", name: name, category: category,
                                                 intervalKm: intervalKm, intervalMonths: months > 0 ? months : nil,
                                                 icon: "wrench.adjustable.fill", partTags: [tag])
                        model.mutate { $0.addComponent(c, to: vehicleID) }
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

// MARK: - Odometer

struct OdometerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var record: VehicleRecord
    @State private var value: Double?

    init(record: VehicleRecord) {
        self.record = record
        _value = State(initialValue: record.vehicle.odometerKm.rounded())
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                NumberField(placeholder: "Odometer", value: $value, suffix: "km")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .padding(16)
                    .card(radius: 18)
                let daily = MaintenanceEstimator.dailyKm(for: record.vehicle)
                Text("Rata-rata pemakaian: ± \(Fmt.decimal(daily)) km/hari")
                    .font(.subheadline).foregroundStyle(Theme.textSecondary)
                if let v = value, v < record.vehicle.odometerKm {
                    Label("Angka lebih kecil dari sebelumnya akan dianggap koreksi.", systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(.orange)
                }
                Spacer()
            }
            .padding(20)
            .navigationTitle("Odometer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Batal") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") {
                        if let v = value { model.mutate { $0.setOdometer(v, for: record.id) } }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(value == nil)
                }
            }
        }
    }
}
