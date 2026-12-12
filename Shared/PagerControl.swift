import SwiftUI
import MotorCore

/// Tombol ‹ 2/6 › di widget. Tiap tombol membawa ID halaman tujuan (bukan nomor), lihat WidgetPageStore.
struct PagerControl: View {
    let kind: String
    let ids: [String]
    let index: Int

    var body: some View {
        HStack(spacing: 2) {
            arrow("chevron.left", delta: -1)
            Text("\(index + 1)/\(ids.count)")
                .font(.caption2.weight(.semibold)).monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize()
            arrow("chevron.right", delta: 1)
        }
    }

    @ViewBuilder
    private func arrow(_ symbol: String, delta: Int) -> some View {
        if let target = WidgetPageStore.neighbor(of: index, in: ids, delta: delta) {
            Button(intent: WidgetPageIntent(kind: kind, targetID: target)) {
                Image(systemName: symbol)
                    .font(.caption2.weight(.bold))
                    .frame(width: 24, height: 22)
                    .background(Circle().fill(Color.white.opacity(0.14)))
            }
            .buttonStyle(.plain)
        }
    }
}
