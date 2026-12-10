import SwiftUI

/// Ikon komponen buatan CekMotor (grid 24×24). Datanya dibuat oleh tools/icons/build.py.
enum GlyphElement {
    case path(String, fill: Bool, width: CGFloat, opacity: Double)
    case circle(cx: CGFloat, cy: CGFloat, r: CGFloat, fill: Bool, width: CGFloat, opacity: Double)
    case rect(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, rx: CGFloat, fill: Bool, width: CGFloat, opacity: Double)

    var isFill: Bool {
        switch self {
        case .path(_, let f, _, _), .circle(_, _, _, let f, _, _), .rect(_, _, _, _, _, let f, _, _): return f
        }
    }

    var lineWidth: CGFloat {
        switch self {
        case .path(_, _, let w, _), .circle(_, _, _, _, let w, _), .rect(_, _, _, _, _, _, let w, _): return w
        }
    }

    var opacity: Double {
        switch self {
        case .path(_, _, _, let o), .circle(_, _, _, _, _, let o), .rect(_, _, _, _, _, _, _, let o): return o
        }
    }

    /// Path dalam koordinat 24×24.
    var unitPath: Path {
        switch self {
        case .path(let d, _, _, _):
            return SVGPathParser.parse(d)
        case .circle(let cx, let cy, let r, _, _, _):
            return Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
        case .rect(let x, let y, let w, let h, let rx, _, _, _):
            return Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: rx)
        }
    }
}

/// Bentuk satu elemen ikon, diskalakan ke kotak yang diminta (bisa dipakai di widget).
struct GlyphShape: Shape {
    let element: GlyphElement

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        let dx = rect.minX + (rect.width - 24 * s) / 2
        let dy = rect.minY + (rect.height - 24 * s) / 2
        return element.unitPath.applying(CGAffineTransform(a: s, b: 0, c: 0, d: s, tx: dx, ty: dy))
    }
}

struct ComponentGlyph: View {
    /// Kunci katalog komponen (mis. "oli_mesin"). Komponen buatan sendiri memakai ikon kunci pas.
    var key: String
    var color: Color
    /// Ikon SF Symbol cadangan kalau kunci tidak dikenal.
    var fallbackSymbol: String = "wrench.adjustable.fill"

    static func hasGlyph(for key: String) -> Bool {
        library[resolve(key)] != nil
    }

    static func resolve(_ key: String) -> String {
        key.hasPrefix("custom_") ? "custom" : key
    }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let scale = side / 24
            if let elements = Self.library[Self.resolve(key)] {
                ZStack {
                    ForEach(elements.indices, id: \.self) { i in
                        let e = elements[i]
                        if e.isFill {
                            GlyphShape(element: e).fill(color.opacity(e.opacity))
                        } else {
                            GlyphShape(element: e).stroke(color.opacity(e.opacity),
                                                          style: StrokeStyle(lineWidth: e.lineWidth * scale, lineCap: .round, lineJoin: .round))
                        }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            } else {
                Image(systemName: fallbackSymbol)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(color)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Pengurai path SVG sederhana: M L H V C S Q T Z (huruf besar & kecil).
enum SVGPathParser {
    static func parse(_ d: String) -> Path {
        var path = Path()
        let tokens = tokenize(d)
        var current = CGPoint.zero
        var start = CGPoint.zero
        var lastControl: CGPoint?
        var command: Character = "M"
        var index = 0

        func number() -> CGFloat? {
            guard index < tokens.count, case .number(let v) = tokens[index] else { return nil }
            index += 1
            return CGFloat(v)
        }
        func point(relative: Bool) -> CGPoint? {
            guard let x = number(), let y = number() else { return nil }
            return relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
        }

        while index < tokens.count {
            if case .command(let c) = tokens[index] {
                command = c
                index += 1
            }
            let rel = command.isLowercase
            switch command.uppercased().first ?? "M" {
            case "M":
                guard let p = point(relative: rel) else { index += 1; continue }
                path.move(to: p); current = p; start = p; lastControl = nil
                command = rel ? "l" : "L" // pasangan berikutnya setelah M = L
            case "L":
                guard let p = point(relative: rel) else { index += 1; continue }
                path.addLine(to: p); current = p; lastControl = nil
            case "H":
                guard let x = number() else { index += 1; continue }
                let p = CGPoint(x: rel ? current.x + x : x, y: current.y)
                path.addLine(to: p); current = p; lastControl = nil
            case "V":
                guard let y = number() else { index += 1; continue }
                let p = CGPoint(x: current.x, y: rel ? current.y + y : y)
                path.addLine(to: p); current = p; lastControl = nil
            case "C":
                guard let c1 = point(relative: rel), let c2 = point(relative: rel), let p = point(relative: rel) else { index += 1; continue }
                path.addCurve(to: p, control1: c1, control2: c2); current = p; lastControl = c2
            case "S":
                guard let c2 = point(relative: rel), let p = point(relative: rel) else { index += 1; continue }
                let c1 = lastControl.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                path.addCurve(to: p, control1: c1, control2: c2); current = p; lastControl = c2
            case "Q":
                guard let c = point(relative: rel), let p = point(relative: rel) else { index += 1; continue }
                path.addQuadCurve(to: p, control: c); current = p; lastControl = c
            case "T":
                guard let p = point(relative: rel) else { index += 1; continue }
                let c = lastControl.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                path.addQuadCurve(to: p, control: c); current = p; lastControl = c
            case "Z":
                path.closeSubpath(); current = start; lastControl = nil
                // Z tidak punya angka; lompat kalau token berikutnya bukan perintah.
                if index < tokens.count, case .number = tokens[index] { index += 1 }
            default:
                index += 1
            }
        }
        return path
    }

    private enum Token { case command(Character), number(Double) }

    private static func tokenize(_ d: String) -> [Token] {
        var out: [Token] = []
        var buffer = ""
        func flush() {
            if !buffer.isEmpty, let v = Double(buffer) { out.append(.number(v)) }
            buffer = ""
        }
        for ch in d {
            if ch.isLetter && ch != "e" && ch != "E" {
                flush()
                out.append(.command(ch))
            } else if ch == "-" {
                // Tanda minus memulai angka baru, kecuali setelah eksponen.
                if let last = buffer.last, last == "e" || last == "E" { buffer.append(ch) } else { flush(); buffer.append(ch) }
            } else if ch == "," || ch == " " || ch == "\n" || ch == "\t" {
                flush()
            } else if ch == "." && buffer.contains(".") {
                flush(); buffer.append(ch)
            } else {
                buffer.append(ch)
            }
        }
        flush()
        return out
    }
}
