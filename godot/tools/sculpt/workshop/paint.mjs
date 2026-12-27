// Skin colouring by position (linear RGB multipliers on the base tone)
import {sstep,clamp} from './sdf.mjs';import {EYE,eyeAngles,lidEdges} from './head.mjs';
export function hash(x,y,z){let h=Math.sin(x*127.1+y*311.7+z*74.7)*43758.5453;return h-Math.floor(h);}
export function noise(x,y,z){const X=Math.floor(x),Y=Math.floor(y),Z=Math.floor(z);x-=X;y-=Y;z-=Z;const u=x*x*(3-2*x),v=y*y*(3-2*y),w=z*z*(3-2*z);const l=(a,b,t)=>a+(b-a)*t;
  return l(l(l(hash(X,Y,Z),hash(X+1,Y,Z),u),l(hash(X,Y+1,Z),hash(X+1,Y+1,Z),u),v),l(l(hash(X,Y,Z+1),hash(X+1,Y,Z+1),u),l(hash(X,Y+1,Z+1),hash(X+1,Y+1,Z+1),u),v),w);}
const mix=(a,b,t)=>[a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t,a[2]+(b[2]-a[2])*t];
const gauss=(x,y,z,c,r)=>{const a=(x-c[0])/r[0],b=(y-c[1])/r[1],d=(z-c[2])/r[2];return Math.exp(-(a*a+b*b+d*d));};
export function facePaint(x,y,z,A){let ax=Math.abs(x);let c=A.skin.slice();
  // blood close to the skin: nose, cheeks, ears, chin
  const red=.55*gauss(ax,y,z,[0.006,1.659,0.105],[.014,.014,.02])+.40*gauss(ax,y,z,[0.042,1.660,0.060],[.022,.020,.03])+.45*gauss(ax,y,z,[0.080,1.683,-0.012],[.02,.036,.026])+.2*gauss(ax,y,z,[0,1.592,.088],[.02,.013,.02]);
  c=mix(c,[c[0]*1.05,c[1]*.72,c[2]*.66],Math.min(1,red)*.55);
  // eye area
  c=mix(c,[c[0]*.72,c[1]*.60,c[2]*.60],.45*gauss(ax,y,z,[0.030,1.6925,.082],[.018,.0115,.03]));
  // lips
  const ml=1.6238+.0004*Math.cos(ax*200);const t=clamp(ax/(.0265*A.H.mouthW),0,1.2);const up=ml+(.0098*Math.pow(Math.max(0,1-t*t),.75)-(ax<.0045?.0014*(1-ax/.0045):0))*A.H.lips,lo=ml-.0112*Math.pow(Math.max(0,1-t*t),.62)*A.H.lips;
  const lip=z>.068?sstep(up+.0007,up-.0007,y)*sstep(lo-.0010,lo+.0010,y)*sstep(1.03,.96,t):0;c=mix(c,A.lip,lip*.8);
  // beard shadow
  const bz=beardMask(ax,y,z);c=mix(c,A.shadow,bz*A.stubble*(1-lip));
  // scalp under the hair + eyebrows
  c=mix(c,A.scalp,hairMask(ax,y,z,A)*A.scalpAmt);
  const e=browMask(ax,y,z,A);c=mix(c,A.hair,e*.93);
  return c;}
export function beardMask(ax,y,z){const jaw=sstep(1.560,1.574,y+.10*Math.max(0,.03-z)*.6);const top=1.6480-.0*ax+ (ax>.03?(ax-.03)*.75:0);const cheek=1-sstep(top-.006,top+.010,y);const moust=ax<.030?(1-sstep(1.6455,1.6485,y)):0;const side=1-sstep(.0,.0075,-(z-.004)+Math.max(0,(1.66-y))*.25);const m=Math.max(cheek,moust)*jaw*side*(z>-.02?1:0);
  const burns=(ax>.058&&z>-.002&&z<.022&&y>1.64&&y<1.70)?sstep(-.002,.004,z)*sstep(.022,.012,z):0;return Math.max(m,burns*.9)*sstep(1.556,1.576,y);}
export function hairLine(ax,z){ // height of the front/side hairline at this place
  if(z>.045)return 1.768-(ax>.030?(ax-.030)*.35:0)+(ax>.022&&ax<.05?.004:0);return 0;}
export function hairMask(ax,y,z,A){const rec=A.recede||0;const front=1.7660+rec*sstep(.012,.036,ax)*sstep(.066,.05,ax);let h=sstep(front-.0025,front+.0035,y-Math.max(0,(ax-.046))*(-1.5)*0);
  // temples: hairline runs down in front of the ear
  const temple=sstep(.031+.004,.031-.004,z-(y-1.700)*.42);const side=temple*sstep(1.672,1.690,y);const nape=sstep(-.012,-.022,z)*sstep(1.606,1.630,y);
  return Math.max(h*(z>.0?1:1),side,nape);}
export function browMask(ax,y,z,A){if(z<.045||ax<.008)return 0;const t=clamp((ax-.0100)/(.0530-.0100),0,1.1);const cy=1.7075+.0098*Math.sin(Math.min(1,t)*1.9)*A.browArch-.0050*t*t;const w=(.0050-.0028*t)*A.browThick;const d=Math.abs(y-cy);const m=sstep(w,w*.35,d)*sstep(0,.08,t)*sstep(1.02,.86,t);const st=noise(ax*900+y*500,y*260-ax*300,3);return clamp(m*(.62+.75*st),0,1);}
