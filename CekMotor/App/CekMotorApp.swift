import SwiftUI
import MotorCore

@main
struct CekMotorApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()
    @State private var recorder = TripRecorder()
    @State private var router = Router()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(recorder)
                .environment(router)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .onAppear(perform: wire)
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

    private func wire() {
        guard recorder.onFinish == nil else { return }
        recorder.vehicleProvider = { [model] in model.vehicle }
        Router.shared = router
        NotificationManager.shared.model = model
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
        }
        model.applyPendingDecisions()
        recorder.liveActivity.endAll()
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
        case "konfirmasi":
            model.applyPendingDecisions()
            router.tab = .trips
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
}
