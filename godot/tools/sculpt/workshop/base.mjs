// Reads the current base model: joints (rest, model space), vertices, weights. Reference only.
import fs from 'fs'; import path from 'path';
const dir='C:/Users/robin/MMA-Concept-Game/godot/assets/characters/';
export function loadBase(file='Superhero_Male_FullBody.gltf', meshName='SuperHero_Male'){
  const g=JSON.parse(fs.readFileSync(dir+file,'utf8'));
  const bin=fs.readFileSync(dir+(g.buffers[0].uri.replace(/%20/g,' ')));
  const acc=i=>{const a=g.accessors[i],bv=g.bufferViews[a.bufferView];const n={SCALAR:1,VEC2:2,VEC3:3,VEC4:4,MAT4:16}[a.type];const T={5120:Int8Array,5121:Uint8Array,5122:Int16Array,5123:Uint16Array,5125:Uint32Array,5126:Float32Array}[a.componentType];
    const off=(bv.byteOffset||0)+(a.byteOffset||0);const st=bv.byteStride;const out=new T(a.count*n);const sz=T.BYTES_PER_ELEMENT;
    if(!st||st===n*sz){const b=bin.subarray(off,off+a.count*n*sz);new Uint8Array(out.buffer).set(b);}else for(let k=0;k<a.count;k++){const b=bin.subarray(off+k*st,off+k*st+n*sz);new Uint8Array(out.buffer,k*n*sz,n*sz).set(b);}
    return {data:out,n,count:a.count,norm:a.normalized,ct:a.componentType};};
  const parent=new Array(g.nodes.length).fill(-1);g.nodes.forEach((n,i)=>(n.children||[]).forEach(c=>parent[c]=i));
  const local=n=>{if(n.matrix)return n.matrix;const [x,y,z,w]=n.rotation||[0,0,0,1],[sx,sy,sz]=n.scale||[1,1,1],[tx,ty,tz]=n.translation||[0,0,0];
    return [(1-2*(y*y+z*z))*sx,(2*(x*y+z*w))*sx,(2*(x*z-y*w))*sx,0,(2*(x*y-z*w))*sy,(1-2*(x*x+z*z))*sy,(2*(y*z+x*w))*sy,0,(2*(x*z+y*w))*sz,(2*(y*z-x*w))*sz,(1-2*(x*x+y*y))*sz,0,tx,ty,tz,1];};
  const mul=(a,b)=>{const o=new Array(16).fill(0);for(let c=0;c<4;c++)for(let r=0;r<4;r++)for(let k=0;k<4;k++)o[c*4+r]+=a[k*4+r]*b[c*4+k];return o;};
  const glob=[];const G=i=>glob[i]||(glob[i]=parent[i]<0?local(g.nodes[i]):mul(G(parent[i]),local(g.nodes[i])));
  const skin=g.skins[0];
  const joints=skin.joints.map((j,k)=>({name:g.nodes[j].name,parent:skin.joints.indexOf(parent[j]),m:G(j),pos:G(j).slice(12,15),idx:k}));
  const node=g.nodes.findIndex(n=>n.name===meshName);const m=g.meshes[g.nodes[node].mesh].primitives[0];
  const pos=acc(m.attributes.POSITION),nor=acc(m.attributes.NORMAL),uv=acc(m.attributes.TEXCOORD_0),ji=acc(m.attributes.JOINTS_0),wt=acc(m.attributes.WEIGHTS_0),idx=acc(m.indices);
  const w=new Float32Array(wt.data.length);const d=wt.ct===5126?1:(wt.ct===5121?255:65535);for(let i=0;i<w.length;i++)w[i]=wt.data[i]/d;
  return {joints,pos:pos.data,nor:nor.data,uv:uv.data,ji:ji.data,w,idx:idx.data,count:pos.count,ibm:acc(skin.inverseBindMatrices).data};
}
if(process.argv[2]==='dump'){
  const b=loadBase();for(const j of b.joints){if(/_0[2-4]|leaf/.test(j.name)&&!/spine|neck/.test(j.name))continue;console.log(j.name.padEnd(14),j.pos.map(v=>v.toFixed(3)).join(' '),' parent',j.parent>=0?b.joints[j.parent].name:'-');}
  let mn=[9,9,9],mx=[-9,-9,-9];for(let i=0;i<b.count;i++)for(let k=0;k<3;k++){mn[k]=Math.min(mn[k],b.pos[i*3+k]);mx[k]=Math.max(mx[k],b.pos[i*3+k]);}console.log('min',mn,'max',mx);
}
