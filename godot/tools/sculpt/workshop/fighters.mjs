import {Sculpt,add,mul,sub,norm} from './sdf.mjs';import {loadBase} from './base.mjs';import * as B from './body.mjs';
let J=null;export function joints(){if(!J){J={};for(const j of loadBase().joints)J[j.name]=j.pos;}return J;}
export function fingers(){const j=joints();const o={};const R={index:0.0092,middle:0.0095,ring:0.0089,pinky:0.0078,thumb:0.0112};for(const k of ['index','middle','ring','pinky','thumb']){const p=[1,2,3].map(i=>j[`${k}_0${i}_l`]);const leaf=j[`${k}_04_leaf_l`]||add(p[2],mul(norm(sub(p[2],p[1])),0.022));o[k]={p:[...p,leaf],r:R[k]};}return o;}
export const SPEC={
  striker:{def:1.05,arm:0.97,delt:0.98,chest:0.95,waist:0.98,thigh:0.98,calf:0.98,trap:1.08,neck:1.01,abs:1.1},
  wrestler:{def:0.8,arm:1.08,fore:1.08,delt:1.06,chest:1.06,back:1.08,waist:1.08,belly:0.25,thigh:1.07,calf:1.05,trap:1.32,neck:1.18,glute:1.05,rib:1.04},
  bjj:{def:1.1,arm:0.93,fore:0.98,delt:0.93,chest:0.88,back:0.98,waist:0.95,thigh:0.94,calf:0.94,trap:1.02,neck:0.97,abs:1.15},
};
export function params(spec){return {...B.DEF,...(typeof spec==='string'?SPEC[spec]:spec),fingers:fingers()};}
export function build(spec){if(spec.head)return buildHead(spec.head);if(spec.full)return buildFull(spec.full);const P=params(spec);const S=new Sculpt();B.torso(S,P);B.neck(S,P);B.leg(S,P);B.arm(S,P);B.foot(S,P);B.hand(S,P);
  S.side=0;S.ell([0,1.70,-0.005],[0.076,0.108,0.098],{k:0.02}); // head placeholder
  return {ops:S.ops,P};}
