import Foundation
import AppIntents
import MotorCore
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Penghubung intent → aplikasi. Diisi aplikasi saat mulai (CekMotorApp.wire).
/// Intent di bawah ini berjenis LiveActivityIntent sehingga selalu dijalankan di proses aplikasi;
/// di widget extension penghubung ini kosong dan tidak pernah dipakai.
@MainActor
enum TripControlCenter {
    /// Selesaikan perjalanan yang sedang direkam sekarang juga.
    static var finishTrip: (() -> Void)?
    /// Mulai (true) / hentikan (false) rekaman.
    static var setRecording: ((Bool) -> Void)?
    /// Nyalakan/matikan Lacak Otomatis.
    static var setAutoTrack: ((Bool) -> Void)?
    /// Jawaban "Tadi naik motor?" dari widget/Live Activity.
    static var answered: ((UUID, Bool) -> Void)?
}

/// Tombol "Selesai" di widget Perjalanan dan Live Activity.
struct FinishTripIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Selesaikan perjalanan"
    static var description = IntentDescription("Menghentikan perjalanan yang sedang direkam sekarang juga.")
    static var isDiscoverable: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        await MainActor.run { TripControlCenter.finishTrip?() }
        return .result()
    }
}

/// Tombol Rekam di Pusat Kontrol / Action Button.
struct ToggleRecordingIntent: SetValueIntent, LiveActivityIntent {
    static var title: LocalizedStringResource = "Rekam perjalanan"
    static var description = IntentDescription("Mulai atau hentikan rekaman perjalanan CekMotor.")

    @Parameter(title: "Merekam")
    var value: Bool

    init() {}

    func perform() async throws -> some IntentResult {
        let on = value
        await MainActor.run { TripControlCenter.setRecording?(on) }
        return .result()
    }
}

/// Tombol Lacak Otomatis di Pusat Kontrol.
struct ToggleAutoTrackIntent: SetValueIntent, LiveActivityIntent {
    static var title: LocalizedStringResource = "Lacak Otomatis"
    static var description = IntentDescription("Nyalakan atau matikan pencatatan perjalanan otomatis CekMotor.")

    @Parameter(title: "Aktif")
    var value: Bool

    init() {}

    func perform() async throws -> some IntentResult {
        let on = value
        await MainActor.run { TripControlCenter.setAutoTrack?(on) }
        return .result()
    }
}

/// Tombol ‹ › di widget: pilih halaman lain. Cukup di proses widget (hanya menulis pilihan halaman).
struct WidgetPageIntent: AppIntent {
    static var title: LocalizedStringResource = "Ganti halaman widget"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Widget")
    var kind: String

    @Parameter(title: "Halaman")
    var targetID: String

    init() {}

    init(kind: String, targetID: String) {
        self.kind = kind
        self.targetID = targetID
    }

    func perform() async throws -> some IntentResult {
        let dir = AppGroup.dataDirectory
        var store = WidgetPageStore.load(from: dir)
        store.select(targetID, for: kind)
        store.save(to: dir)
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
        #endif
        return .result()
    }
}

/// Nama jenis widget (dipakai aplikasi dan widget).
enum WidgetKinds {
    static let status = "CekMotorStatus"
    static let trip = "CekMotorTrip"
    static let recordControl = "CekMotorRecordControl"
    static let autoTrackControl = "CekMotorAutoTrackControl"
}
