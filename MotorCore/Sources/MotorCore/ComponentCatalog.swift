import Foundation

/// Tag bagian model 3D. Harus sama dengan `tag` di file data model (Resources/Models/*.json).
public enum PartTag {
    public static let engineOil = "engine_oil"
    public static let finalGear = "final_gear"
    public static let airFilter = "air_filter"
    public static let cvt = "cvt"
    public static let sparkPlug = "spark_plug"
    public static let brakeFront = "brake_front"
    public static let brakeRear = "brake_rear"
    public static let brakeFluid = "brake_fluid"
    public static let coolant = "coolant"
    public static let battery = "battery"
    public static let tireFront = "tire_front"
    public static let tireRear = "tire_rear"
    public static let throttleBody = "throttle_body"
    /// Isi CVT (terlihat saat cover CVT dibuka di X-ray).
    public static let cvtBelt = "cvt_belt"
    public static let cvtRoller = "cvt_roller"
    public static let cvtClutch = "cvt_clutch"

    public static let all: [String] = [engineOil, finalGear, airFilter, cvt, sparkPlug, brakeFront, brakeRear,
                                       brakeFluid, coolant, battery, tireFront, tireRear, throttleBody,
                                       cvtBelt, cvtRoller, cvtClutch]
}

/// Templat komponen bawaan untuk satu model kendaraan.
public struct ComponentTemplate: Sendable, Hashable {
    public var key: String
    public var name: String
    public var category: ComponentCategory
    public var intervalKm: Double?
    public var intervalMonths: Int?
    public var icon: String
    public var partTags: [String]
    public var isImportant: Bool
    public var note: String

    public func makeComponent() -> TrackedComponent {
        TrackedComponent(key: key, name: name, category: category, intervalKm: intervalKm,
                         intervalMonths: intervalMonths, icon: icon, partTags: partTags,
                         isImportant: isImportant, note: note)
    }
}

public enum ComponentCatalog {
    /// Interval di sini perkiraan umum untuk NMAX lama (155 cc, injeksi, pendingin cairan, CVT).
    /// Pengguna bisa mengubah semuanya. Selalu utamakan buku servis resmi.
    public static func templates(for model: VehicleModel) -> [ComponentTemplate] {
        switch model {
        case .nmaxOld, .genericScooter:
            return nmaxOld
        }
    }

    public static func defaultComponents(for model: VehicleModel) -> [TrackedComponent] {
        templates(for: model).map { $0.makeComponent() }
    }

    public static func template(forKey key: String, model: VehicleModel) -> ComponentTemplate? {
        templates(for: model).first { $0.key == key }
    }