// the whole fighter: body first, then the head on top of it
export function buildFull(who){const P=params(who),H={...HDEF,...HEADS[who]};const S=new Sculpt();B.torso(S,P);B.neck(S,P);B.leg(S,P);B.arm(S,P);B.foot(S,P);B.hand(S,P);const h=new Sculpt();head(h,H);const hw=wrap(h.ops,headWarp(H),0.012);hw[0].k=0.028;return {ops:[...S.ops,...hw],P,H};}
// where the skin softening applies: full on the trunk and limbs, little on face, hands and feet
export function skinWt(x,y,z){const a=Math.abs(x);let w=1;if(y>1.545)w=Math.max(0.045,1-(y-1.545)/0.040);if(a>0.68&&y>1.3)w=Math.min(w,Math.max(0.10,1-(a-0.68)/0.03));if(y<0.13)w=Math.min(w,Math.max(0.10,1-(0.13-y)/0.04));return w;}
import {head,HDEF,headWarp} from './head.mjs';
export const HEADS={
  striker:{jaw:0.96,chin:0.98,brow:0.95,cheek:1.06,noseW:0.90,noseHump:0.0008,lips:1.0,gaunt:0.35,eyeOpen:0.94,wide:0.985,faceLong:0.01},
  wrestler:{jaw:1.10,chin:1.12,brow:1.18,cheek:1.0,noseW:1.14,noseHump:0.0022,noseBend:0.0022,noseZ:-0.002,lips:0.86,ear:'cauliflower',eyeOpen:0.86,wide:1.045,jawWide:1.05,lidHeavy:0.0006},
  bjj:{jaw:0.94,chin:0.94,brow:0.96,cheek:1.05,noseW:1.18,noseZ:0.0005,lips:1.22,mouthW:1.04,gaunt:0.25,eyeOpen:0.92,wide:0.98,faceLong:0.025},
};
export const LOOK={
  striker:{skin:[.40,.205,.125],lip:[.33,.115,.095],hair:[.012,.008,.006],shadow:[.17,.095,.07],scalp:[.05,.034,.028],scalpAmt:.9,stubble:.42,browArch:1,browThick:1,iris:[.075,.035,.015],H:{...HDEF,...HEADS.striker}},
  wrestler:{skin:[.53,.305,.215],lip:[.42,.18,.16],hair:[.075,.036,.018],shadow:[.26,.15,.10],scalp:[.20,.125,.085],scalpAmt:.8,stubble:.75,recede:.012,browArch:.6,browThick:1.15,iris:[.10,.17,.24],H:{...HDEF,...HEADS.wrestler}},
  bjj:{skin:[.20,.095,.055],lip:[.17,.062,.052],hair:[.007,.005,.004],shadow:[.07,.038,.026],scalp:[.022,.015,.012],scalpAmt:.92,stubble:.35,browArch:1.1,browThick:.95,iris:[.05,.022,.010],H:{...HDEF,...HEADS.bjj}},
};
const wrap=(ops,W,m)=>ops.map(o=>({...o,f:((f)=>(x,y,z)=>{const p=W(x,y,z);return f(p[0],p[1],p[2]);})(o.f),bb:[o.bb[0]-m,o.bb[1]-m,o.bb[2]-m,o.bb[3]+m,o.bb[4]+m,o.bb[5]+m]}));
export function buildHead(who){const P=params(who),H={...HDEF,...HEADS[who]};const S=new Sculpt();head(S,H);const T=new Sculpt();B.neck(T,P);B.torso(T,P);const ops=[...wrap(S.ops,headWarp(H),0.012),...T.ops.map((o,i)=>i===0?{...o,k:0.03}:o)];return {ops,H};}
// surface details per fighter
Object.assign(LOOK.striker,{veins:.95,age:.7,nip:[.215,.085,.062],palm:[.50,.29,.20],nail:[.50,.27,.20],ink:[.020,.022,.026],stubble:.55,beardStyle:'full',beardLen:0,hairLen:(ax,y,z)=>1,scalpAmt:.92,scar:[[[.036,1.7150,.079],[.0405,1.7055,.077],.0008]]});
Object.assign(LOOK.wrestler,{veins:.55,age:1.35,nip:[.36,.155,.12],palm:[.62,.38,.30],nail:[.60,.38,.31],ink:[.026,.030,.036],stubble:.85,beardStyle:'full',beardLen:1,bodyHair:.62,freck:.55,hairLen:(ax,y,z)=>1,scalpAmt:.80,scar:[[[-.040,1.7160,.076],[-.046,1.7040,.072],.0009],[[.052,1.676,.066],[.046,1.669,.072],.0007]]});
Object.assign(LOOK.bjj,{veins:1.0,age:.8,nip:[.085,.034,.024],palm:[.42,.235,.165],nail:[.42,.235,.17],ink:[.0075,.008,.010],stubble:.70,beardStyle:'goatee',beardLen:.55,hairLen:(ax,y,z)=>1,scalpAmt:.95});
import {sstep} from './sdf.mjs';
// colour between the hair roots and how well the hair covers the scalp (fades stay lighter)
Object.assign(LOOK.striker,{stubble:.80,root:[.020,.013,.010],cover:(ax,y,z)=>.45+.52*sstep(1.672,1.725,y)});
Object.assign(LOOK.wrestler,{hair:[.058,.032,.019],scalp:[.17,.11,.078],root:[.060,.035,.022],cover:(ax,y,z)=>.84+.12*sstep(1.68,1.74,y)});
Object.assign(LOOK.bjj,{root:[.0095,.0066,.0052],cover:(ax,y,z)=>.62+.36*sstep(1.68,1.73,y)});
for(const k in LOOK)LOOK[k].fing=fingers();
