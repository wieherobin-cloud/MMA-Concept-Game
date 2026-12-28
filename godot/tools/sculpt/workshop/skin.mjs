// Skin of the fighters, painted by position on the T-pose: tone, blood, stubble, brows, veins, tattoos.
import {sstep,clamp,curve,lerp3} from './sdf.mjs';import {EYE,EA,eyeAngles,lidEdges} from './head.mjs';import {LOOK} from './fighters.mjs';
const h3=(x,y,z)=>{let h=Math.imul(x,374761393)^Math.imul(y,668265263)^Math.imul(z,1274126177);h=Math.imul(h^(h>>>13),1274126177);return ((h^(h>>>16))>>>0)/4294967296;};
export function vn(x,y,z){const X=Math.floor(x),Y=Math.floor(y),Z=Math.floor(z);x-=X;y-=Y;z-=Z;const u=x*x*(3-2*x),v=y*y*(3-2*y),w=z*z*(3-2*z);const a=h3(X,Y,Z),b=h3(X+1,Y,Z),c=h3(X,Y+1,Z),d=h3(X+1,Y+1,Z),e=h3(X,Y,Z+1),f=h3(X+1,Y,Z+1),g=h3(X,Y+1,Z+1),i=h3(X+1,Y+1,Z+1);const p=a+(b-a)*u,q=c+(d-c)*u,r=e+(f-e)*u,s=g+(i-g)*u;const m=p+(q-p)*v,n=r+(s-r)*v;return m+(n-m)*w;}
const fbm=(x,y,z)=>vn(x,y,z)*.55+vn(x*2.1+5,y*2.1,z*2.1)*.29+vn(x*4.3,y*4.3+9,z*4.3)*.16;
// nearest random point: [distance (cell units), cell hash]
function dots(x,y,z){const X=Math.floor(x-.5),Y=Math.floor(y-.5),Z=Math.floor(z-.5);let b=9,id=0;for(let i=0;i<2;i++)for(let j=0;j<2;j++)for(let k=0;k<2;k++){const a=X+i,c=Y+j,e=Z+k;const h=h3(a,c,e);const dx=a+.25+.5*h-x,dy=c+.25+.5*h3(c,e,a+7)-y,dz=e+.25+.5*h3(e,a+3,c)-z;const d=dx*dx+dy*dy+dz*dz;if(d<b){b=d;id=h;}}return [Math.sqrt(b),id];}
const mix=(a,b,t)=>[a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t,a[2]+(b[2]-a[2])*t];
const ga=(x,y,z,c,r)=>{const a=(x-c[0])/r[0],b=(y-c[1])/r[1],d=(z-c[2])/r[2];const q=a*a+b*b+d*d;return q>9?0:Math.exp(-q);};
// ---- head masks ----
export function lipMask(ax,y,z,A){if(z<.068||y>1.64||y<1.605)return 0;const w=.0265*A.H.mouthW,L=A.H.lips;const t=clamp(ax/w,0,1.2);const m=1.6236;const up=m+(.0092*Math.pow(Math.max(0,1-t*t),.75)-(ax<.0045?.0013*(1-ax/.0045):0))*L,lo=m-.0108*Math.pow(Math.max(0,1-t*t),.62)*L;return sstep(up+.0007,up-.0007,y)*sstep(lo-.0010,lo+.0010,y)*sstep(1.03,.96,t);}
const earHole=(y,z)=>{const a=(z+.0165)/.0250,b=(y-1.6805)/.0350;return sstep(.86,1.08,Math.sqrt(a*a+b*b));};
export function beardMask(ax,y,z,style){const n=(vn(ax*160,y*160,z*160)-.5)*.004;const top=1.6455+Math.max(0,ax-.022)*.60+n;const under=sstep(1.560,1.580,y+Math.max(0,.02-z)*.25+n);const back=sstep(-.004,.0060,z-.002);
  let m=sstep(top+.0035,top-.0045,y);if(ax<.020)m=Math.min(m,sstep(1.6482+n*.3,1.6452+n*.3,y));
  // bare skin around the lips, with a small tuft under the lower lip
  const q=Math.hypot(ax/.0290,(y-1.6195)/(y>1.6195?.0118:.0150));let bare=sstep(1.12,.86,q+n*20);if(y<1.6145)bare*=sstep(.0065,.0105,ax+n);m*=1-bare;
  if(style==='goatee'){const g=Math.max(sstep(.0330,.0285,ax+n*.5)*sstep(1.6120,1.6060,y),sstep(1.10,.98,Math.abs(q-1.10)*3.2+.35),y>1.628?sstep(.0330,.0290,ax):0);m*=g*(z>.040?1:0);}
  const burn=ax>.052?sstep(1.716,1.704,y)*sstep(1.640,1.652,y)*sstep(.0265+n,.0205+n,z)*sstep(-.006,.001,z):0;return Math.max(m*under*back,style==='goatee'?0:burn)*earHole(y,z);}
