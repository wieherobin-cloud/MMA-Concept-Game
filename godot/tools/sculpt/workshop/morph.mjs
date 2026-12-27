// Face expressions as morph targets of the head: "blink" (eyes shut) and "pain" (grimace).
import {EYE,EA,eyeAngles,lidEdges} from './head.mjs';import {sstep,clamp} from './sdf.mjs';import {LOOK} from './fighters.mjs';
const ga=(x,y,z,c,r)=>{const a=(x-c[0])/r[0],b=(y-c[1])/r[1],d=(z-c[2])/r[2];const q=a*a+b*b+d*d;return q>9?0:Math.exp(-q);};
export function lids(p,H,up,lo){ // turn a lid point around the eyeball: up / lo = how far the lids travel towards each other
  const [a,b,r]=eyeAngles(...p,H);const R=EYE.r;const rad=sstep(R+.0125,R+.0050,r);if(rad<=0||p[2]<EYE.c[2]-.004)return p;const [u,l]=lidEdges(clamp(a,EA[0],EA[1]),H);const gap=Math.max(0,u-l);const win=sstep(EA[0]-.30,EA[0]+.02,a)*sstep(EA[1]+.30,EA[1]-.02,a);const mid=(u+l)/2;let nb=b;
  if(b>=mid)nb=b-gap*up*sstep(u+.95,u+.05,b)*win*rad;else nb=b+gap*lo*sstep(l-.75,l-.04,b)*win*rad;
  return [EYE.c[0]+Math.sin(a)*Math.cos(nb)*r,EYE.c[1]+Math.sin(nb)*r,EYE.c[2]+Math.cos(a)*Math.cos(nb)*r];}
const SHAPES={
  blink:(p,H)=>lids(p,H,.92,.09),
  pain:(p,H)=>{let q=lids(p,H,.52,.30);const [x,y,z]=p;const add=(w,d)=>{q=[q[0]+d[0]*w,q[1]+d[1]*w,q[2]+d[2]*w];};
    add(ga(x,y,z,[.017,1.7130,.082],[.017,.011,.022]),[-.0026,-.0044,.0012]);add(ga(x,y,z,[.042,1.7125,.070],[.014,.010,.022]),[-.0006,-.0024,.0006]);
    add(ga(x,y,z,[.036,1.6660,.070],[.019,.013,.026]),[.0004,.0040,.0022]);add(ga(x,y,z,[.017,1.6560,.090],[.009,.010,.016]),[.0012,.0030,.0004]);
    add(ga(x,y,z,[.013,1.6295,.090],[.012,.0060,.016]),[.0008,.0021,.0004]);add(ga(x,y,z,[.028,1.6230,.078],[.010,.010,.016]),[.0042,-.0004,-.0022]);add(ga(x,y,z,[.015,1.6165,.089],[.014,.0060,.016]),[.0010,-.0017,.0002]);
    return q;}};
const triN=(pos,tri,n)=>{const o=new Float32Array(n*3);for(let t=0;t<tri.length;t+=3){const [a,b,c]=[tri[t]*3,tri[t+1]*3,tri[t+2]*3];const ux=pos[b]-pos[a],uy=pos[b+1]-pos[a+1],uz=pos[b+2]-pos[a+2],vx=pos[c]-pos[a],vy=pos[c+1]-pos[a+1],vz=pos[c+2]-pos[a+2];const nx=uy*vz-uz*vy,ny=uz*vx-ux*vz,nz=ux*vy-uy*vx;for(const i of [a,b,c]){o[i]+=nx;o[i+1]+=ny;o[i+2]+=nz;}}for(let i=0;i<o.length;i+=3){const l=Math.hypot(o[i],o[i+1],o[i+2])||1;o[i]/=l;o[i+1]/=l;o[i+2]/=l;}return o;};
export const NAMES=Object.keys(SHAPES);
// deltas for every vertex of the welded mesh
export function morphs(who,m){const H=LOOK[who].H;const n=m.pos.length/3;const n0=triN(m.pos,m.tri,n);return NAMES.map(k=>{const f=SHAPES[k];const pos=Float32Array.from(m.pos);for(let i=0;i<n;i++){const y=pos[i*3+1];if(y<1.590||y>1.745||pos[i*3+2]<.03)continue;const s=pos[i*3]<0?-1:1;const q=f([pos[i*3]*s,y,pos[i*3+2]],H);pos[i*3]=q[0]*s;pos[i*3+1]=q[1];pos[i*3+2]=q[2];}const n1=triN(pos,m.tri,n);const dn=new Float32Array(n*3);for(let i=0;i<dn.length;i++){pos[i]-=m.pos[i];dn[i]=n1[i]-n0[i];}for(let i=0;i<n;i++)if(Math.abs(pos[i*3])+Math.abs(pos[i*3+1])+Math.abs(pos[i*3+2])<1e-7&&Math.hypot(dn[i*3],dn[i*3+1],dn[i*3+2])<.02)dn[i*3]=dn[i*3+1]=dn[i*3+2]=0;return {pos,nor:dn};});}
