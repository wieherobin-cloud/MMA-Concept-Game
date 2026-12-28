// Grid evaluation (parallel) + surface nets.
import {Worker,isMainThread,parentPort,workerData} from 'worker_threads';import os from 'os';import {fileURLToPath,pathToFileURL} from 'url';
import {cull,applyOp,Eval} from './sdf.mjs';
export function fillSlab(ops,g,x0,x1){const {nx,ny,nz,h,min,d}=g;const B=8;const tmp=new Float32Array(B*B*B);
  for(let bx=x0;bx<x1;bx+=B)for(let by=0;by<ny;by+=B)for(let bz=0;bz<nz;bz+=B){const ex=Math.min(bx+B,x1),ey=Math.min(by+B,ny),ez=Math.min(bz+B,nz);
    const lo=[min[0]+bx*h,min[1]+by*h,min[2]+bz*h],hi=[min[0]+(ex-1)*h,min[1]+(ey-1)*h,min[2]+(ez-1)*h];const l=cull(ops,[...lo,...hi]);
    if(!l.length){for(let x=bx;x<ex;x++)for(let y=by;y<ey;y++)for(let z=bz;z<ez;z++)d[(x*ny+y)*nz+z]=0.5;continue;}
    const n=(ex-bx)*(ey-by)*(ez-bz);tmp.fill(0.5);
    const cx=(lo[0]+hi[0])/2,cy=(lo[1]+hi[1])/2,cz=(lo[2]+hi[2])/2;let cd=0.5;for(const op of l)cd=applyOp(op,cd,op.f(cx,cy,cz));
    if(Math.abs(cd)>B*h*0.87*2.2+0.004){for(let x=bx;x<ex;x++)for(let y=by;y<ey;y++)for(let z=bz;z<ez;z++)d[(x*ny+y)*nz+z]=cd;continue;}
    for(const op of l){const f=op.f;let q=0;for(let x=bx;x<ex;x++){const px=min[0]+x*h;for(let y=by;y<ey;y++){const py=min[1]+y*h;for(let z=bz;z<ez;z++){tmp[q]=applyOp(op,tmp[q],f(px,py,min[2]+z*h));q++;}}}}
    let q=0;for(let x=bx;x<ex;x++)for(let y=by;y<ey;y++)for(let z=bz;z<ez;z++)d[(x*ny+y)*nz+z]=tmp[q++];}}
export function makeGrid(min,max,h){const nx=Math.ceil((max[0]-min[0])/h)+1,ny=Math.ceil((max[1]-min[1])/h)+1,nz=Math.ceil((max[2]-min[2])/h)+1;return {nx,ny,nz,h,min,d:new Float32Array(new SharedArrayBuffer(nx*ny*nz*4))};}
let pool=null;
// module: file with export build(spec) -> {ops}; spec is plain data
export async function evalGrids(module,spec,grids){const n=Math.min(+(process.env.SCW||10),os.cpus().length-2);const jobs=[];grids.forEach((g,gi)=>{for(let x=0;x<g.nx;x+=16)jobs.push([gi,x,Math.min(x+16,g.nx)]);});
  const next=new Int32Array(new SharedArrayBuffer(4));await Promise.all(Array.from({length:n},()=>new Promise((res,rej)=>{const w=new Worker(fileURLToPath(import.meta.url),{workerData:{module,spec,grids,jobs,next}});w.on('error',rej);w.on('exit',c=>c?rej(new Error('worker '+c)):res());})));}
