import { NodeIO } from '@gltf-transform/core';
import { mat4, vec3 } from 'gl-matrix';
const io = new NodeIO();
const doc = await io.read(process.argv[2]);
const root = doc.getRoot();
const out = [];
for (const node of root.listNodes()) {
  const mesh = node.getMesh(); if (!mesh) continue;
  const M = node.getWorldMatrix();
  let mn=[1e9,1e9,1e9], mx=[-1e9,-1e9,-1e9], tri=0;
  for (const prim of mesh.listPrimitives()) {
    const pos = prim.getAttribute('POSITION'); const v=[0,0,0];
    for (let i=0;i<pos.getCount();i++){ pos.getElement(i,v); const w=vec3.transformMat4([],v,M);
      // ke sistem CekMotor (cm): x=-zs, y=ys, z=-xs
      const o=[-w[2], w[1], -w[0]]; for(let k=0;k<3;k++){mn[k]=Math.min(mn[k],o[k]);mx[k]=Math.max(mx[k],o[k]);} }
    tri += (prim.getIndices()?.getCount() ?? pos.getCount())/3;
    const mat = prim.getMaterial();
    var mname = mat?.getName(), col = mat?.getBaseColorFactor()?.map(c=>c.toFixed(2)).join(','), tex = mat?.getBaseColorTexture()?.getName?.() || (mat?.getBaseColorTexture()?'tex':'');
  }
  out.push({ name: node.getName(), tri, mn: mn.map(v=>+v.toFixed(1)), mx: mx.map(v=>+v.toFixed(1)), mname, col, tex });
}
out.sort((a,b)=>b.tri-a.tri);
for (const o of out) console.log(o.name.padEnd(34), String(o.tri).padStart(6), 'min', o.mn.join(','), 'max', o.mx.join(','), '|', o.mname, o.col, o.tex);
