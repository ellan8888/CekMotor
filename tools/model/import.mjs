// Impor model NMAX hasil unduhan (glb) menjadi model CekMotor.
// - Bodi luar: dari file glb, diskalakan ke jarak sumbu roda 1,35 m, roda depan di +x, ban menyentuh y=0.
// - Komponen dalam (oli/mesin, busi, throttle body, filter udara, radiator, aki): dari model prosedural,
//   ditandai `internal` sehingga hanya terlihat di mode X-ray.
// Pemakaian: node import.mjs <file.glb> [nama_keluaran]
import * as THREE from 'three';
import { NodeIO } from '@gltf-transform/core';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { writeModel } from './writer.mjs';
import { parts as procedural, latheZ, cyl, extrude, hull2, ringSector, rbox } from './build.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const outDir = path.resolve(here, '../../CekMotor/Resources/Models');
const src = process.argv[2];
const outName = process.argv[3] || 'nmax_old';
const WB = 1.35;

// Peta bagian glb → material CekMotor + tag komponen. Bagian yang tidak terdaftar memakai trimBlack.
const MAP = {
  'Mesh_0111.rip': ['body'],                 // cangkang bodi utama (cover depan, samping, ekor)
  'Mesh_0048.rip': ['panelGrey'],            // panel abu besar samping dek
  'Mesh_0049.rip': ['floorMat'],             // pijakan kaki
  'Mesh_0093.rip': ['seat'],
  'Mesh_0046.rip': ['visor'],
  'Mesh_0025.rip': ['trimGloss'],            // rumah lampu depan
  'Mesh_0115.rip': ['headlight'],
  'Mesh_0112.rip': ['panelGrey'],            // panel abu di bawah lampu depan
  'Mesh_0063.rip': ['tailRed'],
  'Mesh_0107.rip': ['tailRed'],
  'Mesh_0023.rip': ['lcd'],
  'Mesh_0055.rip': ['lcd'],
  'Mesh_0035.rip': ['chrome'],
  'Mesh_0033.rip': ['chrome'],
  'Mesh_0044.rip': ['chrome'],
  'G-__556014.005': ['chrome'],
  'G-__556014.001': ['chrome'],
  'Mesh_0027.rip': ['chrome'],               // tabung garpu atas
  'Mesh_0045.rip': ['forkLower'],
  'Mesh_0047.rip': ['wheel'],                // pelek depan
  'Mesh_0092.rip.001': ['wheel'],            // pelek belakang
  'Mesh_0016.rip.002': ['rubber', 'tire_front'],
  'Mesh_0070.rip.002': ['rubber', 'tire_front'],
  'Mesh_0016.rip.001': ['rubber', 'tire_rear'],
  'Mesh_0070.rip.001': ['rubber', 'tire_rear'],
  'Mesh_0104.rip': ['disc', 'brake_front'],
  'Mesh_0018.rip': ['caliper', 'brake_front'],
  'Mesh_0067.rip': ['disc', 'brake_rear'],
  'Mesh_0028.rip': ['trimBlack', 'brake_fluid'], // rumah saklar + master rem di setang
  'Mesh_0078.rip': ['engineCase'],                 // rumah CVT bagian dalam / dudukan
  'Mesh_0095.rip': ['engineCase', 'cvt', 'cvt'],   // cover CVT (bisa dibuka di X-ray)
  'Mesh_0096.rip': ['engineCase', 'cvt', 'cvt'],   // cover CVT bagian belakang
  'Mesh_0082.rip': ['engineMetal'],
  'Mesh_0094.rip': ['metal'],
  'Mesh_0098.rip': ['muffler'],
  'Mesh_0076.rip': ['accentSilver'],         // pelindung knalpot
  'Mesh_0088.rip': ['spring'],
  'Mesh_0081.rip': ['rubberHose'],
  'G-__555969': ['metal'],
  'G-__555942': ['metal'],
};

