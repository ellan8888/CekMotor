import Foundation
import CryptoKit
import MotorCore

/// Cadangan online ke Supabase tanpa akun/login.
///
/// Cara kerja: aplikasi membuat **kode cadangan** acak (mis. `CM-7K4Q-9XWD-M2PA-HT3R`).
/// Server hanya menyimpan hash SHA-256 dari kode itu, dan data hanya bisa dibaca/ditulis lewat fungsi RPC
/// yang meminta kode yang sama. Tabelnya sendiri tertutup (RLS tanpa kebijakan).
/// Simpan kode ini baik-baik: kode itulah satu-satunya kunci untuk memulihkan data di iPhone lain.
enum CloudBackupConfig {
    /// Diisi lewat Info.plist (CMSupabaseURL, CMSupabaseKey) supaya mudah diganti tanpa mengubah kode.
    static var url: URL? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "CMSupabaseURL") as? String, !s.isEmpty else { return nil }
        return URL(string: s)
    }
    static var apiKey: String? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "CMSupabaseKey") as? String, !s.isEmpty else { return nil }
        return s
    }
    static var isConfigured: Bool { url != nil && apiKey != nil }
}

struct CloudBackupInfo: Decodable, Sendable {
    var updatedAt: Date
    var sizeBytes: Int
    var summary: String

    enum CodingKeys: String, CodingKey {
        case updatedAt = "updated_at"
        case sizeBytes = "size_bytes"
        case summary
    }
}

enum CloudBackupError: LocalizedError {
    case notConfigured
    case invalidCode
    case notFound
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Cadangan online belum dikonfigurasi di build ini."
        case .invalidCode: return "Kode cadangan tidak valid."
        case .notFound: return "Tidak ada cadangan untuk kode ini."
        case .server(let m): return "Server: \(m)"
        }
    }
}

enum BackupCode {
    private static let alphabet = Array("23456789ABCDEFGHJKMNPQRSTUVWXYZ") // tanpa 0/O/1/I/L

    static func generate() -> String {
        var rng = SystemRandomNumberGenerator()
        let chars = (0..<16).map { _ in alphabet[Int(rng.next(upperBound: UInt32(alphabet.count)))] }
        let groups = stride(from: 0, to: 16, by: 4).map { String(chars[$0..<$0 + 4]) }
        return "CM-" + groups.joined(separator: "-")
    }

    /// Rapikan input pengguna: huruf besar, buang spasi, tambahkan tanda hubung.
    static func normalize(_ input: String) -> String? {
        let raw = input.uppercased().filter { $0.isLetter || $0.isNumber }
        let body = raw.hasPrefix("CM") ? String(raw.dropFirst(2)) : raw
        guard body.count == 16, body.allSatisfy({ alphabet.contains($0) }) else { return nil }
        let chars = Array(body)
        return "CM-" + stride(from: 0, to: 16, by: 4).map { String(chars[$0..<$0 + 4]) }.joined(separator: "-")
    }

    static func hash(_ code: String) -> String {
        SHA256.hash(data: Data(code.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

actor CloudBackupService {
    static let shared = CloudBackupService()

    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 120
        return URLSession(configuration: c)
    }()

    private func rpc(_ name: String, body: [String: Any]) async throws -> Data {
        guard let base = CloudBackupConfig.url, let key = CloudBackupConfig.apiKey else { throw CloudBackupError.notConfigured }
        var req = URLRequest(url: base.appendingPathComponent("rest/v1/rpc/\(name)"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(key, forHTTPHeaderField: "apikey")
        if !key.hasPrefix("sb_") { req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
            throw CloudBackupError.server(msg ?? "HTTP \(status)")
        }
        return data
    }

    /// Unggah cadangan. Data dikompres dulu (zlib) lalu dikirim sebagai base64.
    func upload(_ payload: BackupPayload, code: String) async throws -> CloudBackupInfo {
        let json = try payload.encoded()
        let packed = try ZlibCodec.compress(json)
        let data = try await rpc("cekmotor_backup_put", body: [
            "p_key_hash": BackupCode.hash(code),
            "p_payload": packed.base64EncodedString(),
            "p_summary": payload.summary,
            "p_size": json.count,
        ])
        return try decodeInfo(data)
    }

    func info(code: String) async throws -> CloudBackupInfo? {
        let data = try await rpc("cekmotor_backup_info", body: ["p_key_hash": BackupCode.hash(code)])
        if let s = String(data: data, encoding: .utf8), s.trimmingCharacters(in: .whitespacesAndNewlines) == "null" { return nil }
        return try? decodeInfo(data)
    }

    func download(code: String) async throws -> BackupPayload {
        let data = try await rpc("cekmotor_backup_get", body: ["p_key_hash": BackupCode.hash(code)])
        guard let b64 = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) as? String,
              let packed = Data(base64Encoded: b64) else { throw CloudBackupError.notFound }
        return try BackupPayload.decode(try ZlibCodec.decompress(packed))
    }

    private func decodeInfo(_ data: Data) throws -> CloudBackupInfo {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let s = try decoder.singleValueContainer().decode(String.self)
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = f.date(from: s) { return date }
            f.formatOptions = [.withInternetDateTime]
            return f.date(from: s) ?? Date()
        }
        // RPC yang mengembalikan satu baris tabel dikirim sebagai objek, kadang sebagai array.
        if let arr = try? d.decode([CloudBackupInfo].self, from: data), let first = arr.first { return first }
        return try d.decode(CloudBackupInfo.self, from: data)
    }
}

/// Kompresi zlib memakai framework Compression milik Apple.
enum ZlibCodec {
    static func compress(_ data: Data) throws -> Data {
        try (data as NSData).compressed(using: .zlib) as Data
    }

    static func decompress(_ data: Data) throws -> Data {
        try (data as NSData).decompressed(using: .zlib) as Data
    }
}
