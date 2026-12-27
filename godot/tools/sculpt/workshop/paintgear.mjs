// Painting of shorts, gloves and hands: own designs, own lettering (drawn from strokes).
import {sstep,clamp} from './sdf.mjs';import {vn} from './skin.mjs';import {CUTS,legAxis} from './shorts.mjs';import {LOOK} from './fighters.mjs';import {HJ,frames,FN} from './gear.mjs';
const mix=(a,b,t)=>[a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t,a[2]+(b[2]-a[2])*t];const ink=(d,w=.0006)=>sstep(w,-w,d);
const L={V:[[[0,1],[.31,0],[.62,1]]],I:[[[0,1],[0,0]]],P:[[[0,0],[0,1],[.48,1],[.62,.86],[.62,.6],[.48,.46],[0,.46]]],E:[[[.58,1],[0,1],[0,0],[.58,0]],[[0,.5],[.48,.5]]],R:[[[0,0],[0,1],[.48,1],[.62,.86],[.62,.6],[.48,.46],[0,.46]],[[.30,.46],[.62,0]]],A:[[[0,0],[.31,1],[.62,0]],[[.12,.30],[.50,.30]]],N:[[[0,0],[0,1],[.62,0],[.62,1]]],L:[[[0,1],[0,0],[.56,0]]],
  O:[[[.14,0],[0,.16],[0,.84],[.14,1],[.48,1],[.62,.84],[.62,.16],[.48,0],[.14,0]]],C:[[[.62,.80],[.48,1],[.14,1],[0,.84],[0,.16],[.14,0],[.48,0],[.62,.20]]],T:[[[0,1],[.62,1]],[[.31,1],[.31,0]]],U:[[[0,1],[0,.16],[.14,0],[.48,0],[.62,.16],[.62,1]]],S:[[[.62,.82],[.48,1],[.14,1],[0,.86],[0,.62],[.14,.5],[.48,.5],[.62,.38],[.62,.14],[.48,0],[.14,0],[0,.18]]]};
const wd={I:0};const cache={};
function word(t){if(cache[t])return cache[t];const s=[];let x=0;for(const c of t){for(const l of L[c])for(let i=0;i<l.length-1;i++)s.push([l[i][0]+x,l[i][1],l[i+1][0]+x,l[i+1][1]]);x+=(wd[c]??.62)+.34;}return cache[t]={s,w:x-.34};}
// distance (metres) to a word of height h, centred at 0,0; thick strokes, slightly slanted
export function text(t,u,v,h,th=.10,sl=.16){const W=word(t);const y=v/h+.5,x=u/h+W.w/2-(y-.5)*sl;if(x<-.4||x>W.w+.4||y<-.4||y>1.4)return 1;let d=1e9;for(const [a,b,c,e] of W.s){const ex=c-a,ey=e-b,wx=x-a,wy=y-b;const q=clamp((wx*ex+wy*ey)/(ex*ex+ey*ey),0,1);const dx=Math.abs(wx-ex*q),dy=Math.abs(wy-ey*q);d=Math.min(d,Math.hypot(dx,dy));}return (d-th)*h;}
function poly(px,py,P){let d=1e9,s=1;for(let i=0,j=P.length-1;i<P.length;j=i++){const ex=P[j][0]-P[i][0],ey=P[j][1]-P[i][1],wx=px-P[i][0],wy=py-P[i][1];const t=clamp((wx*ex+wy*ey)/(ex*ex+ey*ey),0,1);const bx=wx-ex*t,by=wy-ey*t;d=Math.min(d,bx*bx+by*by);const c1=py>=P[i][1],c2=py<P[j][1],c3=ex*wy>ey*wx;if((c1&&c2&&c3)||(!c1&&!c2&&!c3))s=-s;}return s*Math.sqrt(d);}
const SNAKE=[[-.30,-.30],[0,-.30],[.30,-.47],[.62,-.47],[.98,-.32],[1.28,-.17],[1.38,0],[1.28,.17],[.98,.32],[.62,.47],[.30,.47],[0,.30],[-.30,.30]];
const ANVIL=[[-1,.40],[-.55,.40],[-.55,.47],[.72,.47],[.72,.22],[.41,.16],[.24,-.04],[.24,-.21],[.5,-.34],[.5,-.51],[-.42,-.51],[-.42,-.34],[-.16,-.21],[-.16,-.04],[-.37,.15],[-.72,.26]];
// snake head seen from above, pointing down
function viperMark(u,v,s){const px=-v/s+.55,py=u/s;let d=poly(px,py,SNAKE);const a=Math.abs(py);const eye=Math.max(Math.abs((px-.84)+(a-.27)*.5)-.045,Math.abs(a-.27)-.11);d=Math.max(d,-eye);d=Math.max(d,-(Math.abs(a-(.02+.10*clamp((1.1-px)/1.1,0,1)))-.022));return d*s;}
function anvilMark(u,v,s){let d=poly(u/s,v/s,ANVIL);const y=v/s;d=Math.max(d,-(Math.abs(y-.30)-.018));for(let i=0;i<5;i++){const t=.45+i*.55;const c=Math.cos(t),q=Math.sin(t);const x=u/s-.1,z=v/s-.60;const p=x*c+z*q,w=Math.abs(-x*q+z*c);d=Math.min(d,Math.max(w-.030,Math.abs(p-(.30+(i%2)*.10))-.13));}return d*s;}
function octoMark(u,v,s){const x=u/s,y=v/s;let d=Math.hypot(x*1.05,(y-.45)*.92)-.52;for(let i=0;i<6;i++){const k=(i-2.5)/2.5;let best=9;for(let t=0;t<=1;t+=.05){const px=k*(.34+.75*t)+.10*Math.sin(t*6+i*1.7)*t,py=.10-1.05*t+.42*Math.abs(k)*t*t;const r=.135*(1-t*.78);best=Math.min(best,Math.hypot(x-px,y-py)-r);}d=Math.min(d,best);}const e=Math.min(Math.hypot(Math.abs(x)-.17,(y-.24)*1.3)-.075);return Math.max(d,-e)*s;}
export const GEAR={
  striker:{base:[.46,.012,.022],side:[.012,.012,.014],trim:[.80,.80,.78],band:[.014,.014,.016],word:'VIPER',ink:[.82,.82,.80],glove:[.020,.020,.022],strap:[.40,.012,.020]},
  wrestler:{base:[.010,.055,.42],side:[.60,.40,.055],trim:[.80,.80,.78],band:[.60,.40,.055],word:'ANVIL',ink:[.008,.030,.22],glove:[.020,.020,.022],strap:[.010,.055,.42]},
  bjj:{base:[.010,.19,.060],side:[.012,.014,.013],trim:[.80,.80,.78],band:[.012,.014,.013],word:'OCTOPUS',ink:[.82,.82,.80],glove:[.020,.020,.022],strap:[.010,.19,.060]}};
