import SwiftUI
import MotorCore

@main
struct CekMotorApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model: AppModel
    @State private var recorder: TripRecorder
    @State private var router: Router
    @Environment(\.scenePhase) private var scenePhase

    /// Dirangkai di sini (bukan di onAppear) karena iOS bisa menghidupkan aplikasi di latar
    /// belakang (mis. motor mulai jalan setelah aplikasi ditutup paksa) tanpa pernah
    /// menampilkan layar. Pada peluncuran seperti itu onAppear tidak terpanggil, padahal
    /// perekam perjalanan butuh data kendaraan dan tempat menyimpan hasilnya.
    init() {
        let model = AppModel()
        let recorder = TripRecorder()
        let router = Router()
        _model = State(initialValue: model)
        _recorder = State(initialValue: recorder)
        _router = State(initialValue: router)
        Self.wire(model: model, recorder: recorder, router: router)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(recorder)
                .environment(router)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .onOpenURL(perform: handle(url:))
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                model.applyPendingDecisions()
        if model.hasVehicle && !DemoMode.isOn {
            NotificationManager.shared.requestPermissionIfNeeded { [model] in model.refreshWidgets() }
        }
                model.refreshWidgets()
                Task { await AutoBackup.runIfDue(model: model) }
            case .background:
                model.saveNow()
            default:
                break
            }
        }
    }

    @MainActor
    private static func wire(model: AppModel, recorder: TripRecorder, router: Router) {
        guard recorder.onFinish == nil else { return }
        recorder.vehicleProvider = { [model] in model.vehicle }
        Router.shared = router
        NotificationManager.shared.model = model
        // Kembalian: true kalau perjalanan ini ditanyakan ("Tadi naik …?").
        recorder.onFinish = { [model] trip, points in
            try? model.store.saveTripPoints(points, for: trip.id)
            let add = Preferences.defaults.bool(forKey: Preferences.Key.tripsAddToOdometer)
            let ask = trip.origin == .automatic && Preferences.defaults.bool(forKey: Preferences.Key.confirmAutoTrips)
            if ask {
                model.mutate { $0.addPendingTrip(trip) }
            } else {
                model.mutate { $0.addTrip(trip, addToOdometer: add) }
            }
            model.saveNow()
            Task {
                await TripNamer.nameIfPossible(trip: trip, points: points, model: model)
                if ask, let named = model.garage.trips.first(where: { $0.id == trip.id }), named.isPending {
                    NotificationManager.shared.notifyPending(named, vehicleName: model.vehicle?.vehicle.name ?? "motor")
                    model.refreshWidgets()
                }
            }
            return ask
        }
        model.onTripsResolved = { [recorder] answers in
            for (id, confirmed) in answers { recorder.liveActivity.resolve(tripID: id, confirmed: confirmed) }
        }

        // Tombol di widget, Live Activity, Pusat Kontrol, Action Button.
        TripControlCenter.finishTrip = { [recorder] in recorder.stopManual() }
        TripControlCenter.setRecording = { [recorder] on in
            if on { recorder.startManual() } else { recorder.stopManual() }
        }
        TripControlCenter.setAutoTrack = { [recorder] on in recorder.setAutoEnabled(on) }
        TripControlCenter.answered = { [model] _, _ in model.applyPendingDecisions() }

        model.applyPendingDecisions()
        recorder.liveActivity.cleanUp { [model] id in
            model.garage.trips.first(where: { $0.id == id })?.isPending == true
        }
        recorder.start()
    }

    /// cekmotor://rekam (mulai/berhenti merekam), cekmotor://komponen
    private func handle(url: URL) {
        guard url.scheme == "cekmotor" else { return }
        switch url.host {
        case "rekam":
            router.tab = .trips
            if recorder.isRecording { recorder.stopManual() } else { recorder.startManual() }
        case "komponen":
            router.tab = .vehicle
        case "berkendara":
            // Dari widget saat sedang berkendara: buka panel rekam (tanpa menghentikan).
            router.tab = .trips
        case "konfirmasi":
            model.applyPendingDecisions()
            router.tab = .trips
        case "perjalanan":
            // Dari widget Perjalanan: cekmotor://perjalanan/<id> membuka detailnya.
            model.applyPendingDecisions()
            router.tab = .trips
            router.openTripID = UUID(uuidString: url.lastPathComponent)
        default:
            break
        }
    }
}

@MainActor
@Observable
final class Router {
    enum Tab: Hashable { case vehicle, trips, history, settings }
    static weak var shared: Router?
    /// Diisi dari notifikasi pengingat: tunjuk komponen ini di model 3D.
    var focusComponentID: UUID?
    /// Diisi dari tombol "Catat servis" di notifikasi: buka form servis untuk komponen ini.
    var logServiceComponentID: UUID?
    var tab: Tab = DemoMode.tab ?? .vehicle
    /// Diisi dari widget Perjalanan: buka detail perjalanan ini.
    var openTripID: UUID?
}
