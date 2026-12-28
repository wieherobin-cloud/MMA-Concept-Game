import path from 'path';import fs from 'fs';import {makeGrid,evalGrids,surfaceNets,project,toTris,normals,sdfAO,soften,GridEval} from './mesh.mjs';import {buildFull,LOOK,skinWt} from './fighters.mjs';import {decimate,loops,zip} from './decimate.mjs';
const SIG=0.0050;const passes=h=>Math.max(1,Math.round((SIG/h)**2*2));
export const CUT={neck:1.548,wrist:0.700,ankle:0.115};
// the head is cut off along a slanted plane: low at the throat, high at the nape, so the trapezius stays with the body
export const neckY=z=>CUT.neck+0.60*Math.max(0,0.020-Math.max(z,-0.115));
// region evaluator: picks the finest grid that contains the point
export class Field{constructor(gs){this.e=gs.map(g=>({e:new GridEval(g),lo:g.min.map(v=>v+.012),hi:[g.min[0]+(g.nx-1)*g.h-.012,g.min[1]+(g.ny-1)*g.h-.012,g.min[2]+(g.nz-1)*g.h-.012],h:g.h}));}
  at(x,y,z){for(const g of this.e)if(x>g.lo[0]&&y>g.lo[1]&&z>g.lo[2]&&x<g.hi[0]&&y<g.hi[1]&&z<g.hi[2])return g;return this.e[y>1.60&&Math.abs(x)<.13?0:this.e.length-1];}
  d(x,y,z){return this.at(x,y,z).e.d(x,y,z);}grad(x,y,z,e){const g=this.at(x,y,z);return g.e.grad(x,y,z,e||g.h*.8);}}
export async function sculptMesh(who,o={}){const t0=Date.now();const hb=o.hb??0.005,hh=o.hh??0.0016,hf=o.hf??0.0022,hn=o.hn??0.0020;const c=CUT;
  const M=0.022;const cl=[];const mk=(a,b,h,e)=>{cl.push([a,b]);return makeGrid(a.map((v,k)=>v-(e[k]<0?M:0)),b.map((v,k)=>v+(e[k]>0?M:0)),h);};
  const gB=makeGrid([-c.wrist-M,c.ankle-M,-0.195],[c.wrist+M,neckY(-1)+M,0.165],hb);cl.push([[-c.wrist,c.ankle,-1],[c.wrist,3,1],(x,y,z)=>y<neckY(z)]);const gH=mk([-0.118,c.neck+0.002,-0.140],[0.118,1.838,0.128],hh,[0,-1,0]);cl[1].push((x,y,z)=>y>neckY(z)+0.0035);
  const gF=[1,-1].map(s=>mk([s>0?0.050:-0.190,-0.014,-0.172],[s>0?0.190:-0.050,c.ankle-0.003,0.145],hf,[0,1,0])); 
  const grids=[gB,gH,...gF];await evalGrids(path.resolve(import.meta.dirname,'fighters.mjs'),{full:who},grids);const t1=Date.now();for(const g of grids)soften(g,passes(g.h),skinWt);const t2=Date.now();
  const pos=[],tri=[];const parts=grids.map((g,gi)=>{const m=surfaceNets(g,cl[gi]);project(m,new GridEval(g),2,g.h*.6);const t=toTris(m);const b=pos.length/3;for(const v of m.pos)pos.push(v);const T=Array.from(t,v=>v+b);for(const v of T)tri.push(v);return T;});
  // stitch neck, ankles, wrists
  const L=parts.map(p=>loops(p));const cen=l=>{let x=0,y=0;for(const v of l){x+=pos[v*3];y+=pos[v*3+1];}return [x/l.length,y/l.length];};const big=L.map(ls=>ls.filter(l=>l.length>12));
  const body=big[0].map(l=>[l,cen(l)]);const take=(f)=>{const c=body.filter(([l,q])=>f(q));if(c.length!==1)throw new Error('loops '+c.length+' '+JSON.stringify(body.map(b=>[b[0].length,...b[1].map(v=>+v.toFixed(2))])));return c[0][0];};
  const one=i=>{if(big[i].length!==1)throw new Error('part '+i+' loops '+big[i].map(l=>l.length+'@'+cen(l).map(v=>v.toFixed(3))));return big[i][0];};
  zip(pos,take(q=>q[1]>1.45&&Math.abs(q[0])<.1),one(1),tri);zip(pos,take(q=>q[1]<.2&&q[0]>0),one(2),tri);zip(pos,take(q=>q[1]<.2&&q[0]<0),one(3),tri);
  const rest=loops(tri);if(rest.length!==2)console.log('open loops left',rest.map(l=>l.length));if(o.check){let c=0,mx=0;for(let t=0;t<tri.length;t+=3)for(let k=0;k<3;k++){const a=tri[t+k]*3,b=tri[t+(k+1)%3]*3;const d=Math.hypot(pos[a]-pos[b],pos[a+1]-pos[b+1],pos[a+2]-pos[b+2]);if(d>.014)c++;mx=Math.max(mx,d);}console.log('fine mesh: edges over 14 mm',c,'longest',(mx*1000).toFixed(1));}
  const P=new Float64Array(pos),n=P.length/3;const imp=new Float64Array(n);for(let i=0;i<n;i++){const x=Math.abs(P[i*3]),y=P[i*3+1],z=P[i*3+2];let w=1;if(y>1.56){w=2.2;if(z>.02&&y<1.735)w=5;if(z>.055&&y<1.72)w=9;if(z>.05&&Math.hypot(x-.0318,y-1.6925)<.0205)w=26;if((y>1.735&&(z<.05||y>1.772))||(z<-.050&&y>1.62))w=1.0;if(x>.066&&z<.03&&z>-.045&&y>1.64&&y<1.72)w=5;}else if(x>.68)w=2.2;else if(y<.12)w=2.4;else if(Math.abs(y-.54)<.10||Math.abs(x-.463)<.06)w=1.5;imp[i]=w;}
  const t3=Date.now();const lock=new Uint8Array(n);for(const l of rest)for(const v of l)lock[v]=1;const D=decimate(P,tri,o.verts??42000,imp,{reg:o.reg??0.02,maxLen:0.022,lock});const F=new Field([gH,...gF,gB]);
  for(let k=0;k<1;k++)for(let i=0;i<D.pos.length;i+=3){const d=F.d(D.pos[i],D.pos[i+1],D.pos[i+2]);if(Math.abs(d)>.004)continue;const g=F.grad(D.pos[i],D.pos[i+1],D.pos[i+2]);const s=Math.max(-.001,Math.min(.001,d/Math.max(.3,g[3])));for(let c=0;c<3;c++)D.pos[i+c]-=g[c]*s;}
  if(!o.quiet)console.log(who,'fine',n,'->',D.pos.length/3,'verts',D.tri.length/3,'tris | grid',t1-t0,'soft',t2-t1,'mesh',t3-t2,'decimate',Date.now()-t3,'ms');
  const nor=new Float32Array(D.pos.length);for(let i=0;i<nor.length;i+=3){const g=F.grad(D.pos[i],D.pos[i+1],D.pos[i+2]);nor[i]=g[0];nor[i+1]=g[1];nor[i+2]=g[2];}
  return {pos:D.pos,tri:D.tri,nor,F,grids};}
