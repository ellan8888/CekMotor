import SwiftUI
import UniformTypeIdentifiers
import UserNotifications
import MotorCore

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(TripRecorder.self) private var recorder
    @AppStorage(Preferences.Key.tripsAddToOdometer) private var tripsAddToOdometer = true
    @AppStorage(Preferences.Key.liveActivityEnabled) private var liveActivityEnabled = true
    @AppStorage(Preferences.Key.confirmAutoTrips) private var confirmAutoTrips = true
    @AppStorage(Preferences.Key.autoConfirmAfterDays) private var autoConfirmAfterDays = 3
    @AppStorage(Preferences.Key.remindersEnabled) private var remindersEnabled = true
    @AppStorage(Preferences.Key.remindersImportantOnly) private var remindersImportantOnly = false
    @AppStorage(Preferences.Key.reminderMinuteOfDay) private var reminderMinuteOfDay = 480
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var upcoming: [(title: String, date: Date)] = []
    @State private var editVehicle = false
    @State private var addComponent = false
    @State private var showAutoTrack = false

    var body: some View {
        NavigationStack {
            Form {
                if let record = model.vehicle {
                    Section("Kendaraan") {
                        Button { editVehicle = true } label: {
                            HStack(spacing: 14) {
                                Circle().fill(Color(hex: record.vehicle.colorHex)).frame(width: 34, height: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(record.vehicle.name).font(.headline)
                                    Text([record.vehicle.model.displayName, record.vehicle.plate].filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(Theme.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Theme.textSecondary)
                            }
                        }
                        .foregroundStyle(.white)
                        Button { addComponent = true } label: { Label("Tambah komponen sendiri", systemImage: "plus.circle") }
                    }
                }

                reminderSection

                Section {
                    Button { showAutoTrack = true } label: {
                        HStack {
                            Label("Lacak Otomatis", systemImage: "location.fill.viewfinder")
                            Spacer()
                            Text(recorder.autoEnabled ? "Nyala" : "Mati").foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .foregroundStyle(.white)
                    Toggle(isOn: $tripsAddToOdometer) { Label("Perjalanan menambah odometer", systemImage: "gauge.with.dots.needle.33percent") }
                    Toggle(isOn: $liveActivityEnabled) { Label("Live Activity saat merekam", systemImage: "platter.filled.top.iphone") }
                } header: {
                    Text("Perjalanan")
                } footer: {
                    Text("Matikan \"menambah odometer\" kalau kamu lebih suka mengisi odometer manual dari speedometer.")
                }

                Section {
                    Toggle(isOn: $confirmAutoTrips) { Label("Tanya \"Tadi naik motor ini?\"", systemImage: "questionmark.bubble") }
                    if confirmAutoTrips {
                        Picker(selection: $autoConfirmAfterDays) {
                            Text("Anggap Ya setelah 1 hari").tag(1)
                            Text("Anggap Ya setelah 3 hari").tag(3)
                            Text("Anggap Ya setelah 7 hari").tag(7)
                            Text("Biarkan menunggu").tag(0)
                        } label: {
                            Label("Kalau tidak dijawab", systemImage: "clock.badge.questionmark")
                        }
                    }
                } header: {
                    Text("Konfirmasi Lacak Otomatis")
                } footer: {
                    Text("Perjalanan otomatis baru menambah odometer setelah kamu jawab Ya, lewat widget, notifikasi (tekan lama), atau tab Perjalanan. Berguna kalau kamu kadang naik mobil atau dibonceng.")
                }

                Section("Data") {
                    NavigationLink { BackupView(restoreOnly: false) } label: {
                        Label("Cadangan & pemulihan", systemImage: "externaldrive.badge.icloud")
                    }
                    HStack {
                        Label("Widget", systemImage: "square.grid.2x2")
                        Spacer()
                        Text(AppGroup.isShared ? "Tersambung" : "Tidak tersedia")
                            .foregroundStyle(AppGroup.isShared ? .green : .orange)
                    }
                }

                Section {
                    LabeledContent("Versi", value: Bundle.main.appVersion)
                    LabeledContent("Model 3D", value: "NMAX 2015–2019 (prosedural)")
                } header: {
                    Text("Tentang")
                } footer: {
                    Text("CekMotor bukan aplikasi resmi Yamaha. Interval servis adalah perkiraan, selalu cek buku servis.")
                }
            }
            .navigationTitle("Pengaturan")
            .task { await refreshReminderInfo() }
            .onChange(of: remindersEnabled) { _, _ in rescheduleReminders() }
            .onChange(of: remindersImportantOnly) { _, _ in rescheduleReminders() }
            .onChange(of: reminderMinuteOfDay) { _, _ in rescheduleReminders() }
            .sheet(isPresented: $editVehicle) { VehicleEditView(existing: model.vehicle?.vehicle) }
            .sheet(isPresented: $addComponent) {
                if let id = model.vehicle?.id { NewComponentView(vehicleID: id) }
            }
            .sheet(isPresented: $showAutoTrack) { AutoTrackSheet().presentationDetents([.medium, .large]) }
        }
    }
}

extension SettingsView {
    @ViewBuilder
    var reminderSection: some View {
        Section {
            Toggle(isOn: $remindersEnabled) { Label("Pengingat servis", systemImage: "bell.badge") }
            if remindersEnabled {
                DatePicker(selection: reminderTime, displayedComponents: .hourAndMinute) {
                    Label("Jam pengingat", systemImage: "clock")
                }
                .environment(\.locale, Fmt.locale)
                Toggle(isOn: $remindersImportantOnly) { Label("Hanya komponen penting (★)", systemImage: "star") }
                if notificationStatus == .denied {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: {
                        Label("Notifikasi dimatikan, buka Pengaturan iPhone", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                } else if notificationStatus == .notDetermined {
                    Button {
                        NotificationManager.shared.requestPermissionIfNeeded {
                            rescheduleReminders()
                            Task { await refreshReminderInfo() }
                        }
                    } label: { Label("Izinkan notifikasi", systemImage: "bell") }
                }
                ForEach(upcoming.prefix(3).indices, id: \.self) { i in
                    HStack {
                        Text(upcoming[i].title).font(.subheadline).lineLimit(1)
                        Spacer()
                        Text(Fmt.date(upcoming[i].date)).font(.caption).foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        } header: {
            Text("Pengingat")
        } footer: {
            Text("CekMotor mengirim notifikasi saat komponen mulai perlu dicek dan saat lewat jadwal (diulang tiap minggu sampai servisnya dicatat). Pengingat malam hari ditunda ke jam pengingat besok paginya. Tekan lama notifikasinya untuk langsung mencatat servis.")
        }
    }

    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: reminderMinuteOfDay / 60, minute: reminderMinuteOfDay % 60, second: 0, of: Date()) ?? Date()
        } set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            reminderMinuteOfDay = (c.hour ?? 8) * 60 + (c.minute ?? 0)
        }
    }

    func rescheduleReminders() {
        ServiceReminderScheduler.shared.reschedule(model.garage, estimator: model.settings)
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            await refreshReminderInfo()
        }
    }

    func refreshReminderInfo() async {
        notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        upcoming = await ServiceReminderScheduler.shared.upcoming()
    }
}

// MARK: - Tambah / ubah kendaraan

struct VehicleEditView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var existing: Vehicle?

    @State private var name: String
    @State private var plate: String
    @State private var colorHex: String
    @State private var year: Int
    @State private var odometer: Double?
    @State private var manualDaily: Double?
    @State private var confirmDelete = false

    init(existing: Vehicle?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _plate = State(initialValue: existing?.plate ?? "")
        _colorHex = State(initialValue: existing?.colorHex ?? "#C8102E")
        _year = State(initialValue: existing?.year ?? 2017)
        _odometer = State(initialValue: existing?.odometerKm)
        _manualDaily = State(initialValue: existing?.manualDailyKm)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    MotorSceneView(resource: VehicleModel.nmaxOld.sceneResource, bodyHex: colorHex, state: .init())
                        .frame(height: 200)
                        .listRowBackground(GlowBackground(color: Color(hex: colorHex)))
                }
                Section("Identitas") {
                    TextField("Nama", text: $name)
                    TextField("Plat nomor", text: $plate).textInputAutocapitalization(.characters)
                    Picker("Tahun", selection: $year) { ForEach(2015...2020, id: \.self) { Text(String($0)).tag($0) } }
                }
                Section("Warna bodi") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(Theme.bodyColors, id: \.hex) { c in
                                Circle().fill(Color(hex: c.hex)).frame(width: 34, height: 34)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: colorHex == c.hex ? 3 : 0))
                                    .onTapGesture { colorHex = c.hex }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                if existing == nil {
                    Section("Odometer") { NumberField(placeholder: "Odometer sekarang", value: $odometer, suffix: "km") }
                }
                Section {
                    NumberField(placeholder: "Otomatis dari catatan", value: $manualDaily, suffix: "km/hari")
                } header: {
                    Text("Rata-rata pemakaian")
                } footer: {
                    Text("Kosongkan supaya dihitung otomatis dari perubahan odometer. Dipakai untuk memperkirakan tanggal servis.")
                }
                if existing != nil, model.garage.vehicles.count > 1 {
                    Section { Button("Hapus kendaraan", role: .destructive) { confirmDelete = true } }
                }
            }
            .navigationTitle(existing == nil ? "Kendaraan baru" : "Ubah kendaraan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Batal") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan", action: save)
                        .fontWeight(.semibold)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (existing == nil && odometer == nil))
                }
            }
            .confirmationDialog("Hapus \(name) beserta semua catatannya?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Hapus", role: .destructive) {
                    if let id = existing?.id { model.mutate { $0.removeVehicle(id) } }
                    dismiss()
                }
            }
        }
    }

    private func save() {
        let cleanName = name.trimmingCharacters(in: .whitespaces)
        if var v = existing {
            v.name = cleanName
            v.plate = plate.trimmingCharacters(in: .whitespaces)
            v.colorHex = colorHex
            v.year = year
            v.manualDailyKm = manualDaily.flatMap { $0 > 0 ? $0 : nil }
            model.mutate { $0.updateVehicle(v) }
        } else {
            let v = Vehicle(name: cleanName, model: .nmaxOld, colorHex: colorHex, plate: plate, year: year,
                            odometerKm: odometer ?? 0, manualDailyKm: manualDaily.flatMap { $0 > 0 ? $0 : nil })
            model.mutate { g in
                let id = g.addVehicle(v)
                g.selectedVehicleID = id
            }
        }
        dismiss()
    }
}

