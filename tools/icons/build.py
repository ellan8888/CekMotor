"""Ikon komponen CekMotor (grid 24x24, gaya garis).
Satu sumber untuk: tools/icons/preview.html (cek visual) dan Shared/ComponentGlyphs.swift (aplikasi + widget).
Elemen: ("p", d, opts) path SVG (perintah M L H V C Q Z saja), ("c", cx, cy, r, opts), ("r", x, y, w, h, rx, opts)
opts: fill=True untuk isi, w=tebal garis (default 1.8), o=opacity.
Jalankan: python3 tools/icons/build.py
"""
import math, json, os

def f(v): return f"{v:.2f}".rstrip('0').rstrip('.')

def gear(cx, cy, ro, ri, teeth, tooth_frac=0.45):
    pts = []
    step = 2 * math.pi / teeth
    for i in range(teeth):
        a0 = i * step - math.pi / 2
        a1 = a0 + step * (1 - tooth_frac) / 2
        a2 = a0 + step * (1 - tooth_frac) / 2 + step * tooth_frac
        a3 = a0 + step
        for a, r in ((a0, ri), (a1, ri), (a1 + 0.08, ro), (a2 - 0.08, ro), (a2, ri)):
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    d = "M" + " L".join(f"{f(x)} {f(y)}" for x, y in pts) + " Z"
    return d