if(!isMainThread&&workerData?.jobs){const {module,spec,grids,jobs,next}=workerData;const m=await import(pathToFileURL(module).href);const S=m.build(spec);const sets=grids.map(g=>g.set?S[g.set]:S.ops);for(;;){const i=Atomics.add(next,0,1);if(i>=jobs.length)break;const [gi,a,b]=jobs[i];fillSlab(sets[gi],grids[gi],a,b);}}
export function surfaceNets(g,clip){const keep=clip&&clip[2];const {nx,ny,nz,h,min,d}=g;const lo=[0,0,0],hi=[nx-1,ny-1,nz-1];if(clip)for(let k=0;k<3;k++){lo[k]=Math.max(0,Math.ceil((clip[0][k]-min[k])/h));hi[k]=Math.min(hi[k],Math.floor((clip[1][k]-min[k])/h));}const id=new Int32Array(nx*ny*nz).fill(-1);const pos=[];const sx=ny*nz,sy=nz;const E=[[0,1],[0,2],[0,4],[1,3],[1,5],[2,3],[2,6],[3,7],[4,5],[4,6],[5,7],[6,7]];const v=new Float64Array(8);
  for(let x=lo[0];x<hi[0];x++)for(let y=lo[1];y<hi[1];y++)for(let z=lo[2];z<hi[2];z++){const b=x*sx+y*sy+z;v[0]=d[b];v[1]=d[b+sx];v[2]=d[b+sy];v[3]=d[b+sx+sy];v[4]=d[b+1];v[5]=d[b+sx+1];v[6]=d[b+sy+1];v[7]=d[b+sx+sy+1];
    let m=0;for(let i=0;i<8;i++)if(v[i]<0)m|=1<<i;if(m===0||m===255)continue;if(keep&&!keep(min[0]+(x+.5)*h,min[1]+(y+.5)*h,min[2]+(z+.5)*h))continue;let px=0,py=0,pz=0,c=0;for(const [a,e] of E){const s=v[a]<0,t=v[e]<0;if(s===t)continue;const f=v[a]/(v[a]-v[e]);
      px+=(a&1)+((e&1)-(a&1))*f;py+=((a>>1)&1)+(((e>>1)&1)-((a>>1)&1))*f;pz+=(a>>2)+((e>>2)-(a>>2))*f;c++;}
    id[b]=pos.length/3;pos.push(min[0]+(x+px/c)*h,min[1]+(y+py/c)*h,min[2]+(z+pz/c)*h);}
  const quads=[];const Q=(a,b,c,e,flip)=>{if(a<0||b<0||c<0||e<0)return;flip?quads.push(a,e,c,b):quads.push(a,b,c,e);};
  for(let x=0;x<nx-1;x++)for(let y=0;y<ny-1;y++)for(let z=0;z<nz-1;z++){const b=x*sx+y*sy+z;const s=d[b]<0;
    if(y>0&&z>0&&s!==(d[b+sx]<0))Q(id[b-sy-1],id[b-1],id[b],id[b-sy],!s);
    if(x>0&&z>0&&s!==(d[b+sy]<0))Q(id[b-sx-1],id[b-sx],id[b],id[b-1],!s);
    if(x>0&&y>0&&s!==(d[b+1]<0))Q(id[b-sx-sy],id[b-sy],id[b],id[b-sx],!s);}
  return {pos:new Float64Array(pos),quads:new Uint32Array(quads)};}
