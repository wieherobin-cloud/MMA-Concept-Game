// writes the .import settings of the fighters (texture compression, no level-of-detail for the hair)
const fs=require('fs');const base='C:/Users/robin/MMA-Concept-Game/godot/assets/characters';
const tex=(p,normal,hq)=>{const f=p+'.import';let keep='';if(fs.existsSync(f)){const m=/^uid=.*$/m.exec(fs.readFileSync(f,'utf8'));if(m)keep=m[0]+'\n';}
fs.writeFileSync(f,`[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n${keep}\n[deps]\n\n[params]\n\ncompress/mode=2\ncompress/high_quality=${hq}\ncompress/normal_map=${normal?1:0}\nmipmaps/generate=true\nroughness/mode=0\nprocess/fix_alpha_border=false\ndetect_3d/compress_to=0\n`);};
for(const id of ['striker','wrestler','bjj']){for(const part of ['body','head','gear'])for(const k of ['albedo','normal','orm'])tex(`${base}/${id}/${id}_${part}_${k}.webp`,k==='normal',k==='albedo'&&part!=='gear');
 const f=`${base}/${id}/${id}.glb.import`;let keep='';if(fs.existsSync(f)){const m=/^uid=.*$/m.exec(fs.readFileSync(f,'utf8'));if(m)keep=m[0]+'\n';}
 fs.writeFileSync(f,`[remap]\n\nimporter="scene"\nimporter_version=1\ntype="PackedScene"\n${keep}\n[deps]\n\n[params]\n\nnodes/use_name_suffixes=false\nmeshes/ensure_tangents=true\nmeshes/generate_lods=true\nmeshes/create_shadow_meshes=true\nmeshes/light_baking=0\nskins/use_named_skins=true\nanimation/import=false\n_subresources={\n"meshes": {\n"${id}_Hair": {\n"generate/lods": 2,\n"generate/shadow_meshes": 2\n}\n}\n}\n`);}
tex(base+'/skin_detail.webp',false,false);
