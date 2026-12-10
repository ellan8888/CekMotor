// Generator model 3D Yamaha NMAX lama (2015–2019) untuk CekMotor.
// Menghasilkan mesh siap pakai (posisi, normal, indeks) per bagian, ditulis ke
//   CekMotor/Resources/Models/nmax_old.json  (manifest)
//   CekMotor/Resources/Models/nmax_old.bin   (Float32 posisi+normal, Uint32 indeks)
// Aplikasi (SceneKit) dan preview (three.js) memakai data yang sama persis.
//
// Sistem koordinat (meter): X = depan motor, Y = atas, Z = kanan motor. Tanah di y = 0.
// Jalankan: node build.mjs

import * as THREE from 'three';
import { mergeVertices, toCreasedNormals } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import { RoundedBoxGeometry } from 'three/examples/jsm/geometries/RoundedBoxGeometry.js';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const outDir = path.resolve(here, '../../CekMotor/Resources/Models');

// ---------- Dimensi utama (dari spesifikasi NMAX 155 2015) ----------
const WB = 1.35;                 // jarak sumbu roda
const FX = WB / 2, RX = -WB / 2; // posisi as depan / belakang
const FR = 0.242, RR = 0.256;    // jari-jari luar ban 110/70-13 dan 130/70-13
const FW = 0.110, RW = 0.130;    // lebar ban
const RIM = 0.168;               // jari-jari pelek 13"
const RAKE = 26 * Math.PI / 180; // sudut garpu

const parts = [];
function add(name, material, geometry, tag = null) {
  parts.push({ name, material, geometry, tag });
}

// ---------- Helper geometri ----------

/** Kurva Catmull-Rom tertutup lewat titik-titik, dengan sudut tajam di indeks `sharp`. */
function smooth(points, { samples = 10, sharp = [], closed = true } = {}) {
  const n = points.length;
  const out = [];
  const P = (i) => points[closed ? (i + n) % n : Math.max(0, Math.min(n - 1, i))];
  const last = closed ? n : n - 1;
  for (let i = 0; i < last; i++) {
    const p0 = P(i - 1), p1 = P(i), p2 = P(i + 1), p3 = P(i + 2);
    const sharpSeg = sharp.includes(i) || sharp.includes((i + 1) % n);
    for (let s = 0; s < samples; s++) {
      const t = s / samples;
      if (sharpSeg) {
        out.push([p1[0] + (p2[0] - p1[0]) * t, p1[1] + (p2[1] - p1[1]) * t]);
        continue;
      }
      const t2 = t * t, t3 = t2 * t;
      const f = (a, b, c, d) => 0.5 * ((2 * b) + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (-a + 3 * b - 3 * c + d) * t3);
      out.push([f(p0[0], p1[0], p2[0], p3[0]), f(p0[1], p1[1], p2[1], p3[1])]);
    }
  }
  if (!closed) out.push(points[n - 1]);
  return out;
}

/** Ekstrusi profil samping (bidang XY) dari z0 ke z1 dengan tepi membulat. */
function extrude(points, z0, z1, { bevel = 0.02, bevelSegs = 4, smoothIt = true, samples = 10, sharp = [] } = {}) {
  const pts = smoothIt ? smooth(points, { samples, sharp }) : points;
  const shape = new THREE.Shape(pts.map(([x, y]) => new THREE.Vector2(x, y)));
  const width = z1 - z0;
  const bt = Math.min(bevel, width * 0.45);
  const geo = new THREE.ExtrudeGeometry(shape, {
    depth: Math.max(0.0005, width - 2 * bt),
    bevelEnabled: bt > 0,
    bevelThickness: bt,
    bevelSize: bt,
    bevelOffset: -bt,
    bevelSegments: bevelSegs,
    curveSegments: 4,
  });
  geo.translate(0, 0, z0 + bt);
  return geo;
}

/** Lathe mengelilingi sumbu Z (as roda), pusat di (cx, cy). profile: [[jari2, z], ...]. */
function latheZ(profile, cx, cy, segments = 64) {
  const geo = new THREE.LatheGeometry(profile.map(([r, z]) => new THREE.Vector2(r, z)), segments);
  geo.rotateX(Math.PI / 2); // sumbu Y lathe → sumbu Z dunia
  geo.scale(1, 1, -1);      // perbaiki arah z setelah rotasi
  flipWinding(geo);
  geo.translate(cx, cy, 0);
  return geo;
}

/** Silinder dari titik a ke b. */
function cyl(a, b, r, { r2 = r, segs = 24, caps = true } = {}) {
  const va = new THREE.Vector3(...a), vb = new THREE.Vector3(...b);
  const len = va.distanceTo(vb);
  const geo = new THREE.CylinderGeometry(r2, r, len, segs, 1, !caps);
  geo.translate(0, len / 2, 0);
  const dir = vb.clone().sub(va).normalize();
  geo.applyQuaternion(new THREE.Quaternion().setFromUnitVectors(new THREE.Vector3(0, 1, 0), dir));
  geo.translate(va.x, va.y, va.z);
  return geo;
}

/** Pipa mengikuti kurva lewat titik-titik 3D. */
function tube(points, r, { segs = 64, radial = 16, closed = false } = {}) {
  const curve = new THREE.CatmullRomCurve3(points.map((p) => new THREE.Vector3(...p)), closed, 'centripetal');
  return new THREE.TubeGeometry(curve, segs, r, radial, closed);
}

function rbox(cx, cy, cz, sx, sy, sz, r = 0.01, rot = null) {
  const geo = new RoundedBoxGeometry(sx, sy, sz, 3, Math.min(r, sx / 2.01, sy / 2.01, sz / 2.01));
  if (rot) geo.rotateZ(rot);
  geo.translate(cx, cy, cz);
  return geo;
}

function sphere(c, r, sx = 1, sy = 1, sz = 1) {
  const geo = new THREE.SphereGeometry(r, 24, 16);
  geo.scale(sx, sy, sz);
  geo.translate(...c);
  return geo;
}

function flipWinding(geo) {
  if (geo.index) {
    const idx = geo.index.array;
    for (let i = 0; i < idx.length; i += 3) { const t = idx[i + 1]; idx[i + 1] = idx[i + 2]; idx[i + 2] = t; }
    geo.index.needsUpdate = true;
  } else {
    for (const name of Object.keys(geo.attributes)) {
      const a = geo.attributes[name];
      const s = a.itemSize, arr = a.array;
      for (let i = 0; i < a.count; i += 3) {
        for (let k = 0; k < s; k++) {
          const t = arr[(i + 1) * s + k]; arr[(i + 1) * s + k] = arr[(i + 2) * s + k]; arr[(i + 2) * s + k] = t;
        }
      }
    }
  }
  return geo;
}

