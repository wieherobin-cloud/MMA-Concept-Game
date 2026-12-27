// Own texture layout: every limb is unrolled like a cylinder; head and body get a texture each.
import {sstep,clamp} from './sdf.mjs';import {neckY} from './make.mjs';
const PI=Math.PI;const legAx=y=>{const t=(0.80-y)/0.70;return [0.108+0.008*t,-0.030-0.050*t];};
// name -> {surf, R, map(p)->[angle,v]} ; u = angle*R (metres)
const C={
  headc:{s:1,R:0.090,f:(x,y,z)=>{const dz=z+0.010+0.042*(1-sstep(1.560,1.655,y)),r=Math.hypot(x,dz);const a=Math.atan2(x,dz);let v;if(y<1.69){const w=1-sstep(1.60,1.69,y);v=y+0.45*(r-0.090)*w;}else{const th=Math.atan2(y-1.69,r);v=1.69+0.112*th;}return [a,v];}},
  // the unrolled head would run into one point at the crown: that spot is a flat patch of its own
  crown:{s:1,pl:1,f:(x,y,z)=>[x,-z]},
  earLo:{s:1,pl:1,f:(x,y,z)=>[-z,y]},earLi:{s:1,pl:1,f:(x,y,z)=>[z,y]},earRo:{s:1,pl:1,f:(x,y,z)=>[z,y]},earRi:{s:1,pl:1,f:(x,y,z)=>[-z,y]},
  torso:{s:0,R:0.158,f:(x,y,z)=>{const dz=z+0.025,r=Math.hypot(x,dz);return [Math.atan2(x,dz),y+0.55*(0.14-r)*sstep(1.40,1.50,y)];}},
  armL:{s:0,R:0.060,f:(x,y,z)=>[Math.atan2(y-1.452,z+0.068),x]},armR:{s:0,R:0.060,f:(x,y,z)=>[-Math.atan2(y-1.452,z+0.068),-x]},
  legL:{s:0,R:0.072,f:(x,y,z)=>{const [cx,cz]=legAx(y);return [Math.atan2(x-cx,z-cz),y];}},legR:{s:0,R:0.072,f:(x,y,z)=>{const [cx,cz]=legAx(y);return [-Math.atan2(-x-cx,z-cz),y];}},
  footL:{s:0,R:0.040,f:(x,y,z)=>[Math.atan2(x-0.117,y-0.030),z+0.5*Math.max(0,0.020-Math.hypot(x-0.117,y-0.03))*sstep(0.06,0.12,z)]},footR:{s:0,R:0.040,f:(x,y,z)=>[-Math.atan2(-x-0.117,y-0.030),z]},
  handLt:{s:0,pl:1,f:(x,y,z)=>[-z,x]},handLb:{s:0,pl:1,f:(x,y,z)=>[z,x]},handRt:{s:0,pl:1,f:(x,y,z)=>[z,-x]},handRb:{s:0,pl:1,f:(x,y,z)=>[-z,-x]},
};
export function chartOf(x,y,z,nx,ny){const a=Math.abs(x),L=x>0;
  if(y>neckY(z)&&a<0.13){if(a>0.0665&&z<0.012&&z>-0.048&&y>1.645&&y<1.718){const o=nx*(L?1:-1)>0;return L?(o?'earLo':'earLi'):(o?'earRo':'earRi');}return y>1.76&&Math.hypot(x,z+.010)<.023?'crown':'headc';}
  if(a>0.700&&y>1.3)return (L?'handL':'handR')+(ny>=0?'t':'b');
  if(a>0.235||(a>0.205&&y>1.385))return L?'armL':'armR';
  if(y<0.93){if(y<0.020+(z+0.135)*1.05)return L?'footL':'footR';return L?'legL':'legR';}
  return 'torso';}
