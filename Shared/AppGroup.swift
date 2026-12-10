import Foundation

/// Folder data bersama aplikasi dan widget.
///
/// Aplikasi yang dipasang lewat SideStore/AltStore/iloader memakai Apple ID gratis, dan alat-alat itu
/// biasanya menambahkan Team ID ke nama App Group (mis. `group.com.ellan8888.cekmotor.ABCDE12345`).
/// Nama aslinya dicatat di Info.plist (`ALTAppGroups`), jadi semua kandidat dicoba satu per satu.
enum AppGroup {
    static let baseIdentifier = "group.com.ellan8888.cekmotor"

    static var candidates: [String] {
        var ids: [String] = []
        if let alt = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] { ids += alt }
        if let custom = Bundle.main.object(forInfoDictionaryKey: "CMAppGroup") as? String { ids.append(custom) }
        ids.append(baseIdentifier)
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }
    }

    /// Folder App Group yang bisa dipakai, atau nil kalau tidak ada (data tetap jalan di folder aplikasi).
    static let sharedContainer: URL? = {
        for id in candidates {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) {
                // Pastikan benar-benar bisa ditulis.
                let probe = url.appendingPathComponent(".probe")
                if (try? Data().write(to: probe)) != nil {
                    try? FileManager.default.removeItem(at: probe)
                    return url
                }
            }
        }
        return nil
    }()

    static var isShared: Bool { sharedContainer != nil }

    /// Folder utama data CekMotor.
    static var dataDirectory: URL {
        let base = sharedContainer
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("CekMotor", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var widgetSnapshotURL: URL {
        dataDirectory.appendingPathComponent("widget-snapshot.json")
    }
}
