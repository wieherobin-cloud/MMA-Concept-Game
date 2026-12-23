# Asset credits

All third-party assets in this folder are CC0 (public domain). Other agents: append your
assets below in the same format.

## World / arena (world agent)

| File(s) | Source | Licence |
| --- | --- | --- |
| `textures/denim_fabric_04/*_1k.jpg` (diffuse, normal GL, roughness) - canvas mat weave | Poly Haven, "Denim Fabric 04" - https://polyhaven.com/a/denim_fabric_04 | CC0 1.0 |
| `textures/fabric_leather_02/*_1k.jpg` (diffuse, normal GL, roughness) - vinyl pads/posts | Poly Haven, "Fabric Leather 02" - https://polyhaven.com/a/fabric_leather_02 | CC0 1.0 |
| `hdri/circus_arena_1k.hdr` - ambient light / reflections | Poly Haven, "Circus Arena" by Oliksiy Yakovlyev - https://polyhaven.com/a/circus_arena | CC0 1.0 |

Everything else in the arena (mat markings, chain-link fence, crowd, LED boards, text) is
generated procedurally in code. All names on boards and mat plates ("Korvex", "Valtrix",
"Nordhalt", "Fight Night", "Octagon Series") are fictional.

## Characters (characters agent)

| File(s) | Source | Licence |
| --- | --- | --- |
| `characters/Superhero_Male_FullBody.gltf/.bin` (body, eyes, eyebrows; image paths edited to `textures/`) | Quaternius, "Universal Base Characters" - https://quaternius.com/packs/universalbasecharacters.html | CC0 1.0 (Quaternius) |
| `characters/textures/T_Superhero_Male_Light.png` (renamed from `T_Superhero_Male_Ligh.png`), `T_Superhero_Male_Normal.png` (Godot/OpenGL normals), `T_Superhero_Male_Roughness.png`, `T_Eye_Brown.png`, `T_Eye_Normal.png`, `T_Hair_1_BaseColor.png`, `T_Hair_1_Normal.png` | Quaternius, "Universal Base Characters" - https://quaternius.com/packs/universalbasecharacters.html | CC0 1.0 (Quaternius) |
| `characters/hair/Hair_Buzzed`, `Hair_Beard`, `Hair_SimpleParted` (`.gltf/.bin`, rigged to the Head bone) | Quaternius, "Universal Base Characters" (Hairstyles) - https://quaternius.com/packs/universalbasecharacters.html | CC0 1.0 (Quaternius) |

MMA gloves, the shorts recolour / waistband shader and all fighter animation (guard, footwork,
strikes, block, hit reactions) are generated procedurally in code. The Universal Animation
Library packs (https://quaternius.com/packs/universalanimationlibrary.html,
https://quaternius.com/packs/universalanimationlibrary2.html, CC0 1.0) were evaluated. UAL1 Standard (assets/animations/ual1/, by Quaternius, CC0 1.0,
License.txt alongside) is included for the clip viewer and the hybrid clip layer prototype.
UAL2 Standard (assets/animations/ual2/UAL2_Standard.glb, UAL2_Standard_RM.glb, by Quaternius,
"Universal Animation Library 2" - https://quaternius.com/packs/universalanimationlibrary2.html,
CC0 1.0, License.txt alongside) is included for the clip viewer and the clip layer evaluation
(docs/ual2_clips.md).
