// Small sculpting kit: a body is an ordered list of soft shapes (signed distance functions).
export const add=(a,b)=>[a[0]+b[0],a[1]+b[1],a[2]+b[2]],sub=(a,b)=>[a[0]-b[0],a[1]-b[1],a[2]-b[2]],mul=(a,s)=>[a[0]*s,a[1]*s,a[2]*s],
 dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2],cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]],len=a=>Math.hypot(a[0],a[1],a[2]),
 norm=a=>{const l=len(a)||1;return [a[0]/l,a[1]/l,a[2]/l];},lerp3=(a,b,t)=>[a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t,a[2]+(b[2]-a[2])*t];
export const clamp=(x,a,b)=>x<a?a:x>b?b:x,sstep=(a,b,x)=>{const t=clamp((x-a)/(b-a),0,1);return t*t*(3-2*t);};
const N=96;
// smooth curve through evenly spaced control values -> lookup table
export function lut(v){const o=new Float64Array(N+2);if(typeof v==='number'){o.fill(v);return o;}const n=v.length-1;
  for(let i=0;i<=N;i++){const u=i/N*n,k=Math.min(n-1,Math.floor(u)),t=u-k;const p1=v[k],p2=v[k+1],p0=k>0?v[k-1]:2*p1-p2,p3=k+2<=n?v[k+2]:2*p2-p1;
    o[i]=Math.max(1e-4,0.5*((2*p1)+(-p0+p2)*t+(2*p0-5*p1+4*p2-p3)*t*t+(-p0+3*p1-3*p2+p3)*t*t*t));}o[N+1]=o[N];return o;}
export function lutS(v){const o=new Float64Array(N+2);if(typeof v==='number'){o.fill(v);return o;}const n=v.length-1;
  for(let i=0;i<=N;i++){const u=i/N*n,k=Math.min(n-1,Math.floor(u)),t=u-k;const p1=v[k],p2=v[k+1],p0=k>0?v[k-1]:2*p1-p2,p3=k+2<=n?v[k+2]:2*p2-p1;
    o[i]=0.5*((2*p1)+(-p0+p2)*t+(2*p0-5*p1+4*p2-p3)*t*t+(-p0+3*p1-3*p2+p3)*t*t*t);}o[N+1]=o[N];return o;}
export function curve(pts,seg=8){const o=[];const n=pts.length-1;for(let k=0;k<n;k++){const p1=pts[k],p2=pts[k+1],p0=k>0?pts[k-1]:p1.map((v,i)=>2*v-p2[i]),p3=k+2<=n?pts[k+2]:p2.map((v,i)=>2*v-p1[i]);
  for(let i=0;i<seg;i++){const t=i/seg;o.push(p1.map((_,c)=>0.5*((2*p1[c])+(-p0[c]+p2[c])*t+(2*p0[c]-5*p1[c]+4*p2[c]-p3[c])*t*t+(-p0[c]+3*p1[c]-3*p2[c]+p3[c])*t*t*t)));}}o.push(pts[n].slice());return o;}

// loft: axis a->b, "up" direction n; radii (tables over 0..1) in +s,-s,+n,-n; optional centre offsets
function loftF(a,b,nn,o){const ax=a[0],ay=a[1],az=a[2];const d=sub(b,a),L=len(d),t=mul(d,1/L);let s=norm(cross(t,nn));const n=cross(s,t);
  const [tx,ty,tz]=t,[sx,sy,sz]=s,[nx,ny,nz]=n;const sp=lut(o.sp??o.w),sn=lut(o.sn??o.w),np=lut(o.np??o.h??o.w),nm=lut(o.nm??o.h??o.w);
  const os=o.os!==undefined?lutS(o.os):null,on=o.on!==undefined?lutS(o.on):null;const ca=1/(o.ca??o.cap??0.01),cb=1/(o.cb??o.cap??0.01);const p=o.p??2;
  return (x,y,z)=>{const dx=x-ax,dy=y-ay,dz=z-az;const e=dx*tx+dy*ty+dz*tz;let ds=dx*sx+dy*sy+dz*sz,dn=dx*nx+dy*ny+dz*nz;
    let u=e/L,ov=0,ic=ca;if(u<0){ov=-e*ca;u=0;}else if(u>1){ov=(e-L)*cb;u=1;ic=cb;}
    const fi=u*N,i=fi|0,f=fi-i;if(os)ds-=os[i]+(os[i+1]-os[i])*f;if(on)dn-=on[i]+(on[i+1]-on[i])*f;
    const S=ds>=0?sp:sn,M=dn>=0?np:nm;const w=S[i]+(S[i+1]-S[i])*f,h=M[i]+(M[i+1]-M[i])*f;
    const qs=Math.abs(ds)/w,qn=Math.abs(dn)/h;
    if(p===2){const k0=Math.sqrt(qs*qs+qn*qn+ov*ov);const a1=qs/w,a2=qn/h,a3=ov*ic;const k1=Math.sqrt(a1*a1+a2*a2+a3*a3);if(k1<1e-7)return -Math.min(w,h);return k0*(k0-1)/k1;}
    const r=Math.pow(Math.pow(qs,p)+Math.pow(qn,p),1/p);const k0=Math.sqrt(r*r+ov*ov);const a1=qs/w,a2=qn/h,a3=ov*ic;const k1=Math.sqrt(a1*a1+a2*a2+a3*a3);if(k1<1e-7)return -Math.min(w,h);
    const q2=Math.sqrt(qs*qs+qn*qn+ov*ov)||1e-9;return (k0-1)*q2/k1;};}
