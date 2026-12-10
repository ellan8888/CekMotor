import SwiftUI
import MotorCore

@main
struct CekMotorApp: App {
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
        recorder.onFinish = { [model] trip, points in
            try? model.store.saveTripPoints(points, for: trip.id)
            let add = Preferences.defaults.bool(forKey: Preferences.Key.tripsAddToOdometer)
            model.mutate { $0.addTrip(trip, addToOdometer: add) }
            model.saveNow()
            Task { await TripNamer.nameIfPossible(trip: trip, points: points, model: model) }
        }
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
        default:
            break
        }
    }
}

@MainActor
@Observable
final class Router {
    enum Tab: Hashable { case vehicle, trips, history, settings }
    var tab: Tab = DemoMode.tab ?? .vehicle
}