export function scalpMask(ax,y,z,A){const n=(vn(ax*210,y*210,z*210)-.5)*.0035;const rec=A.recede||0;const front=1.7650+rec*sstep(.010,.034,ax)-.0055*sstep(.030,.050,ax)*(1-rec*30)+n;const top=z>0?sstep(front-.002,front+.0035,y):1;
  const t=.0335+Math.max(0,y-1.735)*.9-Math.max(0,1.715-y)*.55+n;const side=sstep(t+.0025,t-.0025,z);const nape=sstep(1.603,1.622,y+n*2+Math.max(0,ax-.03)*-.12);const low=z>-.018?sstep(1.690,1.698,y):nape;
  return clamp(Math.max(side,top)*low,0,1)*earHole(y,z);}
function brow(ax,y,z,A){if(z<.040||ax<.006||ax>.060||y<1.69||y>1.73)return 0;const t=clamp((ax-.0095)/(.0535-.0095),-.1,1.1);const cy=1.7052+.0074*Math.sin(clamp(t,0,1)*1.9)*A.browArch-.0040*t*t;const w=(.0050-.0030*Math.max(0,t))*A.browThick;let best=0;
  // single hairs, leaning outwards
  const s=.0011,q=.0016;const i0=Math.floor(ax/s),j0=Math.floor(y/q);for(let i=-5;i<=1;i++)for(let j=-3;j<=2;j++){const a=i0+i,b=j0+j;const r1=h3(a,b,11),r2=h3(a,b,23),r3=h3(a,b,37);const hx=(a+r1)*s,hy=(b+r2)*q;const tt=clamp((hx-.0095)/(.044),-.2,1.2);if(tt<-.02||tt>1.01)continue;const hc=1.7052+.0074*Math.sin(clamp(tt,0,1)*1.9)*A.browArch-.0040*tt*tt;const hw=(.0050-.0030*Math.max(0,tt))*A.browThick;if(Math.abs(hy-hc)>hw*.86)continue;const ang=(tt<.25?1.05-tt*2.6:.40-tt*.75)+(r3-.5)*.5;const L=.0050+.0025*r1;const dx=Math.cos(ang),dy=Math.sin(ang)*(hy>hc?.75:1);const u=clamp((ax-hx)*dx+(y-hy)*dy,0,L);const d=Math.hypot(ax-hx-dx*u,y-hy-dy*u);const wd=.00034*(1-.6*u/L);best=Math.max(best,sstep(wd+.00020,wd*.3,d));}
  const soft=sstep(w*1.05,w*.4,Math.abs(y-cy))*sstep(-.02,.10,t)*sstep(1.03,.85,t);return clamp(best*.85+soft*.42,0,1);}
