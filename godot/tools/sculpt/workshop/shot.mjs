import {fileURLToPath} from 'url';import path from 'path';import {build} from './fighters.mjs';import {makeGrid,evalGrids,surfaceNets,project,toTris,normals,sdfAO} from './mesh.mjs';import {soften,GridEval} from "./mesh.mjs";import {skinWt} from "./fighters.mjs";import {Eval} from './sdf.mjs';import {render} from './view.mjs';import {loadBase} from './base.mjs';
const [,,who='striker',out='a',mode='body',hh]=process.argv;const t0=Date.now();
const S=build(who);const H=(await import('./fighters.mjs')).LOOK[who];const ev=new Eval(S.ops);const h=+(hh||0.006);
const R={body:[[-0.94,-0.012,-0.19],[0.94,1.83,0.17]],torso:[[-0.36,0.84,-0.19],[0.36,1.83,0.17]],hand:[[0.66,1.36,-0.13],[0.94,1.50,0.05]],foot:[[0.05,-0.012,-0.17],[0.19,0.20,0.15]],leg:[[0.0,-0.012,-0.18],[0.22,1.0,0.15]],arm:[[0.1,1.33,-0.18],[0.94,1.56,0.06]]}[mode];
const g=makeGrid(R[0],R[1],h);await evalGrids(path.resolve("fighters.mjs"),who,[g]);const t1=Date.now();soften(g,Math.round((0.0052/h)**2*2),skinWt);const ge=new GridEval(g);
const m=surfaceNets(g);project(m,ge,2,h*0.6);const tri=toTris(m);const nor=normals(m,ge,h*0.6);const ao=sdfAO(m,nor,ge);
console.log(who,mode,'verts',m.pos.length/3,'tris',tri.length/3,'grid',t1-t0,'ms total',Date.now()-t0,'ms');
if(process.argv.includes('cmp')){const b=loadBase();const by={};for(let i=0;i<b.count;i++){let bi=0;for(let k=1;k<4;k++)if(b.w[i*4+k]>b.w[i*4+bi])bi=k;const n=b.joints[b.ji[i*4+bi]].name;if(!/_l$/.test(n)&&/_r$/.test(n))continue;(by[n]??=[]).push(-1000*ev.d(b.pos[i*3],b.pos[i*3+1],b.pos[i*3+2]));}
  for(const n in by){const a=by[n].sort((x,y)=>x-y);if(a.length<12)continue;const q=f=>a[Math.floor(f*(a.length-1))].toFixed(1).padStart(6);console.log(n.padEnd(12),String(a.length).padStart(4),'own surface outside old by mm: p10',q(.1),'p50',q(.5),'p90',q(.9));}}
const part={pos:m.pos,nor,tri,ao,col:H.skin};
const V={body:[{yaw:0,span:1.92},{yaw:40,span:1.92},{yaw:90,span:1.92},{yaw:180,span:1.92}].map(v=>({...v,cx:0,cy:.905,cz:-.03})),
 torso:[0,38,90,180].map(y=>({yaw:y,span:1.02,cx:0,cy:1.34,cz:-.03})),hand:[[0,80],[0,-80],[0,0],[-60,20]].map(([y,p])=>({yaw:y,pitch:p,span:.30,cx:.80,cy:1.44,cz:-.05})),
 foot:[[0,10],[90,5],[-90,5],[30,50],[180,10]].map(([y,p])=>({yaw:y,pitch:p,span:.30,cx:.118,cy:.07,cz:-.02})),leg:[0,45,90,180,-90].map(y=>({yaw:y,span:1.05,cx:.112,cy:.50,cz:-.03})),arm:[[0,0],[0,60],[180,0],[0,-80]].map(([y,p])=>({yaw:y,pitch:p,span:.62,cx:.5,cy:1.45,cz:-.06}))}[mode];
const sz={body:[480,960],torso:[400,560],hand:[480,400],foot:[400,400],leg:[260,760],arm:[900,400]}[mode];
render(`${out}.png`,[part],V,sz[0],sz[1],mode==='arm'?1:V.length);console.log('done',Date.now()-t0,'ms');