function ellF(c,r,ax){const [cx,cy,cz]=c;const [X,Y,Z]=ax;const [rx,ry,rz]=r;return (x,y,z)=>{const dx=x-cx,dy=y-cy,dz=z-cz;
    const a=(dx*X[0]+dy*X[1]+dz*X[2])/rx,b=(dx*Y[0]+dy*Y[1]+dz*Y[2])/ry,g=(dx*Z[0]+dy*Z[1]+dz*Z[2])/rz;
    const k0=Math.sqrt(a*a+b*b+g*g);const a1=a/rx,b1=b/ry,g1=g/rz;const k1=Math.sqrt(a1*a1+b1*b1+g1*g1);if(k1<1e-7)return -Math.min(rx,ry,rz);return k0*(k0-1)/k1;};}
function boxF(c,r,ax,rd){const [cx,cy,cz]=c;const [X,Y,Z]=ax;const hx=r[0]-rd,hy=r[1]-rd,hz=r[2]-rd;return (x,y,z)=>{const dx=x-cx,dy=y-cy,dz=z-cz;
    const a=Math.abs(dx*X[0]+dy*X[1]+dz*X[2])-hx,b=Math.abs(dx*Y[0]+dy*Y[1]+dz*Y[2])-hy,g=Math.abs(dx*Z[0]+dy*Z[1]+dz*Z[2])-hz;
    const ma=a>0?a:0,mb=b>0?b:0,mg=g>0?g:0;return Math.sqrt(ma*ma+mb*mb+mg*mg)+Math.min(Math.max(a,b,g),0)-rd;};}
// distance to a polyline, returns [dist, param] through closure vars
function polyD(pts,cb){const n=pts.length-1;const A=new Float64Array(n*8);let tot=0;const cum=[0];for(let i=0;i<n;i++){const l=len(sub(pts[i+1],pts[i]));tot+=l;cum.push(tot);}
  for(let i=0;i<n;i++){const d=sub(pts[i+1],pts[i]);A.set([...pts[i],...d,1/Math.max(1e-12,dot(d,d)),0],i*8);}
  return (x,y,z)=>{let best=1e9,bu=0;for(let i=0;i<n;i++){const j=i*8;const dx=x-A[j],dy=y-A[j+1],dz=z-A[j+2];let t=(dx*A[j+3]+dy*A[j+4]+dz*A[j+5])*A[j+6];t=t<0?0:t>1?1:t;
      const ex=dx-A[j+3]*t,ey=dy-A[j+4]*t,ez=dz-A[j+5]*t;const q=ex*ex+ey*ey+ez*ez;if(q<best){best=q;bu=(cum[i]+(cum[i+1]-cum[i])*t)/tot;}}
    return cb(Math.sqrt(best),bu,x,y,z);};}
const bbPts=(pts,r)=>{const m=[1e9,1e9,1e9,-1e9,-1e9,-1e9];for(const p of pts)for(let k=0;k<3;k++){m[k]=Math.min(m[k],p[k]-r);m[k+3]=Math.max(m[k+3],p[k]+r);}return m;};
const mx=v=>typeof v==='number'?Math.abs(v):Array.isArray(v)?Math.max(...v.map(Math.abs)):0;
export function axes(rot){ // rot [rx,ry,rz] degrees, applied z then x then y
  const [a,b,c]=(rot||[0,0,0]).map(d=>d*Math.PI/180);const R=(v)=>{let [x,y,z]=v;[x,y]=[x*Math.cos(c)-y*Math.sin(c),x*Math.sin(c)+y*Math.cos(c)];[y,z]=[y*Math.cos(a)-z*Math.sin(a),y*Math.sin(a)+z*Math.cos(a)];[x,z]=[x*Math.cos(b)+z*Math.sin(b),-x*Math.sin(b)+z*Math.cos(b)];return [x,y,z];};
  return [R([1,0,0]),R([0,1,0]),R([0,0,1])];}
