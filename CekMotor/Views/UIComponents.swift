import SwiftUI
import MotorCore

// MARK: - Gaya kartu

struct CardBackground: ViewModifier {
    var radius: CGFloat = 22
    var tint: Color? = nil

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Theme.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(LinearGradient(colors: [(tint ?? .clear).opacity(0.16), .clear],
                                                 startPoint: .topTrailing, endPoint: .bottomLeading))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(tint.map { $0.opacity(0.35) } ?? Theme.stroke, lineWidth: 1)
            )
    }
}

extension View {
    func card(radius: CGFloat = 22, tint: Color? = nil) -> some View {
        modifier(CardBackground(radius: radius, tint: tint))
    }
}

// MARK: - Status

struct StatusPill: View {
    var status: ComponentStatus
    var compact = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: Theme.icon(for: status))
                .font(.system(size: compact ? 10 : 12, weight: .bold))
            if !compact {
                Text(status.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .foregroundStyle(Theme.color(for: status))
        .padding(.horizontal, compact ? 6 : 12)
        .padding(.vertical, compact ? 4 : 7)
        .background(Capsule().fill(Theme.color(for: status).opacity(0.16)))
    }
}

/// Cincin sisa umur besar (halaman detail).
struct LifeRing: View {
    var fraction: Double?
    var status: ComponentStatus
    var icon: String
    var key: String? = nil

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.08), lineWidth: 14)
            Circle()
                .trim(from: 0, to: CGFloat(min(1, max(0, fraction ?? 0))))
                .stroke(Theme.color(for: status), style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: Theme.color(for: status).opacity(0.5), radius: 8)
            VStack(spacing: 6) {
                if let key, ComponentGlyph.hasGlyph(for: key) {
                    ComponentGlyph(key: key, color: Theme.color(for: status), fallbackSymbol: icon)
                        .frame(width: 38, height: 38)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(Theme.color(for: status))
                }
                if let f = fraction {
                    Text("\(Int((max(0, f) * 100).rounded()))%")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                    Text("sisa umur").font(.caption).foregroundStyle(Theme.textSecondary)
                } else {
                    Text("—").font(.system(size: 26, weight: .bold, design: .rounded))
                }
            }
        }
    }
}

/// Ikon komponen dengan latar gradasi.
struct ComponentIcon: View {
    var symbol: String
    var status: ComponentStatus
    var size: CGFloat = 44
    /// Kunci komponen untuk ikon buatan CekMotor; kalau tidak ada, pakai SF Symbol.
    var key: String? = nil

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .fill(Theme.color(for: status).opacity(0.14))
            if let key, ComponentGlyph.hasGlyph(for: key) {
                ComponentGlyph(key: key, color: Theme.color(for: status), fallbackSymbol: symbol)
                    .frame(width: size * 0.66, height: size * 0.66)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(Theme.color(for: status))
            }
        }
        .frame(width: size, height: size)
    }
}

struct SectionHeader: View {
    var title: String
    var icon: String? = nil
    var color: Color = .white
    var count: Int? = nil

    var body: some View {
        HStack(spacing: 10) {
            if let icon {
                Image(systemName: icon).foregroundStyle(color).font(.title3.weight(.semibold))
            }
            Text(title).font(.title3.weight(.bold))
            Spacer()
            if let count {
                Text("\(count)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(color)
                    .frame(minWidth: 30, minHeight: 30)
                    .background(Circle().fill(color.opacity(0.15)))
                    .overlay(Circle().strokeBorder(color.opacity(0.35)))
            }
        }
    }
}

/// Latar layar: hitam pekat dengan cahaya oranye lembut di belakang motor.
struct GlowBackground: View {
    var color: Color = Theme.glow
    var body: some View {
        ZStack {
            Theme.background
            RadialGradient(colors: [color.opacity(0.42), color.opacity(0.10), .clear],
                           center: .center, startRadius: 10, endRadius: 230)
        }
    }
}

struct StatTile: View {
    var title: String
    var value: String
    var icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.textSecondary)
            Text(value)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .card(radius: 16)
    }
}

// MARK: - Input angka

/// Kolom angka dengan pemisah ribuan ("70.000").
struct NumberField: View {
    var placeholder: String
    @Binding var value: Double?
    var suffix: String? = nil
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack {
            TextField(placeholder, text: $text)
                .keyboardType(.numberPad)
                .focused($focused)
                .onChange(of: text) { _, new in
                    let digits = new.filter(\.isNumber)
                    let v = Double(digits)
                    if value != v { value = v }
                    let formatted = v.map { Fmt.int($0) } ?? ""
                    if formatted != new { text = formatted }
                }
            if let suffix { Text(suffix).foregroundStyle(Theme.textSecondary) }
        }
        .onAppear { text = value.map { Fmt.int($0) } ?? "" }
    }
}

extension Double {
    var nonZero: Double? { self == 0 ? nil : self }
}
