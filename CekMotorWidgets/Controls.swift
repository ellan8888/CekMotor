import WidgetKit
import SwiftUI
import AppIntents
import MotorCore

// MARK: - Tombol di Pusat Kontrol / Layar Kunci / Action Button (iOS 18+)

@available(iOSApplicationExtension 18.0, *)
struct RecordControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKinds.recordControl, provider: RecordingValue()) { isOn in
            ControlWidgetToggle("Rekam perjalanan", isOn: isOn, action: ToggleRecordingIntent()) { on in
                Label(on ? "Merekam" : "Rekam", systemImage: on ? "stop.circle.fill" : "record.circle")
            }
            .tint(.red)
        }
        .displayName("Rekam perjalanan")
        .description("Mulai atau hentikan rekaman perjalanan CekMotor.")
    }
}

@available(iOSApplicationExtension 18.0, *)
struct AutoTrackControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKinds.autoTrackControl, provider: AutoTrackValue()) { isOn in
            ControlWidgetToggle("Lacak Otomatis", isOn: isOn, action: ToggleAutoTrackIntent()) { on in
                Label(on ? "Lacak Otomatis aktif" : "Lacak Otomatis mati",
                      systemImage: on ? "location.fill" : "location.slash")
            }
            .tint(.orange)
        }
        .displayName("Lacak Otomatis")
        .description("Nyalakan atau matikan pencatatan perjalanan otomatis CekMotor.")
    }
}

@available(iOSApplicationExtension 18.0, *)
struct RecordingValue: ControlValueProvider {
    var previewValue: Bool { false }

    func currentValue() async throws -> Bool {
        // Status rekaman dianggap aktif hanya kalau data perjalanan langsung masih segar
        // (kalau aplikasi mati di tengah jalan, tombolnya tidak menyangka masih merekam).
        let dir = AppGroup.dataDirectory
        return ControlState.load(from: dir).isRecording && LiveTripState.load(from: dir) != nil
    }
}

@available(iOSApplicationExtension 18.0, *)
struct AutoTrackValue: ControlValueProvider {
    var previewValue: Bool { true }

    func currentValue() async throws -> Bool {
        ControlState.load(from: AppGroup.dataDirectory).autoTrackEnabled
    }
}