// MARK: - Cadangan

struct BackupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var restoreOnly: Bool

    @AppStorage(Preferences.Key.backupCode) private var savedCode = ""
    @State private var lastBackupAt: Date? = Preferences.defaults.object(forKey: Preferences.Key.lastBackupAt) as? Date
    @State private var busy = false
    @State private var message: String?
    @State private var restoreCode = ""
    @State private var pendingRestore: BackupPayload?
    @State private var exportURL: URL?
    @State private var importing = false

    var body: some View {
        Form {
            if CloudBackupConfig.isConfigured {
                if !restoreOnly {
                    Section {
                        if savedCode.isEmpty {
                            Button { Task { await createAndBackup() } } label: {
                                Label("Aktifkan cadangan online", systemImage: "icloud.and.arrow.up")
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Kode cadangan").font(.caption).foregroundStyle(Theme.textSecondary)
                                Text(savedCode).font(.system(.title3, design: .monospaced).weight(.bold))
                                    .textSelection(.enabled)
                            }
                            Button { UIPasteboard.general.string = savedCode; message = "Kode disalin." } label: {
                                Label("Salin kode", systemImage: "doc.on.doc")
                            }
                            Button { Task { await backupNow() } } label: {
                                Label("Cadangkan sekarang", systemImage: "icloud.and.arrow.up")
                            }
                            if let lastBackupAt {
                                LabeledContent("Terakhir", value: "\(Fmt.date(lastBackupAt)) \(Fmt.time(lastBackupAt))")
                            }
                        }
                    } header: {
                        Text("Cadangan online")
                    } footer: {
                        Text("Data dicadangkan otomatis sekali sehari saat aplikasi dibuka. Simpan kode cadangan di tempat aman (mis. catatan atau foto). Tanpa kode ini data tidak bisa dipulihkan.")
                    }
                }
                Section {
                    TextField("CM-XXXX-XXXX-XXXX-XXXX", text: $restoreCode)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.system(.body, design: .monospaced))
                    Button { Task { await fetchForRestore() } } label: {
                        Label("Ambil cadangan", systemImage: "icloud.and.arrow.down")
                    }
                    .disabled(BackupCode.normalize(restoreCode) == nil)
                } header: {
                    Text("Pulihkan dari kode")
                }
            }

            Section {
                if !restoreOnly {
                    Button { exportFile() } label: { Label("Ekspor ke file", systemImage: "square.and.arrow.up") }
                    if let exportURL {
                        ShareLink(item: exportURL) { Label("Bagikan file cadangan", systemImage: "paperplane") }
                    }
                }
                Button { importing = true } label: { Label("Impor dari file", systemImage: "square.and.arrow.down") }
            } header: {
                Text("File cadangan")
            } footer: {
                Text("File .json bisa disimpan di Files, Google Drive, atau dikirim lewat WhatsApp.")
            }

            if busy { Section { HStack { ProgressView(); Text("Memproses…") } } }
            if let message { Section { Text(message).font(.footnote) } }
        }
        .navigationTitle("Cadangan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if restoreOnly { ToolbarItem(placement: .cancellationAction) { Button("Tutup") { dismiss() } } }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            importFile(result)
        }
        .confirmationDialog("Pulihkan cadangan?", isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
                            titleVisibility: .visible) {
            Button("Ganti semua data dengan cadangan", role: .destructive) { applyRestore() }
        } message: {
            Text("\(pendingRestore?.summary ?? ""), dibuat \(pendingRestore.map { Fmt.date($0.exportedAt) } ?? ""). Data di iPhone ini akan diganti.")
        }
    }

    private func createAndBackup() async {
        savedCode = BackupCode.generate()
        await backupNow()
    }

    private func backupNow() async {
        busy = true
        defer { busy = false }
        do {
            let info = try await CloudBackupService.shared.upload(model.makeBackup(), code: savedCode)
            let now = Date()
            Preferences.defaults.set(now, forKey: Preferences.Key.lastBackupAt)
            lastBackupAt = now
            message = "Tersimpan (\(ByteCountFormatter.string(fromByteCount: Int64(info.sizeBytes), countStyle: .file)))."
        } catch {
            message = error.localizedDescription
        }
    }

    private func fetchForRestore() async {
        guard let code = BackupCode.normalize(restoreCode) else { return }
        busy = true
        defer { busy = false }
        do {
            pendingRestore = try await CloudBackupService.shared.download(code: code)
            restoreCode = code
        } catch {
            message = error.localizedDescription
        }
    }

    private func applyRestore() {
        guard let payload = pendingRestore else { return }
        do {
            try model.restore(payload)
            if let code = BackupCode.normalize(restoreCode) { savedCode = code }
            message = "Data berhasil dipulihkan."
            pendingRestore = nil
            if restoreOnly { dismiss() }
        } catch {
            message = error.localizedDescription
        }
    }

    private func exportFile() {
        do {
            let data = try model.makeBackup().encoded()
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("CekMotor-\(f.string(from: Date())).json")
            try data.write(to: url, options: .atomic)
            exportURL = url
            message = "File siap dibagikan."
        } catch {
            message = error.localizedDescription
        }
    }

    private func importFile(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            pendingRestore = try BackupPayload.decode(Data(contentsOf: url))
        } catch {
            message = "File tidak bisa dibaca: \(error.localizedDescription)"
        }
    }
}