    static let nmaxOld: [ComponentTemplate] = [
        ComponentTemplate(key: "oli_mesin", name: "Oli Mesin", category: .mesin,
                          intervalKm: 2500, intervalMonths: 3, icon: "drop.fill",
                          partTags: [PartTag.engineOil], isImportant: true,
                          note: "Kapasitas ganti oli sekitar 0,9 liter (SAE 10W-40, JASO MB)."),
        ComponentTemplate(key: "oli_gardan", name: "Oli Gardan", category: .mesin,
                          intervalKm: 5000, intervalMonths: 6, icon: "gearshape.2.fill",
                          partTags: [PartTag.finalGear], isImportant: true,
                          note: "Sekitar 0,1 liter oli gardan SAE 10W-30/80W-90."),
        ComponentTemplate(key: "filter_udara", name: "Filter Udara", category: .mesin,
                          intervalKm: 12000, intervalMonths: 12, icon: "wind",
                          partTags: [PartTag.airFilter], isImportant: true,
                          note: "Tipe basah (viscous), diganti, tidak disemprot angin."),
        ComponentTemplate(key: "throttle_body", name: "Pembersihan Throttle Body", category: .mesin,
                          intervalKm: 10000, intervalMonths: 12, icon: "sparkles",
                          partTags: [PartTag.throttleBody], isImportant: false,
                          note: "Biasanya dibarengi reset ECU di bengkel."),
        ComponentTemplate(key: "busi", name: "Busi", category: .kelistrikan,
                          intervalKm: 8000, intervalMonths: 12, icon: "bolt.fill",
                          partTags: [PartTag.sparkPlug], isImportant: false,
                          note: "Standar NGK CR8E (iridium CR8EIX lebih awet)."),
        ComponentTemplate(key: "servis_cvt", name: "Servis CVT", category: .cvt,
                          intervalKm: 8000, intervalMonths: 6, icon: "fanblades.fill",
                          partTags: [PartTag.cvt], isImportant: true,
                          note: "Bersihkan ruang CVT dan filter udara CVT, cek roller dan slider."),
        ComponentTemplate(key: "v_belt", name: "V-Belt", category: .cvt,
                          intervalKm: 24000, intervalMonths: 24, icon: "infinity",
                          partTags: [PartTag.cvtBelt], isImportant: true,
                          note: "Cek retak atau aus tiap servis CVT."),
        ComponentTemplate(key: "roller_slider", name: "Roller & Slider", category: .cvt,
                          intervalKm: 24000, intervalMonths: nil, icon: "circle.grid.2x1.fill",
                          partTags: [PartTag.cvtRoller], isImportant: false,
                          note: "Ganti lebih cepat kalau tarikan awal terasa kasar atau ada bunyi."),
        ComponentTemplate(key: "kampas_ganda", name: "Kampas Kopling Ganda", category: .cvt,
                          intervalKm: 30000, intervalMonths: nil, icon: "circle.dashed",
                          partTags: [PartTag.cvtClutch], isImportant: false,
                          note: "Tanda aus: motor bergetar (gredek) saat mulai jalan."),
        ComponentTemplate(key: "kampas_rem_depan", name: "Kampas Rem Depan", category: .rem,
                          intervalKm: 15000, intervalMonths: nil, icon: "circle.circle.fill",
                          partTags: [PartTag.brakeFront], isImportant: true,
                          note: "Cek ketebalan tiap ganti oli. Ganti kalau sudah dekat garis batas."),
        ComponentTemplate(key: "kampas_rem_belakang", name: "Kampas Rem Belakang", category: .rem,
                          intervalKm: 15000, intervalMonths: nil, icon: "circle.circle",
                          partTags: [PartTag.brakeRear], isImportant: true,
                          note: "NMAX lama memakai rem cakram belakang."),
        ComponentTemplate(key: "minyak_rem", name: "Minyak Rem", category: .cairan,
                          intervalKm: 20000, intervalMonths: 24, icon: "drop.triangle.fill",
                          partTags: [PartTag.brakeFluid], isImportant: false,
                          note: "DOT 4. Cek level di tabung setang."),
        ComponentTemplate(key: "air_radiator", name: "Air Radiator", category: .cairan,
                          intervalKm: 24000, intervalMonths: 24, icon: "thermometer.medium",
                          partTags: [PartTag.coolant], isImportant: true,
                          note: "Pakai coolant khusus radiator, jangan air biasa. Cek tabung cadangan."),
        ComponentTemplate(key: "aki", name: "Aki", category: .kelistrikan,
                          intervalKm: nil, intervalMonths: 24, icon: "minus.plus.batteryblock.fill",
                          partTags: [PartTag.battery], isImportant: false,
                          note: "Tipe YTZ7V (aki kering)."),
        ComponentTemplate(key: "ban_depan", name: "Ban Depan", category: .ban,
                          intervalKm: 20000, intervalMonths: 36, icon: "circle.dotted",
                          partTags: [PartTag.tireFront], isImportant: true,
                          note: "Ukuran 110/70-13, tekanan sekitar 29 psi."),
        ComponentTemplate(key: "ban_belakang", name: "Ban Belakang", category: .ban,
                          intervalKm: 15000, intervalMonths: 36, icon: "circle.dotted",
                          partTags: [PartTag.tireRear], isImportant: true,
                          note: "Ukuran 130/70-13, tekanan sekitar 33 psi."),
    ]
}
