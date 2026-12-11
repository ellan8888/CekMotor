import SwiftUI
import MotorCore

/// Label keterangan yang menunjuk bagian di model 3D: kartu kecil + garis penunjuk + titik berdenyut.
/// Posisi titik dibaca dari `SceneAnchorStore` (diperbarui SceneKit tiap frame), jadi garisnya ikut
/// bergerak saat motor berputar.
struct PartCallout: View {
    let store: SceneAnchorStore
    let component: TrackedComponent
    let estimate: ComponentEstimate?
    var onDetail: () -> Void
    var onClose: () -> Void

    @State private var lineProgress: CGFloat = 0
    @State private var cardShown = false
    @State private var cardSize = CGSize(width: 200, height: 120)

    private let margin: CGFloat = 12
    private var status: ComponentStatus { estimate?.status ?? .noData }
    private var color: Color { Theme.color(for: status) }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let anchor = store.point.map { clamp($0, in: size) }
            // Kartu di sisi yang berlawanan dengan titik, supaya garisnya tidak menutupi bagiannya.
            let onLeft = (anchor?.x ?? size.width / 2) > size.width * 0.5
            let origin = CGPoint(x: onLeft ? margin : size.width - cardSize.width - margin, y: margin)
            let start = CGPoint(x: origin.x + (onLeft ? cardSize.width - 26 : 26), y: origin.y + cardSize.height)

            ZStack(alignment: .topLeading) {
                if let anchor {
                    LeaderLine(start: start, end: anchor)
                        .trim(from: 0, to: lineProgress)
                        .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                        .shadow(color: color.opacity(0.6), radius: 4)
                        .allowsHitTesting(false)
                    PulseDot(color: color)
                        .position(anchor)
                        .opacity(lineProgress > 0.95 ? 1 : 0)
                        .animation(.easeOut(duration: 0.2), value: lineProgress > 0.95)
                }
                card
                    .background(GeometryReader { g in
                        Color.clear.preference(key: CardSizeKey.self, value: g.size)
                    })
                    .offset(x: origin.x, y: origin.y)
                    .scaleEffect(cardShown ? 1 : 0.92, anchor: onLeft ? .topLeading : .topTrailing)
                    .opacity(cardShown ? 1 : 0)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .animation(.spring(response: 0.45, dampingFraction: 0.85), value: onLeft)
        }
        .onPreferenceChange(CardSizeKey.self) { cardSize = $0 }
        .onAppear {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.82).delay(0.15)) { cardShown = true }
            withAnimation(.easeOut(duration: 0.55).delay(0.45)) { lineProgress = 1 }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                ComponentIcon(symbol: component.icon, status: status, size: 34, key: component.key)
                VStack(alignment: .leading, spacing: 2) {
                    Text(component.name)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 5) {
                        Circle().fill(color).frame(width: 7, height: 7)
                        Text(status.title).font(.caption2.weight(.semibold)).foregroundStyle(color)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 0)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tutup")
            }
            if let line = Fmt.intervalLine(component) {
                Label(line, systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.75))
                    .labelStyle(TightLabelStyle())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if let estimate {
                LifeBar(fraction: estimate.lifeFraction, status: status)
                Text(Fmt.estimateDetail(estimate))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Button(action: onDetail) {
                HStack(spacing: 4) {
                    Text("Lihat detail")
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                }
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(Capsule().fill(Theme.accent))
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(width: 196)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.black.opacity(0.35)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(color.opacity(0.45), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
    }

    private func clamp(_ p: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: min(max(p.x, 8), size.width - 8), y: min(max(p.y, 8), size.height - 8))
    }
}

private struct CardSizeKey: PreferenceKey {
    static var defaultValue = CGSize(width: 196, height: 120)
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}

/// Garis penunjuk: turun sedikit dari kartu, lalu menyerong ke titik bagian.
struct LeaderLine: Shape {
    var start: CGPoint
    var end: CGPoint

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(start.x, start.y), AnimatablePair(end.x, end.y)) }
        set {
            start = CGPoint(x: newValue.first.first, y: newValue.first.second)
            end = CGPoint(x: newValue.second.first, y: newValue.second.second)
        }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: start)
        let elbow = CGPoint(x: start.x, y: min(end.y, start.y + 18))
        p.addLine(to: elbow)
        p.addLine(to: end)
        return p
    }
}

/// Titik di ujung garis dengan cincin yang berdenyut.
struct PulseDot: View {
    var color: Color
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.7), lineWidth: 2)
                .frame(width: 28, height: 28)
                .scaleEffect(pulse ? 1.25 : 0.4)
                .opacity(pulse ? 0 : 0.9)
            Circle().fill(color.opacity(0.25)).frame(width: 18, height: 18)
            Circle().fill(.white).frame(width: 8, height: 8)
                .overlay(Circle().stroke(color, lineWidth: 2))
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeOut(duration: 1.3).repeatForever(autoreverses: false)) { pulse = true }
        }
    }
}