export function makeShorts(who,F){const G=GEAR[who],c=CUTS[who];
  const height=(x,y,z)=>{const n=(vn(x*26,y*13+3,z*26)-.5)*.0030+(vn(x*70+9,y*38,z*70)-.5)*.0007;let h=c.tight?n*.22:n*.55;if(y>c.top-.045)h=.00022*Math.sin((c.top-y)*2*Math.PI/.0042);h+=(vn(x*1400,y*1400,z*1400)-.5)*.00005;
    const st=Math.abs(y-(c.hem+.016))-.0009;h-=.0004*ink(st,.0006);const s2=Math.abs(y-(c.top-.0465))-.0011;h-=.0005*ink(s2,.0006);if(Math.abs(x)<.03&&y<c.top-.05)h-=.0004*ink(Math.abs(x)-.0008,.0006);return h;};
  const color=(x,y,z)=>{const s=x>=0?1:-1,ax=Math.abs(x);const [cx,cz]=legAxis(Math.min(y,.9));const fd=(vn(x*14,y*14,z*14)-.5)*.10+(vn(x*620,y*620,z*620)-.5)*.10;let col=G.base.slice(),ro=.78;
    const th=Math.atan2(z-cz,ax-cx);                                                         // 0 = outside, + = front
    const inTop=y>c.top-.0455;const t=clamp((c.top-y)/(c.top-c.hem),0,1);const outside=ax>cx-.01||y>.90;
    const u=.128*th; // metres round the leg from the outer side
    if(who==='striker'){const w=.050+.030*t*t;const d=outside?Math.max(-.2,Math.abs(u-.004)-w):1;const cut=Math.max(d,-(y-(c.top-.20))*0-1);col=mix(col,G.side,ink(cut));col=mix(col,G.trim,ink(Math.abs(d-.0045)-.0022));
      const e=y-c.hem;col=mix(col,G.trim,ink(Math.abs(e-.0045)-.0045));
      if(outside&&s>0){col=mix(col,G.trim,ink(viperMark(-(u-.004),y-.795,.040)));}
      if(outside&&s<0){const tx=text('VIPER',(y-.800)*-1,(u-.004),.030,.105,.0);col=mix(col,G.trim,ink(tx));}
    }else if(who==='wrestler'){const d=outside?Math.abs(u-.002)-.0150:1;col=mix(col,G.side,ink(d));col=mix(col,G.trim,ink(Math.abs(d-.0050)-.0016));const e=y-c.hem;col=mix(col,G.side,ink(e-.012));col=mix(col,G.trim,ink(Math.abs(e-.0145)-.0014));ro=.66;
      if(s>0&&z>0&&y<.93){const uu=(Math.atan2(ax-cx,z-cz))*.098;col=mix(col,G.side,ink(anvilMark(uu,y-.812,.034)));}
    }else{const e=y-c.hem;const wave=.052+.018*Math.sin(th*2.2+s)+.010*Math.sin(th*5.1+1+s);const d=e-wave;col=mix(col,G.side,ink(d));col=mix(col,G.trim,ink(Math.abs(d-.0055)-.0022));col=mix(col,[.020,.30,.10],ink(Math.abs(d-.0165)-.0016));
      const w=.017;const sd=outside&&y<c.top-.045?Math.abs(u-.002)-w:1;col=mix(col,G.side,ink(Math.max(sd,-(d-.030))));col=mix(col,G.trim,ink(Math.max(Math.abs(sd-.0035)-.0014,-(d-.030))));
      if(s<0&&z>0&&y<.93){const uu=(Math.atan2(ax-cx,z-cz))*.098;col=mix(col,G.trim,ink(octoMark(uu,y-.800,.040)));}}
    if(y>c.top-.0465){col=G.band.slice();ro=.70;const a=Math.atan2(x,z+.030)*.134;if(z>.0){const d=text(G.word,a,y-(c.top-.0215),.0205,.105,.18);col=mix(col,G.ink,ink(d));}else{const b=Math.atan2(-x,-z-.030)*.140;const d=text(G.word,b,y-(c.top-.0215),.0185,.105,.18);col=mix(col,G.ink,ink(d));}const e=Math.min(Math.abs(y-(c.top-.0030)),Math.abs(y-(c.top-.0420)))-.0011;col=mix(col,who==='wrestler'?G.ink:G.base,ink(e));}
    col=col.map(v=>clamp(v*(1+fd),0,1));return [col[0],col[1],col[2],ro+(vn(x*50,y*50,z*50)-.5)*.10,0];};
  return {height,color};}
