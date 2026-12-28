import {sculptMesh} from './make.mjs';import {layout} from './uv.mjs';
const who=process.argv[2];const m=await sculptMesh(who,{verts:46000,check:1});const P=m.pos,T=m.tri;let c=0,mx=0;for(let t=0;t<T.length;t+=3)for(let k=0;k<3;k++){const a=T[t+k]*3,b=T[t+(k+1)%3]*3;const d=Math.hypot(P[a]-P[b],P[a+1]-P[b+1],P[a+2]-P[b+2]);if(d>.024)c++;if(d>mx)mx=d;}
console.log(who,'final edges over 24 mm',c,'longest',(mx*1000).toFixed(1));const l=layout(m);console.log('mm/texel',l.mmPerTexel.map(v=>v.toFixed(2)));
