// Tiny software renderer for sculpt previews -> PNG
import zlib from 'zlib';import fs from 'fs';
export function png(file,w,h,rgb){const raw=Buffer.alloc((w*3+1)*h);for(let y=0;y<h;y++){raw[y*(w*3+1)]=0;Buffer.from(rgb.buffer,rgb.byteOffset+y*w*3,w*3).copy(raw,y*(w*3+1)+1);}
  const crcT=new Int32Array(256).map((_,n)=>{let c=n;for(let k=0;k<8;k++)c=c&1?0xedb88320^(c>>>1):c>>>1;return c;});const crc=b=>{let c=-1;for(const x of b)c=crcT[(c^x)&255]^(c>>>8);return (c^-1)>>>0;};
  const ch=(t,d)=>{const b=Buffer.concat([Buffer.from(t),d]);const o=Buffer.alloc(8+b.length);o.writeUInt32BE(d.length,0);b.copy(o,4);o.writeUInt32BE(crc(b),4+b.length);return o;};const ih=Buffer.alloc(13);ih.writeUInt32BE(w,0);ih.writeUInt32BE(h,4);ih[8]=8;ih[9]=2;
  fs.writeFileSync(file,Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]),ch('IHDR',ih),ch('IDAT',zlib.deflateSync(raw,{level:4})),ch('IEND',Buffer.alloc(0))]));}
const nrm=a=>{const l=Math.hypot(...a);return a.map(v=>v/l);};
// parts: [{pos,nor,tri,col(per vertex rgb 0..1 or const),ao}] ; views: [{yaw,pitch,cx,cy,cz,span}] each drawn in a w*h tile
export function render(file,parts,views,w,h,cols=views.length){const rows=Math.ceil(views.length/cols);const W=w*cols,H=h*rows;const img=new Uint8Array(W*H*3);
  const SS=2;const bw=w*SS,bh=h*SS;const zb=new Float32Array(bw*bh);const fb=new Float32Array(bw*bh*3);
  views.forEach((v,vi)=>{zb.fill(-1e9);for(let i=0;i<fb.length;i+=3){const y=((i/3)/bw|0)/bh;fb[i]=.10+.07*(1-y);fb[i+1]=.11+.075*(1-y);fb[i+2]=.13+.085*(1-y);}
    const cy=Math.cos(v.yaw*Math.PI/180),sy=Math.sin(v.yaw*Math.PI/180),cp=Math.cos((v.pitch||0)*Math.PI/180),sp=Math.sin((v.pitch||0)*Math.PI/180);
    const R=(x,y,z)=>{const X=x*cy-z*sy,Z=x*sy+z*cy;return [X,y*cp-Z*sp,y*sp+Z*cp];};const s=bh/v.span;
    const L1=nrm([-.55,.65,.6]),L2=nrm([.8,.15,.35]),L3=nrm([.5,.5,-.75]),L4=nrm([-.7,.3,-.65]);
    for(const P of parts){const n=P.pos.length/3;const sx=new Float32Array(n),sY=new Float32Array(n),sz=new Float32Array(n),nx=new Float32Array(n),ny=new Float32Array(n),nz=new Float32Array(n);
      for(let i=0;i<n;i++){const q=R(P.pos[i*3]-v.cx,P.pos[i*3+1]-v.cy,P.pos[i*3+2]-v.cz);let f=1;if(v.dist)f=v.dist/(v.dist-q[2]);sx[i]=bw/2+q[0]*s*f;sY[i]=bh/2-q[1]*s*f;sz[i]=q[2];const m=R(P.nor[i*3],P.nor[i*3+1],P.nor[i*3+2]);nx[i]=m[0];ny[i]=m[1];nz[i]=m[2];}
      const T=P.tri;const cc=P.col;const per=cc.length>3;const spec=P.spec??.25,gl=P.gloss??22;
      for(let t=0;t<T.length;t+=3){const a=T[t],b=T[t+1],c=T[t+2];const x0=sx[a],y0=sY[a],x1=sx[b],y1=sY[b],x2=sx[c],y2=sY[c];const ar=(x1-x0)*(y2-y0)-(x2-x0)*(y1-y0);if(ar>=0&&!P.two)continue;if(ar===0)continue;
        const mnx=Math.max(0,Math.floor(Math.min(x0,x1,x2))),mxx=Math.min(bw-1,Math.ceil(Math.max(x0,x1,x2))),mny=Math.max(0,Math.floor(Math.min(y0,y1,y2))),mxy=Math.min(bh-1,Math.ceil(Math.max(y0,y1,y2)));if(mnx>mxx||mny>mxy)continue;const ia=1/ar;
        for(let y=mny;y<=mxy;y++)for(let x=mnx;x<=mxx;x++){const px=x+.5,py=y+.5;const w1=((px-x0)*(y2-y0)-(x2-x0)*(py-y0))*ia,w2=((x1-x0)*(py-y0)-(px-x0)*(y1-y0))*ia,w0=1-w1-w2;if(w0<-1e-5||w1<-1e-5||w2<-1e-5)continue;
          const z=w0*sz[a]+w1*sz[b]+w2*sz[c];const o=y*bw+x;if(z<=zb[o])continue;let X=w0*nx[a]+w1*nx[b]+w2*nx[c],Y=w0*ny[a]+w1*ny[b]+w2*ny[c],Z=w0*nz[a]+w1*nz[b]+w2*nz[c];const l=Math.hypot(X,Y,Z)||1;X/=l;Y/=l;Z/=l;if(P.two&&Z<0){X=-X;Y=-Y;Z=-Z;}zb[o]=z;
          const ao=P.ao?w0*P.ao[a]+w1*P.ao[b]+w2*P.ao[c]:1;const d=(L,wr)=>Math.max(0,(X*L[0]+Y*L[1]+Z*L[2]+wr)/(1+wr));const sp1=L=>{const hx=L[0],hy=L[1],hz=L[2]+1;const hl=Math.hypot(hx,hy,hz);return Math.pow(Math.max(0,(X*hx+Y*hy+Z*hz)/hl),gl);};
          const k=d(L1,.08)*1.05,f=d(L2,.15)*.28,r=d(L3,0)*.5+d(L4,0)*.4,am=(.10+.09*Y);const ss=(sp1(L1)*spec+sp1(L2)*spec*.25)*(.3+.7*ao);
          for(let q=0;q<3;q++){const al=per?w0*cc[a*3+q]+w1*cc[b*3+q]+w2*cc[c*3+q]:cc[q];const wk=[1.05,.98,.9][q],wf=[.8,.95,1.2][q],wr=[.95,1,1.15][q];fb[o*3+q]=al*((k*wk+f*wf+r*wr)*(.35+.65*ao)+am*2.0*ao*[.85,.95,1.1][q])+ss*wk;}}}}
    const ox=(vi%cols)*w,oy=(vi/cols|0)*h;for(let y=0;y<h;y++)for(let x=0;x<w;x++)for(let q=0;q<3;q++){let a=0;for(let j=0;j<SS;j++)for(let i=0;i<SS;i++)a+=fb[((y*SS+j)*bw+x*SS+i)*3+q];a/=SS*SS;a=a/(1+a*.18);img[((oy+y)*W+ox+x)*3+q]=Math.max(0,Math.min(255,Math.pow(a,1/2.2)*255));}});
  png(file,W,H,img);}