// ---- tattoos: all own drawings, in coordinates unrolled from the arm ----
const TAU=Math.PI*2;const wrapA=a=>{a=(a+Math.PI)%TAU;if(a<0)a+=TAU;return a-Math.PI;};
function polyDist(px,py,P){let d=1e9,s=1;for(let i=0,j=P.length-1;i<P.length;j=i++){const ex=P[j][0]-P[i][0],ey=P[j][1]-P[i][1],wx=px-P[i][0],wy=py-P[i][1];const t=clamp((wx*ex+wy*ey)/(ex*ex+ey*ey),0,1);const bx=wx-ex*t,by=wy-ey*t;d=Math.min(d,bx*bx+by*by);const c1=py>=P[i][1],c2=py<P[j][1],c3=ex*wy>ey*wx;if((c1&&c2&&c3)||(!c1&&!c2&&!c3))s=-s;}return s*Math.sqrt(d);}
const seg=(px,py,a,b)=>{const ex=b[0]-a[0],ey=b[1]-a[1];const t=clamp(((px-a[0])*ex+(py-a[1])*ey)/(ex*ex+ey*ey||1),0,1);return Math.hypot(px-a[0]-ex*t,py-a[1]-ey*t);};
const ink=(d,w=.0005)=>sstep(w,-w,d);
function viper(x,y,z,n){ // left arm: snake winding from wrist to shoulder, head on the front of the shoulder
  if(x<.13||y<1.33)return 0;let a=0;const s=x;const ph=Math.atan2(y-1.452,z+.068),r=Math.hypot(y-1.452,z+.068);
  const s0=.278,s1=.672;if(s>s0-.03&&s<s1+.02){const u=clamp((s-s0)/(s1-s0),0,1);const turns=2.35;const pc=.30+TAU*turns*(Math.pow(u,1.45)*.55+Math.pow(u,2.1)*.45);const slope=.050*TAU*turns*(1.45*.55*Math.pow(u,.45)+2.1*.45*Math.pow(u,1.1))/(s1-s0);const c=1/Math.hypot(1,slope);const hw=.0185*Math.pow(1-u,.55)*(1-.18*sstep(.12,0,u))+.0014;const da=wrapA(ph-pc);const q=da*Math.min(r,.062)*c;const cc=q/hw;if(s<=s1&&Math.abs(cc)<1.25&&s>s0-.004){const along=u*(s1-s0)/c*.98;const out=ink(Math.abs(q)-hw,.0006);const edge=1-ink(Math.abs(q)-hw+.0017,.0005);const f=along/.034;const k=f-Math.floor(f)-.5;const dia=ink((Math.abs(cc)*1.05+Math.abs(k)*2.1-.86)*.010,.0006);const dl=Math.abs((Math.abs(cc)*1.05+Math.abs(k)*2.1-1.08))*.010;const dline=ink(dl-.0008,.0005);
      // scales
      const sx=along/.0046,sy=q/.0040;const row=Math.floor(sy);const gx=sx+(row&1?.5:0);const sc=Math.hypot((gx-Math.floor(gx)-.5)*1.0,(sy-row-.5)*1.05);const scl=ink((.43-sc)*.0045,.0005)*.62;const belly=cc>.55?.18+.62*ink(Math.abs((f*6)-Math.floor(f*6)-.5)*.0050-.0011,.0005):0;
      a=Math.max(a,out*Math.max(edge*.97,dia*.94,dline*.9,cc>.55?belly:.42+scl*.8));}}
  // head (seen from above), pointing to the breast bone
  if(z>-.055&&x<.300&&x>.150){const px=-(x-.272),py=(y-1.4705)+.06*(x-.272);const H=[[-.012,-.0125],[0,-.0128],[.012,-.0188],[.026,-.0190],[.040,-.0132],[.052,-.0075],[.0565,0],[.052,.0075],[.040,.0132],[.026,.0190],[.012,.0188],[0,.0128],[-.012,.0125]];const d=polyDist(px,py,H)-.0012;
    if(d<.004){const out=ink(d,.0005),e=1-ink(d+.0019,.0004);const eye=Math.min(Math.hypot((px-.0335)*1.0,(Math.abs(py)-.0105)*1.35)-.0036);const slit=Math.max(Math.abs((px-.0335)+(Math.abs(py)-.0105)*.4)-.0006,Math.abs(Math.abs(py)-.0105)-.0022);const nos=Math.hypot(px-.0510,Math.abs(py)-.0030)-.0009;const mid=Math.abs(py)-(.0010+.0022*sstep(.045,.0,px));const v=Math.min(seg(px,Math.abs(py),[.006,.0125],[.030,.0045]),seg(px,Math.abs(py),[.030,.0045],[.049,.0015]))-.0008;
      const sx=px/.0040,sy=py/.0036,row=Math.floor(sy),gx=sx+(row&1?.5:0);const sc=Math.hypot(gx-Math.floor(gx)-.5,sy-row-.5);let f=.46+.40*ink((.42-sc)*.004,.0005);f=Math.max(f,ink(mid,.0005)*.55*sstep(.05,.03,px),ink(v,.0004)*.95,ink(nos,.0003));const ey=ink(eye,.0004);f=f*(1-ey)+ey*Math.max(ink(Math.abs(eye)-.0007,.0004)*.95,ink(slit,.0003)*.95);a=Math.max(a,out*Math.max(e*.96,f));}
    const tg=Math.min(seg(px,py,[.0565,0],[.0660,.0008]),seg(px,py,[.0660,.0008],[.0735,.0052]),seg(px,py,[.0660,.0008],[.0740,-.0036]))-.0008;a=Math.max(a,ink(tg,.0004)*.92);}
  return a;}
