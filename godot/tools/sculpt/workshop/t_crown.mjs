import {sculptMesh} from './make.mjs';import {loops} from './decimate.mjs';
const m=await sculptMesh('wrestler',{verts:43000});const P=m.pos,T=m.tri;console.log('loops',loops(T).map(l=>l.length+'@'+[0,1,2].map(k=>(l.reduce((s,v)=>s+P[v*3+k],0)/l.length).toFixed(3))));
const near=new Set();for(let i=0;i<P.length/3;i++)if(P[i*3+1]>1.79&&Math.hypot(P[i*3],P[i*3+2]+.03)<.03)near.add(i);console.log('verts near crown',near.size);
for(const i of [...near].slice(0,25))console.log([0,1,2].map(k=>P[i*3+k].toFixed(4)).join(' '),'n',[0,1,2].map(k=>m.nor[i*3+k].toFixed(2)).join(' '),'d',(m.F.d(P[i*3],P[i*3+1],P[i*3+2])*1000).toFixed(2));
let c=0,flip=0;for(let t=0;t<T.length;t+=3){if(!near.has(T[t]))continue;c++;const [a,b,d]=[T[t]*3,T[t+1]*3,T[t+2]*3];const u=[0,1,2].map(k=>P[b+k]-P[a+k]),v=[0,1,2].map(k=>P[d+k]-P[a+k]);const ny=u[2]*v[0]-u[0]*v[2];if(ny<=0)flip++;}console.log('tris',c,'flipped',flip);
