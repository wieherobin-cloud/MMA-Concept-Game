// Fight shorts cut to each fighter: the smoothed body, widened towards the hem, with folds.
import {Sculpt,sstep,clamp,Eval} from './sdf.mjs';import * as B from './body.mjs';import {params} from './fighters.mjs';
export const CUTS={
  striker:{hem:.655,top:1.034,tight:0,flare:.027,slit:.085,sig:.0085},
  wrestler:{hem:.742,top:1.036,tight:1,flare:.0035,slit:0,sig:.0050},
  bjj:{hem:.612,top:1.030,tight:0,flare:.024,slit:.070,sig:.0085}};
export const legAxis=y=>{const t=(0.80-y)/0.70;return [0.108+0.008*t,-0.030-0.050*t];};
export function clearance(c){return (x,y,z)=>{const ax=Math.abs(x);const [cx,cz]=legAxis(Math.min(y,.86));if(c.tight)return .0026+.0010*sstep(.80,.745,y);const t=clamp((.985-y)/(.985-c.hem),0,1);const dx=ax-cx,dz=z-cz,r=Math.hypot(dx,dz)||1;const o=dx/r;const dirn=y<.88?(o>0?1:1+.55*o):1;return .0042+(.0040*sstep(0,.12,t)+c.flare*Math.pow(t,1.15))*dirn;};}
export function build(spec){const who=spec.shorts,c=CUTS[who],P=params(who);const S=new Sculpt();B.torso(S,P);B.leg(S,P);
  // no nipples, navel or deep lines are needed below cloth
  const ops=S.ops.filter(o=>o.bb[1]<1.16&&o.t!=='d');const G=new Sculpt();const cl=clearance(c);G.side=0;G.fn((x,y,z)=>-cl(x,y,z),[-9,-9,-9,9,9,9]);
  // elastic waistband
  G.fn((x,y,z)=>{if(y<c.top-.052)return 0;const u=(y-(c.top-.021))/.0225;const b=Math.pow(Math.abs(u),6);return -.0016*Math.exp(-b);},[-.3,c.top-.06,-.3,.3,c.top+.03,.3]);
  return {ops:[...ops,...G.ops]};}
// folds, added after the smoothing of the cloth
function folds(who,proj){const c=CUTS[who],P=params(who);const G=new Sculpt();G.side=0;{const g0=G.groove.bind(G);G.groove=(p,w,d)=>g0(p.map(proj),w,d);}let seed={striker:5,bjj:11,wrestler:3}[who];const rnd=()=>(seed=(seed*16807)%2147483647)/2147483647;const T=c.tight;
  for(const s of [1,-1]){if(!T){const n=6;for(let i=0;i<n;i++){const a=(i+.55*rnd())/n*Math.PI*2+(s>0?.2:.7);const y0=c.hem-.012,y1=c.hem+.12+.12*rnd();const d=-(.0048+.0040*rnd());const R=.094*P.thigh+c.flare*.7;const pt=(y,da,rr=1)=>{const [cx,cz]=legAxis(y);return [s*(cx+Math.sin(a+da)*R*rr),y,cz+Math.cos(a+da)*R*rr];};const w=.011+.006*rnd();const tw=.35*(rnd()-.5);G.groove([pt(y0,0),pt((y0+y1)/2,tw*.45),pt(y1,tw,.96)],[w*1.15,w,w*.7],[d,d*.8,d*.08]);const g=.0030+.002*rnd();G.groove([pt(y0,.30),pt((y0+y1)/2,.30+tw*.5),pt(y1-.03,.30+tw,.96)],[w*.9,w*.8,w*.6],[g,g*.8,g*.1]);}}
    const m=T?.55:1.45;
    for(const [p,q,r,d] of [[[.010,.852,.062],[.060,.905,.090],[.122,.968,.066],-.0034],[[.014,.838,.060],[.075,.872,.090],[.146,.915,.056],-.0036],[[.018,.820,.056],[.080,.832,.084],[.156,.860,.046],-.0028],[[.012,.846,.062],[.068,.889,.090],[.134,.942,.062],.0030],[[.016,.829,.058],[.078,.852,.088],[.150,.888,.052],.0028],
      [[.024,.868,-.128],[.090,.850,-.150],[.166,.872,-.100],-.0040],[[.026,.846,-.122],[.090,.826,-.142],[.166,.842,-.092],-.0034],[[.024,.857,-.126],[.090,.838,-.146],[.166,.857,-.096],.0036],[[.150,.990,.040],[.172,.955,.004],[.176,.930,-.050],-.0026],[[.040,.985,.098],[.085,.968,.092],[.130,.975,.060],-.0018]])G.groove([p,q,r].map(v=>[s*v[0],v[1]+.014*(rnd()-.5),v[2]]),[.0080,.0095,.0080],[d*m*.3,d*m,d*m*.25]);
    // gathers below the elastic band
    if(!T)for(let i=0;i<15;i++){const a=(i+rnd()*.7)/15*Math.PI;const x=Math.sin(a)*.170,z=-.028+Math.cos(a)*.128;const d=-(.0016+.0016*rnd());G.groove([[s*x,c.top-.050,z],[s*x*1.02,c.top-.050-.03-.04*rnd(),z*1.02]],[.0050,.0060],[d,d*.1]);}}
  return {ops:G.ops};}
// signed distance to the cut lines (positive = cloth)
export function cutter(who){const c=CUTS[who];return (x,y,z)=>{let d=Math.min(c.top-y,y-c.hem);if(c.slit){const ax=Math.abs(x);const [cx,cz]=legAxis(y);if(ax>cx){const zz=Math.abs(z-cz+.004);const h=c.hem+c.slit;const nx=.957,ny=.29;d=Math.min(d,Math.max(zz*nx-(h-y)*ny,ax>cx+.03?-1:zz));}}return d;};}

export function addFolds(g,who,GridEval){const {nx,ny,nz,h,min,d}=g;const ge=new GridEval(g);const proj=p=>{for(let k=0;k<6;k++){const q=ge.grad(...p),v=ge.d(...p);const s=Math.max(-.02,Math.min(.02,v/Math.max(.3,q[3])));p=p.map((x,i)=>x-q[i]*s);}return p;};const E=new Eval(folds(who,proj).ops);for(let x=0;x<nx;x++)for(let y=0;y<ny;y++)for(let z=0;z<nz;z++){const i=(x*ny+y)*nz+z;if(Math.abs(d[i])>.030)continue;const X=min[0]+x*h,Y=min[1]+y*h,Z=min[2]+z*h;let v=0;for(const o of E.list(X,Y,Z))v+=o.f(X,Y,Z);d[i]+=v;}return g;}