export function layout(m,opt={}){const P=m.pos,N=m.nor,T=m.tri;const out={src:[],uvm:[],ch:[],tri:[[],[]]};const key=new Map();const names=Object.keys(C);
  for(let t=0;t<T.length;t+=3){const v=[T[t],T[t+1],T[t+2]];const c=[0,0,0],n=[0,0,0];for(const i of v)for(let k=0;k<3;k++){c[k]+=P[i*3+k]/3;n[k]+=N[i*3+k]/3;}const nm=chartOf(c[0],c[1],c[2],n[0],n[1]);const D=C[nm];const q=v.map(i=>D.f(P[i*3],P[i*3+1],P[i*3+2]));const wr=[0,0,0];
    if(!D.pl){const ca=D.f(c[0],c[1],c[2])[0];for(let k=0;k<3;k++){let a=q[k][0],w=0;while(a-ca>PI){a-=2*PI;w--;}while(a-ca<-PI){a+=2*PI;w++;}q[k][0]=a*D.R;wr[k]=w;}}
    const id=v.map((i,k)=>{const kk=nm+'|'+i+'|'+wr[k];let o=key.get(kk);if(o===undefined){o=out.src.length;key.set(kk,o);out.src.push(i);out.uvm.push(q[k]);out.ch.push(nm);}return o;});out.tri[D.s].push(...id);}
  // pack charts (metres) into the two textures
  const box={};out.uvm.forEach((q,i)=>{const b=box[out.ch[i]]??=[1e9,1e9,-1e9,-1e9];b[0]=Math.min(b[0],q[0]);b[1]=Math.min(b[1],q[1]);b[2]=Math.max(b[2],q[0]);b[3]=Math.max(b[3],q[1]);});
  const place={};const pack=(ns,W,H,pad)=>{let best=null,bs=0;let seed=7;const rnd=()=>(seed=(seed*16807)%2147483647)/2147483647;const it=ns.map(n=>({n,w:box[n][2]-box[n][0],h:box[n][3]-box[n][1]}));
    const tryAt=(ord,rot,s)=>{const pl=[];for(let k=0;k<ord.length;k++){const i=it[ord[k]];let w=i.w*s+2*pad,h=i.h*s+2*pad;const r=rot[ord[k]];if(r)[w,h]=[h,w];const cx=[0,...pl.map(p=>p.x+p.w)],cy=[0,...pl.map(p=>p.y+p.h)];let bp=null;for(const y of cy)for(const x of cx){if(x+w>W||y+h>H)continue;if(bp&&(y>bp.y||(y===bp.y&&x>=bp.x)))continue;if(pl.some(p=>x<p.x+p.w-1e-6&&p.x<x+w-1e-6&&y<p.y+p.h-1e-6&&p.y<y+h-1e-6))continue;bp={x,y};}if(!bp)return null;pl.push({n:i.n,x:bp.x,y:bp.y,w,h,r});}return pl;};
    for(let t=0;t<400;t++){const ord=it.map((_,i)=>i).sort((a,b)=>it[b].w*it[b].h*(1+rnd()*(t?1.5:0))-it[a].w*it[a].h*(1+rnd()*(t?1.5:0)));const rot=it.map(i=>t?(rnd()<.5?1:0):0);let s=bs||200;let pl=tryAt(ord,rot,s*1.004);if(!pl)continue;let lo=s*1.004,hi=lo*1.6;for(let k=0;k<14;k++){const m=(lo+hi)/2;const q=tryAt(ord,rot,m);if(q){pl=q;lo=m;}else hi=m;}bs=lo;best={};for(const p of pl)best[p.n]={x:p.x+pad,y:p.y+pad,r:p.r,s:lo};}return best;};
  const S=opt.sizes||[[2048,2048],[2048,1024]];Object.assign(place,pack(names.filter(n=>C[n].s===0&&box[n]),S[0][0],S[0][1]-(opt.strip||0),10));
  { // head: the unrolled head fills the left part, the ears sit in a column on the right
    const [W,H]=S[1];const b=box.headc;const col=270;const sx=(W-col-20)/(b[2]-b[0]),sy=(H-20)/(b[3]-b[1]);place.headc={x:10,y:10,r:0,s:sx,sy};{const e=box.crown,s=Math.min(170/(e[2]-e[0]),170/(e[3]-e[1]));place.crown={x:12,y:H-182,r:0,s,sy:s};}let y=10;for(const n of ['earLo','earLi','earRo','earRi']){const e=box[n];if(!e)continue;const s=Math.min((col-24)/(e[2]-e[0]),(H/4-16)/(e[3]-e[1]));place[n]={x:W-col+6,y,r:0,s,sy:s};y+=H/4;}}
  const n=out.src.length;const uv=new Float32Array(n*2);for(let i=0;i<n;i++){const c=out.ch[i],b=box[c],p=place[c],[W,H]=S[C[c].s];let u=(out.uvm[i][0]-b[0])*p.s,v=(b[3]-out.uvm[i][1])*(p.sy||p.s);if(p.r){const h=(b[3]-b[1])*p.s;[u,v]=[h-v,u];}uv[i*2]=(p.x+u)/W;uv[i*2+1]=(p.y+v)/H;}
  const pos=new Float32Array(n*3),nor=new Float32Array(n*3);for(let i=0;i<n;i++)for(let k=0;k<3;k++){pos[i*3+k]=P[out.src[i]*3+k];nor[i*3+k]=N[out.src[i]*3+k];}
  const tri=out.tri.map(t=>new Uint32Array(t));const tan=tangents(pos,nor,uv,tri);const o0=place.torso?.s,o1=place.headc.s;
  return {pos,nor,uv,tan,tri,src:Uint32Array.from(out.src),sizes:S,mmPerTexel:[1000/o0,1000/o1]};}
