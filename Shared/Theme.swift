import SwiftUI
import MotorCore

/// Warna dan gaya CekMotor. Tema gelap dengan aksen oranye (status) dan biru (aksi).
enum Theme {
    static let background = Color(hex: "#0A0A0C")
    static let card = Color(hex: "#17171B")
    static let cardRaised = Color(hex: "#202026")
    static let stroke = Color.white.opacity(0.07)
    static let textSecondary = Color.white.opacity(0.55)
    static let accent = Color(hex: "#3B7CF6")
    static let glow = Color(hex: "#FF8A1F")

    static func color(for status: ComponentStatus) -> Color {
        switch status {
        case .overdue: return Color(hex: "#FF453A")
        case .dueSoon: return Color(hex: "#FF9F0A")
        case .noData: return Color(hex: "#FFD60A")
        case .ok: return Color(hex: "#30D158")
        case .untracked: return Color.white.opacity(0.4)
        }
    }

    /// Warna jejak menurut kecepatan (sama di aplikasi dan widget).
    static func speedColor(kmh: Double) -> Color {
        switch kmh {
        case ..<20: return Color(hex: "#30D158")
        case ..<40: return Color(hex: "#FFD60A")
        case ..<60: return Color(hex: "#FF9F0A")
        default: return Color(hex: "#FF453A")
        }
    }

    static func icon(for status: ComponentStatus) -> String {
        switch status {
        case .overdue: return "exclamationmark.octagon.fill"
        case .dueSoon: return "exclamationmark.triangle.fill"
        case .noData: return "questionmark.circle.fill"
        case .ok: return "checkmark.circle.fill"
        case .untracked: return "minus.circle"
        }
    }

    /// Pilihan warna bodi motor.
    static let bodyColors: [(name: String, hex: String)] = [
        ("Merah Doff", "#A8232B"), ("Merah Glossy", "#C8102E"), ("Hitam Doff", "#2A2B2F"), ("Putih", "#E9E9E6"),
        ("Biru Matte", "#2F4E7A"), ("Abu Titan", "#6B6F76"), ("Kuning", "#E5B219"),
    ]
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        let r, g, b: Double
        if s.count == 6 {
            r = Double((v >> 16) & 0xFF) / 255
            g = Double((v >> 8) & 0xFF) / 255
            b = Double(v & 0xFF) / 255
        } else {
            r = 1; g = 1; b = 1
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}

/// Batang sisa umur komponen (penuh = baru diservis).
struct LifeBar: View {
    var fraction: Double?
    var status: ComponentStatus

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                if let f = fraction {
                    Capsule()
                        .fill(LinearGradient(colors: [Theme.color(for: status).opacity(0.7), Theme.color(for: status)],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, geo.size.width * CGFloat(min(1, max(0, f)))))
                }
            }
        }
        .frame(height: 6)
    }
}


/// Latar widget CekMotor (dipakai widget dan pratinjau widget di aplikasi).
struct WidgetBackground: View {
    var hex: String
    var body: some View {
        ZStack {
            Color(hex: "#0C0C0F")
            RadialGradient(colors: [Theme.glow.opacity(0.35), .clear], center: .topTrailing, startRadius: 5, endRadius: 180)
        }
    }
}