/** Salinan cermin kiri-kanan (z → −z). */
function mirrorZ(geo) {
  const g = geo.clone();
  g.scale(1, 1, -1);
  return flipWinding(g);
}

/** Bagian simetris: tambahkan sisi kanan (z positif) dan sisi kiri hasil cermin. */
function addPair(name, material, geoRight, tag = null) {
  add(`${name}_r`, material, geoRight, tag);
  add(`${name}_l`, material, mirrorZ(geoRight), tag);
}


/** Pecah segitiga yang sisinya lebih panjang dari maxEdge (per sisi, jadi tidak ada retakan). */
function subdivide(geo, maxEdge = 0.03, maxIter = 8) {
  let g = geo.index ? geo.toNonIndexed() : geo;
  let pos = Array.from(g.attributes.position.array);
  const m2 = maxEdge * maxEdge;
  for (let it = 0; it < maxIter; it++) {
    const out = [];
    let changed = false;
    for (let t = 0; t < pos.length; t += 9) {
      const v = [pos.slice(t, t + 3), pos.slice(t + 3, t + 6), pos.slice(t + 6, t + 9)];
      const mid = (a, b) => [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2, (a[2] + b[2]) / 2];
      const long = (a, b) => ((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2) > m2;
      const L = [long(v[0], v[1]), long(v[1], v[2]), long(v[2], v[0])];
      const n = L.filter(Boolean).length;
      if (n === 0) { out.push(...v[0], ...v[1], ...v[2]); continue; }
      changed = true;
      if (n === 3) {
        const a = mid(v[0], v[1]), b = mid(v[1], v[2]), c = mid(v[2], v[0]);
        out.push(...v[0], ...a, ...c, ...a, ...v[1], ...b, ...c, ...b, ...v[2], ...a, ...b, ...c);
      } else if (n === 1) {
        const k = L.indexOf(true); // sisi v[k]→v[k+1]
        const A = v[k], B = v[(k + 1) % 3], C = v[(k + 2) % 3], M = mid(A, B);
        out.push(...A, ...M, ...C, ...M, ...B, ...C);
      } else {
        const k = L.indexOf(false); // sisi pendek v[k]→v[k+1]
        const A = v[k], B = v[(k + 1) % 3], C = v[(k + 2) % 3];
        const M1 = mid(B, C), M2 = mid(C, A);
        out.push(...A, ...B, ...M1, ...A, ...M1, ...M2, ...M2, ...M1, ...C);
      }
    }
    pos = out;
    if (!changed) break;
  }
  const r = new THREE.BufferGeometry();
  r.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  return r;
}

function distToPolygon(x, y, poly) {
  let best = Infinity;
  for (let i = 0; i < poly.length; i++) {
    const [ax, ay] = poly[i], [bx, by] = poly[(i + 1) % poly.length];
    const dx = bx - ax, dy = by - ay;
    const l2 = dx * dx + dy * dy || 1e-12;
    const t = Math.max(0, Math.min(1, ((x - ax) * dx + (y - ay) * dy) / l2));
    const ex = ax + t * dx - x, ey = ay + t * dy - y;
    best = Math.min(best, ex * ex + ey * ey);
  }
  return Math.sqrt(best);
}

/** Panel bodi membulat: ekstrusi + pecah segitiga + gembung di tengah (makin jauh dari tepi makin menonjol). */
function panelRef(points, half, { bevel = 0.05, bulge = 0.03, falloff = 0.12, samples = 12, sharp = [] } = {}, taperFn = null) {
  return { outline: smooth(points, { samples, sharp }), half, bevel, bulge, falloff, taper: taperFn };
}
function panel(points, z0, z1, { bevel = 0.05, bulge = 0.03, falloff = 0.12, samples = 12, sharp = [], maxEdge = 0.028 } = {}) {
  const outline = smooth(points, { samples, sharp });
  let g = extrude(outline, z0, z1, { bevel, smoothIt: false });
  g = subdivide(g, maxEdge);
  const zc = (z0 + z1) / 2;
  const p = g.attributes.position;
  for (let i = 0; i < p.count; i++) {
    const x = p.getX(i), y = p.getY(i), z = p.getZ(i);
    const d = distToPolygon(x, y, outline);
    const off = bulge * ss(0, falloff, d);
    p.setZ(i, z + Math.sign(z - zc) * off);
  }
  return g;
}

/**
 * Lapisan tipis (aksen/emblem) yang menempel mengikuti permukaan panel bodi.
 * ref: { outline, half, bulge, falloff, taper } dari panel yang ditempeli.
 */
function skin(points, ref, { thickness = 0.005, lift = 0.002, samples = 8, maxEdge = 0.02 } = {}) {
  let g = extrude(smooth(points, { samples }), 0, 0.01, { bevel: 0, smoothIt: false });
  g = subdivide(g, maxEdge);
  const p = g.attributes.position;
  for (let i = 0; i < p.count; i++) {
    const x = p.getX(i), y = p.getY(i), t = p.getZ(i) / 0.01; // t: 0 (dalam) … 1 (luar)
    const d = distToPolygon(x, y, ref.outline);
    // Ikuti tepi membulat (bevel) panel: di dekat garis luar permukaan melengkung ke dalam.
    const bt = ref.bevel ?? 0;
    const bevelDrop = d < bt ? bt - Math.sqrt(Math.max(0, bt * bt - (bt - d) * (bt - d))) : 0;
    const surf = (ref.half - bevelDrop + ref.bulge * ss(0, ref.falloff, d)) * (ref.taper ? ref.taper(x, y) : 1);
    p.setZ(i, surf + lift - thickness * 0.5 + thickness * t);
  }
  return g;
}

const rad = (d) => d * Math.PI / 180;
const clamp01 = (t) => Math.max(0, Math.min(1, t));
const ss = (a, b, x) => { const t = clamp01((x - a) / (b - a)); return t * t * (3 - 2 * t); };
const lerp = (a, b, t) => a + (b - a) * t;
/** Ubah lebar (z) bagian sesuai posisi x,y — membuat moncong/ekor meruncing. */
function taper(geo, fn) {
  const p = geo.attributes.position;
  for (let i = 0; i < p.count; i++) p.setZ(i, p.getZ(i) * fn(p.getX(i), p.getY(i)));
  p.needsUpdate = true;
  return geo;
}
const pol = (cx, cy, r, deg) => [cx + r * Math.cos(rad(deg)), cy + r * Math.sin(rad(deg))];

// =====================================================================
// RODA
// =====================================================================
function wheel(prefix, cx, cy, R, W, tireTag, discSide) {
  // Ban: penampang membulat
  const h = R - RIM;
  const tire = [];
  const steps = 18;
  for (let i = 0; i <= steps; i++) {
    const a = Math.PI * (i / steps); // 0..π dari sisi kiri ke kanan lewat tapak
    const z = -Math.cos(a) * W / 2;
    const r = RIM + 0.004 + h * Math.pow(Math.sin(a), 0.55);
    tire.push([r, z * (0.86 + 0.14 * Math.sin(a))]);
  }
  tire.unshift([RIM - 0.002, -W * 0.40]);
  tire.push([RIM - 0.002, W * 0.40]);
  add(`${prefix}_tire`, 'rubber', latheZ(tire, cx, cy, 72), tireTag);

  // Pelek
  const rimProf = [
    [RIM - 0.020, -W * 0.40], [RIM + 0.006, -W * 0.42], [RIM + 0.008, -W * 0.36], [RIM - 0.004, -W * 0.30],
    [RIM - 0.006, W * 0.30], [RIM + 0.008, W * 0.36], [RIM + 0.006, W * 0.42], [RIM - 0.020, W * 0.40],
  ];
  add(`${prefix}_rim`, 'wheel', latheZ(rimProf, cx, cy, 72));

  // Tromol/hub
  add(`${prefix}_hub`, 'wheel', latheZ([[0.012, -W * 0.48], [0.045, -W * 0.46], [0.05, -W * 0.3], [0.05, W * 0.3], [0.045, W * 0.46], [0.012, W * 0.48]], cx, cy, 40));

  // 5 jari-jari ganda (model Y)
  for (let k = 0; k < 5; k++) {
    const base = k * 72 + 18;
    for (const off of [-9, 9]) {
      const a0 = rad(base), a1 = rad(base + off * 1.6);
      const p0 = [cx + 0.042 * Math.cos(a0), cy + 0.042 * Math.sin(a0)];
      const p1 = [cx + (RIM - 0.012) * Math.cos(a1), cy + (RIM - 0.012) * Math.sin(a1)];
      // Jari-jari pipih: kotak memanjang
      const len = Math.hypot(p1[0] - p0[0], p1[1] - p0[1]);
      const g = new RoundedBoxGeometry(len, 0.020, W * 0.34, 2, 0.006);
      g.rotateZ(Math.atan2(p1[1] - p0[1], p1[0] - p0[0]));
      g.translate((p0[0] + p1[0]) / 2, (p0[1] + p1[1]) / 2, 0);
      add(`${prefix}_spoke_${k}_${off > 0 ? 'a' : 'b'}`, 'wheel', g);
    }
  }

  // As roda
  add(`${prefix}_axle`, 'metal', cyl([cx, cy, -W * 0.75], [cx, cy, W * 0.75], 0.009, { segs: 16 }));

  // Piringan cakram (sisi discSide: -1 kiri, +1 kanan)
  const dz = discSide * (W / 2 + 0.006);
  const disc = [];
  const N = 40;
  for (let i = 0; i < N; i++) {
    const a = (i / N) * Math.PI * 2;
    const r = 0.114 - (i % 2 === 0 ? 0 : 0.004); // tepi bergelombang (wave disc)
    disc.push([Math.cos(a) * r, Math.sin(a) * r]);
  }
  const discShape = new THREE.Shape(disc.map(([x, y]) => new THREE.Vector2(x, y)));
  const hole = new THREE.Path();
  hole.absarc(0, 0, 0.058, 0, Math.PI * 2, true);
  discShape.holes.push(hole);
  for (let i = 0; i < 10; i++) {
    const a = (i / 10) * Math.PI * 2;
    const hp = new THREE.Path();
    hp.absarc(Math.cos(a) * 0.088, Math.sin(a) * 0.088, 0.0065, 0, Math.PI * 2, true);
    discShape.holes.push(hp);
  }
  const discGeo = new THREE.ExtrudeGeometry(discShape, { depth: 0.005, bevelEnabled: false, curveSegments: 6 });
  discGeo.translate(cx, cy, dz - 0.0025);
  add(`${prefix}_disc`, 'disc', discGeo, prefix === 'front' ? 'brake_front' : 'brake_rear');
  // Dudukan piringan
  add(`${prefix}_disc_carrier`, 'metal', latheZ([[0.03, dz - 0.004], [0.06, dz - 0.004], [0.06, dz + 0.004], [0.03, dz + 0.004]], cx, cy, 32));
  return dz;
}

const fDiscZ = wheel('front', FX, FR, FR, FW, 'tire_front', -1);
const rDiscZ = wheel('rear', RX, RR, RR, RW, 'tire_rear', +1);

// Kaliper depan (di belakang-atas piringan, sisi kiri)
{
  const a = 150; // derajat dari depan
  const [x, y] = pol(FX, FR, 0.098, a);
  const g = rbox(x, y, fDiscZ - 0.016, 0.075, 0.042, 0.030, 0.010, rad(a - 90));
  add('front_caliper', 'caliper', g, 'brake_front');
  add('front_caliper_bracket', 'metal', rbox(...pol(FX, FR, 0.06, a + 15), fDiscZ - 0.026, 0.06, 0.03, 0.012, 0.005, rad(a - 70)), 'brake_front');
  add('front_brake_hose', 'rubberHose', tube([[x - 0.01, y + 0.02, fDiscZ - 0.02], [FX - 0.10, FR + 0.17, -0.085], [0.56, 0.60, -0.06], [0.52, 0.85, -0.07], [0.45, 0.99, -0.14], [0.41, 1.04, -0.20]], 0.0045, { segs: 60, radial: 8 }), 'brake_front');
}
// Kaliper belakang (sisi kanan, di bawah-depan as)
{
  const a = 205;
  const [x, y] = pol(RX, RR, 0.098, a);
  add('rear_caliper', 'caliper', rbox(x, y, rDiscZ + 0.016, 0.07, 0.042, 0.030, 0.010, rad(a - 90)), 'brake_rear');
  add('rear_brake_hose', 'rubberHose', tube([[x, y + 0.02, rDiscZ + 0.02], [RX + 0.18, 0.30, 0.10], [RX + 0.45, 0.36, 0.09], [-0.05, 0.37, 0.06], [0.36, 0.38, 0.06], [0.48, 0.62, 0.06], [0.48, 0.90, 0.08], [0.43, 1.01, 0.15], [0.41, 1.04, 0.20]], 0.0045, { segs: 60, radial: 8 }), 'brake_rear');
}

// =====================================================================
// GARPU DEPAN
// =====================================================================
const forkDir = [-Math.sin(RAKE), Math.cos(RAKE)];
const forkTop = [FX + forkDir[0] * 0.62, FR + forkDir[1] * 0.62];
for (const side of [1, -1]) {
  const z = side * 0.078;
  const low0 = [FX + 0.012, FR - 0.012];
  const low1 = [FX + forkDir[0] * 0.27, FR + forkDir[1] * 0.27];
  const g1 = cyl([low0[0], low0[1], z], [low1[0], low1[1], z], 0.026, { r2: 0.024 });
  add(`fork_lower_${side > 0 ? 'r' : 'l'}`, 'forkLower', g1);
  const g2 = cyl([low1[0], low1[1], z], [forkTop[0], forkTop[1], z], 0.019);
  add(`fork_upper_${side > 0 ? 'r' : 'l'}`, 'chrome', g2);
}
add('fork_bridge', 'trimBlack', rbox(forkTop[0] - 0.01, forkTop[1] - 0.04, 0, 0.07, 0.05, 0.20, 0.015, -RAKE));

// =====================================================================
// SPATBOR DEPAN (warna bodi)
// =====================================================================
{
  const outer = [], inner = [];
  for (let a = 10; a <= 140; a += 5) outer.push(pol(FX, FR, FR + 0.040 + 0.012 * Math.sin(rad((a - 10) * 1.38)), a));
  for (let a = 140; a >= 10; a -= 5) inner.push(pol(FX, FR, FR + 0.016, a));
  const prof = [...outer, ...inner];
  add('front_fender', 'body', extrude(prof, -0.072, 0.072, { bevel: 0.022, smoothIt: false }));
  // Garis aksen gelap di spatbor
  const strip = [];
  for (let a = 30; a <= 110; a += 5) strip.push(pol(FX, FR, FR + 0.056, a));
  for (let a = 110; a >= 30; a -= 5) strip.push(pol(FX, FR, FR + 0.046, a));
}

// =====================================================================
// BODI DEPAN: tameng kaki (hitam), cover depan (merah), moncong & lampu
// =====================================================================
// Tameng kaki bagian dalam (menghadap pengendara), hitam
add('leg_shield', 'trimBlack', taper(panel([
  [0.32, 0.41], [0.45, 0.42], [0.48, 0.60], [0.50, 0.80], [0.50, 0.94], [0.45, 0.965], [0.39, 0.925], [0.35, 0.78], [0.325, 0.60], [0.31, 0.47],
], -0.175, 0.175, { bevel: 0.05, bulge: 0.012 }), (x, y) => lerp(1, 0.9, ss(0.85, 1.0, y))));

// Cover depan (warna bodi): dari atas spatbor naik ke lampu, lalu ke setang. Meruncing ke depan.
const frontTaper = (x, y) => lerp(1, 0.6, ss(0.60, 0.93, x)) * lerp(0.7, 1, ss(0.42, 0.82, y)) * lerp(1, 0.92, ss(0.92, 1.0, y));
const frontPts = [
  [0.38, 0.42], [0.53, 0.47], [0.64, 0.525], [0.76, 0.55], [0.83, 0.585], [0.885, 0.70], [0.925, 0.835], [0.915, 0.89],
  [0.84, 0.925], [0.70, 0.93], [0.56, 0.915], [0.47, 0.875], [0.405, 0.76], [0.385, 0.58],
];
const frontOpts = { bevel: 0.028, bulge: 0.014, falloff: 0.12, sharp: [6, 7] };
add('front_cover', 'body', taper(panel(frontPts, -0.155, 0.155, frontOpts), frontTaper));
const frontRef = panelRef(frontPts, 0.155, frontOpts, frontTaper);
// Lis gelap di bawah cover depan (di atas roda)
add('front_lower', 'panelGrey', taper(extrude([
  [0.45, 0.405], [0.55, 0.45], [0.66, 0.50], [0.77, 0.525], [0.80, 0.545], [0.76, 0.56], [0.64, 0.54], [0.53, 0.49], [0.46, 0.45],
], -0.17, 0.17, { bevel: 0.02, samples: 8 }), frontTaper));

// Rumah lampu depan: dua "mata elang" hitam glossy dipisah punggung tengah warna bodi
for (const side of [1, -1]) {
  const g = extrude([[0.885, 0.84], [0.912, 0.822], [0.937, 0.84], [0.942, 0.87], [0.917, 0.89], [0.887, 0.875]], 0.015, 0.112, { bevel: 0.008, samples: 8 });
  const p = g.attributes.position;
  for (let i = 0; i < p.count; i++) {
    const z = p.getZ(i);
    p.setY(i, p.getY(i) + (z - 0.015) * 0.22);        // ujung luar naik
    p.setX(i, p.getX(i) - (z - 0.015) * 0.30);        // ujung luar mundur mengikuti muka yang meruncing
  }
  add(`headlight_bezel_${side > 0 ? 'r' : 'l'}`, 'trimGloss', side > 0 ? g : mirrorZ(g));
  const l = extrude([[0.917, 0.84], [0.937, 0.845], [0.942, 0.868], [0.922, 0.876]], 0.025, 0.095, { bevel: 0.003, smoothIt: false });
  const q = l.attributes.position;
  for (let i = 0; i < q.count; i++) {
    const z = q.getZ(i);
    q.setY(i, q.getY(i) + (z - 0.015) * 0.22);
    q.setX(i, q.getX(i) - (z - 0.015) * 0.30 + 0.006);
  }
  add(`headlight_${side > 0 ? 'r' : 'l'}`, 'headlight', side > 0 ? l : mirrorZ(l));
}
// Lampu sein depan (amber) di bahu cover
for (const side of [1, -1]) {
  const g = extrude([[0.78, 0.94], [0.85, 0.915], [0.87, 0.93], [0.80, 0.962]], 0.092, 0.128, { bevel: 0.006, samples: 6 });
  add(`turn_front_${side > 0 ? 'r' : 'l'}`, 'amber', side > 0 ? g : mirrorZ(g));
}
// Emblem garis krom di samping cover depan
// Bagian bawah-belakang cover depan berwarna abu gelap (menyambung ke panel abu di dek)
addPair('front_side_panel', 'panelGrey', skin([[0.39, 0.43], [0.53, 0.475], [0.64, 0.53], [0.60, 0.60], [0.50, 0.64], [0.43, 0.62], [0.40, 0.55]], frontRef, { thickness: 0.006 }));
// Garis tajam di samping cover depan (lipatan bodi NMAX)
addPair('front_side_trim', 'trimGloss', skin([[0.47, 0.70], [0.66, 0.70], [0.84, 0.76], [0.84, 0.768], [0.66, 0.709], [0.47, 0.709]], frontRef, { thickness: 0.004, lift: 0.003 }));
// Aksen perak di tengah muka (di antara dua lampu)
add('front_nose_silver', 'accentSilver', extrude([[0.905, 0.80], [0.93, 0.83], [0.935, 0.895], [0.915, 0.92], [0.895, 0.88]], -0.03, 0.03, { bevel: 0.008, samples: 8 }));
add('front_emblem', 'chrome', rbox(0.935, 0.845, 0, 0.01, 0.018, 0.022, 0.004));

// Visor tinggi hitam (ciri NMAX lama): pelat tipis miring, melebar di bawah, menyempit ke atas
{
  const front = [[0.905, 0.905], [0.875, 0.965], [0.82, 1.05], [0.765, 1.13], [0.745, 1.15]];
  const back = front.map(([x, y]) => [x - 0.014, y - 0.004]).reverse();
  add('windscreen', 'visor', taper(extrude([...front, ...back], -0.168, 0.168, { bevel: 0.005, samples: 6 }),
    (x, y) => lerp(1, 0.5, ss(0.93, 1.15, y))));
}

// =====================================================================
// SETANG & PANEL METER
// =====================================================================
add('handle_cover', 'trimBlack', taper(panel([
  [0.48, 0.985], [0.66, 0.99], [0.67, 1.04], [0.60, 1.075], [0.47, 1.08], [0.405, 1.05], [0.41, 1.00],
], -0.235, 0.235, { bevel: 0.035, bulge: 0.015, falloff: 0.05 }), (x) => lerp(1, 0.7, ss(0.5, 0.68, x))));
add('handle_cover_top', 'body', extrude([
  [0.50, 1.035], [0.655, 1.03], [0.61, 1.07], [0.50, 1.075], [0.46, 1.06],
], -0.20, 0.20, { bevel: 0.02, samples: 8 }));
// Layar meter
add('meter', 'lcd', extrude([[0.47, 1.07], [0.56, 1.072], [0.585, 1.083], [0.47, 1.088], [0.445, 1.081]], -0.085, 0.085, { bevel: 0.004, samples: 6, smoothIt: false }));
// Batang setang + handgrip
for (const side of [1, -1]) {
  const s = side > 0 ? 'r' : 'l';
  add(`handlebar_${s}`, 'metal', cyl([0.42, 1.03, side * 0.22], [0.40, 1.035, side * 0.30], 0.011));
  add(`grip_${s}`, 'rubber', cyl([0.40, 1.035, side * 0.29], [0.385, 1.04, side * 0.375], 0.017, { segs: 20 }));
  add(`bar_end_${s}`, 'chrome', cyl([0.385, 1.04, side * 0.374], [0.384, 1.04, side * 0.392], 0.019, { segs: 20 }));
  add(`switch_${s}`, 'trimBlack', rbox(0.405, 1.035, side * 0.27, 0.05, 0.045, 0.04, 0.012));
  add(`lever_${s}`, 'metal', tube([[0.43, 1.05, side * 0.25], [0.44, 1.05, side * 0.30], [0.43, 1.045, side * 0.36], [0.425, 1.04, side * 0.375]], 0.0055, { segs: 20, radial: 8 }));
  // Tabung minyak rem
  add(`brake_reservoir_${s}`, 'reservoir', rbox(0.415, 1.085, side * 0.235, 0.05, 0.03, 0.045, 0.008), 'brake_fluid');
  add(`brake_reservoir_cap_${s}`, 'metal', rbox(0.415, 1.103, side * 0.235, 0.046, 0.006, 0.041, 0.003), 'brake_fluid');
  // Spion
  add(`mirror_stem_${s}`, 'trimBlack', tube([[0.45, 1.07, side * 0.20], [0.45, 1.16, side * 0.24], [0.43, 1.24, side * 0.29]], 0.007, { segs: 24, radial: 8 }));
  add(`mirror_${s}`, 'trimBlack', extrude([[0.42, 1.23], [0.46, 1.25], [0.47, 1.29], [0.44, 1.31], [0.40, 1.29], [0.395, 1.25]], side > 0 ? 0.26 : -0.38, side > 0 ? 0.38 : -0.26, { bevel: 0.012, samples: 6 }));
}

// =====================================================================
// DEK (FLOOR) DAN RANGKA BAWAH
// =====================================================================
add('floorboard', 'floorMat', extrude([
  [0.34, 0.385], [0.32, 0.415], [-0.11, 0.415], [-0.14, 0.40], [-0.12, 0.385],
], -0.165, 0.165, { bevel: 0.012, smoothIt: false }));
add('floor_side', 'panelGrey', taper(panel([
  [0.44, 0.41], [0.36, 0.25], [0.10, 0.195], [-0.14, 0.205], [-0.22, 0.30], [-0.16, 0.415],
], -0.17, 0.17, { bevel: 0.05, bulge: 0.02, falloff: 0.08 }), (x) => lerp(1, 0.85, ss(0.25, 0.44, x))));
// Garis aksen samping dek (perak)
addPair('floor_trim', 'accentSilver', extrude([[0.33, 0.345], [0.10, 0.30], [-0.15, 0.305], [-0.15, 0.32], [0.10, 0.318], [0.33, 0.36]], 0.188, 0.196, { bevel: 0.002, samples: 8 }));

// =====================================================================
// BODI BELAKANG, AKSEN BUMERANG, JOK, LAMPU BELAKANG
// =====================================================================
const rearBodyProfile = [
  [-0.02, 0.415], [-0.07, 0.56], [-0.125, 0.715], [-0.17, 0.745], [-0.40, 0.762], [-0.62, 0.785], [-0.84, 0.82], [-0.96, 0.855],
  [-0.995, 0.835], [-0.975, 0.79], [-0.88, 0.715], [-0.73, 0.635], [-0.56, 0.56], [-0.40, 0.49], [-0.24, 0.43], [-0.12, 0.405],
];
const rearTaper = (x, y) => lerp(1, 0.52, ss(-0.62, -1.0, x)) * lerp(1, 0.92, ss(0.0, -0.12, -x) * ss(0.5, 0.41, y));
const rearOpts = { bevel: 0.06, bulge: 0.035, falloff: 0.14 };
add('rear_body', 'body', taper(panel(rearBodyProfile, -0.15, 0.15, rearOpts), rearTaper));
const rearRef = panelRef(rearBodyProfile, 0.15, rearOpts, rearTaper);

// Panel abu gelap besar di bagian bawah bodi belakang (khas NMAX lama), batasnya naik ke belakang
addPair('side_boomerang', 'panelGrey', skin([
  [-0.035, 0.42], [-0.075, 0.535], [-0.20, 0.565], [-0.42, 0.605], [-0.66, 0.655], [-0.86, 0.725], [-0.95, 0.785],
  [-0.955, 0.77], [-0.88, 0.715], [-0.73, 0.635], [-0.56, 0.56], [-0.40, 0.49], [-0.24, 0.43], [-0.12, 0.405],
], rearRef, { thickness: 0.006, samples: 10 }));
// Garis lipatan gelap di batas merah–abu
addPair('side_chrome', 'trimGloss', skin([
  [-0.075, 0.535], [-0.20, 0.565], [-0.42, 0.605], [-0.66, 0.655], [-0.86, 0.725], [-0.86, 0.735], [-0.66, 0.665], [-0.42, 0.615], [-0.20, 0.575], [-0.075, 0.545],
], rearRef, { thickness: 0.004, lift: 0.004, samples: 6 }));

// Jok bertingkat
add('seat', 'seat', panel([
  [-0.10, 0.735], [-0.13, 0.775], [-0.20, 0.79], [-0.45, 0.79], [-0.53, 0.80], [-0.58, 0.845], [-0.70, 0.86], [-0.84, 0.865],
  [-0.885, 0.85], [-0.87, 0.82], [-0.70, 0.80], [-0.45, 0.762], [-0.20, 0.745],
], -0.135, 0.135, { bevel: 0.05, bulge: 0.015, falloff: 0.06 }));
taper(parts[parts.length - 1].geometry, (x) => lerp(1, 0.72, ss(-0.66, -0.9, x)) * lerp(1, 0.82, ss(-0.2, -0.1, x)));
// Jahitan/aksen jok
addPair('seat_stitch', 'seatAccent', extrude([[-0.20, 0.775], [-0.45, 0.775], [-0.45, 0.779], [-0.20, 0.779]], 0.120, 0.150, { bevel: 0.002, smoothIt: false }));

// Lampu belakang & sein
add('tail_light', 'tailRed', extrude([[-0.955, 0.80], [-0.99, 0.82], [-0.985, 0.845], [-0.95, 0.85], [-0.93, 0.83]], -0.10, 0.10, { bevel: 0.01, samples: 8 }));
for (const side of [1, -1]) {
  const g = extrude([[-0.93, 0.775], [-0.975, 0.795], [-0.97, 0.81], [-0.93, 0.80]], 0.105, 0.150, { bevel: 0.006, samples: 6 });
  add(`turn_rear_${side > 0 ? 'r' : 'l'}`, 'amber', side > 0 ? g : mirrorZ(g));
}

// Pegangan belakang (grab bar)
for (const side of [1, -1]) {
  add(`grab_bar_${side > 0 ? 'r' : 'l'}`, 'trimBlack', tube([
    [-0.56, 0.835, side * 0.168], [-0.70, 0.875, side * 0.178], [-0.83, 0.89, side * 0.17], [-0.92, 0.895, side * 0.12],
  ], 0.014, { segs: 40, radial: 12 }));
}

// Spakbor belakang (hugger) + dudukan plat
{
  const prof = [];
  for (let a = 60; a <= 150; a += 6) prof.push(pol(RX, RR, RR + 0.035, a));
  for (let a = 150; a >= 60; a -= 6) prof.push(pol(RX, RR, RR + 0.018, a));
  add('rear_hugger', 'trimBlack', extrude(prof, -0.07, 0.07, { bevel: 0.012, smoothIt: false }));
  add('rear_mudguard', 'trimBlack', extrude([[-0.90, 0.72], [-0.95, 0.70], [-1.02, 0.56], [-1.00, 0.53], [-0.92, 0.62], [-0.86, 0.70]], -0.06, 0.06, { bevel: 0.015, samples: 8 }));
  add('plate', 'plate', rbox(-1.01, 0.58, 0, 0.012, 0.09, 0.20, 0.004, rad(-25)));
}

// =====================================================================
// UNIT MESIN (SWING ARM), CVT, GARDAN, FILTER UDARA, THROTTLE BODY, BUSI
// =====================================================================
// Bentuk CVT: lambung dua lingkaran (depan besar di puli depan, belakang di as roda)
function hull2(c1, r1, c2, r2, n = 48) {
  const pts = [];
  const dx = c2[0] - c1[0], dy = c2[1] - c1[1];
  const d = Math.hypot(dx, dy);
  const base = Math.atan2(dy, dx);
  const phi = Math.acos((r1 - r2) / d);
  // busur lingkaran 1 (sisi luar), lalu busur lingkaran 2
  for (let i = 0; i <= n; i++) {
    const a = base + phi + (2 * Math.PI - 2 * phi) * (i / n);
    pts.push([c1[0] + r1 * Math.cos(a), c1[1] + r1 * Math.sin(a)]);
  }
  for (let i = 0; i <= n; i++) {
    const a = base - phi + (2 * phi) * (i / n);
    pts.push([c2[0] + r2 * Math.cos(a), c2[1] + r2 * Math.sin(a)]);
  }
  return pts;
}
const cvtFront = [-0.02, 0.27], cvtRear = [RX, RR];
add('cvt_cover', 'engineCase', extrude(hull2(cvtFront, 0.125, cvtRear, 0.085), -0.165, -0.095, { bevel: 0.022, smoothIt: false }), 'cvt');
add('cvt_cover_trim', 'chrome', extrude(hull2([-0.06, 0.29], 0.07, [-0.42, 0.29], 0.04), -0.172, -0.160, { bevel: 0.004, smoothIt: false }), 'cvt');
add('cvt_intake', 'trimBlack', rbox(-0.15, 0.39, -0.14, 0.16, 0.06, 0.05, 0.02, rad(8)), 'cvt');
// Gardan (final gear) di as belakang sisi kiri, sedikit menonjol dari CVT
add('final_gear_case', 'engineMetal', latheZ([[0.0, -0.175], [0.055, -0.175], [0.065, -0.168], [0.065, -0.150], [0.04, -0.140]], RX, RR, 40), 'final_gear');
add('final_gear_bolt', 'metal', cyl([RX + 0.04, RR - 0.03, -0.18], [RX + 0.04, RR - 0.03, -0.172], 0.01, { segs: 6 }), 'final_gear');

// Bak mesin (crankcase) di tengah
add('crankcase', 'engineMetal', extrude([
  [-0.12, 0.17], [0.10, 0.15], [0.17, 0.20], [0.18, 0.30], [0.10, 0.37], [-0.05, 0.38], [-0.14, 0.31],
], -0.095, 0.075, { bevel: 0.03, samples: 8 }), 'engine_oil');
add('oil_drain_bolt', 'metal', cyl([0.02, 0.152, 0.0], [0.02, 0.13, 0.0], 0.012, { segs: 6 }), 'engine_oil');
add('oil_filler_cap', 'reservoir', cyl([-0.04, 0.33, 0.07], [-0.04, 0.36, 0.105], 0.018, { segs: 16 }), 'engine_oil');

// Silinder dan kepala silinder (hampir mendatar, mengarah ke depan)
add('cylinder', 'engineMetal', rbox(0.21, 0.285, -0.01, 0.13, 0.12, 0.13, 0.02, rad(12)));
add('cylinder_head', 'engineMetal', rbox(0.30, 0.31, -0.01, 0.07, 0.14, 0.15, 0.02, rad(12)));
add('head_cover', 'engineCase', rbox(0.345, 0.325, -0.01, 0.04, 0.12, 0.13, 0.015, rad(12)));
// Busi + cop busi
add('spark_plug', 'sparkPlug', cyl([0.30, 0.37, -0.01], [0.31, 0.43, -0.01], 0.011, { segs: 12 }), 'spark_plug');
add('spark_plug_cap', 'rubber', cyl([0.31, 0.42, -0.01], [0.315, 0.47, -0.01], 0.017, { segs: 16 }), 'spark_plug');
add('ignition_wire', 'rubberHose', tube([[0.315, 0.47, -0.01], [0.28, 0.52, -0.03], [0.16, 0.50, -0.06], [0.06, 0.46, -0.09]], 0.005, { segs: 30, radial: 8 }), 'spark_plug');

// Throttle body + intake manifold (atas mesin, antara filter udara dan kepala silinder)
add('intake_manifold', 'engineMetal', tube([[0.30, 0.37, 0.02], [0.24, 0.44, 0.02], [0.12, 0.47, 0.0]], 0.024, { segs: 24, radial: 14 }), 'throttle_body');
add('throttle_body', 'throttle', cyl([0.13, 0.47, 0.0], [0.02, 0.48, -0.02], 0.030, { segs: 24 }), 'throttle_body');
add('throttle_body_sensor', 'trimBlack', rbox(0.075, 0.515, 0.03, 0.04, 0.03, 0.03, 0.006), 'throttle_body');
add('intake_boot', 'rubber', tube([[0.02, 0.48, -0.02], [-0.06, 0.49, -0.05], [-0.13, 0.50, -0.08]], 0.032, { segs: 20, radial: 14 }), 'air_filter');

// Kotak filter udara (sisi kiri, di atas CVT)
add('air_box', 'trimBlack', extrude([
  [-0.12, 0.43], [-0.10, 0.53], [-0.18, 0.585], [-0.42, 0.585], [-0.47, 0.53], [-0.45, 0.45], [-0.30, 0.43],
], -0.17, -0.03, { bevel: 0.025, samples: 8 }), 'air_filter');
add('air_box_cover', 'engineCase', extrude([
  [-0.15, 0.455], [-0.14, 0.53], [-0.20, 0.565], [-0.40, 0.565], [-0.44, 0.52], [-0.42, 0.465], [-0.30, 0.452],
], -0.182, -0.165, { bevel: 0.006, samples: 8 }), 'air_filter');

// Radiator (sisi kanan mesin) + tabung cadangan
add('radiator', 'radiator', rbox(0.07, 0.30, 0.115, 0.18, 0.15, 0.04, 0.012, rad(5)), 'coolant');
add('radiator_cover', 'trimBlack', rbox(0.07, 0.30, 0.142, 0.19, 0.16, 0.012, 0.005, rad(5)), 'coolant');
for (let i = 0; i < 6; i++) {
  add(`radiator_fin_${i}`, 'trimGloss', rbox(0.07, 0.245 + i * 0.022, 0.150, 0.17, 0.006, 0.006, 0.002, rad(5)), 'coolant');
}
add('coolant_hose', 'rubberHose', tube([[0.16, 0.30, 0.11], [0.26, 0.32, 0.07], [0.30, 0.32, 0.04]], 0.009, { segs: 20, radial: 8 }), 'coolant');
add('coolant_reservoir', 'reservoir', rbox(0.30, 0.47, 0.10, 0.06, 0.09, 0.04, 0.012), 'coolant');

// Aki di bawah jok depan (tersembunyi di bodi)
add('battery', 'battery', rbox(-0.20, 0.60, 0.0, 0.11, 0.10, 0.07, 0.008), 'battery');
add('battery_terminal_pos', 'batteryRed', rbox(-0.17, 0.655, 0.02, 0.018, 0.012, 0.018, 0.003), 'battery');
add('battery_terminal_neg', 'trimBlack', rbox(-0.23, 0.655, 0.02, 0.018, 0.012, 0.018, 0.003), 'battery');

// Lengan ayun kanan (penahan as belakang sisi knalpot)
add('swingarm_right', 'engineCase', extrude(hull2([-0.20, 0.27], 0.035, [RX, RR], 0.03), 0.085, 0.115, { bevel: 0.01, smoothIt: false }));

// Peredam kejut belakang ganda
for (const side of [1, -1]) {
  const z = side * 0.135;
  const a = [RX + 0.05, RR + 0.07, z], b = [-0.50, 0.68, z];
  add(`shock_body_${side > 0 ? 'r' : 'l'}`, 'trimBlack', cyl(a, [a[0] + (b[0] - a[0]) * 0.45, a[1] + (b[1] - a[1]) * 0.45, z], 0.022));
  add(`shock_rod_${side > 0 ? 'r' : 'l'}`, 'chrome', cyl(a, b, 0.008));
  // Pegas
  const spring = [];
  const turns = 9, n = 180;
  for (let i = 0; i <= n; i++) {
    const t = i / n;
    const p = [a[0] + (b[0] - a[0]) * (0.42 + 0.5 * t), a[1] + (b[1] - a[1]) * (0.42 + 0.5 * t)];
    const ang = t * turns * Math.PI * 2;
    const dir = new THREE.Vector3(b[0] - a[0], b[1] - a[1], 0).normalize();
    const perp = new THREE.Vector3(-dir.y, dir.x, 0);
    spring.push([p[0] + perp.x * Math.cos(ang) * 0.028, p[1] + perp.y * Math.cos(ang) * 0.028, z + Math.sin(ang) * 0.028]);
  }
  add(`shock_spring_${side > 0 ? 'r' : 'l'}`, 'spring', tube(spring, 0.0045, { segs: 360, radial: 8 }));
}

// =====================================================================
// KNALPOT (sisi kanan)
// =====================================================================
add('exhaust_header', 'exhaustPipe', tube([
  [0.33, 0.25, -0.01], [0.33, 0.17, 0.02], [0.20, 0.12, 0.06], [0.0, 0.13, 0.11], [-0.18, 0.20, 0.15], [-0.30, 0.30, 0.17],
], 0.019, { segs: 60, radial: 14 }));
add('muffler', 'muffler', extrude([
  [-0.27, 0.29], [-0.32, 0.36], [-0.60, 0.47], [-0.84, 0.53], [-0.90, 0.51], [-0.90, 0.43], [-0.84, 0.40], [-0.60, 0.33], [-0.34, 0.26],
], 0.135, 0.245, { bevel: 0.045, samples: 10 }));
add('muffler_shield', 'accentSilver', extrude([
  [-0.38, 0.35], [-0.60, 0.445], [-0.78, 0.50], [-0.78, 0.475], [-0.60, 0.42], [-0.38, 0.33],
], 0.236, 0.252, { bevel: 0.004, samples: 8 }));
add('muffler_tip', 'chrome', cyl([-0.89, 0.47, 0.19], [-0.94, 0.485, 0.19], 0.028, { segs: 24 }));
add('muffler_tip_inner', 'trimBlack', cyl([-0.935, 0.484, 0.19], [-0.942, 0.486, 0.19], 0.02, { segs: 24 }));

// Standar tengah (dilipat) dan pijakan belakang
add('center_stand', 'trimBlack', tube([[-0.12, 0.22, -0.10], [-0.24, 0.10, -0.12], [-0.30, 0.08, 0], [-0.24, 0.10, 0.12], [-0.12, 0.22, 0.10]], 0.012, { segs: 40, radial: 8 }));
for (const side of [1, -1]) {
  add(`pillion_peg_${side > 0 ? 'r' : 'l'}`, 'trimBlack', rbox(-0.30, 0.40, side * 0.215, 0.09, 0.02, 0.05, 0.008));
}

// =====================================================================
// EKSPOR
// =====================================================================
function finalize(geo) {
  let g = geo.index ? geo.toNonIndexed() : geo;
  for (const k of Object.keys(g.attributes)) if (k !== 'position') g.deleteAttribute(k);
  g = toCreasedNormals(g, rad(38));
  g = mergeVertices(g, 1e-5);
  if (!g.index) throw new Error('mergeVertices tanpa indeks');
  return g;
}

const materials = [...new Set(parts.map((p) => p.material))].sort();
const floats = [];
const indices = [];
const manifestParts = [];
let triangles = 0;
const box = new THREE.Box3();
for (const p of parts) {
  const g = finalize(p.geometry);
  const pos = g.attributes.position.array, nor = g.attributes.normal.array, idx = g.index.array;
  g.computeBoundingBox();
  box.union(g.boundingBox);
  const vOffset = floats.length / 6;
  for (let i = 0; i < pos.length / 3; i++) {
    floats.push(pos[i * 3], pos[i * 3 + 1], pos[i * 3 + 2], nor[i * 3], nor[i * 3 + 1], nor[i * 3 + 2]);
  }
  const iOffset = indices.length;
  for (let i = 0; i < idx.length; i++) indices.push(idx[i]);
  triangles += idx.length / 3;
  manifestParts.push({ name: p.name, material: p.material, tag: p.tag, vertexOffset: vOffset, vertexCount: pos.length / 3, indexOffset: iOffset, indexCount: idx.length });
}

const floatBuf = Buffer.from(new Float32Array(floats).buffer);
const indexBuf = Buffer.from(new Uint32Array(indices).buffer);
fs.mkdirSync(outDir, { recursive: true });
fs.writeFileSync(path.join(outDir, 'nmax_old.bin'), Buffer.concat([floatBuf, indexBuf]));
const manifest = {
  format: 1,
  name: 'Yamaha NMAX 2015–2019 (model prosedural CekMotor)',
  units: 'meter',
  axes: 'x=depan, y=atas, z=kanan',
  vertexStride: 6,
  vertexCount: floats.length / 6,
  indexByteOffset: floatBuf.length,
  indexCount: indices.length,
  bounds: { min: box.min.toArray().map((v) => +v.toFixed(4)), max: box.max.toArray().map((v) => +v.toFixed(4)) },
  materials,
  tags: [...new Set(parts.map((p) => p.tag).filter(Boolean))].sort(),
  parts: manifestParts,
};
fs.writeFileSync(path.join(outDir, 'nmax_old.json'), JSON.stringify(manifest));
console.log(`bagian: ${parts.length}, segitiga: ${triangles}, verteks: ${floats.length / 6}, ukuran: ${((floatBuf.length + indexBuf.length) / 1e6).toFixed(2)} MB`);
console.log('material:', materials.join(', '));
console.log('tag:', manifest.tags.join(', '));
console.log('bounds:', JSON.stringify(manifest.bounds));
