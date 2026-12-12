import SwiftUI
import MotorCore

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        Group {
            if DemoMode.widgetGallery {
                WidgetGalleryView()
            } else if model.hasVehicle {
                TabView(selection: $router.tab) {
                    VehicleHomeView()
                        .tabItem { Label("Kendaraan", systemImage: "scooter") }
                        .tag(Router.Tab.vehicle)
                    TripsView()
                        .tabItem { Label("Perjalanan", systemImage: "map.fill") }
                        .tag(Router.Tab.trips)
                    HistoryView()
                        .tabItem { Label("Riwayat", systemImage: "clock.arrow.circlepath") }
                        .tag(Router.Tab.history)
                    SettingsView()
                        .tabItem { Label("Pengaturan", systemImage: "gearshape.fill") }
                        .tag(Router.Tab.settings)
                }
            } else {
                OnboardingView()
            }
        }
        .alert("Masalah data", isPresented: Binding(get: { model.loadError != nil }, set: { if !$0 { model.loadError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.loadError ?? "")
        }
    }
}

// MARK: - Setup awal

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var name = "NMAX"
    @State private var odometer: Double? = nil
    @State private var colorHex = "#A8232B"
    @State private var plate = ""
    @State private var year: Int = 2017
    @State private var showRestore = false

    var body: some View {
        NavigationStack {
            ZStack {
                GlowBackground(color: Color(hex: colorHex))
                    .ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 22) {
                        VStack(spacing: 6) {
                            Text("CekMotor")
                                .font(.system(size: 34, weight: .heavy, design: .rounded))
                            Text("Catat servis, pantau komponen, rekam perjalanan.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .padding(.top, 12)

                        MotorSceneView(resource: VehicleModel.nmaxOld.sceneResource, bodyHex: colorHex, state: .init())
                            .frame(height: 260)

                        VStack(alignment: .leading, spacing: 16) {
                            labeled("Nama motor") {
                                TextField("mis. Redo", text: $name)
                                    .textInputAutocapitalization(.words)
                            }
                            labeled("Odometer sekarang") {
                                NumberField(placeholder: "70.000", value: $odometer, suffix: "km")
                            }
                            labeled("Warna bodi") {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(Theme.bodyColors, id: \.hex) { c in
                                            Button { colorHex = c.hex } label: {
                                                VStack(spacing: 6) {
                                                    Circle().fill(Color(hex: c.hex))
                                                        .frame(width: 36, height: 36)
                                                        .overlay(Circle().strokeBorder(.white, lineWidth: colorHex == c.hex ? 3 : 0))
                                                    Text(c.name).font(.caption2).foregroundStyle(Theme.textSecondary)
                                                }
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                            HStack(spacing: 12) {
                                labeled("Plat nomor (opsional)") {
                                    TextField("BK 1234 XX", text: $plate)
                                        .textInputAutocapitalization(.characters)
                                }
                                labeled("Tahun") {
                                    Picker("Tahun", selection: $year) {
                                        ForEach(2015...2020, id: \.self) { Text(String($0)).tag($0) }
                                    }
                                    .pickerStyle(.menu)
                                }
                                .frame(width: 110)
                            }
                        }
                        .padding(18)
                        .card()

                        Text("Model: \(VehicleModel.nmaxOld.displayName). Komponen dan interval servis bawaan sudah disiapkan dan bisa diubah kapan saja.")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)

                        Button(action: create) {
                            Text("Mulai")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .background(RoundedRectangle(cornerRadius: 16).fill(Theme.accent))
                                .foregroundStyle(.white)
                        }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || odometer == nil)
                        .opacity(odometer == nil ? 0.5 : 1)

                        Button("Pulihkan dari cadangan") { showRestore = true }
                            .font(.subheadline)
                    }
                    .padding(20)
                }
            }
            .sheet(isPresented: $showRestore) { NavigationStack { BackupView(restoreOnly: true) } }
        }
    }

    @ViewBuilder
    private func labeled<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
            content()
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.cardRaised))
        }
    }

    private func create() {
        let vehicle = Vehicle(name: name.trimmingCharacters(in: .whitespaces), model: .nmaxOld, colorHex: colorHex,
                              plate: plate.trimmingCharacters(in: .whitespaces), year: year, odometerKm: odometer ?? 0)
        model.mutate { $0.addVehicle(vehicle) }
        model.saveNow()
        NotificationManager.shared.requestPermissionIfNeeded { [model] in model.refreshWidgets() }
    }
}