// Bagian prosedural yang dipakai sebagai komponen dalam.
const INTERNAL_PREFIX = ['crankcase', 'oil_', 'cylinder', 'head_cover', 'spark_plug', 'ignition_wire', 'intake_', 'throttle_body',
  'air_box', 'radiator', 'coolant_', 'battery'];

// Isi CVT (di balik cover, sisi kiri). Posisi diukur dari cover CVT model unduhan:
// puli depan dekat mesin, puli belakang di as roda belakang.
function cvtInternals() {
  const out = [];
  const F = [-0.375, 0.30];   // puli depan (variator) + roller
  const R = [-0.68, 0.2415];  // puli belakang + kopling ganda
  const zIn = -0.13, zOut = -0.215;
  const add = (name, material, geometry, tag) => out.push({ name, material, geometry, tag, internal: true });

  // Variator: dua piringan kerucut
  add('cvt_in_drive_face', 'metal', latheZ([[0.012, zIn], [0.072, zIn - 0.006], [0.074, zIn - 0.014], [0.02, zIn - 0.03]], F[0], F[1], 48));
  add('cvt_in_drive_movable', 'metal', latheZ([[0.02, zOut + 0.04], [0.074, zOut + 0.026], [0.072, zOut + 0.018], [0.03, zOut + 0.008], [0.012, zOut + 0.006]], F[0], F[1], 48));
  add('cvt_in_ramp_plate', 'engineMetal', latheZ([[0.012, zOut + 0.004], [0.058, zOut + 0.004], [0.058, zOut - 0.002], [0.012, zOut - 0.002]], F[0], F[1], 40));
  // 6 roller di variator
  for (let i = 0; i < 6; i++) {
    const a = (i / 6) * Math.PI * 2;
    const cx = F[0] + 0.045 * Math.cos(a), cy = F[1] + 0.045 * Math.sin(a);
    add(`cvt_in_roller_${i}`, 'roller', cyl([cx, cy, zOut + 0.01], [cx, cy, zOut + 0.03], 0.0095, { segs: 16 }), 'cvt_roller');
  }
  // Puli belakang (driven) + rumah kopling
  add('cvt_in_driven_face', 'metal', latheZ([[0.015, zIn], [0.062, zIn - 0.006], [0.064, zIn - 0.014], [0.022, zIn - 0.028]], R[0], R[1], 48));
  add('cvt_in_clutch_bell', 'engineMetal', latheZ([[0.01, zOut - 0.004], [0.068, zOut - 0.004], [0.07, zOut + 0.004], [0.07, zOut + 0.03], [0.064, zOut + 0.03], [0.064, zOut + 0.002], [0.01, zOut + 0.002]], R[0], R[1], 56));
  // 3 sepatu kampas kopling ganda di dalam rumah kopling
  for (let i = 0; i < 3; i++) {
    const a0 = i * 120 + 8, a1 = a0 + 100;
    add(`cvt_in_clutch_shoe_${i}`, 'clutchPad', ringSector(R[0], R[1], 0.046, 0.061, a0, a1, zOut + 0.006, zOut + 0.026), 'cvt_clutch');
  }
  // V-belt: pita yang melingkari kedua puli
  const outer = hull2(F, 0.062, R, 0.056, 32);
  const inner = hull2(F, 0.046, R, 0.040, 32).reverse();
  const band = extrude([...outer, ...inner], -0.18, -0.162, { bevel: 0.002, smoothIt: false });
  add('cvt_in_vbelt', 'rubberBelt', band, 'cvt_belt');
  // Filter udara CVT kecil di depan cover
  add('cvt_in_filter', 'trimBlack', rbox(-0.30, 0.40, -0.17, 0.08, 0.05, 0.04, 0.008), 'cvt');
  // Gardan (final gear) di balik puli belakang
  add('cvt_in_final_gear', 'engineMetal', latheZ([[0.0, -0.11], [0.05, -0.11], [0.058, -0.1], [0.058, -0.075], [0.035, -0.07]], R[0], R[1], 40), 'final_gear');
  return out;
}

const io = new NodeIO();
const doc = await io.read(src);