export function project(mesh,ev,it=2,maxStep=0.003){const p=mesh.pos;for(let i=0;i<p.length;i+=3)for(let k=0;k<it;k++){const x=p[i],y=p[i+1],z=p[i+2];const d=ev.d(x,y,z);const g=ev.grad(x,y,z);const s=Math.max(-maxStep,Math.min(maxStep,d/Math.max(0.3,g[3])));p[i]=x-g[0]*s;p[i+1]=y-g[1]*s;p[i+2]=z-g[2]*s;}return mesh;}
export function toTris(m){const p=m.pos,q=m.quads,t=new Uint32Array(q.length/4*6);const D=(a,b)=>(p[a*3]-p[b*3])**2+(p[a*3+1]-p[b*3+1])**2+(p[a*3+2]-p[b*3+2])**2;let o=0;for(let i=0;i<q.length;i+=4){const [a,b,c,d]=[q[i],q[i+1],q[i+2],q[i+3]];if(D(a,c)<=D(b,d)){t.set([a,b,c,a,c,d],o);}else t.set([a,b,d,b,c,d],o);o+=6;}return t;}
export function normals(m,ev,e){const n=new Float32Array(m.pos.length);for(let i=0;i<n.length;i+=3){const g=ev.grad(m.pos[i],m.pos[i+1],m.pos[i+2],e);n[i]=g[0];n[i+1]=g[1];n[i+2]=g[2];}return n;}
export function sdfAO(m,nor,ev){const p=m.pos,o=new Float32Array(p.length/3);const S=[[.004,.35],[.010,.3],[.022,.22],[.045,.14],[.08,.09]];for(let i=0;i<o.length;i++){let a=0;for(const [s,w] of S){const d=ev.d(p[i*3]+nor[i*3]*s,p[i*3+1]+nor[i*3+1]*s,p[i*3+2]+nor[i*3+2]*s);a+=w*Math.max(0,1-Math.max(0,d)/s);}o[i]=Math.max(0,1-a);}return o;}
// soften: gaussian-like blur of the field = the layer of skin and fat over the muscles. wt(x,y,z) 0..1
export function soften(g,passes,wt){const {nx,ny,nz,h,min,d}=g;const a=Float32Array.from(d),t=new Float32Array(d.length);const sx=ny*nz,sy=nz;
  for(let p=0;p<passes;p++){for(let x=0;x<nx;x++)for(let y=0;y<ny;y++){const b=x*sx+y*sy;for(let z=0;z<nz;z++){const i=b+z;t[i]=z>0&&z<nz-1?.25*a[i-1]+.5*a[i]+.25*a[i+1]:a[i];}}
    for(let x=0;x<nx;x++)for(let y=0;y<ny;y++){const b=x*sx+y*sy;const e=y>0&&y<ny-1;for(let z=0;z<nz;z++){const i=b+z;a[i]=e?.25*t[i-sy]+.5*t[i]+.25*t[i+sy]:t[i];}}
    for(let x=0;x<nx;x++){const e=x>0&&x<nx-1;for(let j=0;j<sx;j++){const i=x*sx+j;t[i]=e?.25*a[i-sx]+.5*a[i]+.25*a[i+sx]:a[i];}}a.set(t);}
  for(let x=0;x<nx;x++)for(let y=0;y<ny;y++)for(let z=0;z<nz;z++){const i=x*sx+y*sy+z;if(Math.abs(d[i])>0.05)continue;const w=wt?wt(min[0]+x*h,min[1]+y*h,min[2]+z*h):1;d[i]+=(a[i]-d[i])*w;}return g;}
export class GridEval{constructor(g){this.g=g;}
  d(x,y,z){const {nx,ny,nz,h,min,d}=this.g;let u=(x-min[0])/h,v=(y-min[1])/h,w=(z-min[2])/h;u=u<0?0:u>nx-1.001?nx-1.001:u;v=v<0?0:v>ny-1.001?ny-1.001:v;w=w<0?0:w>nz-1.001?nz-1.001:w;const i=u|0,j=v|0,k=w|0;u-=i;v-=j;w-=k;const b=(i*ny+j)*nz+k,sx=ny*nz;
    const c00=d[b]+(d[b+1]-d[b])*w,c01=d[b+nz]+(d[b+nz+1]-d[b+nz])*w,c10=d[b+sx]+(d[b+sx+1]-d[b+sx])*w,c11=d[b+sx+nz]+(d[b+sx+nz+1]-d[b+sx+nz])*w;const c0=c00+(c01-c00)*v,c1=c10+(c11-c10)*v;return c0+(c1-c0)*u;}
  grad(x,y,z,e){e=e||this.g.h*0.75;const a=this.d(x+e,y,z)-this.d(x-e,y,z),b=this.d(x,y+e,z)-this.d(x,y-e,z),c=this.d(x,y,z+e)-this.d(x,y,z-e);const n=Math.hypot(a,b,c)||1;return [a/n,b/n,c/n,n/(2*e)];}}