export function tangents(pos,nor,uv,tris){const n=pos.length/3;const A=new Float64Array(n*3),B=new Float64Array(n*3);for(const T of tris)for(let t=0;t<T.length;t+=3){const [a,b,c]=[T[t],T[t+1],T[t+2]];const e1=[0,1,2].map(k=>pos[b*3+k]-pos[a*3+k]),e2=[0,1,2].map(k=>pos[c*3+k]-pos[a*3+k]);const u1=uv[b*2]-uv[a*2],v1=uv[b*2+1]-uv[a*2+1],u2=uv[c*2]-uv[a*2],v2=uv[c*2+1]-uv[a*2+1];const d=u1*v2-u2*v1;if(Math.abs(d)<1e-14)continue;const r=1/d;for(let k=0;k<3;k++){const tx=(e1[k]*v2-e2[k]*v1)*r,bx=(e2[k]*u1-e1[k]*u2)*r;for(const i of [a,b,c]){A[i*3+k]+=tx;B[i*3+k]+=bx;}}}
  const o=new Float32Array(n*4);for(let i=0;i<n;i++){const N=[nor[i*3],nor[i*3+1],nor[i*3+2]];let t=[A[i*3],A[i*3+1],A[i*3+2]];const d=t[0]*N[0]+t[1]*N[1]+t[2]*N[2];t=t.map((v,k)=>v-N[k]*d);let l=Math.hypot(...t);if(l<1e-12){t=Math.abs(N[1])<.9?[N[2],0,-N[0]]:[1,0,0];l=Math.hypot(...t)||1;}t=t.map(v=>v/l);const c=[N[1]*t[2]-N[2]*t[1],N[2]*t[0]-N[0]*t[2],N[0]*t[1]-N[1]*t[0]];const w=c[0]*B[i*3]+c[1]*B[i*3+1]+c[2]*B[i*3+2]<0?-1:1;o.set([...t,w],i*4);}return o;}
// texel -> triangle + barycentric coordinates
export function rasterUV(uv,tri,W,H){const id=new Int32Array(new SharedArrayBuffer(W*H*4)).fill(-1),bc=new Float32Array(new SharedArrayBuffer(W*H*8));for(let t=0;t<tri.length;t+=3){const q=[0,1,2].map(k=>[uv[tri[t+k]*2]*W-.5,uv[tri[t+k]*2+1]*H-.5]);const [a,b,c]=q;const ar=(b[0]-a[0])*(c[1]-a[1])-(c[0]-a[0])*(b[1]-a[1]);if(Math.abs(ar)<1e-9)continue;const ia=1/ar;const x0=Math.max(0,Math.floor(Math.min(a[0],b[0],c[0]))),x1=Math.min(W-1,Math.ceil(Math.max(a[0],b[0],c[0]))),y0=Math.max(0,Math.floor(Math.min(a[1],b[1],c[1]))),y1=Math.min(H-1,Math.ceil(Math.max(a[1],b[1],c[1])));
    for(let y=y0;y<=y1;y++)for(let x=x0;x<=x1;x++){const w1=((x-a[0])*(c[1]-a[1])-(c[0]-a[0])*(y-a[1]))*ia,w2=((b[0]-a[0])*(y-a[1])-(x-a[0])*(b[1]-a[1]))*ia,w0=1-w1-w2;if(w0<-1e-4||w1<-1e-4||w2<-1e-4)continue;const i=y*W+x;id[i]=t;bc[i*2]=w1;bc[i*2+1]=w2;}}return {id,bc};}
export function dilate(img,id,W,H,ch,n){const has=new Uint8Array(W*H);for(let i=0;i<W*H;i++)has[i]=id[i]>=0?1:0;let fr=[];for(let i=0;i<W*H;i++)if(has[i])fr.push(i);for(let k=0;k<n;k++){const nx=[];for(const i of fr){const x=i%W,y=(i/W)|0;for(const [dx,dy] of [[1,0],[-1,0],[0,1],[0,-1]]){const X=x+dx,Y=y+dy;if(X<0||Y<0||X>=W||Y>=H)continue;const j=Y*W+X;if(has[j])continue;has[j]=1;for(let c=0;c<ch;c++)img[j*ch+c]=img[i*ch+c];nx.push(j);}}fr=nx;}return has;}
