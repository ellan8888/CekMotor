import Foundation
import AppIntents
import MotorCore
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Mencatat jawaban "Tadi naik NMAX?" dari widget atau notifikasi.
/// Jawaban masuk antrean (TripDecisionQueue); aplikasi yang menerapkannya ke garasi/odometer.
/// Snapshot widget langsung diperbarui supaya kartu konfirmasi hilang seketika.
enum PendingDecisionStore {
    static func record(tripID: UUID, confirmed: Bool) {
        let dir = AppGroup.dataDirectory
        TripDecisionQueue.append(TripDecision(tripID: tripID, confirmed: confirmed), directory: dir)
        patchSnapshot(removing: tripID, confirmed: confirmed)
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    private static func patchSnapshot(removing tripID: UUID, confirmed: Bool) {
        let url = AppGroup.widgetSnapshotURL
        guard let data = try? Data(contentsOf: url),
              var snap = try? CoderFactory.decoder().decode(WidgetSnapshot.self, from: data) else { return }
        snap.applyAnswer(tripID: tripID, confirmed: confirmed)
        if let out = try? CoderFactory.encoder().encode(snap) {
            try? out.write(to: url, options: .atomic)
        }
    }
}

/// Tombol Ya/Bukan di widget dan Live Activity.
/// LiveActivityIntent = dijalankan di proses aplikasi (iOS menghidupkannya di latar belakang kalau perlu),
/// jadi odometer langsung bertambah dan Live Activity yang bertanya bisa ditutup.
struct ConfirmTripIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Konfirmasi perjalanan"
    static var description = IntentDescription("Menjawab apakah perjalanan otomatis tadi memakai motor ini.")
    static var isDiscoverable: Bool = false

    @Parameter(title: "ID perjalanan")
    var tripID: String

    @Parameter(title: "Naik motor ini")
    var confirmed: Bool

    init() {}

    init(tripID: UUID, confirmed: Bool) {
        self.tripID = tripID.uuidString
        self.confirmed = confirmed
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: tripID) {
            PendingDecisionStore.record(tripID: id, confirmed: confirmed)
            let answer = confirmed
            await MainActor.run { TripControlCenter.answered?(id, answer) }
        }
        return .result()
    }
}