const TENT=[[.262,.60,.655,4.6,.55,17,.0,.0150],[.262,-.50,.600,-3.4,.70,15,1.2,.0140],[.262,1.75,.560,2.2,.80,19,2.2,.0135],[.262,-1.75,.500,4.4,.45,21,.7,.0125],[.262,2.95,.520,-3.8,.60,18,3.0,.0125]];
function octopus(x,y,z,n){ // right arm (called with mirrored x): eight-armed hunter, arms run down to the wrist
  if(x<.06||y<1.27)return 0;let a=0;const ph=Math.atan2(y-1.452,z+.068),r=Math.min(.066,Math.hypot(y-1.452,z+.068));
  const tent=(q,hw,al,side)=>{const c=q/hw;const out=ink(Math.abs(q)-hw,.0006);if(out<=0)return 0;const e=1-ink(Math.abs(q)-hw+.0014,.0004);const sp=Math.max(.0042,hw*.85);const k=al/sp-Math.floor(al/sp)-.5;const sr=hw*.30;const sd=Math.hypot(k*sp,(q*side-hw*.48));const ring=ink(Math.abs(sd-sr)-.0006,.0004),hole=ink(sd-sr,.0004);let f=c*side<-.05?.66+.22*vn(al*420,q*420,3):.50;f=f*(1-hole)+hole*.06;f=Math.max(f,ring*.95);return out*Math.max(e*.96,f);};
  if(x>.235)for(let i=0;i<TENT.length;i++){const [s0,p0,s1,sl,am,fr,c0,w0]=TENT[i];if(x>s1)continue;const u=(x-s0)/(s1-s0);if(u<-.08)continue;const pc=p0+sl*(x-s0)*3.2+am*Math.sin(fr*(x-s0)*1.15+c0)*sstep(0,.25,u);const dp=(sl*3.2+am*fr*1.15*Math.cos(fr*(x-s0)*1.15+c0))*.052;const c=1/Math.hypot(1,dp);const hw=w0*Math.pow(clamp(1-u,0,1),.75)+.0008;const q=wrapA(ph-pc)*r*c;if(Math.abs(q)<hw*1.2)a=Math.max(a,tent(q,hw,(x-s0)/c,i&1?1:-1)*sstep(-.03,.03,u+.03));}
  // body and eyes on the front of the shoulder, two arms reaching over the breast
  if(z>-.05){const px=x-.232,py=y-1.4760;const B=Math.min(Math.hypot(px*.95,(py-.004)*1.25)-.0300,Math.hypot(px+.014,(py+.013)*1.2)-.0215);if(B<.004){const out=ink(B,.0005),e=1-ink(B+.0019,.0004);let f=.62+.25*vn(px*300,py*300,1)-.22*ga(px,py,0,[-.004,.014,0],[.016,.010,1]);const sp=dots(px*170,py*170,.5);f*=1-.7*ink((sp[0]-.24)*.005,.0004)*(sp[1]>.45?1:0);const ex=Math.hypot(px+.020,(py+.012)*1.25)-.0056,ex2=Math.hypot(px+.001,(py+.0165)*1.25)-.0056;const E=Math.min(ex,ex2);const pu=Math.min(Math.max(Math.abs(px+.020)-.0032,Math.abs(py+.012)-.0009),Math.max(Math.abs(px+.001)-.0032,Math.abs(py+.0165)-.0009));const ey=ink(E,.0004);f=f*(1-ey)+ey*Math.max(ink(Math.abs(E)-.0008,.0004),ink(pu,.0003));a=Math.max(a,out*Math.max(e*.97,f));}
    const arms=[[[.214,1.459],[.186,1.440],[.160,1.424],[.140,1.432],[.122,1.448],[.100,1.446],[.086,1.430],[.092,1.417],[.103,1.419]],[[.224,1.452],[.206,1.424],[.184,1.402],[.162,1.392],[.143,1.398],[.130,1.389],[.133,1.375],[.145,1.374]]];for(let k=0;k<2;k++){const C=ARMC[k]||(ARMC[k]=curve(arms[k],8));let b=1e9,bi=0,sg=1,al=0,acc=0;for(let i=0;i<C.length-1;i++){const p=C[i],q=C[i+1];const ex=q[0]-p[0],ey=q[1]-p[1],L=Math.hypot(ex,ey);const t=clamp(((x-p[0])*ex+(y-p[1])*ey)/(L*L),0,1);const d=Math.hypot(x-p[0]-ex*t,y-p[1]-ey*t);if(d<b){b=d;bi=(i+t)/(C.length-1);sg=(ex*(y-p[1])-ey*(x-p[0]))>0?1:-1;al=acc+L*t;}acc+=L;}const hw=.0110*Math.pow(1-bi,.62)+.0010;if(b<hw*1.2)a=Math.max(a,tent(b*sg,hw,al,k?1:-1));}}
  return a;}
const ARMC=[];
function anvil(x,y,z,n){let a=0; // left breast: anvil with a spark; right upper arm: forged band (x mirrored by the caller)
  if(z>0&&x>.04&&x<.17&&y>1.37&&y<1.47){const px=(x-.105)*1.02,py=y-1.4180;const P=[[-.040,.0165],[-.0225,.0165],[-.0225,.0190],[.0290,.0190],[.0290,.0090],[.0165,.0065],[.0095,-.0015],[.0095,-.0085],[.0200,-.0135],[.0200,-.0205],[-.0170,-.0205],[-.0170,-.0135],[-.0065,-.0085],[-.0065,-.0015],[-.0150,.0060],[-.0290,.0105]];const d=polyDist(px,py,P)-.0008;const sh=ink(Math.min(seg(px,py,[-.0215,.0152],[.0270,.0152])-.0007,seg(px,py,[-.0140,-.0170],[.0170,-.0170])-.0006),.0004);a=Math.max(a,ink(d,.0005)*(.93-.8*sh));
    for(let i=0;i<9;i++){const t=.35+i*.30;const c=Math.cos(t),s=Math.sin(t);const r0=.0075+(i%2)*.002,r1=.0140+(i%3)*.0035;a=Math.max(a,ink(seg(px-.004,py-.0215,[c*r0,s*r0],[c*r1,s*r1])-.0007,.0004)*.92);}}
  return a;}
