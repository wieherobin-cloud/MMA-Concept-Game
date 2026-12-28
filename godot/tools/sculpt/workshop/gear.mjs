// Own hands (fist / grip) and open-finger MMA gloves, sculpted in the rest frame of the left hand bone.
import {Sculpt,add,sub,norm,cross,mul,lerp3} from './sdf.mjs';
export const HJ=[0.7065,1.4555,-0.0654];
export const V=(x,y,z)=>[HJ[0]+x/1000,HJ[1]+y/1000,HJ[2]+z/1000];
const X=[1,0,0],Y=[0,1,0],Z=[0,0,1];
// joint positions in mm from the wrist: +x along the hand, +y back of the hand, +z thumb side
export const POSE={
  fist:{index:[[117,-7,38],[125,-40,36.5],[97.5,-47,35],[81,-27,34]],middle:[[116,-4,14],[125,-42,13],[95.5,-50,12.5],[76,-28,12]],ring:[[110,-5,-10.5],[118,-41,-10.5],[89.5,-48,-9.8],[70.5,-27,-9]],pinky:[[99,-7,-33],[106,-38,-32.5],[79.5,-45,-31],[63,-28,-30]],
    thumb:[[33.8,-26,40],[67,-41.5,51],[97,-58,45.5],[112,-65.5,18]]},
  grip:{index:[[117,-7,40],[146,-21,42],[165,-41,41],[176,-62,39]],middle:[[115,-4,15],[149,-20,15.5],[170,-41,15],[181,-66,14]],ring:[[109,-5,-11.5],[141,-22,-12],[160,-42,-12],[170,-67,-12]],pinky:[[98.5,-7,-34],[125,-23,-37],[142,-42,-38],[150,-61,-38]],
    thumb:[[33.8,-27.5,41],[60,-46,62],[89,-62,72],[112,-78,73]]}};
