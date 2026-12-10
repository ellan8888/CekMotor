// Menulis daftar bagian (geometri three.js) ke format model CekMotor: <nama>.json + <nama>.bin
import * as THREE from 'three';
import { mergeVertices, toCreasedNormals } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import fs from 'node:fs';
import path from 'node:path';

export function finalize(geo, creaseDeg = 38) {
  let g = geo.index ? geo.toNonIndexed() : geo;
  for (const k of Object.keys(g.attributes)) if (k !== 'position') g.deleteAttribute(k);
  g = toCreasedNormals(g, creaseDeg * Math.PI / 180);
  g = mergeVertices(g, 1e-5);
  if (!g.index) throw new Error('mergeVertices tanpa indeks');
  return g;
}

/** parts: [{ name, material, geometry, tag, internal, crease }] */
export function writeModel(parts, outDir, name, title) {
  const materials = [...new Set(parts.map((p) => p.material))].sort();
  const floats = [];
  const indices = [];
  const manifestParts = [];
  let triangles = 0;
  const box = new THREE.Box3();
  for (const p of parts) {
    const g = finalize(p.geometry, p.crease ?? 38);
    const pos = g.attributes.position.array, nor = g.attributes.normal.array, idx = g.index.array;
    g.computeBoundingBox();
    if (!p.internal) box.union(g.boundingBox);
    const vOffset = floats.length / 6;
    for (let i = 0; i < pos.length / 3; i++) {
      floats.push(pos[i * 3], pos[i * 3 + 1], pos[i * 3 + 2], nor[i * 3], nor[i * 3 + 1], nor[i * 3 + 2]);
    }
    const iOffset = indices.length;
    for (let i = 0; i < idx.length; i++) indices.push(idx[i]);
    triangles += idx.length / 3;
    const entry = { name: p.name, material: p.material, tag: p.tag ?? null, vertexOffset: vOffset, vertexCount: pos.length / 3, indexOffset: iOffset, indexCount: idx.length };
    if (p.internal) entry.internal = true;
    if (p.cover) entry.cover = p.cover;
    manifestParts.push(entry);
  }
  const floatBuf = Buffer.from(new Float32Array(floats).buffer);
  const indexBuf = Buffer.from(new Uint32Array(indices).buffer);
  fs.mkdirSync(outDir, { recursive: true });
  fs.writeFileSync(path.join(outDir, `${name}.bin`), Buffer.concat([floatBuf, indexBuf]));
  const manifest = {
    format: 1, name: title, units: 'meter', axes: 'x=depan, y=atas, z=kanan',
    vertexStride: 6, vertexCount: floats.length / 6,
    indexByteOffset: floatBuf.length, indexCount: indices.length,
    bounds: { min: box.min.toArray().map((v) => +v.toFixed(4)), max: box.max.toArray().map((v) => +v.toFixed(4)) },
    materials, tags: [...new Set(parts.map((p) => p.tag).filter(Boolean))].sort(), parts: manifestParts,
  };
  fs.writeFileSync(path.join(outDir, `${name}.json`), JSON.stringify(manifest));
  console.log(`${name}: bagian ${parts.length}, segitiga ${triangles}, verteks ${floats.length / 6}, ${((floatBuf.length + indexBuf.length) / 1e6).toFixed(2)} MB`);
  console.log('tag:', manifest.tags.join(', '));
  console.log('bounds:', JSON.stringify(manifest.bounds));
  return manifest;
}
