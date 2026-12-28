import path from 'path';import {makeGrid,evalGrids,surfaceNets,project,toTris,normals,sdfAO,GridEval} from './mesh.mjs';import {render} from './view.mjs';
const pose=process.argv[2]||'fist',out=process.argv[3]||'out/g',h=+(process.argv[4]||.0014);const t0=Date.now();
const box=pose==='fist'?[[.625,1.360,-.140],[.885,1.505,.020]]:[[.625,1.350,-.140],[.910,1.505,.040]];const g=[1,2,3].map(()=>makeGrid(box[0],box[1],h));
await evalGrids(path.resolve('gear.mjs'),{hand:pose},[g[0]]);await evalGrids(path.resolve('gear.mjs'),{glove:pose},[g[1]]);await evalGrids(path.resolve('gear.mjs'),{tape:1},[g[2]]);
const parts=g.map((q,i)=>{const e=new GridEval(q);const m=surfaceNets(q);project(m,e,2,h*.6);const tri=toTris(m);const nor=normals(m,e,h*.6);const ao=sdfAO(m,nor,e);return {pos:m.pos,nor,tri,ao,col:[[.40,.205,.125],[.035,.035,.04],[.62,.60,.56]][i],spec:[.16,.35,.08][i],gloss:[18,40,12][i]};});
const c={cx:.765,cy:1.435,cz:-.065,span:.20};render(out+'.png',parts,[{yaw:0,pitch:60,...c},{yaw:90,pitch:10,...c},{yaw:0,pitch:-75,...c},{yaw:40,pitch:25,...c},{yaw:60,pitch:-35,...c},{yaw:180,pitch:30,...c}],520,400,3);console.log(Date.now()-t0,'ms',parts.map(p=>p.tri.length/3));