// 1) Kumpulkan geometri dunia (dalam sistem glb), sekalian cari posisi roda.
const items = [];
for (const node of doc.getRoot().listNodes()) {
  const mesh = node.getMesh();
  if (!mesh) continue;
  const M = new THREE.Matrix4().fromArray(node.getWorldMatrix());
  mesh.listPrimitives().forEach((prim, pi) => {
    const pos = prim.getAttribute('POSITION');
    const arr = new Float32Array(pos.getCount() * 3);
    const v = [0, 0, 0];
    for (let i = 0; i < pos.getCount(); i++) { pos.getElement(i, v); arr.set(v, i * 3); }
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.BufferAttribute(arr, 3));
    const idx = prim.getIndices();
    if (idx) g.setIndex(Array.from(idx.getArray()));
    g.applyMatrix4(M);
    items.push({ name: node.getName(), prim: pi, geometry: g });
  });
}

// glb: depan = −z, kanan motor = −x (model tercermin), atas = +y  →  CekMotor: x = −z, y = y, z = −x
const axis = new THREE.Matrix4().set(0, 0, -1, 0, 0, 1, 0, 0, -1, 0, 0, 0, 0, 0, 0, 1);
for (const it of items) it.geometry.applyMatrix4(axis);

function center(name) {
  const g = items.find((i) => i.name === name).geometry;
  g.computeBoundingBox();
  const b = g.boundingBox;
  return { c: b.getCenter(new THREE.Vector3()), r: (b.max.y - b.min.y) / 2, bottom: b.min.y };
}
const front = center('Mesh_0016.rip.002');
const rear = center('Mesh_0016.rip.001');

// 2) Luruskan (ban depan & belakang sama-sama menyentuh tanah), skalakan, dan pusatkan.
const pitch = Math.atan2(rear.bottom - front.bottom, front.c.x - rear.c.x); // rad, belakang lebih tinggi → putar
const scale = WB / Math.hypot(front.c.x - rear.c.x, front.c.y - rear.c.y);
const T = new THREE.Matrix4()
  .multiply(new THREE.Matrix4().makeScale(scale, scale, scale))
  .multiply(new THREE.Matrix4().makeRotationZ(pitch))
  .multiply(new THREE.Matrix4().makeTranslation(-(front.c.x + rear.c.x) / 2, 0, 0));
const tmp = new THREE.Box3();
for (const it of items) { it.geometry.applyMatrix4(T); }
// Turunkan supaya titik terbawah ban di y = 0
let minY = Infinity;
for (const it of items.filter((i) => i.name.startsWith('Mesh_0016'))) { it.geometry.computeBoundingBox(); minY = Math.min(minY, it.geometry.boundingBox.min.y); }
for (const it of items) it.geometry.translate(0, -minY, 0);
console.log(`skala ${scale.toFixed(4)}, pitch ${(pitch * 180 / Math.PI).toFixed(2)}°`);

// 3) Susun bagian akhir.
const parts = [];
for (const it of items) {
  const [material, tag, cover] = MAP[it.name] ?? ['trimBlack'];
  // Matriks sumbu tadi mencerminkan model → balik urutan segitiga supaya sisi luar tetap di luar.
  const g = it.geometry.index ? it.geometry.toNonIndexed() : it.geometry;
  const a = g.attributes.position.array;
  for (let i = 0; i < a.length; i += 9) {
    for (let k = 0; k < 3; k++) { const t = a[i + 3 + k]; a[i + 3 + k] = a[i + 6 + k]; a[i + 6 + k] = t; }
  }
  parts.push({ name: `ext_${it.name}_${it.prim}`.replace(/[^A-Za-z0-9_]/g, '_'), material, tag, cover, geometry: g, crease: 50 });
}
parts.push(...cvtInternals());
for (const p of procedural) {
  if (!INTERNAL_PREFIX.some((pre) => p.name.startsWith(pre))) continue;
  parts.push({ ...p, internal: true });
}

writeModel(parts, outDir, outName, 'Yamaha NMAX 2015–2019 (bodi impor + komponen dalam CekMotor)');