export class Sculpt{
  constructor(){this.ops=[];this.side=0;}
  // side: 0 = as is (centre), 1 = also mirrored to the other side
  _push(op,o){op.k=o.k??0.012;op.tag=o.tag;const mir=o.m??this.side;this.ops.push(op);if(mir){const g=op.f;const b=op.bb;this.ops.push({...op,f:(x,y,z)=>g(-x,y,z),bb:[-b[3],b[1],b[2],-b[0],b[4],b[5]]});}return this;}
  loft(a,b,n,o){const r=Math.max(mx(o.w),mx(o.h),mx(o.sp),mx(o.sn),mx(o.np),mx(o.nm))+Math.max(mx(o.os),mx(o.on));const c=Math.max(o.cap??0.01,o.ca??0,o.cb??0);return this._push({t:o.t||'u',f:loftF(a,b,n,o),bb:bbPts([a,b],Math.max(r,c)*1.02)},o);}
  ell(c,r,o={}){return this._push({t:o.t||'u',f:ellF(c,r,o.ax||axes(o.rot)),bb:bbPts([c],Math.max(...r))},o);}
  box(c,r,o={}){return this._push({t:o.t||'u',f:boxF(c,r,o.ax||axes(o.rot),o.r??0.005),bb:bbPts([c],len(r))},o);}
  tube(pts,r,o={}){const c=o.raw?pts:curve(pts,o.seg||6);const R=lut(r);return this._push({t:o.t||'u',f:polyD(c,(d,u)=>{const i=u*N|0;return d-(R[i]+(R[i+1]-R[i])*(u*N-i));}),bb:bbPts(c,mx(r))},o);}
  // carve (depth>0) or raise (depth<0) along a curve, gaussian profile
  groove(pts,width,depth,o={}){const c=o.raw?pts:curve(pts,o.seg||6);const D=lutS(depth),W=lut(width);return this._push({t:'d',f:polyD(c,(d,u)=>{const i=u*N|0,f=u*N-i;const w=W[i]+(W[i+1]-W[i])*f;const q=d/w;return q>3?0:(D[i]+(D[i+1]-D[i])*f)*Math.exp(-q*q);}),bb:bbPts(c,mx(width)*3)},{...o,k:0});}
  dent(c,r,depth,o={}){const [X,Y,Z]=o.ax||axes(o.rot);const [rx,ry,rz]=r;const [cx,cy,cz]=c;return this._push({t:'d',f:(x,y,z)=>{const dx=x-cx,dy=y-cy,dz=z-cz;const a=(dx*X[0]+dy*X[1]+dz*X[2])/rx,b=(dx*Y[0]+dy*Y[1]+dz*Y[2])/ry,g=(dx*Z[0]+dy*Z[1]+dz*Z[2])/rz;const q=a*a+b*b+g*g;return q>9?0:depth*Math.exp(-q);},bb:bbPts([c],Math.max(...r)*3)},{...o,k:0});}
  fn(f,bb,o={}){return this._push({t:o.t||'d',f,bb},o);}
}
export function applyOp(op,d,v){const k=op.k;switch(op.t){case 'u':{if(k<=0)return d<v?d:v;const h=k-Math.abs(d-v);const m=d<v?d:v;return h>0?m-h*h/(4*k):m;}
  case 's':{const w=-v;if(k<=0)return d>w?d:w;const h=k-Math.abs(d-w);const m=d>w?d:w;return h>0?m+h*h/(4*k):m;}
  case 'i':{if(k<=0)return d>v?d:v;const h=k-Math.abs(d-v);const m=d>v?d:v;return h>0?m+h*h/(4*k):m;}
  default:return d+v;}}
const MARG=0.035;
export function cull(ops,bb){const o=[];for(const op of ops){const e=op.t==='d'?0:op.k+MARG;const b=op.bb;if(b[0]-e<=bb[3]&&b[3]+e>=bb[0]&&b[1]-e<=bb[4]&&b[4]+e>=bb[1]&&b[2]-e<=bb[5]&&b[5]+e>=bb[2])o.push(op);}return o;}
// point evaluation with a spatial cache of op lists
export class Eval{constructor(ops,cell=0.04){this.ops=ops;this.c=cell;this.m=new Map();}
  list(x,y,z){const c=this.c;const i=Math.floor(x/c),j=Math.floor(y/c),k=Math.floor(z/c);const key=(i+512)*1048576+(j+512)*1024+(k+512);let l=this.m.get(key);if(!l){l=cull(this.ops,[i*c,j*c,k*c,(i+1)*c,(j+1)*c,(k+1)*c]);this.m.set(key,l);}return l;}
  d(x,y,z){const l=this.list(x,y,z);let d=0.5;for(let i=0;i<l.length;i++)d=applyOp(l[i],d,l[i].f(x,y,z));return d;}
  grad(x,y,z,e=0.0008){const l=this.list(x,y,z);const E=(x,y,z)=>{let d=0.5;for(let i=0;i<l.length;i++)d=applyOp(l[i],d,l[i].f(x,y,z));return d;};
    const a=E(x+e,y-e,z-e),b=E(x-e,y-e,z+e),c=E(x-e,y+e,z-e),g=E(x+e,y+e,z+e);const gx=a-b-c+g,gy=-a-b+c+g,gz=-a+b-c+g;const n=Math.hypot(gx,gy,gz)||1;return [gx/n,gy/n,gz/n,n/(4*e)];}
}