def sector(cx, cy, r0, r1, a0, a1, n=8):
    """Juring cincin (bantalan kampas)."""
    pts = [(cx + r1 * math.cos(math.radians(a0 + (a1 - a0) * i / n)), cy + r1 * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]
    pts += [(cx + r0 * math.cos(math.radians(a1 - (a1 - a0) * i / n)), cy + r0 * math.sin(math.radians(a1 - (a1 - a0) * i / n))) for i in range(n + 1)]
    return "M" + " L".join(f"{f(x)} {f(y)}" for x, y in pts) + " Z"

def ticks(cx, cy, r0, r1, n, start=0):
    d = []
    for i in range(n):
        a = math.radians(start + 360 * i / n)
        d.append(f"M{f(cx + r0*math.cos(a))} {f(cy + r0*math.sin(a))} L{f(cx + r1*math.cos(a))} {f(cy + r1*math.sin(a))}")
    return " ".join(d)

def drop(cx, top, h):
    w = h * 0.62
    return (f"M{f(cx)} {f(top)} C{f(cx)} {f(top)} {f(cx-w/2)} {f(top+h*0.48)} {f(cx-w/2)} {f(top+h*0.68)} "
            f"C{f(cx-w/2)} {f(top+h*0.88)} {f(cx-w/4)} {f(top+h)} {f(cx)} {f(top+h)} "
            f"C{f(cx+w/4)} {f(top+h)} {f(cx+w/2)} {f(top+h*0.88)} {f(cx+w/2)} {f(top+h*0.68)} "
            f"C{f(cx+w/2)} {f(top+h*0.48)} {f(cx)} {f(top)} {f(cx)} {f(top)} Z")

def badge(letter):
    """Lencana kecil D (depan) / B (belakang) di pojok kanan bawah."""
    els = [("c", 19.6, 19.6, 3.7, {"w": 1.3})]
    if letter == "D":
        els.append(("p", "M18.3 17.6 L18.3 21.6 L19.4 21.6 Q21.3 21.6 21.3 19.6 Q21.3 17.6 19.4 17.6 Z", {"w": 1.2}))
    else:
        els.append(("p", "M18.3 17.6 L18.3 21.6 L19.9 21.6 Q21.2 21.6 21.2 20.5 Q21.2 19.5 19.8 19.5 L18.3 19.5 M19.8 19.5 Q20.9 19.5 20.9 18.55 Q20.9 17.6 19.7 17.6 L18.3 17.6", {"w": 1.2}))
    return els

def disc_brake(letter):
    cx, cy = 9.8, 10.8
    els = [("c", cx, cy, 7.6, {}), ("c", cx, cy, 2.4, {})]
    for i in range(6):
        a = math.radians(i * 60 + 30)
        els.append(("c", cx + 5.0 * math.cos(a), cy + 5.0 * math.sin(a), 0.75, {"fill": True}))
    # kaliper menjepit tepi kanan-atas piringan
    els.append(("p", sector(cx, cy, 5.6, 9.6, -60, -5, 6), {"fill": True}))
    return els + badge(letter)

def tire(letter, wide=False):
    cx, cy = 9.8, 9.8
    ro, ri = (9.0, 5.0) if wide else (8.6, 5.6)
    els = [("c", cx, cy, ro, {"w": 1.7}), ("c", cx, cy, ri, {"w": 1.5}),
           ("p", ticks(cx, cy, ri + 0.9, ro - 0.9, 16 if wide else 12, 8), {"w": 1.3}),
           ("c", cx, cy, ri - 2.2, {"w": 1.1}), ("c", cx, cy, 1.0, {"fill": True})]
    return els + badge(letter)

ICONS = {
    "oli_mesin": [  # kaleng oli dengan corong dan tetesan
        ("r", 3, 11, 12, 8.5, 1.6, {}),
        ("p", "M6.5 11 L6.5 8.6 L10.5 8.6 L10.5 11", {}),
        ("p", "M5.5 7.6 L11.5 7.6", {}),
        ("p", "M15 13.2 L20.6 9.4", {"w": 2}),
        ("p", "M3 13.3 Q0.9 13.3 0.9 15.25 Q0.9 17.2 3 17.2", {}),
        ("p", "M5.5 15.5 L12.5 15.5", {"w": 1.2, "o": 0.6}),
        ("p", drop(21.2, 12.2, 4.6), {"fill": True}),
    ],
    "oli_gardan": [  # roda gigi + tetesan oli
        ("p", gear(10.2, 11.6, 8.2, 6.3, 9), {"w": 1.6}),
        ("c", 10.2, 11.6, 2.6, {}),
        ("p", drop(19.6, 14.4, 7.0), {"fill": True}),
    ],
    "filter_udara": [  # elemen filter berlipat
        ("r", 2.8, 5, 18.4, 14, 2.2, {}),
        ("p", "M5.2 8.2 L6.9 15.8 L8.6 8.2 L10.3 15.8 L12 8.2 L13.7 15.8 L15.4 8.2 L17.1 15.8 L18.8 8.2", {"w": 1.3}),
        ("p", "M1 2.6 Q4 1.6 6 2.6 Q8 3.6 11 2.6", {"w": 1.2, "o": 0.7}),
    ],
    "throttle_body": [  # lubang throttle, katup kupu-kupu terbuka, poros + tuas, kilau bersih
        ("c", 10.5, 13, 7.3, {}),
        ("p", "M1.6 13 L18.6 13", {"w": 1.2}),
        ("p", "M10.5 6.6 Q13.4 13 10.5 19.4 Q7.6 13 10.5 6.6 Z", {"fill": True}),
        ("p", "M18.6 13 L21.6 9.6", {"w": 2}),
        ("c", 21.6, 9.6, 1.1, {"fill": True}),
        ("p", "M19.6 1.4 Q20 3.3 21.9 3.7 Q20 4.1 19.6 6 Q19.2 4.1 17.3 3.7 Q19.2 3.3 19.6 1.4 Z", {"fill": True}),
    ],
    "busi": [  # busi tegak + percikan
        ("r", 10.3, 1.6, 3.4, 2.6, 0.6, {"fill": True}),
        ("p", "M9.4 4.4 L14.6 4.4 L14 10.6 L10 10.6 Z", {}),
        ("p", "M9.8 6.6 L14.2 6.6 M10 8.6 L14 8.6", {"w": 1.1, "o": 0.7}),
        ("r", 7.9, 10.6, 8.2, 3.5, 0.7, {"fill": True}),
        ("r", 9.6, 14.1, 4.8, 5.2, 0.4, {"w": 1.4}),
        ("p", "M9.6 15.8 L14.4 15 M9.6 17.6 L14.4 16.8", {"w": 1.1}),
        ("p", "M12 19.3 L12 21.4 L14.3 21.4", {"w": 1.5}),
        ("p", "M18.2 14.6 L20.6 16.8 L18.9 17.4 L21.4 20.4", {"w": 1.4}),
    ],
    "servis_cvt": [  # dua puli + sabuk
        ("c", 7, 12, 4.8, {}),
        ("c", 7, 12, 1.6, {"fill": True}),
        ("c", 18.2, 12, 3.2, {}),
        ("c", 18.2, 12, 1.1, {"fill": True}),
        ("p", "M6.6 7.2 L18 8.8 M6.6 16.8 L18 15.2", {"w": 1.4}),
        ("p", "M2.4 3.4 L5 6 M22 3.6 L19.8 5.8", {"w": 1.2, "o": 0.6}),
    ],
    "v_belt": [  # sabuk berbentuk lingkar dengan gigi di dalam
        ("p", "M7 5.5 L17 5.5 C22.2 5.5 22.2 18.5 17 18.5 L7 18.5 C1.8 18.5 1.8 5.5 7 5.5 Z", {"w": 2.2}),
        ("p", " ".join(f"M{x} 7.6 L{x} 9" for x in (7, 9.5, 12, 14.5, 17)) + " " + " ".join(f"M{x} 15 L{x} 16.4" for x in (7, 9.5, 12, 14.5, 17)), {"w": 1.3}),
    ],
    "roller_slider": [  # tiga roller di jalur variator
        ("p", "M2 20.5 Q12 3 22 20.5", {"w": 1.2, "o": 0.6}),
        ("c", 5.8, 13.8, 2.9, {}), ("c", 5.8, 13.8, 0.9, {"fill": True}),
        ("c", 12, 7.6, 2.9, {}), ("c", 12, 7.6, 0.9, {"fill": True}),
        ("c", 18.2, 13.8, 2.9, {}), ("c", 18.2, 13.8, 0.9, {"fill": True}),
    ],
    "kampas_ganda": [  # rumah kopling + tiga sepatu kampas
        ("c", 12, 12, 9.6, {}),
        ("p", sector(12, 12, 5.4, 7.8, -80, 20), {"fill": True}),
        ("p", sector(12, 12, 5.4, 7.8, 40, 140), {"fill": True}),
        ("p", sector(12, 12, 5.4, 7.8, 160, 260), {"fill": True}),
        ("c", 12, 12, 2.2, {}),
    ],
    "kampas_rem_depan": disc_brake("D"),
    "kampas_rem_belakang": disc_brake("B"),
    "minyak_rem": [  # tabung minyak rem dengan garis MAX/MIN
        ("r", 8, 3.2, 8, 3.4, 0.9, {"fill": True}),
        ("r", 5.6, 6.6, 12.8, 14.2, 2.2, {}),
        ("p", "M5.6 10.4 L8.6 10.4 M5.6 16.6 L8.6 16.6", {"w": 1.2}),
        ("p", drop(13.4, 10.2, 7.2), {"fill": True}),
    ],
    "air_radiator": [  # radiator bersirip + tutup
        ("r", 2.8, 7.6, 18.4, 12.6, 1.6, {}),
        ("p", " ".join(f"M{x} 10 L{x} 17.8" for x in (6, 8.4, 10.8, 13.2, 15.6, 18)), {"w": 1.2}),
        ("p", "M16.6 7.6 L16.6 5.6", {"w": 1.6}),
        ("r", 14.6, 3, 4, 2.6, 0.8, {"fill": True}),
        ("p", "M3.5 22.4 Q5.5 21.2 7.5 22.4 Q9.5 23.6 11.5 22.4", {"w": 1.2, "o": 0.7}),
    ],
    "aki": [  # aki dengan terminal + dan −
        ("r", 2.8, 7.2, 18.4, 12.8, 2, {}),
        ("r", 5.2, 4.2, 3.8, 3, 0.6, {"fill": True}),
        ("r", 15, 4.2, 3.8, 3, 0.6, {"fill": True}),
        ("p", "M5.4 13.4 L9.2 13.4 M7.3 11.5 L7.3 15.3", {"w": 1.7}),
        ("p", "M14.9 13.4 L18.7 13.4", {"w": 1.7}),
    ],
    "ban_depan": tire("D"),
    "ban_belakang": tire("B", wide=True),
    "custom": [  # kunci pas
        ("p", "M14.5 3.2 Q11 3.4 10.6 6.8 Q10.5 7.8 10.9 8.8 L3.6 16.1 Q2.6 17.1 3.6 18.6 Q5 20 6 19 L13.3 11.7 Q14.3 12.1 15.3 12 Q18.8 11.6 18.9 8.1 L16.4 10.3 L13.9 9.8 L13.4 7.4 Z", {}),
    ],
}

root = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))