function band(x,y,z){if(x<.285||x>.352)return 0;const ph=Math.atan2(y-1.452,z+.068);const u=(x-.3185)/.0185;const k=ph/TAU*14;const f=Math.abs(k-Math.floor(k)-.5)*2;let a=ink(Math.abs(Math.abs(x-.3185)-.0235)-.0021,.0005);a=Math.max(a,ink(Math.abs(Math.abs(x-.3185)-.0292)-.0008,.0004));const tri=u>0?f-u:f+u-0;const zig=ink((Math.abs(u*.9-(f-.5)*1.5)-.24)*.012,.0006)*(Math.abs(u)<.98?1:0);const dia=ink((Math.abs(u)*1.0+Math.abs(f-(0))*1.6-.46)*.012,.0005);a=Math.max(a,zig,dia);return a*.94;}
export function tattoo(who,x,y,z,n){if(who==='striker')return viper(x,y,z,n);if(who==='bjj')return octopus(-x,y,z,n);if(who==='wrestler')return Math.max(anvil(x,y,z,n),band(-x,y,z));return 0;}
// ---- veins (left side, mirrored with a small shift) ----
const VE=[[[[.478,1.462,-.030],[.43,1.476,-.024],[.36,1.480,-.018],[.29,1.474,-.006],[.235,1.468,.004]],.0016,.00085],[[[.480,1.455,-.029],[.53,1.440,-.024],[.59,1.434,-.030],[.665,1.440,-.040]],.0014,.00080],[[[.474,1.476,-.028],[.525,1.500,-.044],[.59,1.494,-.056],[.68,1.476,-.050]],.0015,.00085],[[[.53,1.440,-.024],[.555,1.462,-.022],[.60,1.478,-.034],[.63,1.484,-.050]],.0012,.0006],
 [[[.083,.115,-.060],[.080,.22,-.052],[.068,.33,-.066],[.070,.43,-.066],[.080,.52,-.045]],.0015,.0006],[[[.100,.075,-.010],[.103,.052,.030],[.108,.036,.058]],.0013,.0007],[[[.133,.070,-.016],[.137,.045,.022],[.132,.032,.050]],.0013,.0007],[[[.103,.052,.030],[.120,.047,.020],[.137,.045,.022]],.0011,.0005],[[[.058,1.030,.088],[.071,1.080,.088],[.086,1.130,.080]],.0014,.0004],
 [[[.056,1.598,-.006],[.055,1.560,.000],[.062,1.520,.006]],.0017,.0005],[[[.068,1.708,.030],[.0665,1.728,.034],[.060,1.748,.045]],.0011,.0004],[[[.100,.690,.050],[.088,.750,.062],[.092,.810,.066]],.0014,.0004]];
