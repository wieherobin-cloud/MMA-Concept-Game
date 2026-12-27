import {loadBase} from './base.mjs';
const b=loadBase();const f=v=>v.toFixed(3).padStart(7);
// slice triangles by plane axis=c -> points
function slice(ax,c,filter){const pts=[];for(let t=0;t<b.idx.length;t+=3){const v=[0,1,2].map(k=>{const i=b.idx[t+k]*3;return [b.pos[i],b.pos[i+1],b.pos[i+2]];});
  for(let e=0;e<3;e++){const p=v[e],q=v[(e+1)%3];if((p[ax]-c)*(q[ax]-c)<0){const s=(c-p[ax])/(q[ax]-p[ax]);const r=p.map((x,k)=>x+(q[k]-x)*s);if(filter(r))pts.push(r);}}}return pts;}
const ext=(pts,k)=>{let a=9,z=-9;for(const p of pts){a=Math.min(a,p[k]);z=Math.max(z,p[k]);}return [a,z];};
console.log('TORSO/HEAD y : halfwidth  zfront zback   z@x=0 front/back');
for(let y=1.80;y>0.84;y-=0.02){const lim=y>1.36&&y<1.54?0.2:0.4;const p=slice(1,y,r=>Math.abs(r[0])<lim);if(!p.length)continue;const x=ext(p,0),z=ext(p,2);const m=p.filter(r=>Math.abs(r[0])<0.012);const mz=ext(m,2);
  // width at front/back quarter
  console.log(y.toFixed(2),f(x[1]),f(z[1]),f(z[0]),' mid',f(mz[1]),f(mz[0]),' x.05:',...[0.05,0.1,0.15].map(q=>{const n=p.filter(r=>Math.abs(Math.abs(r[0])-q)<0.006);if(!n.length)return '   -   ';const e=ext(n,2);return f(e[1])+'/'+f(e[0]);}));}
console.log('LEG y : xmin xmax  zmin zmax');
for(let y=0.96;y>0;y-=0.03){const p=slice(1,y,r=>r[0]>0.0&&r[0]<0.4);if(!p.length)continue;const x=ext(p,0),z=ext(p,2);console.log(y.toFixed(2),f(x[0]),f(x[1]),f(z[0]),f(z[1]));}
console.log('ARM x : ymin ymax zmin zmax');
for(let x=0.16;x<0.93;x+=0.02){const p=slice(0,x,r=>r[1]>1.2);if(!p.length)continue;const y=ext(p,1),z=ext(p,2);console.log(x.toFixed(2),f(y[0]),f(y[1]),f(z[0]),f(z[1]));}