# ---------- preview HTML ----------
def svg(els, color="#30D158", size=72):
    out = [f'<svg width="{size}" height="{size}" viewBox="0 0 24 24" fill="none" stroke="{color}" stroke-linecap="round" stroke-linejoin="round">']
    for e in els:
        kind, opts = e[0], e[-1]
        style = f'fill="{color}" stroke="none"' if opts.get("fill") else f'stroke-width="{opts.get("w", 1.8)}"'
        if "o" in opts: style += f' opacity="{opts["o"]}"'
        if kind == "p": out.append(f'<path d="{e[1]}" {style}/>')
        elif kind == "c": out.append(f'<circle cx="{e[1]}" cy="{e[2]}" r="{e[3]}" {style}/>')
        elif kind == "r": out.append(f'<rect x="{e[1]}" y="{e[2]}" width="{e[3]}" height="{e[4]}" rx="{e[5]}" {style}/>')
    out.append('</svg>')
    return "".join(out)

colors = ["#30D158", "#FF9F0A", "#FFD60A", "#FF453A"]
cells = []
for i, (k, els) in enumerate(ICONS.items()):
    c = colors[i % 4]
    cells.append(f'<div class="cell"><div class="ic" style="background:{c}22">{svg(els, c)}</div><span>{k}</span></div>')
