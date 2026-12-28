// Own head sculpt. All sizes in metres, model space (chin ~1.577, top ~1.81, nose tip ~+z .112).
import {add,mul,sub,norm,cross,sstep,clamp} from './sdf.mjs';
const Z=[0,0,1],Y=[0,1,0],X=[1,0,0];
export const HDEF={jaw:1,chin:1,chinZ:0,brow:1,cheek:1,noseW:1,noseZ:0,noseHump:0,noseBend:0,noseL:0,lips:1,mouthW:1,ear:'normal',earOut:1,gaunt:0,eyeOpen:1,eyeTilt:0,cran:1,cleft:0,lidHeavy:0,
  wide:1,jawWide:1,faceLong:0};
export const EYE={c:[0.0318,1.6925,0.0690],r:0.0122};
export function eyeAngles(x,y,z,H){ // angles of a point around the (left) eye centre
  const dx=x-EYE.c[0],dy=y-EYE.c[1],dz=z-EYE.c[2];const r=Math.hypot(dx,dy,dz);return [Math.atan2(dx,Math.max(1e-6,dz)),Math.asin(clamp(dy/(r||1),-1,1)),r];}
export const EA=[-1.00,1.10];
export function lidEdges(a,H){ // almond opening between the inner and outer corner EA (radians on the eyeball)
  const t=clamp((a-EA[0])/(EA[1]-EA[0]),0,1);const tilt=(t-0.5)*(0.10+H.eyeTilt);
  const up=Math.pow(Math.max(0,Math.sin(Math.PI*Math.pow(t,0.86))),0.72)*0.315*H.eyeOpen,lo=Math.pow(Math.max(0,Math.sin(Math.PI*Math.pow(t,1.15))),0.80)*0.375;
  return [up+tilt-0.02,-lo+tilt-0.02,t];}