export function makeGlove(who,F,pose){const G=GEAR[who];const fr=frames(pose);
  const height=(x,y,z)=>{const g=vn(x*900,y*900,z*900),g2=vn(x*420,y*420,z*420);let h=(g-.5)*.00010+(g2-.5)*.00016;const X=(x-HJ[0])*1000,Z=(z-HJ[2])*1000;if(X<-39.5&&X>-47)h+=0;for(const s of [-34.8,-8.2])h-=.00030*ink(Math.abs(X-s)-.35,.3)*(Math.abs(((Z*.35)%1+1)%1-.5)<.33?1:0);return h;};
  const color=(x,y,z,nx,ny,nz)=>{const X=(x-HJ[0])*1000,Y=(y-HJ[1])*1000,Z=(z-HJ[2])*1000;let c=G.glove.slice(),ro=.46+(vn(x*160,y*160,z*160)-.5)*.16;if(X<-40.5&&X<-39.8)return tape(x,y,z);
    const strap=X>-37.6&&X<-5.4;if(strap){c=G.strap.slice();ro=.62;const tab=Y>21.8&&Math.abs(X+21.5)<14&&Math.abs(Z+8)<21;if(tab){c=G.glove.slice();ro=.50;}}
    if(X<-38){c=G.glove.slice();ro=.70;}
    // emblem on the back of the hand: three chevrons in an octagon
    if(ny>.35&&X>62&&X<96){const u=(X-79),v=(Z-3);const a=Math.abs(u),b=Math.abs(v);const oc=Math.max(a,b,(a+b)*.7071)-10.2;const w=v+0;let d=Math.abs(oc)-.75;for(const k of [-4.6,0,4.6]){const q=u-k-(5.2-Math.abs(w))*.62;d=Math.min(d,Math.max(Math.abs(q)-.95,Math.abs(w)-5.0));}c=mix(c,[.80,.80,.78],ink(d,.28));}
    if(ny>.2&&X>-34&&X<-9&&Math.abs(Z+8)<20&&Y>21.8){const u=X+21.5,v=Z+8;let d=Math.max(Math.abs(u),Math.abs(v)-5)-9.0;d=Math.abs(d)-.55;for(const k of [-6,0,6])d=Math.min(d,Math.max(Math.abs(v-k)-1.1,Math.abs(u)-4.2+Math.abs(k)*.25));c=mix(c,[.80,.80,.78],ink(d,.28));}
    const e=(vn(x*1900,y*1900,z*1900)-.5)*.10;return [clamp(c[0]*(1+e),0,1),clamp(c[1]*(1+e),0,1),clamp(c[2]*(1+e),0,1),ro,0];};
  const tape=(x,y,z)=>{const n=(vn(x*700,y*700,z*700)-.5)*.10+(vn(x*90,y*90,z*90)-.5)*.10;return [.62*(1+n),.60*(1+n),.56*(1+n),.9,0];};
  return {height,color};}