export function makeSkin(who,F){const A=LOOK[who],V=[];const lin=A.skin;
  if(A.veins)for(const sd of [1,-1])for(const [pts,w,h] of VE){const c=curve(pts.map((p,i)=>[p[0]+(sd<0?.004*Math.sin(i*2.1+p[1]*40):0),p[1]+(sd<0?.004*Math.cos(i*1.7+p[0]*30):0),p[2]]),14).map(p=>{let q=[p[0]*sd,p[1],p[2]];for(let k=0;k<4;k++){const g=F.grad(...q),d=F.d(...q);q=q.map((v,i)=>v-g[i]*clamp(d,-.01,.01));}return q;});const b=[1e9,1e9,1e9,-1e9,-1e9,-1e9];for(const p of c)for(let k=0;k<3;k++){b[k]=Math.min(b[k],p[k]-.008);b[k+3]=Math.max(b[k+3],p[k]+.008);}V.push({c,w:w*1.45,h:h*A.veins*.62,b});}
  const vein=(x,y,z)=>{let o=0;for(const v of V){const b=v.b;if(x<b[0]||y<b[1]||z<b[2]||x>b[3]||y>b[4]||z>b[5])continue;let d=1e9;for(let i=0;i<v.c.length-1;i++){const p=v.c[i],q=v.c[i+1];const ex=q[0]-p[0],ey=q[1]-p[1],ez=q[2]-p[2],wx=x-p[0],wy=y-p[1],wz=z-p[2];const t=clamp((wx*ex+wy*ey+wz*ez)/(ex*ex+ey*ey+ez*ez),0,1);d=Math.min(d,Math.hypot(wx-ex*t,wy-ey*t,wz-ez*t));}const e=d/v.w;if(e<2.6)o=Math.max(o,Math.exp(-e*e)*v.h);}return o;};
  const wr=(d,w)=>Math.exp(-(d/w)*(d/w));
  // fine relief in metres (veins, folds, lip lines, stubble)
  const height=(x,y,z)=>{const ax=Math.abs(x);let h=vein(x,y,z);
    if(y>1.548&&ax<.13){const T=EYE;if(z>.03){const nn=(vn(x*60,y*20,3)-.5)*.004;
        if(y>1.722&&y<1.77&&ax<.045)for(const [l,d] of [[1.7340,.00016],[1.7450,.00020],[1.7555,.00014]])h-=d*(A.age||1)*wr(y+nn-l-.10*ax*ax*8,.0011)*sstep(.045,.030,ax);
        if(ax<.014&&y>1.700&&y<1.728)h-=.00026*(A.age||1)*wr(ax-.0058-(y-1.712)*.05,.0010)*sstep(1.700,1.708,y)*sstep(1.728,1.720,y);
        if(ax>.048&&ax<.064&&y>1.680&&y<1.706)for(const s of [-.30,.02,.36])h-=.00018*(A.age||1)*wr(y-1.6925-(ax-.048)*s-.002*s,.0008)*sstep(.048,.052,ax)*sstep(.064,.058,ax);}
      const lm=lipMask(ax,y,z,A);if(lm>0)h+=.00009*(vn(x*1100,y*160,5)-.5)*lm;
      const p=dots(x*900,y*900,z*900);h-=.000045*Math.max(0,1-p[0]*2.4)*(ax<.05&&z>.05?1.3:.7);h+=.00006*(vn(x*420,y*420,z*420)-.5);
      if(ax>.02||z<.05)h-=0;for(const l of [1.5705,1.5560])if(y>1.55&&z>-.02)h-=.00020*wr(y-l+.10*ax+(vn(x*50,l*90,2)-.5)*.004,.0011)*sstep(.052,.036,ax)*sstep(.0,.018,z);}
    else{h+=.00010*(vn(x*230,y*230,z*230)-.5);if(ax<.02&&z>.05)h-=.0026*sstep(1.25,.35,Math.hypot(ax/.0060,(y-1.090)/.0080));
      if(ax>.445&&ax<.49&&z<-.085)h-=.00035*wr((ax-.4665)%.0065-.00325,.0012)*sstep(-.085,-.097,z);
      if(y>.505&&y<.600&&z>-.005){for(const l of [.518,.530,.566,.579])h-=.00028*wr(y-l-(ax-.115)*(ax-.115)*9*(l>.55?-1:1)+(vn(x*70,l*50,1)-.5)*.004,.0014)*sstep(.036,.022,Math.abs(ax-.115));}
      if(ax>.79&&ax<.93)h-=.00025*wr(((ax*1000)%9)/1000-.0045,.0008)*(n01(y)>.0?1:0)*.0;}
    return h;};
  const n01=v=>v;
  const color=(x,y,z,nx,ny,nz)=>{const ax=Math.abs(x);let c=lin.slice(),ro=.54,hair=0;
    const m1=fbm(x*11+3,y*11,z*11)-.5,m2=fbm(x*42,y*42+7,z*42)-.5,m3=vn(x*330,y*330,z*330)-.5;const L=1+m1*.24+m2*.14+m3*.07;c=[c[0]*L,c[1]*(L-m2*.09-m1*.04),c[2]*(L-m2*.10-m1*.05)];
    const red=(a)=>{const t=clamp(a,0,1);c=[c[0]*(1+.03*t),c[1]*(1-.30*t),c[2]*(1-.34*t)];};
    const headZ=y>1.548&&ax<.13;
    if(headZ){
      red(.75*ga(ax,y,z,[.004,1.658,.106],[.015,.013,.022])+.55*ga(ax,y,z,[.042,1.662,.062],[.022,.018,.030])+.85*ga(ax,y,z,[.082,1.683,-.014],[.018,.036,.026])+.30*ga(ax,y,z,[0,1.592,.088],[.022,.012,.02])+.35*ga(ax,y,z,[.0315,1.6925,.082],[.018,.011,.03]));
      { const k=.42*ga(ax,y,z,[.0300,1.6890,.082],[.019,.0125,.03])+.25*ga(ax,y,z,[.018,1.694,.078],[.008,.010,.02]);c=mix(c,[c[0]*.64,c[1]*.52,c[2]*.54],k);}
      ro=.50-.10*ga(ax,y,z,[0,1.735,.09],[.035,.022,.03])-.13*ga(ax,y,z,[0,1.665,.10],[.014,.03,.03])-.05*ga(ax,y,z,[.045,1.675,.06],[.02,.015,.03]);
      const lm=lipMask(ax,y,z,A);
      const bm=beardMask(ax,y,z,A.beardStyle);if(bm>.01){const d=dots(x*1150,y*1150,z*1150);const spot=sstep(.42,.14,d[0]);c=mix(c,A.shadow,bm*A.stubble*(1-lm)*.62);c=mix(c,A.hair,bm*spot*A.stubble*(1-lm)*.62);if(A.beardLen)c=mix(c,A.root,sstep(.10,.75,bm)*(1-lm)*.90);hair=Math.max(hair,bm*(A.beardLen||0)*(1-lm));}
      const sm=scalpMask(ax,y,z,A);if(sm>.005){const d=dots(x*950,y*950,z*950);const spot=sstep(.62,.20,d[0]);c=mix(c,A.scalp,sm*A.scalpAmt*.80);c=mix(c,A.root,sstep(.25,.95,sm)*A.cover(ax,y,z));c=mix(c,A.hair,sm*spot*.66*A.scalpAmt);ro+=.10*sm;hair=Math.max(hair,sm*A.hairLen(ax,y,z));}
      c=mix(c,[A.lip[0]*(1+m2*.3),A.lip[1]*(1+m2*.3),A.lip[2]*(1+m2*.3)],lm*.84);ro-=.12*lm;
      if(z>.075&&ax<.030){const g=Math.exp(-Math.pow((y-1.6236)/.00085,2))*sstep(.0275*A.H.mouthW,.022*A.H.mouthW,ax);c=mix(c,[.045,.014,.012],g*.86);}
      c=mix(c,A.hair,brow(ax,y,z,A)*.94);
      // lash line, waterline
      const [an,b,r]=eyeAngles(ax,y,z,A.H);if(r<EYE.r+.0045&&z>EYE.c[2]){const [u,l]=lidEdges(an,A.H);if(an>EA[0]-.02&&an<EA[1]+.04){const du=(b-u)*EYE.r,dl=(l-b)*EYE.r;c=mix(c,[.012,.008,.007],.92*sstep(.0014,.0002,du)*sstep(-.0010,-.0002,du));c=mix(c,[.05,.026,.022],.55*sstep(.0010,.0001,dl)*sstep(-.0010,-.0002,dl));if(du<-.0004&&dl<-.0004)c=[.20,.06,.05];}}
      if(ga(ax,y,z,[.0066,1.6495,.0955],[.0030,.0042,.0055])>.4&&ny<-.1)c=mix(c,[.03,.012,.010],.75);
      if(A.scar)for(const [p,q,w] of A.scar){const e=q.map((v,i)=>v-p[i]);const t=clamp(((x-p[0])*e[0]+(y-p[1])*e[1]+(z-p[2])*e[2])/(e[0]*e[0]+e[1]*e[1]+e[2]*e[2]),0,1);const d=Math.hypot(x-p[0]-e[0]*t,y-p[1]-e[1]*t,z-p[2]-e[2]*t);c=mix(c,[lin[0]*1.22,lin[1]*1.18,lin[2]*1.18],.8*sstep(w*1.5,w*.4,d));}
    }else{
      red(.55*ga(ax,y,z,[.466,1.452,-.110],[.026,.030,.022])+.50*ga(ax,y,z,[.115,.552,.024],[.034,.036,.030])+.45*ga(ax,y,z,[.825,1.462,-.06],[.022,.02,.06])+.25*ga(ax,y,z,[.04,1.44,.08],[.10,.06,.06])+.30*ga(ax,y,z,[.23,1.525,-.06],[.07,.03,.05]));
      {const k=Math.max(ga(ax,y,z,[.466,1.452,-.110],[.020,.022,.02]),ga(ax,y,z,[.115,.552,.024],[.024,.028,.03]))*(.6+.8*vn(x*140,y*140,z*140));if(k>0)c=mix(c,[c[0]*.80,c[1]*.72,c[2]*.72],clamp(k,0,1)*.5);}
      const na=Math.hypot(ax-.102,(y-1.366)*1.08);if(z>.04&&na<.03){const nn=(vn(x*300,y*300,z*300)-.5)*.004;c=mix(c,A.nip,.78*sstep(.0145+nn,.0095+nn,na));c=mix(c,[A.nip[0]*.7,A.nip[1]*.62,A.nip[2]*.62],.6*sstep(.0050,.0032,na));}
      if(ax<.02&&z>.05)c=mix(c,[c[0]*.45,c[1]*.36,c[2]*.36],sstep(1.0,.25,Math.hypot(ax/.0065,(y-1.090)/.0085)));
      const palm=(ax>.70&&y<1.47?sstep(-.15,-.6,ny):0)+(y<.05?sstep(-.45,-.85,ny)*sstep(.035,.018,y):0);if(palm>0){c=mix(c,A.palm,clamp(palm,0,1)*.8);ro+=.06;}
      if(A.bodyHair){let q=0;const chest=z>.02?ga(ax,y,z,[.035,1.415,.09],[.070,.062,.06])*1.1+ga(ax,y,z,[0,1.17,.10],[.020,.16,.05])*.8+ga(ax,y,z,[0,1.06,.10],[.05,.05,.05])*.8:0;const fo=ax>.49&&ax<.70?.55*sstep(-.4,.4,ny)*sstep(.49,.53,ax):0;const sh=y<.50&&y>.12?.75*sstep(.50,.44,y)*sstep(.12,.17,y):(y>=.5&&y<.82?.35*sstep(.60,.66,y):0);const am=clamp(Math.max(chest,fo,sh),0,1)*A.bodyHair;
        if(am>.03){const s=.0042;const i0=Math.floor(x/s),j0=Math.floor(y/s),k0=Math.floor(z/s);for(let i=-1;i<=1;i++)for(let j=-1;j<=1;j++)for(let k=-1;k<=1;k++){const a=i0+i,b=j0+j,d=k0+k;const r1=h3(a,b,d);if(r1>am)continue;const r2=h3(b,d,a+5),r3=h3(d,a+9,b);const px=(a+r2)*s,py=(b+r3)*s,pz=(d+h3(a+2,d,b+4))*s;const dir=ax>.45?[.75*Math.sign(x),-.55,(r2-.5)*.9]:[(r2-.5)*1.3-Math.sign(x)*.35*(y>1.3?1:0),-.85,(r3-.5)*.9];const l=.0062+.004*r3;const wx=x-px,wy=y-py,wz=z-pz;const dl=Math.hypot(...dir);const t=clamp((wx*dir[0]+wy*dir[1]+wz*dir[2])/dl,0,l);const e=Math.hypot(wx-dir[0]/dl*t,wy-dir[1]/dl*t,wz-dir[2]/dl*t);q=Math.max(q,sstep(.00085,.0002,e)*(1-.5*t/l));}c=mix(c,A.hair,q*.50);}}
      // nails
      if(y<.040&&z>.05){const T=[[.0895,.128,.0128],[.1085,.129,.0092],[.1245,.120,.0086],[.1395,.108,.0082],[.1535,.092,.0080]];for(const [tx,tz,r] of T){const e=Math.hypot((ax-tx)/(r*.66),(z-tz+r*.35)/(r*.70));if(ny>.25&&e<1.15){c=mix(c,A.nail,.75*sstep(1.08,.90,e));ro-=.16*sstep(1.0,.8,e);}}}
      if(ax>.86){for(const k of ['index','middle','ring','pinky']){const j=A.fing[k];const tp=j.p[3],r=j.r;const e=Math.hypot((ax-tp[0]+.0035)/.0060,(z-tp[2])/(r*.68));if(ny>.3&&e<1.1){c=mix(c,A.nail,.75*sstep(1.05,.88,e));ro-=.16;}}}
    }
    const ve=vein(x,y,z);if(ve>0)c=mix(c,[c[0]*.80,c[1]*.90,c[2]*1.02],clamp(ve/.0009,0,1)*.34);
    { const d=dots(x*15+.3,y*15,z*15);if(d[1]>.80&&d[0]<.030+.02*d[1])c=mix(c,[c[0]*.36,c[1]*.26,c[2]*.24],.8*sstep(.034,.018,d[0]*(1.4-d[1]*.5)));if(A.freck){const f=dots(x*120,y*120,z*120);const am=A.freck*(ga(ax,y,z,[.23,1.50,-.06],[.10,.06,.09])+ga(ax,y,z,[.035,1.672,.085],[.03,.015,.03])+.6*ga(ax,y,z,[.1,1.46,-.13],[.12,.08,.06]));if(f[1]<am)c=mix(c,[c[0]*.72,c[1]*.56,c[2]*.48],.7*sstep(.30,.14,f[0]));}}
    const tk=tattoo(who,x,y,z);if(tk>0){const f=.93*tk*(.90+.10*m3*2);c=mix(c,A.ink,clamp(f,0,1));ro+=.02*tk;}
    return [clamp(c[0],0,1),clamp(c[1],0,1),clamp(c[2],0,1),clamp(ro+m2*.10+m3*.05,.2,.95),clamp(hair,0,1)];};
  return {height,color,A};}