export function head(S,H){
  S.side=0;
  // skull
  S.ell([0,1.7225,-0.0110],[0.0735*H.cran,0.0875,0.0955],{k:0.0});
  S.ell([0,1.7300,-0.0330],[0.0765*H.cran,0.0760,0.0730],{k:0.03});
  S.ell([0,1.6720,-0.0500],[0.0590,0.0560,0.0500],{k:0.03});
  S.ell([0,1.7470,0.0300],[0.0590,0.0480,0.0545],{k:0.03});
  // face block
  S.loft([0,1.705,0.022],[0,1.590,0.036],Z,{w:[0.0630,0.0600,0.0520*H.jaw,0.0410*H.jaw,0.0260],np:[0.0590,0.0560,0.0520,0.0470,0.0400],nm:[0.05,0.05,0.045,0.04,0.03],cap:0.012,p:2.3,k:0.02});
  S.ell([0,1.6060,0.0180],[0.0400*H.jaw,0.0240,0.0470],{k:0.03});
  S.ell([0,1.6370,0.0725],[0.0290,0.0190,0.0205],{k:0.016});
  S.side=1;
  // jaw bone, chewing muscle, chin
  S.tube([[0.0535*H.jaw,1.660,-0.004],[0.0500*H.jaw,1.6170,0.004],[0.0390*H.jaw,1.5965,0.038],[0.0195,1.5875,0.0655],[0,1.5865,0.0720]],[0.0090,0.0100*H.jaw,0.0100,0.0106,0.0115],{k:0.020});
  S.loft([0.0530*H.jaw,1.674,0.028],[0.0480*H.jaw,1.6130,0.010],[1,0,0.30],{w:[0.014,0.0200,0.0200,0.014],h:[0.006,0.0095*H.jaw,0.0110*H.jaw,0.006],cap:0.014,k:0.018});
  S.side=0;
  S.ell([0,1.5930,0.0755+H.chinZ],[0.0205*H.chin,0.0150*H.chin,0.0145*H.chin],{k:0.012});
  S.side=1;
  S.ell([0.0115*H.chin,1.5905,0.0750+H.chinZ],[0.0110,0.0115,0.0115],{k:0.010});
  // cheek flesh + cheek bones
  S.ell([0.0360,1.6420,0.0500],[0.0225,0.0300,0.0225],{k:0.020});
  S.ell([0.0465,1.6735,0.0525],[0.0195,0.0125*H.cheek,0.0165*H.cheek],{rot:[0,28,-14],k:0.018});
  S.tube([[0.0480,1.6760,0.0520],[0.0590,1.6815,0.0300],[0.0625,1.6790,0.0000]],[0.0078*H.cheek,0.0070,0.0060],{k:0.026});
  S.ell([0.0520,1.6500,0.0290],[0.0150,0.0250,0.0250],{k:0.020});
  if(H.gaunt)S.dent([0.0490,1.6420,0.0500],[0.0150,0.0170,0.0160],0.0045*H.gaunt);
  S.dent([0.0720,1.7140,0.0360],[0.0190,0.0280,0.0280],0.0026);
  // brow ridge
  S.tube([[0.0030,1.7110,0.0820],[0.0200,1.7135,0.0835],[0.0380,1.7140,0.0760],[0.0530,1.7055,0.0580]],[0.0075,0.0088*H.brow,0.0082*H.brow,0.0065],{k:0.012});
  S.side=0;S.ell([0,1.7110,0.0800],[0.0130,0.0085,0.0095*H.brow],{k:0.010});S.side=1;
  // eye sockets
  S.ell([0.0315,1.6935,0.0885],[0.0185,0.0115,0.0165],{t:'s',k:0.014,rot:[0,16,-4]});
  // --- nose ---
  S.side=0;
  const nb=H.noseBend,nz=H.noseZ,nl=H.noseL;
  S.tube([[0,1.7040,0.0785],[nb*.3,1.6920,0.0820+nz*.3+H.noseHump*.4],[nb,1.6790,0.0895+nz*.7+H.noseHump],[nb*.4,1.6660+nl*.6,0.0985+nz]],[0.0074,0.0062,0.0066*H.noseW,0.0076*H.noseW],{k:0.010});
  S.side=1;
  S.ell([0.0085*H.noseW,1.6700,0.0795],[0.0098*H.noseW,0.0190,0.0140],{rot:[-18,0,12],k:0.012});
  S.side=0;
  S.ell([0,1.6605+nl,0.1015+nz],[0.0100*H.noseW,0.0090,0.0102],{k:0.006});
  S.side=1;
  S.ell([0.0048*H.noseW,1.6590+nl,0.1020+nz],[0.0066*H.noseW,0.0070,0.0078],{k:0.004});
  S.ell([0.0122*H.noseW,1.6563+nl*.7,0.0925+nz*.5],[0.0068*H.noseW,0.0072,0.0104],{rot:[-8,20,0],k:0.0070});
  S.ell([0.0068*H.noseW,1.6490+nl*.8,0.0950+nz*.6],[0.0036*H.noseW,0.0046,0.0064],{t:'s',k:0.0022,rot:[-24,16,0]});
  S.groove([[0.0178*H.noseW,1.6655+nl*.6,0.0905],[0.0208*H.noseW,1.6575+nl*.6,0.0865],[0.0188*H.noseW,1.6490+nl*.6,0.0850]],[0.0028,0.0028,0.0026],[0.0003,0.0013,0.0011]);
  // --- mouth ---
  const L=H.lips,w=H.mouthW;S.side=1;
  S.tube([[0.0262*w,1.6233,0.0785],[0.0150*w,1.6275,0.0890],[0.0058,1.6300,0.0930],[0,1.6284,0.0932]],[0.0018,0.0034*L,0.0041*L,0.0038*L],{k:0.0050});
  S.tube([[0.0252*w,1.6228,0.0785],[0.0135*w,1.6184,0.0888],[0,1.6168,0.0918]],[0.0018,0.0042*L,0.0052*L],{k:0.0050});
  S.groove([[0.0275*w,1.6230,0.0800],[0.0140*w,1.6242,0.0925],[0,1.6233,0.0965]],[0.0021,0.0019,0.0019],[0.0026,0.0040,0.0040]);
  S.dent([0.0292*w,1.6226,0.0770],[0.0050,0.0055,0.0060],0.0018);
  S.groove([[0.0200,1.6550,0.0850],[0.0300,1.6400,0.0790],[0.0345,1.6240,0.0720]],[0.0048,0.0052,0.0060],[0.0012,0.0022,0.0008]);
  S.groove([[0.0190,1.6090,0.0850],[0,1.6070,0.0890]],0.0062,[0.0010,0.0032]);
  S.side=0;
  S.groove([[0,1.6460,0.0950],[0,1.6345,0.0965]],0.0034,[0.0010,0.0015]);
  if(H.cleft)S.groove([[0,1.5990,0.0920+H.chinZ],[0,1.5870,0.0890+H.chinZ]],0.0035,[0.0006,0.0022*H.cleft]);
  // --- eyelids: a thin shell around the eyeball with an almond opening ---
  S.side=1;
  const R=EYE.r,c=EYE.c;const bb=[c[0]-0.018,c[1]-0.018,c[2]-0.016,c[0]+0.018,c[1]+0.018,c[2]+0.018];
  S.fn((x,y,z)=>{const [a,b,r]=eyeAngles(x,y,z,H);const [u]=lidEdges(a,H);const heavy=b>u?0.0006+H.lidHeavy:0;return r-(R+0.0017+heavy);},bb,{t:'u',k:0.0055});
  S.fn((x,y,z)=>{const [a,b,r]=eyeAngles(x,y,z,H);const [u,l,t]=lidEdges(a,H);let o=Math.max(b-u,l-b)*R;if(a<EA[0]||a>EA[1])o=Math.max(o,Math.max(EA[0]-a,a-EA[1])*R);return Math.max(o,(R-0.0009)-r,-(z-c[2])+0.001,r-(R+0.0052),0.0150-x);},bb,{t:'s',k:0.0007});
  // lid crease, lower lid bag
  const onEye=(a,b,r)=>[c[0]+Math.sin(a)*Math.cos(b)*r,c[1]+Math.sin(b)*r,c[2]+Math.cos(a)*Math.cos(b)*r];
  const cr=[],bg=[];for(let i=0;i<=8;i++){const a=EA[0]+.06+i/8*(EA[1]-EA[0]-.02);const [u,l]=lidEdges(a,H);cr.push(onEye(a,Math.max(u,0.02)+0.27,R+0.0034));bg.push(onEye(a,Math.min(l,-0.05)-0.42,R+0.0030));}
  S.groove(cr,0.0017,[0.0004,0.0014,0.0016,0.0012],{raw:1});S.groove(bg,0.0026,[0.0009,0.0010,0.0007,0.0002],{raw:1});
  // --- ears ---
  ear(S,H);
}
function ear(S,H){S.side=1;const o=[0.0705,1.6800,-0.0060];const til=0.20;const U=[0,Math.cos(til),-Math.sin(til)],out=0.42*H.earOut;const Bk=[Math.sin(out),-Math.sin(til)*Math.cos(out),-Math.cos(til)*Math.cos(out)];const Nn=norm(cross(U,Bk));const N=Nn[0]<0?mul(Nn,-1):Nn;
  const P=(b,u,n=0)=>add(o,add(add(mul(Bk,b),mul(U,u)),mul(N,n)));const AX=[Bk,U,N];
  const cauli=H.ear==='cauliflower';
  S.ell(P(0.0125,0.0030,0.0008),[0.0145,0.0290,0.0030],{ax:AX,k:0.006});
  S.tube([P(0.0070,0.0030,0.0030),P(0.0010,0.0150,0.0045),P(0.0045,0.0275,0.0035),P(0.0145,0.0315,0.0030),P(0.0245,0.0240,0.0030),P(0.0278,0.0090,0.0030),P(0.0238,-0.0070,0.0028),P(0.0165,-0.0185,0.0020)],[0.0024,0.0029,0.0030,0.0030,0.0030,0.0028,0.0024,0.0022],{k:0.0022});
  S.ell(P(0.0085,-0.0215,0.0018),[0.0080,0.0080,0.0036],{ax:AX,k:0.008});
  if(!cauli){
    S.tube([P(0.0130,0.0215,0.0030),P(0.0190,0.0110,0.0040),P(0.0185,-0.0030,0.0040),P(0.0125,-0.0125,0.0030)],[0.0020,0.0027,0.0028,0.0024],{k:0.0025});
    S.ell(P(0.0098,-0.0010,0.0050),[0.0066,0.0098,0.0052],{ax:AX,t:'s',k:0.0025});
    S.ell(P(0.0145,0.0205,0.0052),[0.0055,0.0045,0.0032],{ax:AX,t:'s',k:0.002});
  }else{
    S.ell(P(0.0165,0.0130,0.0040),[0.0085,0.0110,0.0062],{ax:AX,k:0.004});S.ell(P(0.0195,-0.0010,0.0036),[0.0070,0.0085,0.0052],{ax:AX,k:0.004});S.ell(P(0.0105,0.0220,0.0034),[0.0070,0.0055,0.0046],{ax:AX,k:0.004});
    S.ell(P(0.0088,-0.0020,0.0060),[0.0042,0.0066,0.0046],{ax:AX,t:'s',k:0.003});
  }
  S.ell(P(0.0025,-0.0035,0.0048),[0.0034,0.0058,0.0034],{ax:AX,k:0.003});
}
// proportions: gentle space warp applied to every head shape
export function headWarp(H){const ww=1/H.wide,jw=1/H.jawWide,fl=H.faceLong;return (x,y,z)=>{const j=1-sstep(1.60,1.665,y);const s=ww+(jw-1)*j;return [x*s,y<1.70?1.70+(y-1.70)*(1/(1+fl)):y,z];};}
