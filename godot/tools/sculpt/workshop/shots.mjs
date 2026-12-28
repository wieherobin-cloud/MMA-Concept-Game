import path from 'path';import {makeGrid,evalGrids,surfaceNets,project,toTris,normals,sdfAO,GridEval,soften} from './mesh.mjs';import {render} from './view.mjs';import {CUTS,cutter,addFolds} from './shorts.mjs';import {openSurface,rims} from './mesher.mjs';import {LOOK} from './fighters.mjs';import {skinWt} from './fighters.mjs';
const who=process.argv[2]||'striker';const t0=Date.now();const c=CUTS[who];const h=.0045;
const g=makeGrid([-.285,c.hem-.03,-.235],[.285,c.top+.03,.185],h),b=makeGrid([-.25,.34,-.19],[.25,1.35,.17],.005);
await evalGrids(path.resolve('shorts.mjs'),{shorts:who},[g]);await evalGrids(path.resolve('fighters.mjs'),who,[b]);soften(g,Math.round((c.sig/h)**2*2),(x,y,z)=>1);addFolds(g,who,GridEval);soften(b,2,skinWt);
const m=openSurface(g,cutter(who));const e=m.e;let nor=new Float32Array(m.pos.length);for(let i=0;i<nor.length;i+=3){const q=e.grad(m.pos[i],m.pos[i+1],m.pos[i+2],.004);nor[i]=q[0];nor[i+1]=q[1];nor[i+2]=q[2];}
const r=rims(m,nor,.0022,.014,p=>p[1]>.95?[0,-1,0]:[0,1,0]);console.log(who,'shorts tris',m.tri.length/3,'with rim',r.tri.length/3,Date.now()-t0,'ms');
const eb=new GridEval(b);const mb=surfaceNets(b);project(mb,eb,2,.003);const tb=toTris(mb),nb=normals(mb,eb,.003);const A={pos:r.pos,nor:r.nor,tri:r.tri,col:{striker:[.45,.02,.03],wrestler:[.02,.07,.42],bjj:[.03,.22,.08]}[who],spec:.06,gloss:8,two:true};
render(process.argv[3]+'.png',[{pos:mb.pos,nor:nb,tri:tb,ao:sdfAO(mb,nb,eb),col:LOOK[who].skin,spec:.15,gloss:18},A],[0,40,90,180].map(y=>({yaw:y,span:.74,cx:0,cy:.83,cz:-.03})),400,560,4);console.log(Date.now()-t0,'ms');
