import path from 'path';import {makeGrid,evalGrids,surfaceNets,project,toTris,normals,sdfAO,soften,GridEval} from './mesh.mjs';import {buildHead,LOOK,skinWt} from './fighters.mjs';import {render} from './view.mjs';import {facePaint} from './paint.mjs';import {EYE} from './head.mjs';
const [,,who='striker',out='h',hh='0.0015',views='all']=process.argv;const t0=Date.now();const h=+hh;
const g=makeGrid([-0.10,1.50,-0.135],[0.10,1.822,0.125],h);await evalGrids(path.resolve('fighters.mjs'),{head:who},[g]);soften(g,Math.round((0.0042/h)**2*2),(x,y,z)=>Math.min(1,Math.max(.045,(1.585-y)/.03)));const ge=new GridEval(g);
const m=surfaceNets(g);project(m,ge,2,h*.6);const tri=toTris(m),nor=normals(m,ge,h*.6),ao=sdfAO(m,nor,ge);const A=LOOK[who];
const n=m.pos.length/3;const col=new Float32Array(n*3);const lin=c=>c.map(v=>Math.pow(v,2.2));for(let i=0;i<n;i++){const c=facePaint(m.pos[i*3],m.pos[i*3+1],m.pos[i*3+2],A);col.set(c,i*3);}
console.log(who,'head verts',n,'ms',Date.now()-t0);
function eye(s){const pos=[],nor=[],tri=[],col=[];const R=EYE.r,N=40,M=28;for(let j=0;j<=M;j++)for(let i=0;i<=N;i++){const th=j/M*Math.PI,ph=i/N*2*Math.PI;const d=[Math.sin(th)*Math.cos(ph),Math.sin(th)*Math.sin(ph),Math.cos(th)];const g=[d[0]*Math.cos(s*.05)+d[2]*Math.sin(s*.05),d[1],d[2]*Math.cos(s*.05)-d[0]*Math.sin(s*.05)];
  pos.push(s*EYE.c[0]+g[0]*R,EYE.c[1]+g[1]*R,EYE.c[2]+g[2]*R);nor.push(...g);const a=th*R;let c=[.62,.58,.55];if(a<.0060)c=A.iris;if(a>.0054&&a<.0060)c=A.iris.map(v=>v*.35);if(a<.0023)c=[.01,.01,.01];col.push(...c);}
  for(let j=0;j<M;j++)for(let i=0;i<N;i++){const a=j*(N+1)+i,b=a+1,c=a+N+1,d=c+1;tri.push(a,c,b,b,c,d);}return {pos,nor,tri,col,spec:.9,gloss:160};}
const parts=[{pos:m.pos,nor,tri,ao,col,spec:.16,gloss:18},eye(1),eye(-1)];
const V=(views==='all'?[[0,0],[35,0],[90,0],[-40,12],[20,-18],[180,0]]:[[0,0],[35,3]]).map(([y,p])=>({yaw:y,pitch:p,cx:0,cy:views==='all'?1.675:1.665,cz:-.005,span:views==='all'?.33:.20,dist:1.2}));
render(`${out}.png`,parts,V,views==='all'?640:900,views==='all'?640:900,views==='all'?3:2);console.log('done',Date.now()-t0);