export function makeTape(){return {height:(x,y,z)=>(vn(x*1500,y*1500,z*1500)-.5)*.00010,color:(x,y,z)=>{const n=(vn(x*700,y*700,z*700)-.5)*.12+(vn(x*90,y*90,z*90)-.5)*.14;return [.60*(1+n),.58*(1+n),.54*(1+n),.92,0];}};}
export function makeHand(who,F,pose){const A=LOOK[who],P=frames(pose);const T=P.thumb;
  const jd=(x,y,z)=>{let b=1,wh=null;for(const k of [...FN,'thumb'])for(const i of [1,2]){const p=P[k][i];const d=Math.hypot(x-p[0],y-p[1],z-p[2]);if(d<b){b=d;wh=[k,i];}}return [b,wh];};
  const nail=(x,y,z)=>{const d=[T[3][0]-T[2][0],T[3][1]-T[2][1],T[3][2]-T[2][2]];const l=Math.hypot(...d);const u=d.map(v=>v/l);const up=pose==='fist'?[.35,-.85,.35]:[.2,.55,.8];const q=up[0]*u[0]+up[1]*u[1]+up[2]*u[2];let n=up.map((v,i)=>v-u[i]*q);const ln=Math.hypot(...n);n=n.map(v=>v/ln);const s=[u[1]*n[2]-u[2]*n[1],u[2]*n[0]-u[0]*n[2],u[0]*n[1]-u[1]*n[0]];const c=[0,1,2].map(i=>T[2][i]+(T[3][i]-T[2][i])*.72);const v=[x-c[0],y-c[1],z-c[2]];const a=v[0]*s[0]+v[1]*s[1]+v[2]*s[2],b=v[0]*u[0]+v[1]*u[1]+v[2]*u[2],h=v[0]*n[0]+v[1]*n[1]+v[2]*n[2];return h>.004?Math.max(Math.pow(Math.abs(a/.0066),3)+Math.pow(Math.abs(b/.0082),3)):9;};
  const height=(x,y,z)=>{const [d,w]=jd(x,y,z);let h=(vn(x*420,y*420,z*420)-.5)*.00012;if(d<.016){const k=1-d/.016;h-=.00045*k*Math.pow(Math.abs(Math.sin((x*.8+y*.75+(vn(x*200,y*200,z*200)-.5)*.004)*1350)),5);}const q=nail(x,y,z);if(q<1.6)h+=.0003*sstep(1.25,.9,q)-.0003*Math.exp(-Math.pow((q-1.2)/.18,2));return h;};
  const color=(x,y,z,nx,ny,nz)=>{let c=A.skin.slice(),ro=.55;const m=(vn(x*60,y*60,z*60)-.5)*.16+(vn(x*330,y*330,z*330)-.5)*.07;c=c.map(v=>v*(1+m));const [d]=jd(x,y,z);const k=sstep(.017,.004,d);c=[c[0]*(1-.10*k),c[1]*(1-.24*k),c[2]*(1-.26*k)];const palm=pose==='fist'?sstep(.52,.95,-nx)*sstep(-.02,-.05,y-HJ[1])*0:sstep(-.2,-.7,ny)*sstep(.015,.03,x-HJ[0]);c=mix(c,A.palm,palm*.75);const q=nail(x,y,z);c=mix(c,A.nail,sstep(1.15,.9,q)*.8);if(q<1)ro=.36;return [clamp(c[0],0,1),clamp(c[1],0,1),clamp(c[2],0,1),ro,0];};
  return {height,color};}