html = f"""<!DOCTYPE html><html><head><meta charset="utf-8"><style>
body{{background:#0A0A0C;color:#fff;font:14px -apple-system,Helvetica;margin:0;padding:20px}}
.grid{{display:grid;grid-template-columns:repeat(6,150px);gap:16px}}
.cell{{background:#17171B;border-radius:20px;padding:14px;display:flex;flex-direction:column;gap:10px}}
.ic{{width:96px;height:96px;border-radius:26px;display:flex;align-items:center;justify-content:center}}
span{{font-size:12px;color:#aaa}}</style></head><body><div class="grid">{''.join(cells)}</div></body></html>"""
open(os.path.join(os.path.dirname(__file__), 'preview.html'), 'w').write(html)

# ---------- Swift ----------
def sw_opts(o):
    return f'fill: {"true" if o.get("fill") else "false"}, width: {o.get("w", 1.8)}, opacity: {o.get("o", 1)}'
lines = ["// File ini DIBUAT OTOMATIS oleh tools/icons/build.py — jangan diedit manual.", "import CoreGraphics", "",
         "extension ComponentGlyph {", "    static let library: [String: [GlyphElement]] = ["]
for k, els in ICONS.items():
    lines.append(f'        "{k}": [')
    for e in els:
        kind, o = e[0], e[-1]
        if kind == "p": lines.append(f'            .path("{e[1]}", {sw_opts(o)}),')
        elif kind == "c": lines.append(f'            .circle(cx: {e[1]}, cy: {e[2]}, r: {e[3]}, {sw_opts(o)}),')
        elif kind == "r": lines.append(f'            .rect(x: {e[1]}, y: {e[2]}, w: {e[3]}, h: {e[4]}, rx: {e[5]}, {sw_opts(o)}),')
    lines.append("        ],")
lines += ["    ]", "}", ""]
open(os.path.join(root, 'Shared', 'ComponentGlyphs.swift'), 'w').write("\n".join(lines))
print("ikon:", len(ICONS))