const R={index:[.0114,.0104,.0094],middle:[.0117,.0107,.0097],ring:[.0111,.0101,.0092],pinky:[.0098,.0089,.0082],thumb:[.0128,.0116,.0110]};
export const FN=['index','middle','ring','pinky'];
export function frames(pose){const P=POSE[pose];const o={};for(const k in P)o[k]=P[k].map(p=>V(...p));return o;}
export function hand(S,pose){const F=frames(pose);const fist=pose==='fist';
  S.loft(V(-34,-3,0.5),V(116,-6.5,1),Y,{w:[.0275,.0278,.0310,.0375,.0425,.0450,.0440],np:[.0195,.0180,.0165,.0155,.0140,.0128,.0120],nm:[.0195,.0190,.0190,.0190,.0185,.0165,.0130],cap:.010,k:.012,p:2.4});
  S.ell(V(47,-22,35),[.030,.0165,.0175],{rot:[0,14,-18],k:.014});S.ell(V(46,-21,-29),[.032,.0140,.0145],{k:.014});
  S.ell(V(8,5.5,-24),[.010,.0085,.0085],{k:.010});
  for(const k of FN){const p=F[k],r=R[k];
    S.ell(add(p[0],mul(X,-.002)),[.0125,r[0]*1.10,r[0]*1.02],{k:.008});
    for(let i=0;i<3;i++){const a=p[i],b=p[i+1];const r0=r[Math.max(0,i-0)],r1=r[Math.min(2,i+1)];const back=norm(cross(Z,sub(b,a)));const e=i===2?lerp3(a,b,.72):b;
      S.loft(a,e,back,{w:[r0*1.03,r0*1.02,r0*1.01,r1*1.02],np:[r0*1.02,r0*.94,r0*.93,r1*1.0],nm:[r0*1.0,r0*1.06,r0*1.05,r1*1.0],cap:i===2?r[2]*.98:r1*.75,ca:r0*.8,k:i?.0032:.006});}
    // knuckle caps of the bent joints
    if(fist){const b1=norm(add(norm(sub(p[1],p[0])),norm(sub(p[1],p[2]))));S.ell(add(p[1],mul(b1,r[1]*.24)),[r[1]*.88,r[1]*.88,r[1]*.97],{k:.006});const b2=norm(add(norm(sub(p[2],p[1])),norm(sub(p[2],p[3]))));S.ell(add(p[2],mul(b2,r[2]*.18)),[r[2]*.90,r[2]*.90,r[2]*.96],{k:.006});}}
  // web between thumb and index finger
  S.ell(V(fist?82:74,fist?-27:-24,fist?43:46),fist?[.026,.0150,.0110]:[.024,.0130,.0120],{rot:[0,18,-24],k:.014});
  // valleys between the knuckles
  for(const [a,b] of [['index','middle'],['middle','ring'],['ring','pinky']]){const m=lerp3(F[a][0],F[b][0],.5);S.groove([add(m,[-.030,.0120,0]),add(m,[-.010,.0120,0]),add(m,[.010,.004,0])],[.0055,.0055,.0050],[.0002,.0022,.0030]);}
  // thumb with nail
  {const p=F.thumb,r=R.thumb;const up=fist?[.35,-.85,.35]:[.2,.55,.8];for(let i=0;i<3;i++){const e=i===2?lerp3(p[2],p[3],.66):p[i+1];S.loft(p[i],e,up,{w:i===2?[r[1]*1.02,r[2]*.98,r[2]*1.10,r[2]*1.02]:[r[i]*1.10,r[i]*.98,r[i+1]*1.02],h:i===2?[r[1]*1.0,r[2]*.95,r[2]*.90,r[2]*.80]:[r[i]*1.05,r[i]*.99,r[i+1]*1.0],cap:i===2?r[2]*.95:r[i+1]*.7,k:i?.004:.013});}
    const d=norm(sub(p[3],p[2]));const c=lerp3(p[2],p[3],.70);const s=norm(cross(d,up)),n=norm(cross(s,d));S.ell(add(c,mul(n,r[2]*.73)),[.0076,.0021,.0092],{ax:[s,n,d],k:.0014});}
}
export function glove(S,pose){const F=frames(pose);const fist=pose==='fist';hand(S,pose);
  S.fn(()=>-.0021,[-9,-9,-9,9,9,9]);                                                    // leather lies over the skin
  // padding: back of the hand, knuckle roll, one pad per finger
  S.loft(V(26,9,1),V(110,8.5,1.5),Y,{w:[.0290,.0345,.0410,.0455,.0475],h:[.0070,.0098,.0118,.0135,.0145],cap:.010,k:.006,p:3});
  const kn=FN.map(k=>add(F[k][0],[.0035,.0120,0]));S.tube([add(kn[0],[-.002,-.002,.0045]),kn[1],kn[2],add(kn[3],[-.002,-.002,-.0035])],[.0138,.0148,.0145,.0126],{k:.010});
  for(const k of FN){const p=F[k];const d=norm(sub(p[1],p[0]));const b=norm(cross(d,Z)).map(v=>-v);const bk=b[0]>0||!fist?b:mul(b,-1);const n=fist?norm([1,.18,0]):norm([-d[1],d[0],0]);const L=Math.hypot(...sub(p[1],p[0]));
    S.loft(add(p[0],mul(n,.0095)),add(p[0],add(mul(d,L*.90),mul(n,.0118))),n,{w:[.0118,.0126,.0126,.0120,.0106].map(v=>v*(k==='pinky'?.90:1)),h:[.0112,.0130,.0132,.0118,.0080],cap:.0055,k:.0036,p:3});}
  // seams in the padding
  const top=(x,dz=0)=>[V(x-3,40,52+dz),V(x,40,20),V(x,40,-14),V(x-5,40,-50)];
  for(const [x,w,d] of [[96,.0026,.0030],[62,.0024,.0026]])S.fn((()=>{return (a,b,c)=>{const X0=(a-HJ[0])*1000,Y0=(b-HJ[1])*1000,Z0=(c-HJ[2])*1000;if(Y0<4)return 0;const q=(X0-x+.0022*(Z0-4)*(Z0-4)*(x>80?1:.6))/(w*1000);return q*q>9?0:d*Math.exp(-q*q);};})(),[HJ[0]+(x-16)/1000,HJ[1]+.004,HJ[2]-.062,HJ[0]+(x+9)/1000,HJ[1]+.040,HJ[2]+.064]);
  // finger openings
  for(const k of FN){const p=F[k];const d=norm(sub(p[1],p[0]));const L=Math.hypot(...sub(p[1],p[0]));const c=add(p[0],mul(d,L*.98+.030));const ax=[d,norm(cross(Z,d)),Z];S.box(add(c,[0,0,0]),[.0305,.034,.0168],{ax,r:.002,t:'s',k:.0016});}
  if(fist)S.box(V(97,-66.5,-2),[.044,.0320,.0560],{r:.003,t:'s',k:.0016});
  else S.box(V(60,-38,-3),[.0270,.0185,.0270],{r:.010,t:'s',k:.0030});
  {const p=F.thumb;const d=norm(sub(p[2],p[1]));const c=add(lerp3(p[1],p[2],.40),mul(d,.040));const s=norm(cross(d,[.2,.6,.8])),n=norm(cross(s,d));S.box(c,[.022,.022,.040],{ax:[s,n,d],r:.002,t:'s',k:.0012});}
  // thumb sleeve
  {const p=F.thumb,r=R.thumb;const e=lerp3(p[1],p[2],.46);S.loft(p[0],p[1],[.2,.6,.8],{w:[.0150,.0150,.0148],h:[.0145,.0145,.0142],cap:.008,k:.008});S.loft(p[1],e,[.2,.6,.8],{w:[.0148,.0140,.0142],h:[.0142,.0134,.0136],cap:.0022,ca:.010,k:.004});}
  // cuff, strap and tab
  S.loft(V(-46,-1.5,.5),V(24,-2.5,.5),Y,{w:[.0325,.0318,.0322,.0350],np:[.0245,.0242,.0245,.0250],nm:[.0240,.0238,.0250,.0262],cap:.0026,cb:.012,k:.004,p:2.3});
  S.loft(V(-37,-1.5,.5),V(-6,-1.8,.5),Y,{w:.0352,np:.0275,nm:.0270,cap:.0022,k:.0008,p:2.3});
  S.box(V(-21.5,24.5,-8),[.0135,.0050,.0200],{r:.0028,k:.0010});
}
export function build(spec){const S=new Sculpt();S.side=0;if(spec.hand)hand(S,spec.hand);else if(spec.glove)glove(S,spec.glove);else if(spec.tape){S.loft(V(-66,-2,.3),V(-40,-2,.3),Y,{w:.0302,np:.0222,nm:.0222,cap:.0016,k:0,p:2.2});for(const x of [-60,-53.5,-47])S.fn((a,b,c)=>{const q=((a-HJ[0])*1000-x-(c-HJ[2])*40)/1.0;return q*q>9?0:.0006*Math.exp(-q*q);},[HJ[0]-.08,HJ[1]-.04,HJ[2]-.05,HJ[0]-.03,HJ[1]+.04,HJ[2]+.05]);}
  return {ops:S.ops};}
